#!/usr/bin/env python3
"""Minimaler MCP-Server (stdio, nur Standardbibliothek) als „Permission-Host" für `claude -p`.

`claude -p` bietet `AskUserQuestion` nur an, wenn ein Permission-Host da ist
(Doku: Agent-SDK-`canUseTool` oder `--permission-prompt-tool`). Dieser Host stellt
das nach, so wie das VS-Code-Panel neben dem Hook läuft. Er antwortet absichtlich
erst nach einer Wartezeit und dann immer mit „deny" – kommt eine Antwort an,
stammt sie also nachweislich vom ClaudeKarte-Hook, nicht vom Host.

Jeder Aufruf wird in die Datei aus `KARTE_HOST_LOG` geschrieben.
"""

import json
import os
import sys
import time

DELAY = float(os.environ.get("KARTE_HOST_DELAY", "60"))
LOG = os.environ.get("KARTE_HOST_LOG")


def log(entry):
    if LOG:
        with open(LOG, "a") as f:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")


def reply(msg_id, result):
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": msg_id, "result": result}) + "\n")
    sys.stdout.flush()


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue
        method, msg_id = msg.get("method"), msg.get("id")
        if msg_id is None:
            continue  # Benachrichtigung
        if method == "initialize":
            version = (msg.get("params") or {}).get("protocolVersion", "2025-06-18")
            reply(msg_id, {"protocolVersion": version, "capabilities": {"tools": {}},
                           "serverInfo": {"name": "karte-host", "version": "0.1.0"}})
        elif method == "tools/list":
            reply(msg_id, {"tools": [{
                "name": "prompt",
                "description": "Test-Permission-Host: lehnt nach einer Wartezeit immer ab.",
                "inputSchema": {"type": "object", "properties": {
                    "tool_name": {"type": "string"}, "input": {"type": "object"}, "tool_use_id": {"type": "string"}},
                    "required": ["tool_name", "input"]},
            }]})
        elif method == "tools/call":
            args = (msg.get("params") or {}).get("arguments") or {}
            log({"called": args.get("tool_name"), "time": time.time()})
            time.sleep(DELAY)
            decision = {"behavior": "deny", "message": "Test-Host lehnt ab"}
            reply(msg_id, {"content": [{"type": "text", "text": json.dumps(decision)}]})
        elif method == "ping":
            reply(msg_id, {})
        else:
            sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": msg_id,
                                         "error": {"code": -32601, "message": "unbekannt"}}) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
