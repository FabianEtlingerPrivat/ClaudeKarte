"""Tests für scripts/statusline.py und die Statuszeile in install.sh (v3, Nutzungslimits)."""

import io
import json
import os
import shutil
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import karte_hooks  # noqa: E402
import statusline  # noqa: E402
from test_settings_tool import Base, EXISTING, TOKEN  # noqa: E402

INPUT = {"session_id": "s1", "transcript_path": "/Users/x/.claude/projects/p/s1.jsonl",
         "model": {"id": "claude-opus", "display_name": "Opus"}, "workspace": {"current_dir": "/p/karte"},
         "rate_limits": {"five_hour": {"used_percentage": 63.4, "resets_at": "2026-10-24T16:40:00Z"},
                         "seven_day": {"used_percentage": 41, "resets_at": 1793084400}}}


class FakeResponse:
    status = 200

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


class FakeOpener:
    def __init__(self, fail=False):
        self.requests, self.fail = [], fail

    def open(self, req, timeout=None):
        self.requests.append((req, timeout))
        if self.fail:
            raise OSError("Verbindung abgelehnt")
        return FakeResponse()


class StatusLineScriptTests(unittest.TestCase):
    def setUp(self):
        self.home = os.path.join(ROOT, ".work", "tests-py", "statusline-" + os.urandom(6).hex())
        os.makedirs(self.home)
        os.chmod(self.home, 0o700)
        self.old = os.environ.get("CLAUDEKARTE_HOME")
        os.environ["CLAUDEKARTE_HOME"] = self.home

    def tearDown(self):
        shutil.rmtree(self.home, ignore_errors=True)
        if self.old is None:
            os.environ.pop("CLAUDEKARTE_HOME", None)
        else:
            os.environ["CLAUDEKARTE_HOME"] = self.old

    def write_token(self, mode=0o600):
        path = os.path.join(self.home, "hook-token")
        fd = os.open(path, os.O_WRONLY | os.O_CREAT, mode)
        os.write(fd, (TOKEN + "\n").encode())
        os.close(fd)
        os.chmod(path, mode)

    def run_script(self, data, opener, argv=("--port", "53210")):
        out = io.StringIO()
        raw = json.dumps(data).encode() if not isinstance(data, bytes) else data
        rc = statusline.main(list(argv), stdin=io.BytesIO(raw), stdout=out, opener=opener)
        return rc, out.getvalue()

    def test_sends_only_limits_and_prints_line(self):
        self.write_token()
        opener = FakeOpener()
        rc, out = self.run_script(INPUT, opener)
        self.assertEqual(rc, 0)
        self.assertEqual(out, "Opus · 5 Std. 63 %\n")
        (req, timeout), = opener.requests
        self.assertEqual(req.full_url, f"http://127.0.0.1:53210/statusline?t={TOKEN}")
        self.assertEqual(timeout, 1.0)
        self.assertEqual(json.loads(req.data), {"rate_limits": INPUT["rate_limits"]}, "keine Pfade, kein Modell")

    def test_fail_open_when_app_is_down(self):
        self.write_token()
        rc, out = self.run_script(INPUT, FakeOpener(fail=True))
        self.assertEqual((rc, out), (0, "Opus · 5 Std. 63 %\n"))

    def test_no_token_or_unsafe_token_sends_nothing(self):
        opener = FakeOpener()
        self.assertEqual(self.run_script(INPUT, opener)[1], "Opus · 5 Std. 63 %\n")
        self.write_token(mode=0o644)
        self.run_script(INPUT, opener)
        self.assertEqual(opener.requests, [])

    def test_without_limits_nothing_is_sent(self):
        self.write_token()
        opener = FakeOpener()
        rc, out = self.run_script({"model": {"display_name": "Sonnet"}}, opener)
        self.assertEqual(out, "Sonnet\n")
        self.assertEqual(opener.requests, [])

    def test_broken_input(self):
        self.assertEqual(self.run_script(b"kein json", FakeOpener())[1], "Claude\n")
        self.assertEqual(statusline.line({"model": {"display_name": "A\x1b[31mB"}}), "A[31mB", "keine Steuerzeichen")
        self.assertEqual(statusline.line({"rate_limits": {"five_hour": {"used_percentage": "viel"}}}), "Claude")

    def test_port_argument(self):
        self.assertEqual(statusline.port_from(["--port", "53297"]), 53297)
        self.assertEqual(statusline.port_from(["--port", "99999"]), 53210)
        self.assertEqual(statusline.port_from([]), 53210)

    def test_default_opener_ignores_proxies(self):
        os.environ["http_proxy"] = "http://proxy.invalid:1"
        try:
            self.write_token()
            # Ohne laufende App: kein Fehler, kein Proxy (ein Proxy-Versuch hinge bis zum Zeitlimit).
            status = statusline.send(b"{}", 1, TOKEN, timeout=0.5)
            self.assertIsNone(status)
        finally:
            os.environ.pop("http_proxy", None)


class StatusLineInstallTests(Base):
    def setUp(self):
        super().setUp()
        self.script = os.path.join(ROOT, "scripts", "statusline.py")

    def test_install_with_statusline_and_uninstall(self):
        self.write_settings(EXISTING)
        rc, out = self.run_tool("install", "--apply", "--with-statusline")
        self.assertEqual(rc, 0, out)
        after = self.load()
        self.assertEqual(after["statusLine"]["type"], "command")
        self.assertEqual(after["statusLine"]["command"], f"/usr/bin/env python3 -I {self.script} --port 53210")
        self.assertTrue(karte_hooks.is_karte_statusline(after["statusLine"]))
        self.assertNotIn(TOKEN, after["statusLine"]["command"], "das Token liest das Skript selbst")
        rc, out = self.run_tool("uninstall", "--apply")
        self.assertEqual(rc, 0, out)
        self.assertEqual(self.load(), EXISTING)

    def test_foreign_statusline_is_never_replaced(self):
        own = dict(EXISTING, statusLine={"type": "command", "command": "~/bin/meine-zeile.sh"})
        self.write_settings(own)
        with self.assertRaises(SystemExit) as e:
            self.run_tool("install", "--apply", "--with-statusline")
        self.assertIn("eigene Statuszeile", str(e.exception))
        self.assertEqual(self.load(), own)
        # Ohne --with-statusline geht die Installation, und die eigene Zeile bleibt (auch beim Entfernen).
        self.assertEqual(self.run_tool("install", "--apply")[0], 0)
        self.assertEqual(self.load()["statusLine"], own["statusLine"])
        self.assertEqual(self.run_tool("uninstall", "--apply")[0], 0)
        self.assertEqual(self.load(), own)

    def test_paths_with_spaces_are_quoted_and_recognized(self):
        entry = karte_hooks.statusline_entry("/Users/x/Mein Projekt/scripts/statusline.py", 53210)
        self.assertEqual(entry["command"], "/usr/bin/env python3 -I '/Users/x/Mein Projekt/scripts/statusline.py' --port 53210")
        self.assertTrue(karte_hooks.is_karte_statusline(entry))
        for cmd in ["python3 /x/scripts/statusline.py --port 1", "/usr/bin/env python3 -I /x/statusline.py --port 1",
                    "/usr/bin/env python3 -I /x/scripts/statusline.py --port 1; rm -rf ~"]:
            self.assertFalse(karte_hooks.is_karte_statusline({"type": "command", "command": cmd}), cmd)

    def test_dry_run_shows_statusline(self):
        self.write_settings(EXISTING)
        rc, out = self.run_tool("install", "--with-statusline")
        self.assertEqual(rc, 0)
        self.assertIn('"statusLine"', out)
        self.assertIn("Trockenlauf", out)


if __name__ == "__main__":
    unittest.main()
