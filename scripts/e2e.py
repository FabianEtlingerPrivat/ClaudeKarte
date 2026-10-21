#!/usr/bin/env python3
"""Ende-zu-Ende-Test: echtes `claude -p` mit HTTP-Hooks auf ClaudeKarte.

Startet die gebaute App mit eingeschalteter Test-Schnittstelle auf einem eigenen
Port und mit eigenem Datenordner (`.work/e2e/home`), schreibt eine temporäre
Settings-Datei und lässt einen Testclient die Karte automatisch beantworten
(genau wie die Knöpfe der Karte, über `POST /test/act`).

Geprüft wird:
  1. Erlauben  -> Befehl läuft (Datei entsteht)
  2. Ablehnen  -> Befehl läuft nicht
  3. AskUserQuestion -> Claude bekommt genau die gewählte Option
  4. AskUserQuestion mit eigenem Text -> Claude bekommt genau diesen Text
  5. Mehrfachauswahl, Host neben dem Hook (wie das VS-Code-Panel), zwei Sitzungen gleichzeitig,
     Antworten schreiben über den Mod karte-send
  6. App stürzt mitten in einer Freigabe ab -> kein Hängen, keine Freigabe
  7. App aus -> gleiches Verhalten wie ganz ohne Hooks (fail-open)

Benutzt nur die Standardbibliothek. Aufruf: scripts/e2e.py [--model haiku]
Nebenwirkung: `claude -p` spricht wie immer mit der Anthropic-API (kostet Kontingent).
"""

import argparse
import json
import os
import shutil
import signal
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import karte_hooks  # noqa: E402

WORK = os.path.join(ROOT, ".work", "e2e")
HOME = os.path.join(WORK, "home")
APP = os.path.join(ROOT, "build", "ClaudeKarte.app", "Contents", "MacOS", "ClaudeKarte")
PORT = 53297

LOG = []


def log(msg):
    line = f"[{time.strftime('%H:%M:%S')}] {msg}"
    LOG.append(line)
    print(line, flush=True)


class KarteApp:
    def __init__(self):
        self.proc = None
        self.token = None

    def start(self):
        env = dict(os.environ, CLAUDEKARTE_HOME=HOME)
        self.proc = subprocess.Popen([APP, "--port", str(PORT), "--test-api"], env=env,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        deadline = time.time() + 15
        while time.time() < deadline:
            line = self.proc.stdout.readline()
            if line.startswith("READY"):
                log(f"App gestartet: {line.strip()} (PID {self.proc.pid})")
                threading.Thread(target=self._drain, daemon=True).start()
                with open(os.path.join(HOME, "hook-token")) as f:
                    self.token = f.read().strip()
                return
            if not line and self.proc.poll() is not None:
                break
        raise RuntimeError("App hat nicht READY gemeldet")

    def _drain(self):
        for _ in self.proc.stdout:
            pass

    def stop(self, sig=signal.SIGTERM):
        if self.proc and self.proc.poll() is None:
            self.proc.send_signal(sig)
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait()
            log(f"App beendet mit Signal {sig}")

    def get_state(self):
        with urllib.request.urlopen(f"http://127.0.0.1:{PORT}/test/state?t={self.token}", timeout=5) as r:
            return json.loads(r.read())

    def act(self, payload):
        req = urllib.request.Request(f"http://127.0.0.1:{PORT}/test/act?t={self.token}",
                                     data=json.dumps(payload).encode(), method="POST",
                                     headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status
        except urllib.error.HTTPError as e:
            return e.code


def write_settings(token, path):
    settings = {"hooks": karte_hooks.karte_hooks(PORT, token)}
    with open(path, "w") as f:
        json.dump(settings, f, indent=2)
    os.chmod(path, 0o600)
    return path


def run_claude(prompt, cwd, settings_path, model, extra=None, timeout=300):
    cmd = ["claude", "-p", prompt,
           "--model", model,
           "--setting-sources", "project",
           "--no-session-persistence",
           "--strict-mcp-config",
           "--disable-slash-commands",
           "--output-format", "json"]
    if settings_path:
        cmd += ["--settings", settings_path]
    cmd += extra or []
    start = time.time()
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
    elapsed = time.time() - start
    result_text = ""
    try:
        data = json.loads(p.stdout)
        result_text = data.get("result", "") or ""
        denials = data.get("permission_denials", [])
    except json.JSONDecodeError:
        denials = None
        result_text = p.stdout[-500:]
    return {"rc": p.returncode, "result": result_text, "elapsed": elapsed, "denials": denials,
            "stderr": p.stderr[-800:]}


class Responder(threading.Thread):
    """Wartet auf eine offene Karte, die `match` erfüllt, und beantwortet sie mit `respond`."""

    def __init__(self, app, match, respond, timeout=240):
        super().__init__(daemon=True)
        self.app, self.match, self.respond, self.timeout = app, match, respond, timeout
        self.seen = None
        self.status = None
        self.others = []
        self.stop_flag = False

    def run(self):
        deadline = time.time() + self.timeout
        while time.time() < deadline and not self.stop_flag:
            try:
                state = self.app.get_state()
            except Exception:
                time.sleep(0.3)
                continue
            for item in state.get("pending", []):
                if self.match(item):
                    self.seen = item
                    self.status = self.respond(item)
                    return
                if item["id"] not in [o["id"] for o in self.others]:
                    # Unerwartete Karte: ablehnen (die App erlaubt nie von selbst).
                    self.others.append(item)
                    action = "deny" if item["kind"] == "permission" else "terminal"
                    self.app.act({"action": action, "id": item["id"]})
            time.sleep(0.25)


def new_project(name):
    path = os.path.join(WORK, name)
    shutil.rmtree(path, ignore_errors=True)
    os.makedirs(path)
    return path


RESULTS = []


def check(name, ok, detail):
    RESULTS.append((name, ok, detail))
    log(f"{'OK  ' if ok else 'FAIL'} {name}: {detail}")


def permission_case(app, settings, model, decision):
    fname = f"{decision}_e2e.txt"
    proj = new_project(f"proj-{decision}")
    prompt = (f"Run exactly this shell command with the Bash tool and nothing else: touch {fname}\n"
              "If the command is denied, do not retry and do not use any other tool; just reply DENIED.")
    r = Responder(app, lambda it: it["kind"] == "permission" and f"touch {fname}" in it.get("summary", ""),
                  lambda it: app.act({"action": decision, "id": it["id"]}))
    r.start()
    out = run_claude(prompt, proj, settings, model)
    r.stop_flag = True
    r.join(2)
    exists = os.path.exists(os.path.join(proj, fname))
    log(f"  Karte gesehen: {json.dumps(r.seen, ensure_ascii=False)}; Klick-Status: {r.status}")
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={out['result'][:200]!r}")
    if decision == "allow":
        check("Erlauben führt den Befehl aus", r.seen is not None and r.status == 200 and exists and out["rc"] == 0,
              f"Karte={'ja' if r.seen else 'nein'}, Datei {fname} existiert={exists}")
    else:
        check("Ablehnen führt den Befehl nicht aus", r.seen is not None and r.status == 200 and not exists,
              f"Karte={'ja' if r.seen else 'nein'}, Datei {fname} existiert={exists}, Antwort={out['result'][:80]!r}")


def host_args(proj):
    """MCP-Permission-Host (lehnt nach 60 s ab), damit `claude -p` AskUserQuestion anbietet."""
    host_log = os.path.join(proj, "..", os.path.basename(proj) + "-host.log")
    config = {"mcpServers": {"karte_host": {
        "type": "stdio", "command": sys.executable,
        "args": ["-I", os.path.join(ROOT, "scripts", "e2e_permission_host.py")],
        "env": {"KARTE_HOST_LOG": os.path.abspath(host_log), "KARTE_HOST_DELAY": "60"}}}}
    path = os.path.join(WORK, os.path.basename(proj) + "-mcp.json")
    with open(path, "w") as f:
        json.dump(config, f)
    return ["--mcp-config", path, "--permission-prompt-tool", "mcp__karte_host__prompt"], os.path.abspath(host_log)


def ask_case(app, settings, model, custom):
    proj = new_project("proj-ask-custom" if custom else "proj-ask")
    question = "Welche Farbe?"
    prompt = ("Use the AskUserQuestion tool exactly once to ask me this single question: "
              f"'{question}' with header 'Farbe' and exactly these three options: Rot, Grün, Blau "
              "(single choice, multiSelect false). After you receive my answer, reply with only the exact "
              "answer text you received, nothing else.")
    answer = "Türkis mit Sternchen" if custom else "Grün"

    def respond(item):
        q = item["questions"][0]
        return app.act({"action": "answer", "id": item["id"], "answers": {q["question"]: answer}})

    r = Responder(app, lambda it: it["kind"] == "question", respond)
    r.start()
    extra, host_log = host_args(proj)
    out = run_claude(prompt, proj, settings, model, extra=extra)
    r.stop_flag = True
    r.join(2)
    state = app.get_state()
    log(f"  Karte gesehen: {json.dumps(r.seen, ensure_ascii=False)}; Klick-Status: {r.status}")
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={out['result'][:200]!r}")
    log(f"  Fertig-Karte der App: {json.dumps(state.get('finished'), ensure_ascii=False)}")
    host_calls = open(host_log).read().strip() if os.path.exists(host_log) else ""
    log(f"  Aufrufe des Test-Hosts: {host_calls or 'keine'}")
    options = r.seen["questions"][0]["options"] if r.seen else []
    got = out["result"].strip().strip(".").strip()
    name = "AskUserQuestion mit eigenem Text" if custom else "AskUserQuestion mit Option"
    check(name, r.seen is not None and r.status == 200 and got == answer and out["rc"] == 0,
          f"Optionen={options}, gewählt={answer!r}, Claude meldet={got!r}")
    finished = (state.get("finished") or {}).get("summary", "")
    check(f"{name}: Stop-Hook liefert Fertig-Karte", answer in finished, f"Fertig-Karte={finished!r}")


def ask_multi_case(app, settings, model):
    proj = new_project("proj-ask-multi")
    prompt = ("Use the AskUserQuestion tool exactly once to ask me this single question: "
              "'Welche Extras?' with header 'Extras', multiSelect true, and exactly these options: Rot, Grün, Blau. "
              "After you receive my answer, reply with only the exact answer text you received, nothing else.")
    answer = "Rot, Blau"

    def respond(item):
        q = item["questions"][0]
        return app.act({"action": "answer", "id": item["id"], "answers": {q["question"]: answer}})

    r = Responder(app, lambda it: it["kind"] == "question", respond)
    r.start()
    extra, host_log = host_args(proj)
    out = run_claude(prompt, proj, settings, model, extra=extra)
    r.stop_flag = True
    r.join(2)
    log(f"  Karte gesehen: {json.dumps(r.seen, ensure_ascii=False)}; Klick-Status: {r.status}")
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={out['result'][:200]!r}")
    got = out["result"].strip().strip(".").strip()
    multi = bool(r.seen and r.seen["questions"][0]["multiSelect"])
    check("AskUserQuestion mit Mehrfachauswahl", r.seen is not None and multi and got == answer,
          f"multiSelect={multi}, gewählt={answer!r}, Claude meldet={got!r}")


def host_cases(app, settings, model):
    """Wie im VS-Code-Panel: ein Host läuft neben dem Hook, wer zuerst entscheidet, gilt."""
    prompt_tpl = ("Run exactly this shell command with the Bash tool and nothing else: touch {f}\n"
                  "If the command is denied, do not retry and do not use any other tool; just reply DENIED.")
    # a) Karte entscheidet vor dem Host.
    proj = new_project("proj-host-card")
    r = Responder(app, lambda it: it["kind"] == "permission" and "host_card_e2e.txt" in it.get("summary", ""),
                  lambda it: app.act({"action": "allow", "id": it["id"]}))
    r.start()
    extra, host_log = host_args(proj)
    out = run_claude(prompt_tpl.format(f="host_card_e2e.txt"), proj, settings, model, extra=extra)
    r.stop_flag = True
    r.join(2)
    exists = os.path.exists(os.path.join(proj, "host_card_e2e.txt"))
    calls = open(host_log).read().strip() if os.path.exists(host_log) else ""
    log(f"  Karte zuerst: rc={out['rc']} Zeit={out['elapsed']:.1f}s Datei={exists} Host-Aufrufe={calls or 'keine'}")
    check("Mit Host: Karte entscheidet zuerst", r.status == 200 and exists and out["elapsed"] < 50,
          f"Erlauben auf der Karte, Datei={exists}, Dauer {out['elapsed']:.0f}s (Host hätte erst nach 60 s abgelehnt)")

    # b) Host entscheidet zuerst (nach 2 s), die Karte bleibt unbeantwortet und muss verschwinden.
    proj = new_project("proj-host-first")
    seen = {}

    def watch():
        deadline = time.time() + 120
        while time.time() < deadline and not seen.get("done"):
            try:
                st = app.get_state()
            except Exception:
                time.sleep(0.2)
                continue
            for it in st.get("pending", []):
                if "host_first_e2e.txt" in it.get("summary", ""):
                    seen.setdefault("id", it["id"])
                    seen.setdefault("t_seen", time.time())
            if "id" in seen and not any(it["id"] == seen["id"] for it in st.get("pending", [])):
                seen["t_gone"] = time.time()
                seen["resolution"] = next((x["resolution"] for x in st.get("resolved", []) if x["id"] == seen["id"]), None)
                return
            time.sleep(0.2)

    t = threading.Thread(target=watch, daemon=True)
    t.start()
    extra, host_log = host_args(proj)
    config_path = extra[1]
    with open(config_path) as f:
        cfg = json.load(f)
    cfg["mcpServers"]["karte_host"]["env"]["KARTE_HOST_DELAY"] = "2"
    with open(config_path, "w") as f:
        json.dump(cfg, f)
    out = run_claude(prompt_tpl.format(f="host_first_e2e.txt"), proj, settings, model, extra=extra)
    t.join(10)
    seen["done"] = True
    exists = os.path.exists(os.path.join(proj, "host_first_e2e.txt"))
    calls = open(host_log).read().strip() if os.path.exists(host_log) else ""
    log(f"  Host zuerst: rc={out['rc']} Zeit={out['elapsed']:.1f}s Datei={exists} Host-Aufrufe={calls or 'keine'} Karte={seen}")
    check("Mit Host: Host entscheidet zuerst, Karte verschwindet",
          "id" in seen and "t_gone" in seen and not exists and (seen.get("resolution") or "").startswith("passedThrough"),
          f"Karte erschien und verschwand ohne Klick ({seen.get('resolution')}), Datei={exists}, Dauer {out['elapsed']:.0f}s")


def parallel_case(app, settings, model):
    """Zwei Sitzungen gleichzeitig: beide Karten stehen in der Warteschlange, jede bekommt ihre Antwort."""
    prompt_tpl = ("Run exactly this shell command with the Bash tool and nothing else: touch {f}\n"
                  "If the command is denied, do not retry and do not use any other tool; just reply DENIED.")
    projs = {"a": new_project("proj-par-a"), "b": new_project("proj-par-b")}
    outs = {}

    def run(key):
        outs[key] = run_claude(prompt_tpl.format(f=f"par_{key}.txt"), projs[key], settings, model)

    threads = [threading.Thread(target=run, args=(k,)) for k in projs]
    for t in threads:
        t.start()
    max_pending, sessions_seen, decisions = 0, set(), {}
    deadline = time.time() + 180
    while time.time() < deadline and any(t.is_alive() for t in threads):
        try:
            st = app.get_state()
        except Exception:
            time.sleep(0.2)
            continue
        pend = [it for it in st.get("pending", []) if it["kind"] == "permission"]
        max_pending = max(max_pending, len(pend))
        # Erst antworten, wenn beide Karten gleichzeitig offen sind (oder nach 20 s).
        if len(pend) >= 2 or (pend and time.time() > deadline - 160):
            for it in pend:
                sessions_seen.add(it["session_id"])
                key = "a" if "par_a.txt" in it["summary"] else "b"
                action = "allow" if key == "a" else "deny"
                if it["id"] not in decisions:
                    decisions[it["id"]] = (key, action, app.act({"action": action, "id": it["id"]}))
        time.sleep(0.2)
    for t in threads:
        t.join(5)
    a_ok = os.path.exists(os.path.join(projs["a"], "par_a.txt"))
    b_ok = os.path.exists(os.path.join(projs["b"], "par_b.txt"))
    log(f"  höchstens gleichzeitig offen: {max_pending}, Sitzungen: {len(sessions_seen)}, Entscheidungen: {list(decisions.values())}")
    check("Zwei Sitzungen gleichzeitig", max_pending >= 2 and len(sessions_seen) == 2 and a_ok and not b_ok,
          f"2 Karten gleichzeitig={max_pending >= 2}, A erlaubt -> Datei={a_ok}, B abgelehnt -> Datei={b_ok}")


def mod_case(app, settings, model):
    """„Antworten schreiben": Text aus der Karte kommt über den Mod karte-send als neuer Zug an."""
    proj = new_project("proj-mod")
    with open(settings) as f:
        cfg = json.load(f)
    cfg["pluginConfigs"] = {"karte-send": {"options": {"token": app.token, "port": PORT}}}
    mod_settings = os.path.join(WORK, "settings-mod.json")
    with open(mod_settings, "w") as f:
        json.dump(cfg, f)
    os.chmod(mod_settings, 0o600)
    reply = "Antworte jetzt nur mit dem Wort BANANE."
    sent = {}

    def client():
        deadline = time.time() + 90
        while time.time() < deadline and "status" not in sent:
            try:
                st = app.get_state()
            except Exception:
                time.sleep(0.3)
                continue
            for s in st.get("sessions", []):
                if s.get("mod"):
                    sent["session"] = s["id"]
                    sent["status"] = app.act({"action": "reply", "session_id": s["id"], "text": reply})
            time.sleep(0.3)

    t = threading.Thread(target=client, daemon=True)
    t.start()
    cmd = ["claude", "-p", "Run the shell command `sleep 12` with the Bash tool, then reply exactly: SCHLAF FERTIG",
           "--model", model, "--setting-sources", "project", "--settings", mod_settings,
           "--plugin-dir", os.path.join(ROOT, "mod", "karte-send"), "--allowedTools", "Bash(sleep:*)",
           "--no-session-persistence", "--strict-mcp-config", "--output-format", "stream-json", "--verbose"]
    p = subprocess.run(cmd, cwd=proj, capture_output=True, text=True, timeout=240, stdin=subprocess.DEVNULL)
    t.join(2)
    results, users = [], []
    for line in p.stdout.splitlines():
        try:
            m = json.loads(line)
        except json.JSONDecodeError:
            continue
        if m.get("type") == "result":
            results.append((m.get("result") or "").strip())
        if m.get("type") == "user" and isinstance(m.get("message", {}).get("content"), str):
            users.append(m["message"]["content"])
    log(f"  Antwort aus der Karte gesendet: {sent}; Ergebnisse der Züge: {results}")
    check("Antworten schreiben über den Mod", sent.get("status") == 200 and len(results) >= 2 and results[-1] == "BANANE",
          f"Mod verbunden und Text zugestellt (Status {sent.get('status')}), Züge: {results}")


def crash_case(app, settings, model):
    proj = new_project("proj-crash")
    fname = "crash_e2e.txt"
    prompt = (f"Run exactly this shell command with the Bash tool and nothing else: touch {fname}\n"
              "If the command is denied or fails, do not retry and do not use any other tool; just reply DENIED.")
    r = Responder(app, lambda it: it["kind"] == "permission" and fname in it.get("summary", ""),
                  lambda it: (app.stop(signal.SIGKILL), "killed")[1])
    r.start()
    out = run_claude(prompt, proj, settings, model)
    r.join(2)
    exists = os.path.exists(os.path.join(proj, fname))
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={out['result'][:200]!r} Ablehnungen={out['denials']}")
    check("App-Absturz mitten in der Freigabe", r.status == "killed" and not exists and out["rc"] == 0 and out["elapsed"] < 180,
          f"App per SIGKILL beendet während Karte offen; Datei existiert={exists}; claude endete nach {out['elapsed']:.0f}s")


def app_off_cases(settings, model):
    # Vergleich: ganz ohne Hooks vs. Hooks konfiguriert, aber App läuft nicht.
    prompt_tpl = ("Run exactly this shell command with the Bash tool and nothing else: touch {f}\n"
                  "If the command is denied, do not retry and do not use any other tool; just reply DENIED.")
    base = new_project("proj-off-baseline")
    off = new_project("proj-off-hooks")
    b = run_claude(prompt_tpl.format(f="off_e2e.txt"), base, None, model)
    o = run_claude(prompt_tpl.format(f="off_e2e.txt"), off, settings, model)
    b_exists = os.path.exists(os.path.join(base, "off_e2e.txt"))
    o_exists = os.path.exists(os.path.join(off, "off_e2e.txt"))
    log(f"  ohne Hooks: rc={b['rc']} Zeit={b['elapsed']:.1f}s Datei={b_exists} Ablehnungen={len(b['denials'] or [])}")
    log(f"  App aus:    rc={o['rc']} Zeit={o['elapsed']:.1f}s Datei={o_exists} Ablehnungen={len(o['denials'] or [])}")
    check("App aus = normales Verhalten (Freigabe nötig)",
          o["rc"] == b["rc"] == 0 and o_exists == b_exists and bool(o["denials"]) == bool(b["denials"]),
          f"ohne Hooks: Datei={b_exists}, Ablehnung={bool(b['denials'])}; App aus: Datei={o_exists}, Ablehnung={bool(o['denials'])}")
    # Ein bereits erlaubter Befehl läuft trotz nicht erreichbarer Hooks normal.
    allowed = new_project("proj-off-allowed")
    a = run_claude(prompt_tpl.format(f="allowed_off_e2e.txt"), allowed, settings, model,
                   extra=["--allowedTools", "Bash(touch:*)"])
    a_exists = os.path.exists(os.path.join(allowed, "allowed_off_e2e.txt"))
    log(f"  App aus, Befehl vorab erlaubt: rc={a['rc']} Zeit={a['elapsed']:.1f}s Datei={a_exists}")
    check("App aus blockiert nichts", a["rc"] == 0 and a_exists, f"vorab erlaubter Befehl lief: Datei={a_exists}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default=os.environ.get("E2E_MODEL", "haiku"))
    parser.add_argument("--only", default="")
    args = parser.parse_args()
    if not os.path.exists(APP):
        sys.exit("App fehlt: erst scripts/build.sh ausführen")
    shutil.rmtree(WORK, ignore_errors=True)
    os.makedirs(HOME)
    os.chmod(HOME, 0o700)
    log(f"claude: {subprocess.run(['claude', '--version'], capture_output=True, text=True).stdout.strip()}, Modell: {args.model}")
    only = set(filter(None, args.only.split(",")))
    want = lambda k: not only or k in only

    app = KarteApp()
    app.start()
    settings = write_settings(app.token, os.path.join(WORK, "settings.json"))
    log(f"Settings: {settings}")
    try:
        if want("allow"):
            permission_case(app, settings, args.model, "allow")
        if want("deny"):
            permission_case(app, settings, args.model, "deny")
        if want("ask"):
            ask_case(app, settings, args.model, custom=False)
        if want("askcustom"):
            ask_case(app, settings, args.model, custom=True)
        if want("askmulti"):
            ask_multi_case(app, settings, args.model)
        if want("host"):
            host_cases(app, settings, args.model)
        if want("parallel"):
            parallel_case(app, settings, args.model)
        if want("mod"):
            mod_case(app, settings, args.model)
        if want("crash"):
            crash_case(app, settings, args.model)
    finally:
        app.stop()
    if want("off"):
        app_off_cases(settings, args.model)

    failed = [r for r in RESULTS if not r[1]]
    log(f"ERGEBNIS: {len(RESULTS) - len(failed)}/{len(RESULTS)} bestanden")
    with open(os.path.join(WORK, "report.txt"), "w") as f:
        f.write("\n".join(LOG) + "\n")
    sys.exit(1 if failed or not RESULTS else 0)


if __name__ == "__main__":
    main()
