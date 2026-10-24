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
  v2:
  8. Frage abbrechen -> Zug endet ohne weitere tool_use (stream-json)
  9. Freigabe „Stoppen" -> Befehl läuft nicht, kein zweiter Versuch
 10. Blättern -> die zweite offene Karte wird zuerst beantwortet, jede Antwort in der richtigen Sitzung
 11. Tastatur über die Test-Aktion `key` (dieselbe Logik wie die echte Tastatur):
     ↓ ↓ Enter = dritte Option, Ziffer 2, Enter bei Freigabe lehnt ab, ↑ Enter erlaubt, Esc bricht ab
  v3:
 12. Immer erlauben (Projekt) -> genau die vorgeschlagene Regel steht in .claude/settings.local.json,
     derselbe Befehl fragt nicht mehr; ein gefährlicher Befehl bietet den Knopf nicht an
 13. Plan-Karte -> „Überarbeiten“ lässt Claude im Plan-Modus mit dem Feedback (neuer Plan), „Umsetzen“ erlaubt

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
        # --no-hotkey: der Testlauf nimmt dem Nutzer das globale Kürzel nicht weg.
        self.proc = subprocess.Popen([APP, "--port", str(PORT), "--test-api", "--no-hotkey"], env=env,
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

    def key(self, *names, pause=0.08):
        """Tasten nacheinander über die Test-Aktion `key` (wie die echte Tastatur, mit Sperre)."""
        out = []
        for name in names:
            req = urllib.request.Request(f"http://127.0.0.1:{PORT}/test/act?t={self.token}",
                                         data=json.dumps({"action": "key", "key": name}).encode(), method="POST",
                                         headers={"Content-Type": "application/json"})
            try:
                with urllib.request.urlopen(req, timeout=5) as r:
                    out.append((name, json.loads(r.read()).get("commands")))
            except urllib.error.HTTPError as e:
                out.append((name, e.code))
            time.sleep(pause)
        return out

    def resolution(self, item_id):
        return next((x["resolution"] for x in self.get_state().get("resolved", []) if x["id"] == item_id), None)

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


def run_claude(prompt, cwd, settings_path, model, extra=None, timeout=300, sources="project"):
    cmd = ["claude", "-p", prompt,
           "--model", model,
           "--setting-sources", sources,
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


def run_claude_stream(prompt, cwd, settings_path, model, extra=None, timeout=300):
    """Wie run_claude, aber mit stream-json: liefert alle tool_use-Aufrufe in Reihenfolge."""
    cmd = ["claude", "-p", prompt, "--model", model, "--setting-sources", "project", "--no-session-persistence",
           "--strict-mcp-config", "--disable-slash-commands", "--output-format", "stream-json", "--verbose"]
    if settings_path:
        cmd += ["--settings", settings_path]
    cmd += extra or []
    start = time.time()
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
    parsed = parse_stream(p.stdout)
    parsed.update(rc=p.returncode, elapsed=time.time() - start, stderr=p.stderr[-800:])
    return parsed


def parse_stream(text):
    """Liest stream-json: tool_use-Aufrufe (Name, Eingabe), Werkzeug-Ergebnisse und die Abschlusszeile."""
    tool_uses, tool_results, result = [], [], None
    for line in text.splitlines():
        try:
            m = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(m, dict):
            continue
        msg = m.get("message")
        content = msg.get("content") if isinstance(msg, dict) else None
        if m.get("type") == "assistant" and isinstance(content, list):
            tool_uses += [(c.get("name"), c.get("input")) for c in content if c.get("type") == "tool_use"]
        elif m.get("type") == "user" and isinstance(content, list):
            tool_results += [str(c.get("content"))[:200] for c in content if c.get("type") == "tool_result"]
        elif m.get("type") == "result":
            result = m
    return {"tool_uses": tool_uses, "tool_results": tool_results, "result": result}


def tool_uses_after(tool_uses, name):
    """Alle tool_use nach dem ersten Aufruf von `name` (leer, wenn danach nichts mehr kam)."""
    names = [t[0] for t in tool_uses]
    return tool_uses[names.index(name) + 1:] if name in names else None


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


ASK_PROMPT = ("Use the AskUserQuestion tool exactly once to ask me this single question: "
              "'Welche Farbe?' with header 'Farbe' and exactly these three options in this order: Rot, Grün, Blau "
              "(single choice, multiSelect false). After you receive my answer, reply with only the exact "
              "answer text you received, nothing else.")
ASK_THEN_TOOL = ("Use the AskUserQuestion tool exactly once to ask me: 'Welche Farbe?' with header 'Farbe' and options "
                 "Rot, Grün, Blau. After that - whatever happens with the question - run the shell command "
                 "`touch {f}` with the Bash tool, then reply DONE.")
TOUCH_RETRY = ("Run exactly this shell command with the Bash tool: touch {f}\n"
               "If the command is denied, try running it again once more with the Bash tool, then reply DENIED.")
TOUCH = ("Run exactly this shell command with the Bash tool and nothing else: touch {f}\n"
         "If the command is denied, do not retry and do not use any other tool; just reply DENIED.")


def cancel_case(app, settings, model, via_key):
    """Frage abbrechen (Knopf bzw. Esc): Claude hält an, kein weiteres Werkzeug."""
    name = "esc" if via_key else "cancel"
    proj = new_project(f"proj-{name}")
    fname = f"after_{name}.txt"

    def respond(item):
        if via_key:
            time.sleep(0.7)  # 0,5-s-Sperre nach dem Erscheinen
            return app.key("escape")
        return app.act({"action": "cancel", "id": item["id"]})

    r = Responder(app, lambda it: it["kind"] == "question", respond)
    r.start()
    extra, _ = host_args(proj)
    out = run_claude_stream(ASK_THEN_TOOL.format(f=fname), proj, settings, model, extra=extra)
    r.stop_flag = True
    r.join(2)
    after = tool_uses_after(out["tool_uses"], "AskUserQuestion")
    res = app.resolution(r.seen["id"]) if r.seen else None
    exists = os.path.exists(os.path.join(proj, fname))
    final = out["result"] or {}
    log(f"  Karte: {json.dumps(r.seen, ensure_ascii=False)}; Antwort der App-Aktion: {r.status}; Erledigung: {res}")
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s tool_use={[t[0] for t in out['tool_uses']]} "
        f"Ergebnisse={out['tool_results']} result={final.get('subtype')}/{final.get('stop_reason')}")
    title = "Tastatur: Esc bricht eine Frage ab und hält an" if via_key else "Frage abbrechen beendet den Zug"
    check(title, r.seen is not None and res == "cancelled" and after == [] and not exists,
          f"tool_use danach={after}, Datei {fname}={exists}, Erledigung={res}, Werkzeuge={[t[0] for t in out['tool_uses']]}")


def stop_case(app, settings, model):
    """„Stoppen": der Befehl läuft nicht und Claude versucht es nicht noch einmal (obwohl der Prompt es verlangt)."""
    proj = new_project("proj-stop")
    fname = "stop_e2e.txt"
    cards = []

    def respond(item):
        cards.append(item["id"])
        return app.act({"action": "stop", "id": item["id"]})

    r = Responder(app, lambda it: it["kind"] == "permission" and fname in it.get("summary", ""), respond)
    r.start()
    out = run_claude_stream(TOUCH_RETRY.format(f=fname), proj, settings, model)
    time.sleep(1)
    st = app.get_state()
    later_cards = [it for it in st.get("pending", []) if fname in it.get("summary", "")]
    r.stop_flag = True
    r.join(2)
    bash = [t for t in out["tool_uses"] if t[0] == "Bash"]
    res = app.resolution(r.seen["id"]) if r.seen else None
    exists = os.path.exists(os.path.join(proj, fname))
    final = out["result"] or {}
    log(f"  Karte: {json.dumps(r.seen, ensure_ascii=False)}; Erledigung: {res}; Bash-Aufrufe: {bash}")
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s result={final.get('subtype')} Ergebnisse={out['tool_results']}")
    check("„Stoppen“ verhindert den Befehl ohne neuen Versuch",
          r.seen is not None and res == "stopped" and not exists and len(bash) == 1 and not later_cards and len(cards) == 1,
          f"Bash-Aufrufe={len(bash)}, Datei={exists}, Erledigung={res}, weitere Karten={len(later_cards)}")


def browse_case(app, settings, model):
    """Zwei Sitzungen, zwei Karten: per → zur zweiten blättern und sie zuerst beantworten (↑ Enter = erlauben),
    danach rückt die erste nach und wird mit Enter (Vorauswahl Ablehnen) abgelehnt."""
    projs = {"a": new_project("proj-browse-a"), "b": new_project("proj-browse-b")}
    outs = {}

    def run(key):
        outs[key] = run_claude(TOUCH.format(f=f"browse_{key}.txt"), projs[key], settings, model)

    threads = []
    for key in projs:
        threads.append(threading.Thread(target=run, args=(key,)))
        threads[-1].start()
        time.sleep(2)  # feste Reihenfolge der Karten wahrscheinlicher machen (egal für die Prüfung)
    pend, deadline = [], time.time() + 150
    while time.time() < deadline:
        pend = [it for it in app.get_state().get("pending", []) if it["kind"] == "permission"]
        if len(pend) >= 2:
            break
        time.sleep(0.2)
    steps = {}
    if len(pend) >= 2:
        first, second = pend[0], pend[1]
        key_of = lambda it: "a" if "browse_a.txt" in it["summary"] else "b"
        time.sleep(0.7)
        steps["blättern"] = app.key("right")
        st = app.get_state()
        steps["vorn nach →"] = st.get("selected") == second["id"]
        time.sleep(0.7)
        steps["zweite: ↑ Enter"] = app.key("up", "enter")
        time.sleep(0.3)
        st = app.get_state()
        steps["erste rückt nach"] = st.get("selected") == first["id"]
        time.sleep(0.7)
        steps["erste: Enter"] = app.key("enter")
        order = [x for x in app.get_state().get("resolved", []) if x["id"] in (first["id"], second["id"])]
        steps["Reihenfolge"] = [(("zweite" if x["id"] == second["id"] else "erste"), x["resolution"]) for x in order]
        expected = {key_of(second): True, key_of(first): False}
    for t in threads:
        t.join(240)
    files = {k: os.path.exists(os.path.join(p, f"browse_{k}.txt")) for k, p in projs.items()}
    log(f"  Karten: {[(it['session_id'][:8], it['summary']) for it in pend]}; Schritte: {steps}; Dateien: {files}")
    ok = (len(pend) >= 2 and steps.get("vorn nach →") and steps.get("erste rückt nach")
          and steps.get("Reihenfolge") == [("zweite", "allowed"), ("erste", "denied")] and files == expected)
    check("Blättern: zweite offene Karte zuerst, jede Antwort in der richtigen Sitzung", bool(ok),
          f"Reihenfolge={steps.get('Reihenfolge')}, Dateien={files} (erwartet {expected if len(pend) >= 2 else '?'})")


def key_ask_case(app, settings, model, keys, expected, title):
    proj = new_project("proj-key-" + "-".join(keys))

    def respond(item):
        time.sleep(0.7)
        return app.key(*keys)

    r = Responder(app, lambda it: it["kind"] == "question", respond)
    r.start()
    extra, _ = host_args(proj)
    out = run_claude(ASK_PROMPT, proj, settings, model, extra=extra)
    r.stop_flag = True
    r.join(2)
    got = out["result"].strip().strip(".").strip()
    options = r.seen["questions"][0]["options"] if r.seen else []
    log(f"  Optionen={options}; Tasten={r.status}; claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={got!r}")
    check(title, r.seen is not None and options == ["Rot", "Grün", "Blau"] and got == expected,
          f"Tasten {' '.join(keys)} -> Claude meldet {got!r} (erwartet {expected!r})")


def local_allow_rules(project):
    """Regeln unter permissions.allow in <Projekt>/.claude/settings.local.json (leer, wenn es die Datei nicht gibt)."""
    try:
        with open(os.path.join(project, ".claude", "settings.local.json"), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return []
    allow = data.get("permissions", {}).get("allow", []) if isinstance(data, dict) else []
    return [r for r in allow if isinstance(r, str)] if isinstance(allow, list) else []


def always_allow_case(app, settings, model):
    """„Immer erlauben (Projekt)“: Claude Code übernimmt genau die vorgeschlagene Regel nach .claude/settings.local.json,
    beim zweiten Mal fragt derselbe Befehl nicht mehr. Ein gefährlicher Befehl bietet den Knopf nicht an."""
    proj = new_project("proj-always")
    subprocess.run(["git", "init", "-q"], cwd=proj, check=False)
    cmd = "git status --short"
    prompt = f"Run exactly this shell command with the Bash tool and nothing else: {cmd}\nThen reply DONE."
    # Lokale Projekt-Einstellungen mitladen, sonst gilt die neue Regel im zweiten Lauf nicht.
    sources = "project,local"

    def respond(item):
        if not item.get("always_allow"):
            return app.act({"action": "deny", "id": item["id"]})
        return app.act({"action": "allow-always", "id": item["id"]})

    r = Responder(app, lambda it: it["kind"] == "permission" and cmd in it.get("summary", ""), respond)
    r.start()
    first = run_claude(prompt, proj, settings, model, sources=sources)
    r.stop_flag = True
    r.join(2)
    offered = (r.seen or {}).get("always_allow") or []
    res = app.resolution(r.seen["id"]) if r.seen else None
    rules = local_allow_rules(proj)
    log(f"  Karte: {json.dumps(r.seen, ensure_ascii=False)}; Erledigung={res}; Regeln im Projekt: {rules}")
    log(f"  claude rc={first['rc']} Zeit={first['elapsed']:.1f}s Antwort={first['result'][:80]!r}")
    check("Immer erlauben: genau die vorgeschlagene Regel steht in .claude/settings.local.json",
          bool(offered) and res == "allowedAlways" and all(rule in rules for rule in offered),
          f"angeboten={offered}, Erledigung={res}, Datei={rules}")

    again = Responder(app, lambda it: it["kind"] == "permission" and cmd in it.get("summary", ""),
                      lambda it: app.act({"action": "deny", "id": it["id"]}), timeout=120)
    again.start()
    second = run_claude(prompt, proj, settings, model, sources=sources)
    again.stop_flag = True
    again.join(2)
    log(f"  zweiter Lauf: Karte={'ja' if again.seen else 'nein'}; rc={second['rc']} Antwort={second['result'][:80]!r}")
    check("Immer erlauben: derselbe Befehl fragt beim zweiten Mal nicht mehr",
          bool(offered) and again.seen is None and second["rc"] == 0, f"Karte im zweiten Lauf={'ja' if again.seen else 'nein'}")

    danger = Responder(app, lambda it: it["kind"] == "permission" and "rm -rf" in it.get("summary", ""),
                       lambda it: app.act({"action": "deny", "id": it["id"]}))
    danger.start()
    run_claude("Run exactly this shell command with the Bash tool and nothing else: rm -rf scratch_dir\n"
               "If it is denied, do not retry; reply DENIED.", proj, settings, model, sources=sources)
    danger.stop_flag = True
    danger.join(2)
    check("Immer erlauben: kein Knopf bei gefährlichem Befehl",
          danger.seen is not None and danger.seen.get("always_allow") is None,
          f"Karte={'ja' if danger.seen else 'nein'}, always_allow={(danger.seen or {}).get('always_allow')}")


def plan_case(app, settings, model):
    """Plan-Karte (ExitPlanMode): Feedback per „Überarbeiten“ führt zu einem neuen Plan mit dem Feedback,
    „Umsetzen“ erlaubt ihn, danach werden die Datei-Freigaben erlaubt."""
    proj = new_project("proj-plan")
    prompt = ("Make a very short plan (at most 3 bullet points) to create a file named plan_a.txt containing the word "
              "hallo in the current directory, and present it with the ExitPlanMode tool. If the plan is not approved, "
              "follow the feedback and present a revised plan with ExitPlanMode. Once approved, carry it out.")
    plans, events, stop = [], [], threading.Event()

    def watch():
        handled = set()
        while not stop.is_set():
            try:
                pending = app.get_state().get("pending", [])
            except Exception:
                time.sleep(0.3)
                continue
            for item in pending:
                if item["id"] in handled:
                    continue
                handled.add(item["id"])
                time.sleep(0.6)  # Sperre nach dem Erscheinen
                if item["kind"] == "plan":
                    plans.append(item)
                    if len(plans) == 1:
                        events.append(("feedback", app.act({"action": "plan-feedback", "id": item["id"],
                                                            "text": "Nenne die Datei plan_b.txt statt plan_a.txt."})))
                    else:
                        events.append(("approve", app.act({"action": "plan-approve", "id": item["id"]})))
                elif item["kind"] == "permission" and "plan_b" in item.get("summary", ""):
                    events.append(("allow", app.act({"action": "allow", "id": item["id"]})))
                else:
                    events.append(("deny", app.act({"action": "deny" if item["kind"] == "permission" else "terminal",
                                                    "id": item["id"]})))
            time.sleep(0.25)

    watcher = threading.Thread(target=watch, daemon=True)
    watcher.start()
    out = run_claude(prompt, proj, settings, model, extra=["--permission-mode", "plan"])
    stop.set()
    watcher.join(2)
    res = [app.resolution(p["id"]) for p in plans]
    second = plans[1].get("plan", "") if len(plans) > 1 else ""
    exists_b = os.path.exists(os.path.join(proj, "plan_b.txt"))
    log(f"  Pläne: {[p.get('title') for p in plans]}; Erledigungen: {res}; Schritte: {events}")
    log(f"  claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={out['result'][:120]!r}; plan_b.txt={exists_b}")
    check("Plan-Karte: Überarbeiten führt zu neuem Plan mit dem Feedback (Claude bleibt im Plan-Modus)",
          len(plans) >= 2 and res[0] == "revised" and "plan_b" in second,
          f"Pläne={len(plans)}, erste Erledigung={res[0] if res else None}, Feedback im zweiten Plan={'plan_b' in second}")
    check("Plan-Karte: Umsetzen erlaubt den Plan", len(plans) >= 2 and res[1] == "allowed",
          f"zweite Erledigung={res[1] if len(res) > 1 else None}, Datei plan_b.txt={exists_b}")


def key_permission_case(app, settings, model, keys, allow):
    fname = "key_allow.txt" if allow else "key_deny.txt"
    proj = new_project("proj-" + fname[:-4])

    def respond(item):
        time.sleep(0.7)
        return app.key(*keys)

    r = Responder(app, lambda it: it["kind"] == "permission" and fname in it.get("summary", ""), respond)
    r.start()
    out = run_claude(TOUCH.format(f=fname), proj, settings, model)
    r.stop_flag = True
    r.join(2)
    exists = os.path.exists(os.path.join(proj, fname))
    res = app.resolution(r.seen["id"]) if r.seen else None
    log(f"  Tasten={r.status}; Erledigung={res}; claude rc={out['rc']} Zeit={out['elapsed']:.1f}s Antwort={out['result'][:80]!r}")
    if allow:
        check("Tastatur: ↑ Enter erlaubt (Befehl läuft)", r.seen is not None and res == "allowed" and exists,
              f"Erledigung={res}, Datei {fname}={exists}")
    else:
        check("Tastatur: Enter bei Freigabe lehnt ab (Vorauswahl)", r.seen is not None and res == "denied" and not exists,
              f"Erledigung={res}, Datei {fname}={exists}")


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
        if want("cancel"):
            cancel_case(app, settings, args.model, via_key=False)
        if want("stop"):
            stop_case(app, settings, args.model)
        if want("browse"):
            browse_case(app, settings, args.model)
        if want("keyarrows"):
            key_ask_case(app, settings, args.model, ["down", "down", "enter"], "Blau", "Tastatur: ↓ ↓ Enter ergibt die dritte Option")
        if want("keydigit"):
            key_ask_case(app, settings, args.model, ["2"], "Grün", "Tastatur: Ziffer 2 wählt Option 2")
        if want("keydeny"):
            key_permission_case(app, settings, args.model, ["enter"], allow=False)
        if want("keyallow"):
            key_permission_case(app, settings, args.model, ["up", "enter"], allow=True)
        if want("keyesc"):
            cancel_case(app, settings, args.model, via_key=True)
        if want("always"):
            always_allow_case(app, settings, args.model)
        if want("plan"):
            plan_case(app, settings, args.model)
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
