"""Tests für scripts/settings_tool.py und scripts/karte_hooks.py (nur Standardbibliothek).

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

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import karte_hooks  # noqa: E402
import settings_tool  # noqa: E402

TOKEN = "ab" * 32


def read(path):
    with open(path) as f:
        return f.read()

# Wie eine echte settings.json mit eigenem SessionEnd-Hook (Command-Hook) und weiteren Einstellungen.
EXISTING = {
    "model": "opus",
    "permissions": {"allow": ["Bash(git status)"]},
    "hooks": {
        "SessionEnd": [{"hooks": [{"type": "command", "command": "~/bin/notiz-sichern.sh"}]}],
        "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "echo vorher"}]}],
    },
    "env": {"FOO": "bar"},
}


class Base(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.join(ROOT, ".work", "tests-py", uuid.uuid4().hex)
        os.makedirs(self.dir)
        self.settings = os.path.join(self.dir, "settings.json")
        self.token_file = os.path.join(self.dir, "hook-token")
        fd = os.open(self.token_file, os.O_WRONLY | os.O_CREAT, 0o600)
        os.write(fd, (TOKEN + "\n").encode())
        os.close(fd)

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def write_settings(self, data, mode=0o644):
        with open(self.settings, "w") as f:
            json.dump(data, f, indent=4)
        os.chmod(self.settings, mode)

    def run_tool(self, action, *extra, answer="ja\n"):
        out = io.StringIO()
        rc = settings_tool.run(action, ["--settings", self.settings, "--token-file", self.token_file, *extra],
                               stdin=io.StringIO(answer), stdout=out)
        return rc, out.getvalue()

    def load(self):
        with open(self.settings) as f:
            return json.load(f)

    def backups(self):
        return [f for f in os.listdir(self.dir) if ".claudekarte-backup-" in f]


class DryRunTests(Base):
    def test_dry_run_writes_nothing(self):
        self.write_settings(EXISTING)
        before = read(self.settings)
        rc, out = self.run_tool("install")
        self.assertEqual(rc, 0)
        self.assertEqual(read(self.settings), before)
        self.assertEqual(self.backups(), [])
        self.assertIn("Trockenlauf", out)
        self.assertIn("+", out)
        self.assertIn("/hook/permission?t=<TOKEN>", out, "Vorschau zeigt das Token nicht")
        self.assertNotIn(TOKEN, out)

    def test_dry_run_without_token_uses_placeholder(self):
        self.write_settings(EXISTING)
        os.unlink(self.token_file)
        rc, out = self.run_tool("install")
        self.assertEqual(rc, 0)
        self.assertIn(settings_tool.TOKEN_PLACEHOLDER, out)


class InstallTests(Base):
    def test_install_adds_only_karte_and_keeps_foreign_hooks(self):
        self.write_settings(EXISTING)
        rc, out = self.run_tool("install", "--apply")
        self.assertEqual(rc, 0, out)
        after = self.load()
        self.assertEqual(karte_hooks.remove_karte(after), EXISTING, "ohne ClaudeKarte genau wie vorher")
        self.assertEqual(after["hooks"]["SessionEnd"][0], EXISTING["hooks"]["SessionEnd"][0], "eigener SessionEnd-Hook bleibt")
        urls = [h["url"] for groups in after["hooks"].values() for g in groups for h in g["hooks"] if h.get("type") == "http"]
        self.assertTrue(all(u.startswith("http://127.0.0.1:53210/hook/") and u.endswith("?t=" + TOKEN) for u in urls))
        events = set(after["hooks"])
        for e in ["PermissionRequest", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionStart", "SessionEnd", "UserPromptSubmit"]:
            self.assertIn(e, events)
        ask = [g for g in after["hooks"]["PreToolUse"] if g.get("matcher") == "AskUserQuestion"]
        self.assertEqual(ask[0]["hooks"][0]["timeout"], 590)
        self.assertEqual(after["hooks"]["PermissionRequest"][0]["hooks"][0]["timeout"], 590)
        self.assertTrue(all(h["type"] == "http" for g in after["hooks"]["Stop"] for h in g["hooks"]), "keine prompt/agent-Hooks")

    def test_backup_is_created_with_0600(self):
        self.write_settings(EXISTING)
        original = read(self.settings)
        self.run_tool("install", "--apply")
        backups = self.backups()
        self.assertEqual(len(backups), 1)
        path = os.path.join(self.dir, backups[0])
        self.assertEqual(read(path), original)
        self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)

    def test_settings_file_becomes_0600(self):
        self.write_settings(EXISTING, mode=0o644)
        self.run_tool("install", "--apply")
        self.assertEqual(stat.S_IMODE(os.stat(self.settings).st_mode), 0o600, "enthält das Token")

    def test_install_is_idempotent(self):
        self.write_settings(EXISTING)
        self.run_tool("install", "--apply")
        first = self.load()
        rc, out = self.run_tool("install", "--apply")
        self.assertEqual(self.load(), first)
        self.assertIn("Keine Änderung", out)
        self.assertEqual(len(self.backups()), 1)

    def test_refusal_writes_nothing(self):
        self.write_settings(EXISTING)
        before = read(self.settings)
        rc, out = self.run_tool("install", "--apply", answer="nein\n")
        self.assertEqual(rc, 1)
        self.assertEqual(read(self.settings), before)
        self.assertEqual(self.backups(), [])

    def test_missing_settings_file_is_created(self):
        rc, _ = self.run_tool("install", "--apply")
        self.assertEqual(rc, 0)
        self.assertIn("PermissionRequest", self.load()["hooks"])

    def test_apply_without_token_fails(self):
        self.write_settings(EXISTING)
        os.unlink(self.token_file)
        with self.assertRaises(SystemExit):
            self.run_tool("install", "--apply")

    def test_insecure_token_file_is_refused(self):
        self.write_settings(EXISTING)
        os.chmod(self.token_file, 0o644)
        with self.assertRaises(SystemExit):
            self.run_tool("install")

    def test_invalid_json_is_not_touched(self):
        with open(self.settings, "w") as f:
            f.write("{ kaputt")
        with self.assertRaises(SystemExit):
            self.run_tool("install", "--apply")
        self.assertEqual(read(self.settings), "{ kaputt")

    def test_symlinked_settings_keeps_link(self):
        real = os.path.join(self.dir, "echt.json")
        with open(real, "w") as f:
            json.dump(EXISTING, f)
        os.symlink(real, self.settings)
        self.run_tool("install", "--apply")
        self.assertTrue(os.path.islink(self.settings), "Symlink bleibt erhalten")
        with open(real) as f:
            self.assertIn("PermissionRequest", json.load(f)["hooks"])


class UninstallTests(Base):
    def test_uninstall_restores_original(self):
        self.write_settings(EXISTING)
        self.run_tool("install", "--apply")
        rc, out = self.run_tool("uninstall", "--apply")
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.load(), EXISTING)
        self.assertEqual(len(self.backups()), 2)

    def test_uninstall_dry_run(self):
        self.write_settings(EXISTING)
        self.run_tool("install", "--apply")
        installed = read(self.settings)
        rc, out = self.run_tool("uninstall")
        self.assertEqual(read(self.settings), installed)
        self.assertIn("-", out)
        self.assertIn("Trockenlauf", out)

    def test_uninstall_without_karte_changes_nothing(self):
        self.write_settings(EXISTING)
        rc, out = self.run_tool("uninstall", "--apply")
        self.assertIn("Keine Änderung", out)
        self.assertEqual(self.backups(), [])

    def test_mixed_group_keeps_foreign_hook(self):
        mixed = {"hooks": {"Stop": [{"hooks": [
            {"type": "command", "command": "say fertig"},
            {"type": "http", "url": f"http://127.0.0.1:53210/hook/status?t={TOKEN}", "timeout": 5},
        ]}]}}
        self.write_settings(mixed)
        self.run_tool("uninstall", "--apply")
        self.assertEqual(self.load(), {"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say fertig"}]}]}})

    def test_foreign_http_hooks_are_not_removed(self):
        foreign = {"hooks": {"Stop": [{"hooks": [{"type": "http", "url": "http://127.0.0.1:9999/andere-app"}]}]}}
        self.assertEqual(karte_hooks.remove_karte(foreign), foreign)


if __name__ == "__main__":
    unittest.main()
