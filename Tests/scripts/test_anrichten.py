"""Tests für kueche/anrichten.py (nur Standardbibliothek, läuft auch mit /usr/bin/python3 3.9).

Aufruf: python3 -m unittest discover -s Tests/scripts -v
Arbeitet ausschließlich in .work/tests-py (nie in ~/.claude).
"""

import io
import json
import os
import shutil
import stat
import sys
import unittest
import uuid
from unittest.mock import patch

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "kueche"))
import anrichten  # noqa: E402

# Absichtlich eigenwillig formatiert: Tabs, \u-Escapes, 1.50, 1e3, Leerzeilen, Schlüsselreihenfolge.
SETTINGS = (
    '{\n'
    '\t"respectGitignore": false,\n'
    '\t"env": {"FOO": "b\\u00e4r", "LEER": ""},\n'
    '\n'
    '\t"model"  :   "opus",\n'
    '\t"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "echo \\"model\\": x"}]}]},\n'
    '\t"zahl": 1.50, "gross": 1e3,\n'
    '\t"modelSettings": {\n'
    '\t\t"claude-opus-5-5": {"effortLevel": "high"},\n'
    '\t\t"claude-sonnet-5-5": {"effortLevel": "high"}\n'
    '\t},\n'
    '\t"theme": "dark"\n'
    '}\n'
)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


class Base(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.join(ROOT, ".work", "tests-py", uuid.uuid4().hex)
        self.claude = os.path.join(self.dir, ".claude")
        os.makedirs(self.claude)
        umgebung = patch.dict(os.environ, {"HOME": self.dir, "CLAUDE_CONFIG_DIR": ""})
        umgebung.start()
        self.addCleanup(umgebung.stop)
        self.settings = os.path.join(self.claude, "settings.json")
        self.brigade = os.path.join(self.claude, "sous-chef", "brigade.json")
        self.codex = os.path.join(self.claude, "sous-chef", "codex.json")

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def write_settings(self, text=SETTINGS, mode=0o600):
        with open(self.settings, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(self.settings, mode)

    def run_tool(self, *args, answer="ja\n"):
        out = io.StringIO()
        rc = anrichten.ausfuehren(["--claude-dir", self.claude, *args], stdin=io.StringIO(answer), stdout=out)
        return rc, out.getvalue()

    def run_fail(self, *args):
        with self.assertRaises(anrichten.Fehler) as ctx:
            self.run_tool(*args)
        return str(ctx.exception)

    def generated(self):
        return [os.path.join(self.claude, ziel) for _, ziel, _ in anrichten.ZIELE]

    def backups(self):
        base = os.path.join(self.claude, "sous-chef", "sicherungen")
        return sorted(os.listdir(base)) if os.path.isdir(base) else []

    def brigade_json(self):
        with open(self.brigade, encoding="utf-8") as f:
            return json.load(f)


class VorschauTests(Base):
    def test_preview_writes_nothing(self):
        self.write_settings()
        rc, out = self.run_tool("preset", "Sparsam")
        self.assertEqual(rc, 0)
        self.assertEqual(read(self.settings), SETTINGS)
        self.assertFalse(os.path.exists(self.brigade))
        self.assertTrue(all(not os.path.exists(p) for p in self.generated()))
        self.assertIn("Vorschau: nichts geschrieben", out)
        self.assertIn('+\t"model"  :   "haiku",', out, "Unterschied zeigt die neue Zeile")

    def test_answer_no_writes_nothing(self):
        self.write_settings()
        rc, out = self.run_tool("anrichten", "--apply", answer="nein\n")
        self.assertEqual(rc, 1)
        self.assertIn("Abgebrochen", out)
        self.assertEqual(read(self.settings), SETTINGS)
        self.assertEqual(self.backups(), [])

    def test_zeigen_json(self):
        rc, out = self.run_tool("zeigen", "--json")
        self.assertEqual(rc, 0)
        data = json.loads(out)
        self.assertEqual(data["aktiv"], "Ausgewogen")
        self.assertEqual([p["name"] for p in data["presets"]], ["Ausgewogen", "Sparsam", "Volle Power"])
        self.assertEqual(data["rollen"]["berater"], {"modell": "fable", "aufwand": "high"})
        self.assertFalse(os.path.exists(self.brigade), "zeigen schreibt nichts")


class SettingsTests(Base):
    def test_only_three_values_change_byte_for_byte(self):
        self.write_settings()
        rc, out = self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        after = read(self.settings)
        # Erwartung von Hand: nur die Werte ersetzt, advisorModel am Ende angehängt, im Stil der Datei.
        expected = (SETTINGS
                    .replace('"model"  :   "opus"', '"model"  :   "sonnet"')
                    .replace('"claude-sonnet-5-5": {"effortLevel": "high"}', '"claude-sonnet-5-5": {"effortLevel": "medium"}')
                    .replace('\t"theme": "dark"\n}', '\t"theme": "dark",\n\t"advisorModel": "fable"\n}'))
        self.assertEqual(after, expected)

    def test_hooks_text_with_model_word_is_untouched(self):
        self.write_settings()
        self.run_tool("anrichten", "--apply", "--yes")
        self.assertIn('"command": "echo \\"model\\": x"', read(self.settings))

    def test_new_model_entry_in_model_settings(self):
        self.write_settings()
        rc, out = self.run_tool("preset", "Sparsam", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        data = json.loads(read(self.settings))
        self.assertEqual(data["model"], "haiku")
        self.assertEqual(data["advisorModel"], "opus")
        self.assertEqual(data["modelSettings"]["claude-haiku-5-5"], {"effortLevel": "medium"})
        self.assertEqual(data["modelSettings"]["claude-opus-5-5"], {"effortLevel": "high"}, "andere Modelle bleiben")
        rest = {k: v for k, v in data.items() if k not in ("model", "advisorModel", "modelSettings")}
        orig = json.loads(SETTINGS)
        self.assertEqual(rest, {k: v for k, v in orig.items() if k not in ("model", "modelSettings")})

    def test_full_model_id_and_1m_suffix(self):
        self.write_settings()
        rc, out = self.run_tool("rolle", "sous", "--modell", "claude-opus-5-5[1m]", "--aufwand", "xhigh", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        data = json.loads(read(self.settings))
        self.assertEqual(data["model"], "claude-opus-5-5[1m]")
        self.assertEqual(data["modelSettings"]["claude-opus-5-5"], {"effortLevel": "xhigh"})

    def test_missing_and_empty_settings(self):
        rc, out = self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        self.assertEqual(json.loads(read(self.settings)),
                         {"model": "sonnet", "advisorModel": "fable", "modelSettings": {"claude-sonnet-5-5": {"effortLevel": "medium"}}})
        self.assertEqual(stat.S_IMODE(os.stat(self.settings).st_mode), 0o600)
        self.write_settings("{}")
        self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(json.loads(read(self.settings))["model"], "sonnet")

    def test_single_line_settings_stay_single_line_style(self):
        self.write_settings('{"a": 1}')
        self.run_tool("anrichten", "--apply", "--yes")
        text = read(self.settings)
        self.assertTrue(text.startswith('{"a": 1, "model": "sonnet"'), text)
        self.assertEqual(json.loads(text)["a"], 1)

    def test_duplicate_keys_abort(self):
        self.write_settings('{"model": "opus", "model": "sonnet"}')
        msg = self.run_fail("anrichten", "--apply", "--yes")
        self.assertIn("doppelte Schlüssel", msg)
        self.assertEqual(read(self.settings), '{"model": "opus", "model": "sonnet"}')
        self.assertTrue(all(not os.path.exists(p) for p in self.generated()), "auch die Agents bleiben ungeschrieben")

    def test_invalid_json_and_non_object_abort(self):
        for text in ['{"model": NaN}', '[1, 2]', '{"a": 1,}']:
            self.write_settings(text)
            self.run_fail("anrichten", "--apply", "--yes")
            self.assertEqual(read(self.settings), text)

    def test_keeps_file_mode(self):
        self.write_settings(mode=0o644)
        self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(stat.S_IMODE(os.stat(self.settings).st_mode), 0o644)

    def test_symlinked_settings_written_through(self):
        target = os.path.join(self.dir, "echte-settings.json")
        with open(target, "w") as f:
            f.write(SETTINGS)
        os.symlink(target, self.settings)
        self.run_tool("anrichten", "--apply", "--yes")
        self.assertTrue(os.path.islink(self.settings), "Link bleibt Link")
        self.assertEqual(json.loads(read(target))["model"], "sonnet")

    def test_berater_off(self):
        self.write_settings()
        rc, out = self.run_tool("rolle", "berater", "--modell", "off", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        self.assertEqual(json.loads(read(self.settings))["advisorModel"], "off")

    def test_patch_function_directly(self):
        text, data = anrichten.settings_aendern('{\n  "x": [1, {"model": "a"}]\n}\n', [(("model",), "haiku")])
        self.assertEqual(text, '{\n  "x": [1, {"model": "a"}],\n  "model": "haiku"\n}\n')
        self.assertEqual(data["x"][1]["model"], "a", "verschachteltes model bleibt")
        # Gleicher Wert: Text bleibt exakt gleich.
        same, _ = anrichten.settings_aendern('{"model":"haiku"}', [(("model",), "haiku")])
        self.assertEqual(same, '{"model":"haiku"}')
        # modelSettings ist kein Objekt: wird ersetzt, Rest bleibt.
        text, data = anrichten.settings_aendern('{"modelSettings": 5, "b": 2}', [(("modelSettings", "m", "effortLevel"), "low")])
        self.assertEqual(data, {"modelSettings": {"m": {"effortLevel": "low"}}, "b": 2})


class DateienTests(Base):
    def test_generates_agents_and_skills(self):
        self.write_settings()
        rc, out = self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        roles = {"agents/commis.md": ("haiku", "low"), "agents/koch.md": ("sonnet", "medium"),
                 "agents/pruefer.md": ("sonnet", "high"), "skills/sous-chef/SKILL.md": ("opus", "high"),
                 "skills/brigade/SKILL.md": ("haiku", "low")}
        for rel, (model, effort) in roles.items():
            text = read(os.path.join(self.claude, rel))
            head = text.split("---")[1]
            self.assertTrue(text.startswith("---\n"), rel)
            self.assertIn("\nmodel: %s\n" % model, head, rel)
            self.assertIn("\neffort: %s\n" % effort, head, rel)
            self.assertIn(anrichten.MARKER_KENNUNG, head, rel)
            self.assertNotIn("{{", text, rel)
        commis = read(os.path.join(self.claude, "agents/commis.md")).split("---")[1]
        self.assertIn("\ntools: Read, Grep, Glob\n", commis, "Commis darf nur lesen")
        pruefer = read(os.path.join(self.claude, "agents/pruefer.md")).split("---")[1]
        self.assertNotIn("Edit", pruefer)
        self.assertNotIn("Write", pruefer)
        brigade = read(os.path.join(self.claude, "skills/brigade/SKILL.md"))
        self.assertIn('python3 "%s"' % os.path.abspath(anrichten.__file__), brigade)
        sous = read(os.path.join(self.claude, "skills/sous-chef/SKILL.md"))
        self.assertIn(os.path.join(self.claude, "sous-chef", "plaene"), sous)
        self.assertIn("AskUserQuestion", sous)
        self.assertIn("beendest du deine Antwort", sous)
        self.assertIn("Station: selbst | koch | commis | codex", sous)
        self.assertIn(os.path.join(ROOT, "kueche", "codex_abgeben.py"), sous)
        self.assertIn("--claude-dir " + self.claude, sous)
        self.assertIn("Zum Schluss den Agent", sous)

    def test_idempotent(self):
        self.write_settings()
        self.run_tool("anrichten", "--apply", "--yes")
        before = {p: read(p) for p in self.generated() + [self.settings, self.brigade]}
        rc, out = self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(rc, 0)
        self.assertIn("Keine Änderung nötig", out)
        self.assertEqual({p: read(p) for p in before}, before)
        self.assertEqual(len(self.backups()), 1, "zweiter Lauf legt keine Sicherung an")

    def test_backup_of_changed_files(self):
        self.write_settings()
        self.run_tool("anrichten", "--apply", "--yes")
        koch_alt = read(os.path.join(self.claude, "agents/koch.md"))
        settings_alt = read(self.settings)
        self.run_tool("preset", "Volle Power", "--apply", "--yes")
        latest = os.path.join(self.claude, "sous-chef", "sicherungen", self.backups()[-1])
        self.assertEqual(read(os.path.join(latest, "agents/koch.md")), koch_alt)
        self.assertEqual(read(os.path.join(latest, "settings.json")), settings_alt)
        self.assertEqual(stat.S_IMODE(os.stat(os.path.join(latest, "settings.json")).st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(os.stat(latest).st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(os.stat(os.path.dirname(latest)).st_mode), 0o700, "auch der Sicherungsordner")

    def test_old_backups_are_pruned(self):
        self.write_settings()
        base = os.path.join(self.claude, "sous-chef", "sicherungen")
        os.makedirs(base)
        for i in range(anrichten.SICHERUNGEN_BEHALTEN + 5):
            os.makedirs(os.path.join(base, "20000101-0000%02d" % i))
        self.run_tool("anrichten", "--apply", "--yes")
        self.assertEqual(len(self.backups()), anrichten.SICHERUNGEN_BEHALTEN)

    def test_foreign_file_is_never_overwritten(self):
        self.write_settings()
        own = os.path.join(self.claude, "skills", "brigade", "SKILL.md")
        os.makedirs(os.path.dirname(own))
        with open(own, "w") as f:
            f.write("---\nname: brigade\n---\nmein eigener Skill\n")
        msg = self.run_fail("anrichten", "--apply", "--yes")
        self.assertIn("nicht von Anrichten erzeugt", msg)
        self.assertEqual(read(own), "---\nname: brigade\n---\nmein eigener Skill\n")
        self.assertEqual(read(self.settings), SETTINGS, "nichts geschrieben")

    def test_symlinked_target_is_refused(self):
        self.write_settings()
        os.makedirs(os.path.join(self.claude, "agents"))
        os.symlink("/etc/hosts", os.path.join(self.claude, "agents", "koch.md"))
        self.assertIn("symbolischer Link", self.run_fail("anrichten", "--apply", "--yes"))

    def test_file_changed_after_preview_aborts(self):
        self.write_settings()
        settings = self.settings

        class Sneaky(io.StringIO):
            def readline(self):
                with open(settings, "a") as f:
                    f.write(" ")
                return "ja\n"
        out = io.StringIO()
        rc = anrichten.ausfuehren(["--claude-dir", self.claude, "anrichten", "--apply"], stdin=Sneaky(), stdout=out)
        self.assertEqual(rc, 2)
        self.assertIn("inzwischen geändert", out.getvalue())
        self.assertTrue(all(not os.path.exists(p) for p in self.generated()))


class BrigadeTests(Base):
    def test_role_change_makes_eigenes(self):
        self.write_settings()
        self.run_tool("rolle", "koch", "--modell", "opus", "--apply", "--yes")
        b = self.brigade_json()
        self.assertIsNone(b["preset"])
        self.assertEqual(anrichten.aktives_preset(b), "Eigenes")
        self.assertEqual(b["rollen"]["koch"], {"modell": "opus", "aufwand": "medium"})
        self.assertIn("\nmodel: opus\n", read(os.path.join(self.claude, "agents/koch.md")))

    def test_preset_switch_and_case_insensitive_name(self):
        self.write_settings()
        rc, out = self.run_tool("preset", "volle power", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.brigade_json()["preset"], "Volle Power")
        self.assertEqual(json.loads(read(self.settings))["model"], "opus")

    def test_unknown_preset_and_bad_values(self):
        self.write_settings()
        self.assertIn("gibt es nicht", self.run_fail("preset", "Turbo", "--apply", "--yes"))
        self.assertIn("Aufwand", self.run_fail("rolle", "sous", "--aufwand", "max", "--apply", "--yes"))
        self.assertIn("Aufwand", self.run_fail("rolle", "koch", "--aufwand", "ultra", "--apply", "--yes"))
        self.assertIn("unbekanntes Modell", self.run_fail("rolle", "koch", "--modell", "gpt-5", "--apply", "--yes"))
        self.assertIn("unbekanntes Modell", self.run_fail("rolle", "koch", "--modell", "off", "--apply", "--yes"))
        self.assertIn("unbekanntes Modell", self.run_fail("rolle", "koch", "--modell", "opus\nevil: x", "--apply", "--yes"))
        self.assertEqual(read(self.settings), SETTINGS)
        rc, out = self.run_tool("rolle", "commis", "--aufwand", "max", "--apply", "--yes")
        self.assertEqual(rc, 0, "max geht bei Agents")

    def test_save_rename_delete_custom_preset(self):
        self.write_settings()
        self.run_tool("rolle", "koch", "--modell", "haiku", "--apply", "--yes")
        rc, out = self.run_tool("speichern", "Schnell", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        b = self.brigade_json()
        self.assertEqual(b["presets"][-1], {"name": "Schnell", "fest": False, "rollen": b["rollen"]})
        self.assertEqual(b["preset"], "Schnell", "aktive Besetzung passt jetzt zum Preset")
        self.run_tool("umbenennen", "schnell", "Flott", "--apply", "--yes")
        self.assertEqual(self.brigade_json()["presets"][-1]["name"], "Flott")
        self.run_tool("loeschen", "Flott", "--apply", "--yes")
        self.assertEqual([p["name"] for p in self.brigade_json()["presets"]], ["Ausgewogen", "Sparsam", "Volle Power"])
        self.assertEqual(self.brigade_json()["preset"], None)

    def test_save_overwrites_own_preset(self):
        self.write_settings()
        self.run_tool("speichern", "Meins", "--apply", "--yes")
        self.run_tool("rolle", "pruefer", "--modell", "opus", "--apply", "--yes")
        self.run_tool("speichern", "Meins", "--apply", "--yes")
        presets = self.brigade_json()["presets"]
        self.assertEqual([p["name"] for p in presets].count("Meins"), 1)
        self.assertEqual(presets[-1]["rollen"]["pruefer"]["modell"], "opus")

    def test_fixed_presets_are_protected(self):
        self.write_settings()
        self.assertIn("festes Preset", self.run_fail("loeschen", "Sparsam", "--apply", "--yes"))
        self.assertIn("festes Preset", self.run_fail("umbenennen", "Sparsam", "Geizig", "--apply", "--yes"))
        self.assertIn("festes Preset", self.run_fail("speichern", "ausgewogen", "--apply", "--yes"))

    def test_names_are_validated(self):
        self.write_settings()
        self.assertIn("reserviert", self.run_fail("speichern", "eigenes", "--apply", "--yes"))
        self.assertIn("leer", self.run_fail("speichern", "   ", "--apply", "--yes"))
        self.assertIn("zu lang", self.run_fail("speichern", "x" * 41, "--apply", "--yes"))
        self.assertIn("Steuerzeichen", self.run_fail("speichern", "a\u202eb", "--apply", "--yes"))
        with self.assertRaises(anrichten.Fehler):
            anrichten.name_pruefen("-x")
        with self.assertRaises(SystemExit, msg="argparse lehnt Namen wie Optionen ab"):
            self.run_tool("speichern", "-x", "--apply", "--yes")
        self.run_tool("speichern", "Eins", "--apply", "--yes")
        self.run_tool("speichern", "Zwei", "--apply", "--yes")
        self.assertIn("gibt es schon", self.run_fail("umbenennen", "Zwei", "EINS", "--apply", "--yes"))

    def test_first_run_always_generates(self):
        self.write_settings()
        rc, out = self.run_tool("speichern", "Gleich zu Beginn", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        self.assertTrue(all(os.path.exists(p) for p in self.generated()), "erster Lauf richtet alles an")
        self.assertEqual(json.loads(read(self.settings))["model"], "sonnet")

    def test_claude_config_dir_is_default(self):
        old = os.environ.get("CLAUDE_CONFIG_DIR")
        os.environ["CLAUDE_CONFIG_DIR"] = self.claude
        try:
            out = io.StringIO()
            rc = anrichten.ausfuehren(["anrichten", "--apply", "--yes"], stdin=io.StringIO(""), stdout=out)
        finally:
            if old is None:
                del os.environ["CLAUDE_CONFIG_DIR"]
            else:
                os.environ["CLAUDE_CONFIG_DIR"] = old
        self.assertEqual(rc, 0, out.getvalue())
        self.assertTrue(os.path.exists(self.brigade))

    def test_save_does_not_touch_settings_or_agents(self):
        self.write_settings()
        self.run_tool("anrichten", "--apply", "--yes")
        settings = read(self.settings)
        before = {p: read(p) for p in self.generated()}
        rc, out = self.run_tool("speichern", "Nur Datei", "--apply", "--yes")
        self.assertEqual(rc, 0, out)
        self.assertEqual(read(self.settings), settings)
        self.assertEqual({p: read(p) for p in self.generated()}, before)

    def test_warning_when_advisor_weaker(self):
        self.write_settings()
        self.run_tool("rolle", "berater", "--modell", "sonnet", "--apply", "--yes")
        rc, out = self.run_tool("rolle", "sous", "--modell", "opus", "--apply", "--yes")
        self.assertIn("schwächer als der Sous Chef", out)
        self.assertEqual(anrichten.modell_rang("claude-fable-5-2"), 4)
        self.assertIsNone(anrichten.modell_rang("off"))

    def test_broken_brigade_file_aborts(self):
        self.write_settings()
        os.makedirs(os.path.dirname(self.brigade))
        for broken in ['{"version": 2}', '{"version": 1, "rollen": {}}', "kein json"]:
            with open(self.brigade, "w") as f:
                f.write(broken)
            self.run_fail("anrichten", "--apply", "--yes")
            self.assertEqual(read(self.settings), SETTINGS)

    def test_template_is_valid(self):
        with open(os.path.join(ROOT, "kueche", "brigade.json"), encoding="utf-8") as f:
            b = anrichten.streng_lesen(f.read())
        anrichten.brigade_pruefen(b)
        self.assertEqual([p["name"] for p in b["presets"]], ["Ausgewogen", "Sparsam", "Volle Power"])
        self.assertTrue(all(p["fest"] for p in b["presets"]))
        ausgewogen = b["presets"][0]["rollen"]
        self.assertEqual([(ausgewogen[r]["modell"], ausgewogen[r]["aufwand"]) for r in anrichten.ROLLEN],
                         [("fable", "high"), ("opus", "high"), ("sonnet", "medium"), ("sonnet", "medium"),
                          ("haiku", "low"), ("sonnet", "high"), ("gpt-6.2-sol", "high")])
        for p in b["presets"]:
            self.assertEqual(anrichten.hinweise(dict(b, rollen=p["rollen"])), [], p["name"])
            self.assertEqual(p["rollen"]["codex"], {"modell": "gpt-6.2-sol", "aufwand": "high"})


class CodexTests(Base):
    def test_alte_brigade_und_presets_werden_migriert(self):
        alt = json.loads(read(os.path.join(ROOT, "kueche", "brigade.json")))
        for eintrag in [alt] + alt["presets"]:
            del eintrag["rollen"]["codex"]
        os.makedirs(os.path.dirname(self.brigade))
        with open(self.brigade, "w", encoding="utf-8") as f:
            json.dump(alt, f)
        roh = read(self.brigade)
        rc, out = self.run_tool("zeigen", "--json")
        self.assertEqual(rc, 0, out)
        self.assertEqual(json.loads(out)["aktiv"], "Ausgewogen")
        self.assertEqual(json.loads(out)["rollen"]["codex"], {"modell": "gpt-6.2-sol", "aufwand": "high"})
        self.assertEqual(read(self.brigade), roh)

        self.run_tool("anrichten", "--apply", "--yes")
        b = self.brigade_json()
        standard = {"modell": "gpt-6.2-sol", "aufwand": "high"}
        self.assertEqual(json.loads(read(self.codex)), standard)
        self.assertTrue(all(p["rollen"]["codex"] == standard for p in b["presets"]))
        self.assertEqual(stat.S_IMODE(os.stat(self.codex).st_mode), 0o600)

    def test_codex_rolle_hat_eigene_datei_und_sicherung(self):
        self.write_settings()
        self.run_tool("anrichten", "--apply", "--yes")
        codex_alt, brigade_alt = read(self.codex), read(self.brigade)
        self.write_settings(SETTINGS)
        self.run_tool("rolle", "codex", "--modell", "anbieter/modell-id", "--aufwand", "ultra", "--apply", "--yes")
        neu = {"modell": "anbieter/modell-id", "aufwand": "ultra"}
        self.assertEqual(json.loads(read(self.codex)), neu)
        self.assertEqual(self.brigade_json()["rollen"]["codex"], neu)
        self.assertEqual(read(self.settings), SETTINGS)

        sicherung = os.path.join(self.claude, "sous-chef", "sicherungen", self.backups()[-1], "sous-chef")
        self.assertEqual(read(os.path.join(sicherung, "codex.json")), codex_alt)
        self.assertEqual(read(os.path.join(sicherung, "brigade.json")), brigade_alt)
        for datei in ("codex.json", "brigade.json"):
            shutil.copyfile(os.path.join(sicherung, datei), os.path.join(self.claude, "sous-chef", datei))
        self.assertEqual(self.brigade_json()["rollen"]["codex"], json.loads(read(self.codex)))

    def test_preset_uebernimmt_codex_und_prueft_aufwand(self):
        self.run_tool("rolle", "codex", "--aufwand", "ultra", "--apply", "--yes")
        self.assertFalse(os.path.exists(self.settings))
        self.assertIn("geht nicht", self.run_fail("rolle", "codex", "--aufwand", "extrem", "--apply", "--yes"))
        self.assertIn("ungültige Modell-ID", self.run_fail("rolle", "codex", "--modell", "mit leerzeichen"))
        self.run_tool("speichern", "Mit Codex", "--apply", "--yes")
        self.run_tool("preset", "Sparsam", "--apply", "--yes")
        self.assertEqual(json.loads(read(self.codex))["aufwand"], "high")
        self.run_tool("preset", "Mit Codex", "--apply", "--yes")
        self.assertEqual(json.loads(read(self.codex))["aufwand"], "ultra")


if __name__ == "__main__":
    unittest.main()
