#!/usr/bin/env python3
"""Küche · Anrichten: Brigade (Rolle → Modell + Aufwand) nach Claude Code übertragen.

Die einzige Quelle ist `~/.claude/sous-chef/brigade.json`. Daraus erzeugt das
Skript aus den Vorlagen in `vorlagen/`:

    ~/.claude/agents/commis.md   (nur lesen)
    ~/.claude/agents/koch.md
    ~/.claude/agents/pruefer.md
    ~/.claude/skills/sous-chef/SKILL.md   (model = Chefkoch)
    ~/.claude/skills/brigade/SKILL.md
    ~/.claude/sous-chef/codex.json       (Modell und Aufwand für Codex)

und setzt in `~/.claude/settings.json` NUR `model` (Sous Chef), `advisorModel`
(Berater) und `modelSettings.<Modell-ID>.effortLevel` (Aufwand des Sous Chef).
Alles andere in settings.json bleibt Byte für Byte gleich: Das Skript ersetzt
nur die Werte dieser Schlüssel im Text und prüft danach, dass sich im JSON
nichts anderes geändert hat.

Standard ist eine **Vorschau** (nichts wird geschrieben). Erst mit `--apply`
(und „ja“ oder `--yes`) wird geschrieben, vorher werden alle betroffenen
Dateien nach `~/.claude/sous-chef/sicherungen/<Zeit>/` gesichert.

    anrichten.py zeigen [--json]
    anrichten.py anrichten [--apply] [--yes]
    anrichten.py preset "Sparsam" [--apply] [--yes]
    anrichten.py rolle sous --modell sonnet --aufwand medium [--apply] [--yes]
    anrichten.py speichern "Mein Preset" [--apply] [--yes]
    anrichten.py umbenennen "Alt" "Neu" [--apply] [--yes]
    anrichten.py loeschen "Mein Preset" [--apply] [--yes]

Optionen für Tests: --claude-dir <Ordner> (statt ~/.claude), --brigade <Datei>,
--vorlagen <Ordner>. Läuft mit dem Python 3.9 von macOS (/usr/bin/python3).
"""

import argparse
import copy
import difflib
import fcntl
import json
import os
import re
import shlex
import shutil
import stat
import sys
import tempfile
import time

HIER = os.path.dirname(os.path.abspath(__file__))

ROLLEN = ["berater", "chefkoch", "sous", "koch", "commis", "pruefer", "codex"]
ROLLEN_NAMEN = {
    "berater": "Berater", "chefkoch": "Chefkoch", "sous": "Sous Chef",
    "koch": "Koch", "commis": "Commis", "pruefer": "Prüfer", "codex": "Codex",
}
ROLLEN_AUFGABE = {
    "berater": "advisorModel, wird bei Problemen gefragt",
    "chefkoch": "plant in /sous-chef",
    "sous": "Hauptmodell der Sitzung",
    "koch": "Agent koch, schreibt viel",
    "commis": "Agent commis, liest viel (auch /brigade)",
    "pruefer": "Agent pruefer, prüft die Abnahme",
    "codex": "übernimmt abgegebene Bons",
}
AUFWAENDE = ["low", "medium", "high", "xhigh", "max"]
# settings.json nimmt „max“ nicht an (nur /effort, --effort oder die Umgebungsvariable).
AUFWAENDE_SOUS = ["low", "medium", "high", "xhigh"]
AUFWAENDE_CODEX = ["low", "medium", "high", "xhigh", "max", "ultra"]
CODEX_STANDARD = {"modell": "gpt-6.2-sol", "aufwand": "high"}
CODEX_MODELL_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:/-]*")
# Kurzname → volle ID, nur für den Schlüssel in modelSettings (model selbst bleibt der Kurzname, den Claude Code
# auflöst). Zeigt ein Kurzname in Claude Code einmal auf eine neue Version, hier nachziehen (Stand 2.1.322).
ALIASE = {
    "fable": "claude-fable-5-2",
    "opus": "claude-opus-5-5",
    "sonnet": "claude-sonnet-5-5",
    "haiku": "claude-haiku-5-5",
}
# „aus“ wird als advisorModel "off" geschrieben: Claude Code überspringt den Berater dann („not a valid advisor
# model“). Den Schlüssel zu löschen reicht nicht, dann nimmt Claude Code Opus als Standard-Berater (getestet mit 2.1.322).
BERATER_AUS = "off"
VOLLE_ID = re.compile(r"^claude-[a-z0-9]+(?:-[a-z0-9]+)*(?:\[1m\])?$")
# Reihenfolge der Stärke: ein Berater muss mindestens so stark sein wie das Hauptmodell.
RANG = [("haiku", 1), ("sonnet", 2), ("opus", 3), ("fable", 4), ("mythos", 4)]

MARKER = "# Erzeugt von Küche/Anrichten (ClaudeKarte). Nicht von Hand ändern: Vorlage in kueche/vorlagen anpassen."
MARKER_KENNUNG = "Erzeugt von Küche/Anrichten"
EIGENES = "Eigenes"
MAX_NAME = 40
SICHERUNGEN_BEHALTEN = 30

# (Vorlage, Ziel relativ zu ~/.claude, Rolle für Modell und Aufwand)
ZIELE = [
    ("commis.md", "agents/commis.md", "commis"),
    ("koch.md", "agents/koch.md", "koch"),
    ("pruefer.md", "agents/pruefer.md", "pruefer"),
    ("sous-chef/SKILL.md", "skills/sous-chef/SKILL.md", "chefkoch"),
    ("brigade/SKILL.md", "skills/brigade/SKILL.md", "commis"),
]


class Fehler(Exception):
    """Abbruch mit Meldung; es wurde nichts geschrieben (außer es steht dabei)."""


# ---------------------------------------------------------------- JSON lesen

def _keine_doppelten(paare):
    schluessel = [k for k, _ in paare]
    doppelt = sorted({k for k in schluessel if schluessel.count(k) > 1})
    if doppelt:
        raise ValueError("doppelte Schlüssel: " + ", ".join(doppelt))
    return dict(paare)


def _keine_konstanten(name):
    raise ValueError("ungültiger Wert " + name)


def streng_lesen(text):
    """JSON streng lesen: keine doppelten Schlüssel, kein NaN/Infinity, keine unendlichen Zahlen."""
    daten = json.loads(text, object_pairs_hook=_keine_doppelten, parse_constant=_keine_konstanten)

    def gehen(v):
        if isinstance(v, float) and v in (float("inf"), float("-inf")):
            raise ValueError("Zahl außerhalb des gültigen Bereichs")
        if isinstance(v, dict):
            for x in v.values():
                gehen(x)
        elif isinstance(v, list):
            for x in v:
                gehen(x)
    gehen(daten)
    return daten


def roh_lesen(pfad):
    try:
        with open(pfad, encoding="utf-8") as f:
            return f.read()
    except FileNotFoundError:
        return None


# ------------------------------------------- settings.json im Text ändern

_LEER = " \t\r\n"


def _ueber_leer(s, i):
    while i < len(s) and s[i] in _LEER:
        i += 1
    return i


def _ende_string(s, i):
    i += 1
    while True:
        c = s[i]
        if c == "\\":
            i += 2
            continue
        if c == '"':
            return i + 1
        i += 1


def _ende_wert(s, i):
    c = s[i]
    if c == '"':
        return _ende_string(s, i)
    if c in "{[":
        tiefe = 0
        while True:
            c = s[i]
            if c == '"':
                i = _ende_string(s, i)
                continue
            if c in "{[":
                tiefe += 1
            elif c in "}]":
                tiefe -= 1
                if tiefe == 0:
                    return i + 1
            i += 1
    j = i
    while j < len(s) and s[j] not in ",}]" + _LEER:
        j += 1
    return j


def _mitglieder(s, start):
    """Mitglieder des Objekts, das bei s[start] == '{' beginnt: [(Schlüssel, Schlüssel-Anfang, Wert-Anfang, Wert-Ende)]
    und der Index der schließenden '}'."""
    i = _ueber_leer(s, start + 1)
    aus = []
    if s[i] == "}":
        return aus, i
    while True:
        k_anfang = i
        k_ende = _ende_string(s, i)
        schluessel = json.loads(s[i:k_ende])
        i = _ueber_leer(s, k_ende)
        i = _ueber_leer(s, i + 1)  # ':'
        v_ende = _ende_wert(s, i)
        aus.append((schluessel, k_anfang, i, v_ende))
        i = _ueber_leer(s, v_ende)
        if s[i] == ",":
            i = _ueber_leer(s, i + 1)
            continue
        return aus, i


def _einzug_der_zeile(s, pos):
    """Leerraum vom Zeilenanfang bis pos, oder None, wenn davor schon etwas steht."""
    anfang = s.rfind("\n", 0, pos) + 1
    stueck = s[anfang:pos]
    return stueck if stueck.strip() == "" else None


def _fuehrender_leerraum(s, pos):
    """Einzug der Zeile, in der pos steht (Leerraum am Zeilenanfang)."""
    anfang = s.rfind("\n", 0, pos) + 1
    ende = anfang
    while ende < pos and s[ende] in " \t":
        ende += 1
    return s[anfang:ende]


def _verschachtelt(pfad, wert):
    for k in reversed(pfad):
        wert = {k: wert}
    return wert


def _als_text(wert, einzug, einheit):
    if not isinstance(wert, dict):
        return json.dumps(wert, ensure_ascii=False)
    text = json.dumps(wert, ensure_ascii=False, indent=len(einheit))
    return text.replace("\n", "\n" + einzug)


def _setzen(s, start, pfad, wert):
    mitglieder, zu = _mitglieder(s, start)
    eigener = _fuehrender_leerraum(s, start)
    treffer = [m for m in mitglieder if m[0] == pfad[0]]
    if treffer:
        _, _, v_anfang, v_ende = treffer[-1]
        if len(pfad) > 1 and s[v_anfang] == "{":
            return _setzen(s, v_anfang, pfad[1:], wert)
        ziel = wert if len(pfad) == 1 else _verschachtelt(pfad[1:], wert)
        einzug = _mitglied_einzug(s, mitglieder, eigener)
        return s[:v_anfang] + _als_text(ziel, einzug, _einheit(einzug, eigener)) + s[v_ende:]
    # Neu anlegen, im Stil der Nachbarn.
    ziel = wert if len(pfad) == 1 else _verschachtelt(pfad[1:], wert)
    if not mitglieder:
        einzug = eigener + "  "
        neu = "{\n" + einzug + json.dumps(pfad[0], ensure_ascii=False) + ": " + _als_text(ziel, einzug, "  ") + "\n" + eigener + "}"
        return s[:start] + neu + s[zu + 1:]
    einzug = _mitglied_einzug(s, mitglieder, eigener)
    mehrzeilig = "\n" in s[start:mitglieder[0][1]]
    wert_text = _als_text(ziel, einzug, _einheit(einzug, eigener)) if mehrzeilig else json.dumps(ziel, ensure_ascii=False)
    paar = json.dumps(pfad[0], ensure_ascii=False) + ": " + wert_text
    letztes_ende = mitglieder[-1][3]
    einschub = (",\n" + einzug + paar) if mehrzeilig else (", " + paar)
    return s[:letztes_ende] + einschub + s[letztes_ende:]


def _mitglied_einzug(s, mitglieder, eigener):
    if mitglieder:
        einzug = _einzug_der_zeile(s, mitglieder[0][1])
        if einzug is not None and len(einzug) > len(eigener):
            return einzug
    return eigener + "  "


def _einheit(einzug, eigener):
    unterschied = len(einzug) - len(eigener)
    return einzug[-unterschied:] if unterschied > 0 else "  "


def settings_aendern(roh, aenderungen):
    """Setzt die Werte (Pfad-Tupel → Wert) im Text von settings.json; alles andere bleibt Byte für Byte gleich.

    Gibt (neuer Text, neues JSON) zurück. Wirft Fehler, wenn sich mehr ändern würde als verlangt.
    """
    if roh is None or not roh.strip():
        roh = "{}\n" if roh is None else roh + "{}\n"
    try:
        vorher = streng_lesen(roh)
    except ValueError as e:
        raise Fehler("settings.json ist kein eindeutig lesbares JSON (%s). Nichts geändert." % e)
    if not isinstance(vorher, dict):
        raise Fehler("settings.json enthält kein JSON-Objekt. Nichts geändert.")
    erwartet = copy.deepcopy(vorher)
    text = roh
    for pfad, wert in aenderungen:
        knoten = erwartet
        for k in pfad[:-1]:
            if not isinstance(knoten.get(k), dict):
                knoten[k] = {}
            knoten = knoten[k]
        if pfad[-1] in knoten and knoten[pfad[-1]] == wert and type(knoten[pfad[-1]]) is type(wert):
            continue
        knoten[pfad[-1]] = wert
        start = _ueber_leer(text, 0)
        text = _setzen(text, start, list(pfad), wert)
    try:
        nachher = streng_lesen(text)
    except ValueError as e:
        raise Fehler("Interner Fehler: geänderte settings.json wäre ungültig (%s). Nichts geschrieben." % e)
    if nachher != erwartet:
        raise Fehler("Abbruch: Die Änderung würde fremde Einstellungen berühren. Nichts geschrieben.")
    return text, nachher


# ---------------------------------------------------------------- Brigade

def modell_rang(modell):
    m = modell.lower()
    for name, rang in RANG:
        if m == name or m.startswith("claude-" + name):
            return rang
    return None


def modell_id(modell):
    """Volle Modell-ID für modelSettings (Alias → ID, ohne „[1m]“)."""
    if modell in ALIASE:
        return ALIASE[modell]
    return modell.replace("[1m]", "")


def modell_ok(modell, rolle):
    if not isinstance(modell, str):
        return False
    if rolle == "codex":
        return bool(CODEX_MODELL_ID.fullmatch(modell))
    if rolle == "berater" and modell == BERATER_AUS:
        return True
    return modell in ALIASE or bool(VOLLE_ID.match(modell))


def name_pruefen(name):
    if not isinstance(name, str):
        raise Fehler("Preset-Name muss Text sein.")
    name = name.strip()
    if not name:
        raise Fehler("Preset-Name darf nicht leer sein.")
    if len(name) > MAX_NAME:
        raise Fehler("Preset-Name ist zu lang (höchstens %d Zeichen)." % MAX_NAME)
    if any(ord(c) < 32 or ord(c) == 127 or 0x200B <= ord(c) <= 0x200F or 0x202A <= ord(c) <= 0x202E
           or 0x2066 <= ord(c) <= 0x2069 for c in name):
        raise Fehler("Preset-Name enthält Steuerzeichen.")
    if name.startswith("-"):
        raise Fehler("Preset-Name darf nicht mit „-“ beginnen.")
    if name.casefold() == EIGENES.casefold():
        raise Fehler("„%s“ ist reserviert (so heißt eine Besetzung, die zu keinem Preset passt)." % EIGENES)
    return name


def besetzung_pruefen(rollen, wo):
    if not isinstance(rollen, dict) or sorted(rollen) != sorted(ROLLEN):
        raise Fehler("%s: braucht genau die Rollen %s." % (wo, ", ".join(ROLLEN)))
    for rolle in ROLLEN:
        eintrag = rollen[rolle]
        if not isinstance(eintrag, dict) or sorted(eintrag) != ["aufwand", "modell"]:
            raise Fehler("%s, %s: braucht genau „modell“ und „aufwand“." % (wo, rolle))
        if not modell_ok(eintrag["modell"], rolle):
            if rolle == "codex":
                raise Fehler("%s, Codex: ungültige Modell-ID %r." % (wo, eintrag["modell"]))
            raise Fehler("%s, %s: unbekanntes Modell %r (fable, opus, sonnet, haiku oder volle ID wie claude-opus-5-5%s)."
                         % (wo, rolle, eintrag["modell"], ", beim Berater auch off" if rolle == "berater" else ""))
        erlaubt = {"sous": AUFWAENDE_SOUS, "codex": AUFWAENDE_CODEX}.get(rolle, AUFWAENDE)
        if eintrag["aufwand"] not in erlaubt:
            raise Fehler("%s, %s: Aufwand %r geht nicht (%s)." % (wo, rolle, eintrag["aufwand"], ", ".join(erlaubt)))


def brigade_pruefen(b):
    if not isinstance(b, dict) or b.get("version") != 1:
        raise Fehler("brigade.json: version muss 1 sein.")
    unbekannt = set(b) - {"version", "preset", "rollen", "presets"}
    if unbekannt:
        raise Fehler("brigade.json: unbekannte Felder %s." % ", ".join(sorted(unbekannt)))
    besetzung_pruefen(b.get("rollen"), "brigade.json")
    presets = b.get("presets")
    if not isinstance(presets, list) or not presets:
        raise Fehler("brigade.json: presets muss eine nicht leere Liste sein.")
    gesehen = set()
    for p in presets:
        if not isinstance(p, dict) or sorted(p) != ["fest", "name", "rollen"] or not isinstance(p["fest"], bool):
            raise Fehler("brigade.json: jedes Preset braucht genau name, fest (true/false) und rollen.")
        name = name_pruefen(p["name"])
        if name != p["name"]:
            raise Fehler("brigade.json: Preset-Name %r hat Leerzeichen am Rand." % p["name"])
        if name.casefold() in gesehen:
            raise Fehler("brigade.json: Preset %r gibt es doppelt." % name)
        gesehen.add(name.casefold())
        besetzung_pruefen(p["rollen"], "Preset " + name)
    if b.get("preset") is not None and not isinstance(b.get("preset"), str):
        raise Fehler("brigade.json: preset muss Text oder null sein.")


def aktives_preset(b):
    """Name des ersten Presets mit genau dieser Besetzung, sonst „Eigenes“."""
    for p in b["presets"]:
        if p["rollen"] == b["rollen"]:
            return p["name"]
    return EIGENES


def hinweise(b):
    aus = []
    berater = b["rollen"]["berater"]["modell"]
    sous = b["rollen"]["sous"]["modell"]
    if berater != BERATER_AUS:
        rb, rs = modell_rang(berater), modell_rang(sous)
        if rb is not None and rs is not None and rb < rs:
            aus.append("Berater (%s) ist schwächer als der Sous Chef (%s): Claude Code nutzt ihn dann nicht." % (berater, sous))
    return aus


def preset_finden(b, name):
    for p in b["presets"]:
        if p["name"].casefold() == name.strip().casefold():
            return p
    return None


def brigade_laden(pfad, vorlage):
    roh = roh_lesen(pfad)
    neu = roh is None
    if neu:
        roh = roh_lesen(vorlage)
        if roh is None:
            raise Fehler("Vorlage fehlt: %s" % vorlage)
    try:
        b = streng_lesen(roh)
    except ValueError as e:
        raise Fehler("%s ist kein eindeutig lesbares JSON (%s). Nichts geändert." % (pfad if not neu else vorlage, e))
    # Version 1 hatte ursprünglich sechs Rollen. Nur eine fehlende Codex-Rolle wird ergänzt.
    if isinstance(b, dict):
        presets = b.get("presets")
        eintraege = [b] + (presets if isinstance(presets, list) else [])
        for eintrag in eintraege:
            rollen = eintrag.get("rollen") if isinstance(eintrag, dict) else None
            if isinstance(rollen, dict):
                rollen.setdefault("codex", CODEX_STANDARD.copy())
    brigade_pruefen(b)
    return b, (None if neu else roh)


def brigade_text(b):
    b = dict(b)
    b["preset"] = None if aktives_preset(b) == EIGENES else aktives_preset(b)
    reihe = {"version": b["version"], "preset": b["preset"], "rollen": b["rollen"], "presets": b["presets"]}
    return json.dumps(reihe, ensure_ascii=False, indent=2) + "\n"


# ---------------------------------------------------------------- Erzeugen

def vorlage_fuellen(text, werte):
    for k, v in werte.items():
        text = text.replace("{{" + k + "}}", v)
    rest = re.findall(r"\{\{[A-Z_]+\}\}", text)
    if rest:
        raise Fehler("Vorlage hat ungefüllte Platzhalter: %s" % ", ".join(sorted(set(rest))))
    return text


def sicherer_pfad(p):
    if any(c in p for c in '"`\n\r$'):
        raise Fehler("Pfad enthält Zeichen, die in einer Anleitung nicht sicher sind: %r" % p)
    return p


def dateien_planen(b, claude_dir, vorlagen, brigade_pfad):
    werte_alle = {
        "MARKER": MARKER,
        "ANRICHTEN": sicherer_pfad(os.path.abspath(__file__)),
        "CODEX_ABGEBEN": shlex.quote(os.path.join(HIER, "codex_abgeben.py")),
        "CLAUDE_DIR": shlex.quote(claude_dir),
        "BRIGADE": sicherer_pfad(brigade_pfad),
        "PLAENE": sicherer_pfad(os.path.join(os.path.dirname(brigade_pfad), "plaene")),
    }
    plan = []
    for quelle, ziel, rolle in ZIELE:
        text = roh_lesen(os.path.join(vorlagen, quelle))
        if text is None:
            raise Fehler("Vorlage fehlt: %s" % os.path.join(vorlagen, quelle))
        werte = dict(werte_alle, MODELL=b["rollen"][rolle]["modell"], AUFWAND=b["rollen"][rolle]["aufwand"])
        inhalt = vorlage_fuellen(text, werte)
        pfad = os.path.join(claude_dir, ziel)
        if os.path.islink(pfad):
            raise Fehler("%s ist ein symbolischer Link. Nichts geändert." % pfad)
        alt = roh_lesen(pfad)
        if alt is not None and MARKER_KENNUNG not in alt:
            raise Fehler("%s gibt es schon und wurde nicht von Anrichten erzeugt. Nichts geändert "
                         "(Datei umbenennen oder löschen, dann erneut anrichten)." % pfad)
        plan.append((pfad, alt, inhalt))
    return plan


def settings_aenderungen(b):
    sous = b["rollen"]["sous"]
    return [
        (("model",), sous["modell"]),
        (("advisorModel",), b["rollen"]["berater"]["modell"]),
        (("modelSettings", modell_id(sous["modell"]), "effortLevel"), sous["aufwand"]),
    ]


# ---------------------------------------------------------------- Schreiben

def atomar_schreiben(pfad, text, modus=0o600):
    echt = os.path.realpath(pfad)
    ordner = os.path.dirname(echt)
    os.makedirs(ordner, exist_ok=True)
    if os.path.exists(echt):
        modus = stat.S_IMODE(os.stat(echt).st_mode)
    fd, tmp = tempfile.mkstemp(prefix=".anrichten-", dir=ordner)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, modus)
        os.replace(tmp, echt)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def sicherung_anlegen(basis, dateien, claude_dir):
    """Kopiert (Pfad, Inhalt) nach basis/<Zeit>/<Pfad relativ zu claude_dir>, Ordner 0700, Dateien 0600."""
    os.makedirs(basis, mode=0o700, exist_ok=True)
    os.chmod(basis, 0o700)
    stempel = time.strftime("%Y%m%d-%H%M%S")
    ziel = os.path.join(basis, stempel)
    n = 1
    while os.path.exists(ziel):
        n += 1
        ziel = os.path.join(basis, "%s-%d" % (stempel, n))
    os.makedirs(ziel, mode=0o700)
    for pfad, inhalt in dateien:
        rel = os.path.relpath(pfad, claude_dir)
        if rel.startswith(".."):
            rel = os.path.basename(pfad)
        datei = os.path.join(ziel, rel)
        os.makedirs(os.path.dirname(datei), mode=0o700, exist_ok=True)
        fd = os.open(datei, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(inhalt)
    alle = sorted(d for d in os.listdir(basis) if os.path.isdir(os.path.join(basis, d)))
    for alt in alle[:-SICHERUNGEN_BEHALTEN]:
        shutil.rmtree(os.path.join(basis, alt), ignore_errors=True)
    return ziel


def unterschied(vorher, nachher, name):
    zeilen = difflib.unified_diff((vorher or "").splitlines(keepends=True), nachher.splitlines(keepends=True),
                                  fromfile=name + " (vorher)", tofile=name + " (nachher)", n=1)
    return "".join(zeilen)


# ---------------------------------------------------------------- Ablauf

def tabelle(b):
    zeilen = ["Brigade · %s" % aktives_preset(b), ""]
    for rolle in ROLLEN:
        e = b["rollen"][rolle]
        zeilen.append("  %-10s %-20s %-7s %s" % (ROLLEN_NAMEN[rolle], e["modell"], e["aufwand"], ROLLEN_AUFGABE[rolle]))
    zeilen.append("")
    zeilen.append("Presets: " + ", ".join(p["name"] + ("" if p["fest"] else " (eigen)") for p in b["presets"]))
    for h in hinweise(b):
        zeilen.append("Hinweis: " + h)
    return "\n".join(zeilen)


def ausfuehren(argv=None, stdin=sys.stdin, stdout=sys.stdout):
    claude_standard = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--claude-dir", default=claude_standard)
    parser.add_argument("--brigade", default=None, help="Standard: <claude-dir>/sous-chef/brigade.json")
    parser.add_argument("--vorlagen", default=os.path.join(HIER, "vorlagen"))
    parser.add_argument("--vorlage-brigade", default=os.path.join(HIER, "brigade.json"))
    parser.add_argument("--apply", action="store_true", help="wirklich schreiben (sonst nur Vorschau)")
    parser.add_argument("--yes", action="store_true", help="ohne Rückfrage schreiben (nur mit --apply)")
    parser.add_argument("--json", action="store_true", help="zeigen: als JSON ausgeben")
    unter = parser.add_subparsers(dest="befehl")
    unter.add_parser("zeigen")
    unter.add_parser("anrichten")
    p = unter.add_parser("preset")
    p.add_argument("name")
    p = unter.add_parser("rolle")
    p.add_argument("rolle", choices=ROLLEN)
    p.add_argument("--modell")
    p.add_argument("--aufwand")
    p = unter.add_parser("speichern")
    p.add_argument("name")
    p = unter.add_parser("umbenennen")
    p.add_argument("alt")
    p.add_argument("neu")
    p = unter.add_parser("loeschen")
    p.add_argument("name")
    # Optionen dürfen auch hinter dem Befehl stehen.
    args, rest = parser.parse_known_args(argv)
    if rest:
        args = parser.parse_args(rest, namespace=args)
    befehl = args.befehl or "zeigen"

    claude_dir = os.path.abspath(os.path.expanduser(args.claude_dir))
    brigade_pfad = os.path.abspath(os.path.expanduser(args.brigade or os.path.join(claude_dir, "sous-chef", "brigade.json")))
    sous_chef_dir = os.path.dirname(brigade_pfad)

    def sag(text=""):
        print(text, file=stdout)

    os.makedirs(sous_chef_dir, mode=0o700, exist_ok=True)
    sperre = open(os.path.join(sous_chef_dir, ".sperre"), "w")
    try:
        fcntl.flock(sperre.fileno(), fcntl.LOCK_EX)
        b, brigade_roh = brigade_laden(brigade_pfad, args.vorlage_brigade)

        if befehl == "zeigen":
            if args.json:
                sag(json.dumps({"aktiv": aktives_preset(b), "rollen": b["rollen"],
                                "presets": [{"name": x["name"], "fest": x["fest"]} for x in b["presets"]],
                                "hinweise": hinweise(b), "datei": brigade_pfad}, ensure_ascii=False, indent=2))
            else:
                sag(tabelle(b))
            return 0

        neu = copy.deepcopy(b)
        erzeugen = True
        if befehl == "preset":
            p = preset_finden(neu, args.name)
            if p is None:
                raise Fehler("Preset %r gibt es nicht. Vorhanden: %s" % (args.name, ", ".join(x["name"] for x in neu["presets"])))
            neu["rollen"] = copy.deepcopy(p["rollen"])
        elif befehl == "rolle":
            if args.modell is None and args.aufwand is None:
                raise Fehler("rolle: --modell und/oder --aufwand angeben.")
            if args.modell is not None:
                neu["rollen"][args.rolle]["modell"] = args.modell.strip()
            if args.aufwand is not None:
                neu["rollen"][args.rolle]["aufwand"] = args.aufwand.strip()
        elif befehl == "speichern":
            name = name_pruefen(args.name)
            p = preset_finden(neu, name)
            if p is not None and p["fest"]:
                raise Fehler("„%s“ ist ein festes Preset und kann nicht überschrieben werden." % p["name"])
            if p is not None:
                p["rollen"] = copy.deepcopy(neu["rollen"])
            else:
                neu["presets"].append({"name": name, "fest": False, "rollen": copy.deepcopy(neu["rollen"])})
            erzeugen = False
        elif befehl == "umbenennen":
            p = preset_finden(neu, args.alt)
            if p is None:
                raise Fehler("Preset %r gibt es nicht." % args.alt)
            if p["fest"]:
                raise Fehler("„%s“ ist ein festes Preset und kann nicht umbenannt werden." % p["name"])
            ziel = name_pruefen(args.neu)
            andere = preset_finden(neu, ziel)
            if andere is not None and andere is not p:
                raise Fehler("Ein Preset „%s“ gibt es schon." % andere["name"])
            p["name"] = ziel
            erzeugen = False
        elif befehl == "loeschen":
            p = preset_finden(neu, args.name)
            if p is None:
                raise Fehler("Preset %r gibt es nicht." % args.name)
            if p["fest"]:
                raise Fehler("„%s“ ist ein festes Preset und kann nicht gelöscht werden." % p["name"])
            neu["presets"].remove(p)
            erzeugen = False
        brigade_pruefen(neu)
        # Beim ersten Lauf auch Agents, Skills und Einstellungen anlegen. Ein Codex-Wechsel betrifft nur die Besetzung.
        nur_codex = befehl == "rolle" and args.rolle == "codex"
        erzeugen = not nur_codex and (erzeugen or brigade_roh is None)

        # Was sich ändern würde.
        aenderungen = []  # (Pfad, alter Inhalt oder None, neuer Inhalt, Anzeige)
        neuer_brigade_text = brigade_text(neu)
        if brigade_roh != neuer_brigade_text:
            aenderungen.append((brigade_pfad, brigade_roh, neuer_brigade_text, True))
        codex_pfad = os.path.join(claude_dir, "sous-chef", "codex.json")
        if erzeugen or nur_codex:
            if os.path.islink(codex_pfad):
                raise Fehler("%s ist ein symbolischer Link. Nichts geändert." % codex_pfad)
            codex_alt = roh_lesen(codex_pfad)
            codex_neu = json.dumps(neu["rollen"]["codex"], ensure_ascii=False, indent=2) + "\n"
            if codex_alt != codex_neu:
                aenderungen.append((codex_pfad, codex_alt, codex_neu, True))
        settings_pfad = os.path.join(claude_dir, "settings.json")
        settings_roh = None
        if erzeugen:
            for pfad, alt, inhalt in dateien_planen(neu, claude_dir, args.vorlagen, brigade_pfad):
                if alt != inhalt:
                    aenderungen.append((pfad, alt, inhalt, False))
            settings_roh = roh_lesen(settings_pfad)
            settings_neu, _ = settings_aendern(settings_roh, settings_aenderungen(neu))
            if settings_neu != settings_roh:
                aenderungen.append((settings_pfad, settings_roh, settings_neu, True))

        sag(tabelle(neu))
        sag()
        if not aenderungen:
            sag("Keine Änderung nötig.")
            return 0
        for pfad, alt, inhalt, zeige_diff in aenderungen:
            art = "neu" if alt is None else "geändert"
            sag("%-9s %s" % (art, pfad))
            if zeige_diff and alt is not None:
                sag(unterschied(alt, inhalt, os.path.basename(pfad)).rstrip("\n"))
        if not args.apply:
            sag()
            sag("Vorschau: nichts geschrieben. Zum Ausführen --apply anhängen.")
            return 0
        if not args.yes:
            stdout.write("Diese Dateien schreiben? Vorher wird alles gesichert. [ja/nein] ")
            stdout.flush()
            antwort = (stdin.readline() or "").strip().lower()
            if antwort not in ("ja", "j", "yes", "y"):
                sag("Abgebrochen, nichts geschrieben.")
                return 1
        # Zwischen Vorschau und Schreiben darf sich nichts geändert haben.
        for pfad, alt, _, _ in aenderungen:
            if roh_lesen(pfad) != alt:
                sag("Abbruch: %s wurde inzwischen geändert. Nichts geschrieben; bitte erneut ausführen." % pfad)
                return 2
        zu_sichern = [(p, alt) for p, alt, _, _ in aenderungen if alt is not None]
        if zu_sichern:
            ordner = sicherung_anlegen(os.path.join(sous_chef_dir, "sicherungen"), zu_sichern, claude_dir)
            sag("Sicherung: %s" % ordner)
        # Erst die eigenen Dateien, settings.json zuletzt.
        for pfad, alt, inhalt, _ in sorted(aenderungen, key=lambda a: a[0] == settings_pfad):
            if pfad == settings_pfad and roh_lesen(pfad) != alt:
                sag("Abbruch: settings.json wurde gerade geändert. Sie bleibt, wie sie ist; der Rest ist geschrieben.")
                return 2
            atomar_schreiben(pfad, inhalt, 0o600 if pfad in (settings_pfad, brigade_pfad, codex_pfad) else 0o644)
        sag("Geschrieben: %d Datei(en)." % len(aenderungen))
        if erzeugen:
            sag("Agents, Skills und Berater an/aus gelten sofort. Ein anderes Berater-Modell gilt nach /clear, "
                "der Sous Chef (Hauptmodell) ab der nächsten Sitzung (oder /model).")
        return 0
    finally:
        sperre.close()


def main():
    try:
        return ausfuehren(sys.argv[1:])
    except Fehler as e:
        print("Fehler: %s" % e, file=sys.stderr)
        return 3


if __name__ == "__main__":
    sys.exit(main())
