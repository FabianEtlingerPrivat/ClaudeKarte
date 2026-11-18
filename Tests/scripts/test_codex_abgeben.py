"""Tests für die Codex-Abgabe mit einem lokalen Ersatzprogramm und temporärem HOME."""

import json
import os
import shlex
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SKRIPT = ROOT / "kueche" / "codex_abgeben.py"


class CodexAbgabeTests(unittest.TestCase):
    def setUp(self):
        basis = ROOT / ".work" / "tests-py"
        basis.mkdir(parents=True, exist_ok=True)
        temporaer = tempfile.TemporaryDirectory(dir=basis)
        self.addCleanup(temporaer.cleanup)
        self.home = Path(temporaer.name)
        self.projekt = self.home / "Projekt mit Leerzeichen"
        self.bin = self.home / "bin"
        self.projekt.mkdir()
        self.bin.mkdir()
        self.claude = self.home / ".claude"
        self.logs = self.claude / "sous-chef" / "codex-laeufe"
        self.umgebung = dict(os.environ, HOME=str(self.home), PATH=str(self.bin))
        self.umgebung.pop("CLAUDE_CONFIG_DIR", None)

    def ausfuehren(self, *argumente, stdin=""):
        return subprocess.run([sys.executable, "-I", str(SKRIPT), *argumente], cwd=self.projekt,
                              env=self.umgebung, input=stdin, text=True, capture_output=True, timeout=10)

    def ersatz_codex(self, code, text=""):
        ersatz = self.bin / "codex"
        ersatz.write_text('#!/bin/sh\nprintf "Ordner: %s\\nArgument: " "$PWD"\n'
                          'printf "%s\\n" "$@"\n/bin/cat\n'
                          f'printf "%s\\n" {shlex.quote(text)} >&2\nexit {code}\n', encoding="utf-8")
        ersatz.chmod(0o700)

    def besetzung(self, modell, aufwand):
        pfad = self.claude / "sous-chef" / "codex.json"
        pfad.parent.mkdir(parents=True, exist_ok=True)
        pfad.write_text(json.dumps({"modell": modell, "aufwand": aufwand}), encoding="utf-8")

    def log_der_ausgabe(self, ergebnis, status):
        datei, = self.logs.iterdir()
        self.assertTrue(datei.name.endswith(f"-{status}.log"), datei.name)
        self.assertIn(f"Log: {datei}", ergebnis.stdout)
        self.assertEqual(stat.S_IMODE(datei.stat().st_mode), 0o600)
        return datei.read_text(encoding="utf-8")

    def test_trockenlauf_zeigt_standard_und_startet_nichts(self):
        self.ersatz_codex(7, "Der Ersatz darf nicht laufen.")
        ergebnis = self.ausfuehren("--trocken")
        self.assertEqual(ergebnis.returncode, 0, ergebnis.stderr)
        self.assertEqual(shlex.split(ergebnis.stdout), [
            "codex", "exec", "-m", "gpt-6.2-sol", "-c", "model_reasoning_effort=high",
            "--sandbox", "workspace-write", "-C", str(self.projekt), "-"
        ])
        self.assertFalse(self.claude.exists())

    def test_datei_und_besetzung_werden_uebergeben(self):
        self.ersatz_codex(0, "Ausgabe auf stderr")
        self.claude = self.home / "Claude Konfiguration"
        self.logs = self.claude / "sous-chef" / "codex-laeufe"
        self.umgebung["CLAUDE_CONFIG_DIR"] = str(self.claude)
        self.besetzung("anbieter/modell-id", "ultra")
        aufgabe = self.home / "Bon mit Leerzeichen.md"
        aufgabe.write_text("Prüfe diesen Bon.\n", encoding="utf-8")
        ziel = self.projekt / "Unterordner"
        ziel.mkdir()
        ergebnis = self.ausfuehren("--projekt", str(ziel), str(aufgabe))
        self.assertEqual(ergebnis.returncode, 0, ergebnis.stderr)
        self.assertIn("Ergebnis: ok", ergebnis.stdout)
        log = self.log_der_ausgabe(ergebnis, "ok")
        self.assertIn(f"Ordner: {ziel}\n", log)
        self.assertIn(f"exec\n-m\nanbieter/modell-id\n-c\nmodel_reasoning_effort=ultra\n"
                      f"--sandbox\nworkspace-write\n-C\n{ziel}\n-\n", log)
        self.assertIn("Prüfe diesen Bon.", log)
        self.assertIn("Ausgabe auf stderr", log)

    def test_stdin_und_fehlercode(self):
        self.ersatz_codex(5, "Fehler im Ersatzlauf")
        ergebnis = self.ausfuehren(stdin="Bon von stdin\n")
        self.assertEqual(ergebnis.returncode, 5)
        self.assertIn("Ergebnis: Fehler (Prozesscode 5)", ergebnis.stdout)
        log = self.log_der_ausgabe(ergebnis, "fehler")
        self.assertIn("Bon von stdin", log)
        self.assertIn("Fehler im Ersatzlauf", log)

    def test_fehlende_cli_wird_gemeldet(self):
        ergebnis = self.ausfuehren("-", stdin="Bon")
        self.assertEqual(ergebnis.returncode, 127)
        self.assertIn("Codex fehlt im PATH", ergebnis.stderr)
        self.assertIn("Codex fehlt im PATH", self.log_der_ausgabe(ergebnis, "fehler"))

    def test_ungueltige_besetzung_und_leere_aufgabe_starten_nichts(self):
        leer = self.ausfuehren(stdin=" \n")
        self.assertEqual(leer.returncode, 2)
        self.assertIn("Die Aufgabe ist leer", leer.stderr)
        self.besetzung("gpt-6.2-sol", "extrem")
        aufwand = self.ausfuehren("--trocken")
        self.assertEqual(aufwand.returncode, 2)
        self.assertIn("ungültigen Aufwand", aufwand.stderr)
        self.besetzung("--ungueltig", "high")
        modell = self.ausfuehren("--trocken")
        self.assertEqual(modell.returncode, 2)
        self.assertIn("ungültige Modell-ID", modell.stderr)
        self.assertFalse(self.logs.exists())
