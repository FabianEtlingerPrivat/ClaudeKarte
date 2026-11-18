#!/usr/bin/env python3
"""Gibt eine Aufgabe aus einer Datei oder von stdin an Codex ab."""

import argparse
import datetime
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path


def besetzung_laden(pfad):
    try:
        besetzung = json.loads(pfad.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return "gpt-6.2-sol", "high"
    except ValueError as fehler:
        raise ValueError(f"{pfad} enthält kein gültiges JSON.") from fehler
    if not isinstance(besetzung, dict) or set(besetzung) != {"modell", "aufwand"}:
        raise ValueError(f"{pfad} braucht genau „modell“ und „aufwand“.")
    modell, aufwand = besetzung["modell"], besetzung["aufwand"]
    if not isinstance(modell, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:/-]*", modell):
        raise ValueError(f"{pfad} enthält eine ungültige Modell-ID.")
    if aufwand not in ("low", "medium", "high", "xhigh", "max", "ultra"):
        raise ValueError(f"{pfad} enthält einen ungültigen Aufwand (low, medium, high, xhigh, max oder ultra).")
    return modell, aufwand


def starten(befehl, projekt, aufgabe, ordner):
    ordner.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, zwischenpfad = tempfile.mkstemp(prefix=".codex-", suffix=".tmp", dir=ordner)
    meldung = None
    try:
        with os.fdopen(fd, "wb") as log:
            try:
                code = subprocess.run(befehl, cwd=projekt, input=aufgabe, stdout=log,
                                      stderr=subprocess.STDOUT).returncode
            except FileNotFoundError:
                code, meldung = 127, "Codex fehlt im PATH. Installiere die Codex-CLI oder ergänze den PATH."
            except OSError as fehler:
                code, meldung = 126, f"Codex konnte nicht gestartet werden ({fehler})."
            except KeyboardInterrupt:
                code, meldung = 130, "Codex-Lauf wurde abgebrochen."
            if meldung:
                log.write(f"\nFehler: {meldung}\n".encode("utf-8"))
            log.write(f"\nCodex-Prozesscode: {code}\n".encode("utf-8"))
        # Das Menü sieht nur abgeschlossene Läufe. UTC-Zeit und Status stehen im Dateinamen.
        zeit = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S-%f")
        status = "ok" if code == 0 else "fehler"
        pfad = ordner / f"codex-{zeit}-{uuid.uuid4().hex}-{status}.log"
        os.replace(zwischenpfad, pfad)
    finally:
        Path(zwischenpfad).unlink(missing_ok=True)
    if meldung:
        print(f"Fehler: {meldung}", file=sys.stderr)
    print(f"Log: {pfad}")
    print("Ergebnis: ok" if code == 0 else f"Ergebnis: Fehler (Prozesscode {code})")
    return 128 - code if code < 0 else code


def main():
    claude_standard = os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("aufgabe", nargs="?", default="-", help="Aufgabendatei oder „-“ für stdin")
    parser.add_argument("--projekt", type=Path, default=Path.cwd(), help="Projektordner (Standard: Arbeitsordner)")
    parser.add_argument("--claude-dir", type=Path, default=claude_standard, help="Konfigurationsordner von Claude Code")
    parser.add_argument("--trocken", action="store_true", help="nur den Codex-Befehl anzeigen")
    args = parser.parse_args()
    try:
        sous_chef = args.claude_dir.expanduser().resolve() / "sous-chef"
        modell, aufwand = besetzung_laden(sous_chef / "codex.json")
        projekt = args.projekt.expanduser().resolve()
        if not projekt.is_dir():
            raise ValueError(f"Projektordner existiert nicht: {projekt}")
        befehl = ["codex", "exec", "-m", modell, "-c", f"model_reasoning_effort={aufwand}",
                  "--sandbox", "workspace-write", "-C", str(projekt), "-"]
        if args.trocken:
            print(shlex.join(befehl))
            return 0
        aufgabe = sys.stdin.buffer.read() if args.aufgabe == "-" else Path(args.aufgabe).expanduser().read_bytes()
        if not aufgabe.strip():
            raise ValueError("Die Aufgabe ist leer. Übergib eine Datei oder Text über stdin.")
        return starten(befehl, projekt, aufgabe, sous_chef / "codex-laeufe")
    except (OSError, ValueError) as fehler:
        print(f"Fehler: {fehler}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
