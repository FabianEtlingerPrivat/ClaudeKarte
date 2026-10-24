#!/usr/bin/env python3
"""ClaudeKarte-Hooks in eine Claude-Code-`settings.json` eintragen oder austragen.

Standard ist ein **Trockenlauf**: Das Skript zeigt nur die Vorschau (Unterschied
vorher/nachher) und schreibt nichts. Erst mit `--apply` (und Bestätigung mit „ja"
oder `--yes`) wird geschrieben, und vorher wird immer eine Sicherung angelegt.

    scripts/install.sh                  # Vorschau für ~/.claude/settings.json
    scripts/install.sh --apply          # eintragen (fragt nach)
    scripts/install.sh --apply --with-mod   # zusätzlich den Mod karte-send dauerhaft laden
    scripts/install.sh --apply --with-statusline   # zusätzlich die Statuszeile (Nutzungslimits im Menü)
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
import re
import stat
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import karte_hooks  # noqa: E402

def default_settings_path():
    return os.path.join(os.path.expanduser("~"), ".claude", "settings.json")


def token_path():
    home = os.environ.get("CLAUDEKARTE_HOME") or os.path.join(os.path.expanduser("~"), ".claudekarte")
    return os.path.join(home, "hook-token")


def read_token(path):
    """Liest das Token nur, wenn die Datei sicher ist (eigene Datei, 0600, kein Symlink)."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    except FileNotFoundError:
        return None
    except OSError:
        raise SystemExit(f"Token-Datei ist keine normale Datei: {path}")
    with os.fdopen(fd) as f:
        st = os.fstat(f.fileno())
        if not stat.S_ISREG(st.st_mode):
            raise SystemExit(f"Token-Datei ist keine normale Datei: {path}")
        if st.st_uid != os.getuid() or (st.st_mode & 0o077):
            raise SystemExit(f"Token-Datei hat unsichere Rechte (erwartet 0600): {path}")
        token = f.read().strip()
    if len(token) != 64 or any(c not in "0123456789abcdef" for c in token):
        raise SystemExit(f"Token-Datei hat ein unerwartetes Format: {path}")
    return token


def _no_duplicates(pairs):
    keys = [k for k, _ in pairs]
    dupes = {k for k in keys if keys.count(k) > 1}
    if dupes:
        raise ValueError(f"doppelte Schlüssel: {', '.join(sorted(dupes))}")
    return dict(pairs)


def _no_constants(name):
    raise ValueError(f"ungültiger Wert {name}")


def parse_strict(raw):
    """JSON streng lesen: keine doppelten Schlüssel, kein NaN/Infinity, keine Riesenzahlen."""
    data = json.loads(raw, object_pairs_hook=_no_duplicates, parse_constant=_no_constants)

    def walk(v):
        if isinstance(v, float) and v in (float("inf"), float("-inf")):
            raise ValueError("Zahl außerhalb des gültigen Bereichs")
        if isinstance(v, dict):
            for x in v.values():
                walk(x)
        elif isinstance(v, list):
            for x in v:
                walk(x)
    walk(data)
    return data


def read_raw(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except FileNotFoundError:
        return None


def load_settings(path):
    raw = read_raw(path)
    if raw is None:
        return {}, None
    if not raw.strip():
        return {}, raw
    try:
        data = parse_strict(raw)
    except ValueError as e:
        raise SystemExit(f"{path} ist kein eindeutig lesbares JSON ({e}). Nichts geändert.")
    if not isinstance(data, dict):
        raise SystemExit(f"{path} enthält kein JSON-Objekt. Nichts geändert.")
    return data, raw


def render(data):
    return json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n"


_TOKEN_LIKE = re.compile(r"(?<![0-9a-f])[0-9a-f]{64}(?![0-9a-f])")


def mask(text, token=None):
    """Tokens nie anzeigen (Hook-URLs, Mod-Optionen), egal ob neu, alt oder fremd."""
    text = _TOKEN_LIKE.sub("<TOKEN>", text)
    return text.replace(token, "<TOKEN>") if token else text


def diff(before, after, path, token):
    lines = difflib.unified_diff(mask(before, token).splitlines(keepends=True),
                                 mask(after, token).splitlines(keepends=True),
                                 fromfile=f"{path} (vorher)", tofile=f"{path} (nachher)")
    return "".join(lines)


def without_karte(settings, port):
    return karte_hooks.remove_statusline(karte_hooks.remove_mod(karte_hooks.remove_karte(settings, port)))


def check_only_karte_changed(before, after, port):
    """Sicherheitsnetz: ohne ClaudeKarte-Einträge (Hooks dieses Ports, Mod) müssen beide Fassungen gleich sein."""
    if without_karte(before, port) != without_karte(after, port):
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
    parser.add_argument("--with-mod", action="store_true",
                        help="install: zusätzlich den Mod karte-send dauerhaft laden (env + pluginConfigs)")
    parser.add_argument("--mod-dir", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                                                          "mod", karte_hooks.MOD_NAME))
    parser.add_argument("--with-statusline", action="store_true",
                        help="install: zusätzlich die Statuszeile eintragen (schickt Nutzungslimits an die App)")
    parser.add_argument("--statusline-script", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "statusline.py"))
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
            token = "0" * 64  # nur für die Vorschau; angezeigt wird <TOKEN>
            print(f"Hinweis: noch kein Token ({args.token_file}); die Vorschau zeigt einen Platzhalter.", file=stdout)
        after = karte_hooks.add_karte(before, args.port, token)
        if args.with_mod:
            if not os.path.isfile(os.path.join(args.mod_dir, ".claude-plugin", "plugin.json")):
                raise SystemExit(f"Mod-Ordner nicht gefunden: {args.mod_dir}")
            after = karte_hooks.add_mod(after, os.path.abspath(args.mod_dir), args.port, token)
        if args.with_statusline:
            if not os.path.isfile(args.statusline_script):
                raise SystemExit(f"Statuszeilen-Skript nicht gefunden: {args.statusline_script}")
            try:
                after = karte_hooks.add_statusline(after, os.path.abspath(args.statusline_script), args.port)
            except karte_hooks.ForeignStatusLine:
                raise SystemExit("Es gibt schon eine eigene Statuszeile (statusLine). Die ersetzt ClaudeKarte nie. Nichts geändert.")
    else:
        after = without_karte(before, args.port)
    check_only_karte_changed(before, after, args.port)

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
    # Zwischen Vorschau und Schreiben darf sich die Datei nicht geändert haben (sonst ginge etwas verloren).
    current = read_raw(path)
    if current != raw:
        print("Abbruch: Die Datei wurde inzwischen geändert. Nichts geschrieben; bitte erneut ausführen.", file=stdout)
        return 2
    if current is not None:
        saved = backup(path, current)
        print(f"Sicherung: {saved}", file=stdout)
    if read_raw(path) != current:
        print("Abbruch: Die Datei wurde während der Sicherung geändert. Nichts geschrieben.", file=stdout)
        return 2
    write_atomic(path, after_text)
    print(f"Geschrieben: {path}", file=stdout)
    if action == "install":
        print("Rückgängig machen: scripts/uninstall.sh --apply (oder die Sicherung zurückkopieren).", file=stdout)
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("install", "uninstall"):
        sys.exit("Aufruf: settings_tool.py install|uninstall [Optionen]")
    sys.exit(run(sys.argv[1], sys.argv[2:]))
