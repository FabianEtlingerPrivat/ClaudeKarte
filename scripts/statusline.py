#!/usr/bin/env python3
"""Statuszeile für Claude Code mit Brücke zu ClaudeKarte (v3, Nutzungslimits im Menü).

Claude Code ruft die Statuszeile mit einem JSON auf stdin auf. Bei Pro/Max steht darin
`rate_limits.five_hour` und `rate_limits.seven_day`. Dieses Skript

1. schickt **nur** `rate_limits` an `http://127.0.0.1:<Port>/statusline?t=<Token>`
   (1 s Zeitlimit, ohne Proxy; läuft die App nicht, passiert nichts: fail-open),
2. gibt eine kurze Zeile aus: Modell und 5-Stunden-Prozent, z. B. `Opus · 5 Std. 63 %`.

Das Token liest es aus `~/.claudekarte/hook-token` (bzw. `$CLAUDEKARTE_HOME`), nur wenn die
Datei sicher ist (eigene Datei, 0600, kein Symlink). Nur Standardbibliothek.

Eingetragen wird es mit `scripts/install.sh --apply --with-statusline`.
"""

import json
import os
import stat
import sys
import urllib.request

DEFAULT_PORT = 53210
MAX_INPUT = 1024 * 1024


def token_path():
    home = os.environ.get("CLAUDEKARTE_HOME") or os.path.join(os.path.expanduser("~"), ".claudekarte")
    return os.path.join(home, "hook-token")


def read_token(path):
    """Token oder None (fehlt, unsicher oder kaputt: dann schickt die Statuszeile nichts)."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    except OSError:
        return None
    try:
        with os.fdopen(fd) as f:
            st = os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid() or (st.st_mode & 0o077):
                return None
            token = f.read(200).strip()
    except (OSError, UnicodeDecodeError):
        return None
    if len(token) != 64 or any(c not in "0123456789abcdef" for c in token):
        return None
    return token


def payload(data):
    """Nur die Limits verlassen das Skript (keine Pfade, kein Modell, keine Sitzung)."""
    limits = data.get("rate_limits") if isinstance(data, dict) else None
    if not isinstance(limits, dict):
        return None
    return json.dumps({"rate_limits": limits}).encode()


def send(body, port, token, timeout=1.0, opener=None):
    """POST an die App; jeder Fehler wird verschluckt. Ohne Proxy (nur 127.0.0.1)."""
    opener = opener or urllib.request.build_opener(urllib.request.ProxyHandler({}))
    req = urllib.request.Request(f"http://127.0.0.1:{int(port)}/statusline?t={token}", data=body, method="POST",
                                 headers={"Content-Type": "application/json"})
    try:
        with opener.open(req, timeout=timeout) as r:
            return r.status
    except Exception:
        return None


def line(data):
    """Kurze Zeile: Modell und 5-Stunden-Prozent (falls bekannt)."""
    data = data if isinstance(data, dict) else {}
    model = data.get("model")
    name = model.get("display_name") if isinstance(model, dict) else None
    text = name if isinstance(name, str) and name.strip() else "Claude"
    text = "".join(c for c in text if c.isprintable())[:40]
    five = (data.get("rate_limits") or {}).get("five_hour") if isinstance(data.get("rate_limits"), dict) else None
    if isinstance(five, dict):
        p = five.get("used_percentage")
        if isinstance(p, (int, float)) and not isinstance(p, bool) and 0 <= p <= 1000:
            text += f" · 5 Std. {round(p)} %"
    return text


def port_from(argv):
    if "--port" in argv:
        i = argv.index("--port")
        if i + 1 < len(argv) and argv[i + 1].isdigit() and 1 <= int(argv[i + 1]) <= 65535:
            return int(argv[i + 1])
    return DEFAULT_PORT


def main(argv=None, stdin=None, stdout=None, opener=None):
    argv = sys.argv[1:] if argv is None else argv
    stdin = stdin or sys.stdin.buffer
    stdout = stdout or sys.stdout
    try:
        data = json.loads(stdin.read(MAX_INPUT) or b"{}")
    except ValueError:
        data = {}
    body = payload(data)
    token = read_token(token_path()) if body else None
    if body and token:
        send(body, port_from(argv), token, opener=opener)
    print(line(data), file=stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
