#!/usr/bin/env python3
"""ClaudeKarte-Hooks in eine Claude-Code-`settings.json` eintragen oder austragen.

Standard ist ein **Trockenlauf**: Das Skript zeigt nur die Vorschau (Unterschied
vorher/nachher) und schreibt nichts. Erst mit `--apply` (und Bestätigung mit „ja"
oder `--yes`) wird geschrieben, und vorher wird immer eine Sicherung angelegt.

    scripts/install.sh                  # Vorschau für ~/.claude/settings.json
    scripts/install.sh --apply          # eintragen (fragt nach)
    scripts/uninstall.sh                # Vorschau der Entfernung
    scripts/uninstall.sh --apply        # austragen (fragt nach)
    ... --settings <Datei>              # andere Datei (z. B. eine Kopie zum Üben)

Regeln: Es werden nur Einträge von ClaudeKarte hinzugefügt oder entfernt
(erkennbar an `http://127.0.0.1:<Port>/hook/`). Alle anderen Einstellungen und
Hooks bleiben Byte für Byte im JSON-Sinn gleich; das prüft das Skript vor dem
Schreiben selbst.
"""

import argparse
import difflib
import json
import os
import stat
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import karte_hooks  # noqa: E402

TOKEN_PLACEHOLDER = "<TOKEN-AUS-~/.claudekarte/hook-token>"


def default_settings_path():
    return os.path.join(os.path.expanduser("~"), ".claude", "settings.json")


def token_path():
    home = os.environ.get("CLAUDEKARTE_HOME") or os.path.join(os.path.expanduser("~"), ".claudekarte")
    return os.path.join(home, "hook-token")


def read_token(path):
    """Liest das Token nur, wenn die Datei sicher ist (eigene Datei, 0600, kein Symlink)."""
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        return None
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
        raise SystemExit(f"Token-Datei ist keine normale Datei: {path}")
    if st.st_uid != os.getuid() or (st.st_mode & 0o077):
        raise SystemExit(f"Token-Datei hat unsichere Rechte (erwartet 0600): {path}")
    with open(path) as f:
        token = f.read().strip()
    if len(token) != 64 or any(c not in "0123456789abcdef" for c in token):
        raise SystemExit(f"Token-Datei hat ein unerwartetes Format: {path}")
    return token


def load_settings(path):
    if not os.path.exists(path):
        return {}, None
    with open(path, encoding="utf-8") as f:
        raw = f.read()
    if not raw.strip():
        return {}, raw
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as e:
        raise SystemExit(f"{path} ist kein gültiges JSON ({e}). Nichts geändert.")
    if not isinstance(data, dict):
        raise SystemExit(f"{path} enthält kein JSON-Objekt. Nichts geändert.")
    return data, raw


def render(data):
    return json.dumps(data, indent=2, ensure_ascii=False) + "\n"


def mask(text, token):
    return text.replace(token, "<TOKEN>") if token and token != TOKEN_PLACEHOLDER else text


def diff(before, after, path, token):
    lines = difflib.unified_diff(mask(before, token).splitlines(keepends=True),
                                 mask(after, token).splitlines(keepends=True),
                                 fromfile=f"{path} (vorher)", tofile=f"{path} (nachher)")
    return "".join(lines)


def check_only_karte_changed(before, after, port):
    """Sicherheitsnetz: ohne ClaudeKarte-Einträge müssen beide Fassungen gleich sein."""
    if karte_hooks.remove_karte(before, port) != karte_hooks.remove_karte(after, port):
        raise SystemExit("Abbruch: Die Änderung würde fremde Einstellungen berühren. Nichts geschrieben.")


def backup(path, raw):
    stamp = time.strftime("%Y%m%d-%H%M%S")
    target = f"{path}.claudekarte-backup-{stamp}"
    n = 1
    while os.path.exists(target):
        n += 1
        target = f"{path}.claudekarte-backup-{stamp}-{n}"
    fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(raw)
    return target


def write_atomic(path, text):
    real = os.path.realpath(path)
    directory = os.path.dirname(real)
    os.makedirs(directory, exist_ok=True)
    mode = 0o600
    if os.path.exists(real):
        mode = stat.S_IMODE(os.stat(real).st_mode) & 0o600 or 0o600
    fd, tmp = tempfile.mkstemp(prefix=".settings-", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, real)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def run(action, argv=None, stdin=sys.stdin, stdout=sys.stdout):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--settings", default=default_settings_path(), help="Pfad der settings.json")
    parser.add_argument("--port", type=int, default=karte_hooks.DEFAULT_PORT)
    parser.add_argument("--apply", action="store_true", help="wirklich schreiben (sonst nur Vorschau)")
    parser.add_argument("--yes", action="store_true", help="ohne Rückfrage schreiben (nur mit --apply)")
    parser.add_argument("--token-file", default=token_path())
    args = parser.parse_args(argv)
    if not (1 <= args.port <= 65535):
        raise SystemExit("Ungültiger Port")

    path = args.settings
    before, raw = load_settings(path)
    token = None
    if action == "install":
        token = read_token(args.token_file)
        if token is None:
            if args.apply:
                raise SystemExit(f"Kein Token gefunden ({args.token_file}). Erst ClaudeKarte einmal starten.")
            token = TOKEN_PLACEHOLDER
            print(f"Hinweis: noch kein Token ({args.token_file}); die Vorschau zeigt einen Platzhalter.", file=stdout)
        after = karte_hooks.add_karte(before, args.port, token)
    else:
        after = karte_hooks.remove_karte(before, None)
    check_only_karte_changed(before, after, None)

    before_text = raw if raw is not None else ""
    after_text = render(after)
    if before == after:
        print("Keine Änderung nötig.", file=stdout)
        return 0
    print(diff(render(before) if raw is not None else "", after_text, path, token), file=stdout)
    if raw is not None and raw != render(before):
        print("Hinweis: Die Datei wird dabei einheitlich formatiert (2 Leerzeichen Einzug); der Inhalt "
              "außerhalb der ClaudeKarte-Einträge bleibt gleich.", file=stdout)

    if not args.apply:
        print("Trockenlauf: nichts geschrieben. Zum Ausführen --apply anhängen.", file=stdout)
        return 0
    if not args.yes:
        print(f"Änderung an {path} schreiben? Vorher wird eine Sicherung angelegt. [ja/nein] ", end="", file=stdout)
        stdout.flush()
        answer = (stdin.readline() or "").strip().lower()
        if answer not in ("ja", "j", "yes", "y"):
            print("Abgebrochen, nichts geschrieben.", file=stdout)
            return 1
    if raw is not None:
        saved = backup(path, before_text)
        print(f"Sicherung: {saved}", file=stdout)
    write_atomic(path, after_text)
    print(f"Geschrieben: {path}", file=stdout)
    if action == "install":
        print("Rückgängig machen: scripts/uninstall.sh --apply (oder die Sicherung zurückkopieren).", file=stdout)
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("install", "uninstall"):
        sys.exit("Aufruf: settings_tool.py install|uninstall [Optionen]")
    sys.exit(run(sys.argv[1], sys.argv[2:]))
