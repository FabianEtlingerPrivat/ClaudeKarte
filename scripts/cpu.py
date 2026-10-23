#!/usr/bin/env python3
"""CPU-Last von build/ClaudeKarte.app je Zustand des Hawara in der Menüleiste.

Startet die App mit eigenem Ordner und Port (nichts Installiertes wird berührt), schickt Status-Hooks
wie Claude Code und misst die verbrauchte CPU-Zeit (ps) über jeweils DAUER Sekunden.

    scripts/cpu.py            # DAUER=60
    DAUER=20 scripts/cpu.py
    APP=/Applications/ClaudeKarte.app/Contents/MacOS/ClaudeKarte scripts/cpu.py   # Vergleich mit der installierten App
"""
import json
import os
import subprocess
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = os.environ.get("APP", os.path.join(ROOT, "build/ClaudeKarte.app/Contents/MacOS/ClaudeKarte"))
HOME = os.path.join(ROOT, ".work/cpu-home")
PORT = int(os.environ.get("PORT", "53297"))
DAUER = float(os.environ.get("DAUER", "60"))


def cpu_seconds(pid):
    out = subprocess.run(["ps", "-o", "time=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    # Format [[hh:]mm:]ss.cc
    total = 0.0
    for part in out.split(":"):
        total = total * 60 + float(part)
    return total


def post(token, event, **extra):
    body = {"session_id": "cpu-probe", "hook_event_name": event, "cwd": ROOT, **extra}
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}/hook/status?t={token}", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(req, timeout=5) as r:
        r.read()


def measure(pid, name):
    start, t0 = cpu_seconds(pid), time.monotonic()
    time.sleep(DAUER)
    used, wall = cpu_seconds(pid) - start, time.monotonic() - t0
    print(f"{name:<34} CPU {used:6.2f} s in {wall:5.1f} s = {100 * used / wall:5.2f} %")
    sys.stdout.flush()
    return used / wall


def run(reduce_motion):
    os.makedirs(HOME, exist_ok=True)
    os.chmod(HOME, 0o700)
    env = dict(os.environ, CLAUDEKARTE_HOME=HOME)
    args = [APP, "--port", str(PORT), "--no-hotkey"] + (["--reduce-motion"] if reduce_motion else [])
    app = subprocess.Popen(args, env=env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    try:
        line = app.stdout.readline()
        if not line.startswith("READY"):
            print("App nicht bereit:", line)
            return 1
        with open(os.path.join(HOME, "hook-token")) as f:
            token = f.read().strip()
        reduce = subprocess.run(["defaults", "read", "com.apple.universalaccess", "reduceMotion"], capture_output=True, text=True).stdout.strip()
        print(f"App {APP} (PID {app.pid}), Port {PORT}, Messdauer je Zustand {DAUER:.0f} s, "
              f"Bewegung reduzieren: System {reduce or 'nicht gesetzt'}, --reduce-motion {'an' if reduce_motion else 'aus'}")
        time.sleep(10)
        results = {}
        if reduce_motion:
            post(token, "UserPromptSubmit", prompt="x")
            results["arbeitet"] = measure(app.pid, "Arbeitet, ruhiges Bild")
            post(token, "Notification", message="Claude is waiting for your input")
            results["frage"] = measure(app.pid, "Frage, ruhiges Bild")
            return results
        results["ruhe"] = measure(app.pid, "Ruhe (Leerlauf, blinzelt)")
        post(token, "UserPromptSubmit", prompt="x")
        results["arbeitet"] = measure(app.pid, "Arbeitet (Takt 300 ms)")
        post(token, "Notification", message="Claude is waiting for your input")
        results["frage"] = measure(app.pid, "Frage (winkt mit der Karte)")
        post(token, "Stop", last_assistant_message="Fertig.")
        # 3 s Hüpfen, dann ist der Hawara in Ruhe; die „Fertig“-Karte blendet sich nach 12 s aus.
        time.sleep(15)
        results["ruhe2"] = measure(app.pid, "Ruhe nach Fertig (Karte weg)")
        return results
    finally:
        app.terminate()
        app.wait(timeout=10)


def main():
    if not os.environ.get("APP"):
        subprocess.run(["codesign", "--verify", "--deep", "--strict", os.path.dirname(os.path.dirname(os.path.dirname(APP)))], check=True)
    normal = run(False)
    ok = normal["ruhe"] < 0.01 and normal["ruhe2"] < 0.01
    print(f"ERGEBNIS: Leerlauf unter 1 % CPU: {'ja' if ok else 'nein'}")
    if os.environ.get("APP"):
        return 0 if ok else 1
    still = run(True)
    ok_still = max(still.values()) <= min(normal["arbeitet"], normal["frage"]) / 2
    print(f"ERGEBNIS: Bewegung reduzieren ohne Animation (höchstens halb so viel CPU wie animiert): {'ja' if ok_still else 'nein'}")
    return 0 if ok and ok_still else 1


if __name__ == "__main__":
    sys.exit(main())
