#!/bin/bash
# Entfernt alle ClaudeKarte-Hooks aus ~/.claude/settings.json; fremde Hooks bleiben.
# Ohne --apply nur Vorschau (Trockenlauf). Mit --apply: Sicherung, Rückfrage, Schreiben.
set -euo pipefail
exec /usr/bin/env python3 -I "$(cd "$(dirname "$0")" && pwd)/settings_tool.py" uninstall "$@"
