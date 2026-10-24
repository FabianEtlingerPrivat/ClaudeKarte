"""Hook-Einträge von ClaudeKarte für Claude-Code-Settings (nur Standardbibliothek).

Wird vom Ende-zu-Ende-Test (temporäre Settings-Datei) und vom
Installations-Skript benutzt. ClaudeKarte-Einträge erkennt man an der URL
`http://127.0.0.1:<Port>/hook/...`.
"""

import copy
import re
import shlex

DEFAULT_PORT = 53210

# Ereignisse, die nur den Status melden (sofortige leere Antwort).
STATUS_EVENTS_WITH_MATCHER = ["PostToolUse"]
# v3: TaskCreated/TaskCompleted für die Aufgabenliste im Menü.
STATUS_EVENTS = ["Notification", "Stop", "SessionStart", "SessionEnd", "UserPromptSubmit", "TaskCreated", "TaskCompleted"]


def base_url(port):
    return f"http://127.0.0.1:{int(port)}/hook/"


def _hook(port, token, path, timeout):
    return {"type": "http", "url": f"{base_url(port)}{path}?t={token}", "timeout": timeout}


def karte_hooks(port, token):
    """Alle Hook-Gruppen von ClaudeKarte als dict {Ereignis: [Gruppe, ...]}."""
    status = lambda: _hook(port, token, "status", 5)
    hooks = {
        "PermissionRequest": [
            {"matcher": "*", "hooks": [_hook(port, token, "permission", 590)]},
        ],
        "PreToolUse": [
            {"matcher": "AskUserQuestion", "hooks": [_hook(port, token, "ask", 590)]},
            {"matcher": "*", "hooks": [status()]},
        ],
    }
    for event in STATUS_EVENTS_WITH_MATCHER:
        hooks[event] = [{"matcher": "*", "hooks": [status()]}]
    for event in STATUS_EVENTS:
        hooks[event] = [{"hooks": [status()]}]
    return hooks


# Genau die URLs, die ClaudeKarte selbst einträgt (Port, Weg und 64-stelliges Hex-Token).
_KARTE_URL = re.compile(r"^http://127\.0\.0\.1:(\d{1,5})/hook/(permission|ask|status)\?t=[0-9a-f]{64}$")


def is_karte_hook(hook, port=DEFAULT_PORT):
    """True nur für Hooks, die genau wie ClaudeKarte-Einträge aussehen (fremde HTTP-Hooks nie)."""
    if not isinstance(hook, dict) or hook.get("type") != "http":
        return False
    url = hook.get("url")
    if not isinstance(url, str):
        return False
    m = _KARTE_URL.match(url)
    return bool(m) and (port is None or int(m.group(1)) == int(port))


def remove_karte(settings, port=DEFAULT_PORT):
    """Entfernt alle ClaudeKarte-Hooks; fremde Hooks bleiben unverändert."""
    result = copy.deepcopy(settings)
    hooks = result.get("hooks")
    if not isinstance(hooks, dict):
        return result
    for event in list(hooks.keys()):
        groups = hooks[event]
        if not isinstance(groups, list):
            continue
        new_groups = []
        for group in groups:
            if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
                new_groups.append(group)
                continue
            kept = [h for h in group["hooks"] if not is_karte_hook(h, port)]
            if len(kept) == len(group["hooks"]):
                new_groups.append(group)
            elif kept:
                g = dict(group)
                g["hooks"] = kept
                new_groups.append(g)
        if new_groups:
            hooks[event] = new_groups
        else:
            del hooks[event]
    if not hooks:
        del result["hooks"]
    return result


def add_karte(settings, port, token):
    """Fügt die ClaudeKarte-Hooks hinzu (vorher vorhandene ClaudeKarte-Einträge werden ersetzt)."""
    result = remove_karte(settings, port)
    hooks = result.setdefault("hooks", {})
    for event, groups in karte_hooks(port, token).items():
        hooks.setdefault(event, [])
        hooks[event].extend(groups)
    return result


# --- Mod karte-send ---------------------------------------------------------

MOD_NAME = "karte-send"
PLUGIN_DIRS_VAR = "CLAUDE_CODE_PLUGIN_DIRS"


def _is_mod_dir(path, mod_dir=None):
    path = path.rstrip("/")
    return (mod_dir is not None and path == mod_dir.rstrip("/")) or path.endswith("/mod/" + MOD_NAME)


def add_mod(settings, mod_dir, port, token):
    """Lädt den Mod dauerhaft (env CLAUDE_CODE_PLUGIN_DIRS) und setzt seine Optionen (pluginConfigs)."""
    result = remove_mod(settings, mod_dir)
    env = result.setdefault("env", {})
    dirs = [d for d in str(env.get(PLUGIN_DIRS_VAR, "")).split(":") if d]
    dirs.append(mod_dir)
    env[PLUGIN_DIRS_VAR] = ":".join(dirs)
    result.setdefault("pluginConfigs", {})[MOD_NAME] = {"options": {"port": int(port), "token": token}}
    return result


# --- Statuszeile (v3) ---------------------------------------------------------

STATUSLINE_RE = re.compile(r"^/usr/bin/env python3 -I (?:'[^']*/scripts/statusline\.py'|[^\s']*/scripts/statusline\.py) --port \d{1,5}$")


def statusline_entry(script_path, port):
    return {"type": "command", "command": f"/usr/bin/env python3 -I {shlex.quote(script_path)} --port {int(port)}", "padding": 0}


def is_karte_statusline(entry):
    """True nur für die Statuszeile, die ClaudeKarte selbst einträgt."""
    return (isinstance(entry, dict) and entry.get("type") == "command" and isinstance(entry.get("command"), str)
            and bool(STATUSLINE_RE.match(entry["command"])))


class ForeignStatusLine(ValueError):
    """Es gibt schon eine eigene Statuszeile; die wird nie ersetzt."""


def add_statusline(settings, script_path, port):
    result = copy.deepcopy(settings)
    current = result.get("statusLine")
    if current is not None and not is_karte_statusline(current):
        raise ForeignStatusLine("statusLine ist schon belegt")
    result["statusLine"] = statusline_entry(script_path, port)
    return result


def remove_statusline(settings):
    """Entfernt nur die eigene Statuszeile; eine fremde bleibt."""
    result = copy.deepcopy(settings)
    if is_karte_statusline(result.get("statusLine")):
        del result["statusLine"]
    return result


def remove_mod(settings, mod_dir=None):
    """Entfernt nur die Einträge des Mods; andere Plugin-Ordner und Optionen bleiben."""
    result = copy.deepcopy(settings)
    env = result.get("env")
    if isinstance(env, dict) and isinstance(env.get(PLUGIN_DIRS_VAR), str):
        dirs = [d for d in env[PLUGIN_DIRS_VAR].split(":") if d and not _is_mod_dir(d, mod_dir)]
        if dirs:
            env[PLUGIN_DIRS_VAR] = ":".join(dirs)
        else:
            del env[PLUGIN_DIRS_VAR]
        if not env:
            del result["env"]
    configs = result.get("pluginConfigs")
    if isinstance(configs, dict) and MOD_NAME in configs:
        del configs[MOD_NAME]
        if not configs:
            del result["pluginConfigs"]
    return result
