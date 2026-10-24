"""Tests der Auswertung von `claude -p --output-format stream-json` im Ende-zu-Ende-Test."""

import json
import os
import shutil
import sys
import unittest
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import e2e  # noqa: E402


def line(obj):
    return json.dumps(obj)


ASK = {"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "AskUserQuestion", "input": {"questions": []}}]}}
DENIED = {"type": "user", "message": {"content": [{"type": "tool_result", "content": "hook error: abgebrochen"}]}}
BASH = {"type": "assistant", "message": {"content": [{"type": "text", "text": "ok"}, {"type": "tool_use", "name": "Bash", "input": {"command": "touch x"}}]}}
RESULT = {"type": "result", "subtype": "success", "stop_reason": "tool_use"}


class ParseStreamTests(unittest.TestCase):
    def test_collects_tool_uses_in_order(self):
        parsed = e2e.parse_stream("\n".join(map(line, [{"type": "system", "subtype": "init"}, ASK, DENIED, BASH, RESULT])))
        self.assertEqual([t[0] for t in parsed["tool_uses"]], ["AskUserQuestion", "Bash"])
        self.assertEqual(parsed["tool_results"], ["hook error: abgebrochen"])
        self.assertEqual(parsed["result"]["subtype"], "success")

    def test_ignores_odd_lines(self):
        text = "\n".join(["kein json", line([1, 2]), line({"type": "system", "message": "nur Text"}),
                          line({"type": "user", "message": {"content": "Text statt Liste"}}), line(ASK)])
        parsed = e2e.parse_stream(text)
        self.assertEqual([t[0] for t in parsed["tool_uses"]], ["AskUserQuestion"])
        self.assertIsNone(parsed["result"])

    def test_tool_uses_after(self):
        uses = [("AskUserQuestion", {}), ("Bash", {"command": "touch x"})]
        self.assertEqual(e2e.tool_uses_after(uses, "AskUserQuestion"), [("Bash", {"command": "touch x"})])
        self.assertEqual(e2e.tool_uses_after(uses[:1], "AskUserQuestion"), [], "nichts danach = Zug beendet")
        self.assertIsNone(e2e.tool_uses_after([], "AskUserQuestion"), "ohne Frage kein Beleg")


class LocalRulesTests(unittest.TestCase):
    def setUp(self):
        self.dir = os.path.join(ROOT, ".work", "tests-py", uuid.uuid4().hex)
        os.makedirs(os.path.join(self.dir, ".claude"))
        self.addCleanup(shutil.rmtree, self.dir, True)

    def write(self, text):
        with open(os.path.join(self.dir, ".claude", "settings.local.json"), "w") as f:
            f.write(text)

    def test_reads_allow_rules(self):
        self.write(json.dumps({"permissions": {"allow": ["Bash(git status:*)", 3], "deny": ["Bash(rm:*)"]}}))
        self.assertEqual(e2e.local_allow_rules(self.dir), ["Bash(git status:*)"])

    def test_missing_or_broken_file_is_empty(self):
        self.assertEqual(e2e.local_allow_rules(self.dir), [])
        self.write("kein json")
        self.assertEqual(e2e.local_allow_rules(self.dir), [])
        self.write(json.dumps({"permissions": {"allow": "Bash"}}))
        self.assertEqual(e2e.local_allow_rules(self.dir), [])


if __name__ == "__main__":
    unittest.main()
