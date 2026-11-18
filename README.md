# ClaudeKarte

Eine kleine Mac-App, die direkt unter der Notch eine schwarze Karte zeigt, sobald Claude Code etwas von dir braucht. Sie läuft neben Alcove, ersetzt es nicht und verändert es nicht.

| Freigabe | Frage | Gefährlicher Befehl | Fertig |
| --- | --- | --- | --- |
| ![Freigabe](docs/screenshots/01-freigabe.png) | ![Frage](docs/screenshots/02-frage.png) | ![Gefahr](docs/screenshots/04-gefahr.png) | ![Fertig](docs/screenshots/05-fertig.png) |

| Freigabe mit Tastatur | Frage mit Tastatur | Blättern | Menüleiste |
| --- | --- | --- | --- |
| ![Stoppen](docs/screenshots/11-freigabe-stoppen.png) | ![Abbrechen](docs/screenshots/10-frage-abbrechen.png) | ![Blättern](docs/screenshots/12-blaettern.png) | ![Menüleiste](docs/screenshots/13-menueleiste.png) |

| Menüleiste: der Hawara je Zustand, hell und dunkel ([mehr](#menüleiste)) |
| --- |
| ![Hawara](docs/screenshots/14-hawara-zustaende.png) |

| App-Icons A–D ([mehr](#app-icon)) |
| --- |
| ![App-Icons](docs/screenshots/15-app-icons.png) |

Was die Karte kann:

1. **Befehle freigeben:** *Erlauben*, *Ablehnen* oder *Im Terminal* (dann fragt Claude Code wie gewohnt selbst).
2. **Fragen beantworten:** Claudes Auswahlfragen (`AskUserQuestion`) per Klick, mit Mehrfachauswahl und eigenem Text.
3. **Status und „Fertig“-Karte:** Der Hawara in der Menüleiste zeigt, ob Claude arbeitet, wartet oder fertig ist (siehe [Menüleiste](#menüleiste)). Nach jeder fertigen Antwort erscheint eine Karte mit der Antwort in Kurzform. Die Übersicht aller Sitzungen öffnest du über das Menü *Sitzungen unter der Notch zeigen*.
4. **Antworten schreiben:** In der „Fertig“-Karte eine Antwort tippen; der Mod `karte-send` reicht sie in die laufende Sitzung ein.
5. **Abbrechen und Stoppen (v2):** Eine Frage lässt sich *abbrechen* wie mit Esc in Claude Code: Die Frage wird abgelehnt, und Claude hält an. Bei Freigaben lehnt *Stoppen* ab und hält Claude ebenfalls an.
6. **Mehrere Karten (v2):** Mit „‹ 1 von 3 ›“ blätterst du zwischen offenen Karten, jede mit ihrem Projekt. Neben dem Menüleisten-Symbol steht die Zahl offener Karten, orange, solange etwas wartet. Das Menü zeigt je Sitzung Status und offene Karten. Ein Klick holt eine Karte nach vorn.
7. **Tastatur wie in Claude Code (v2):** ⌃⌥Leertaste holt den Fokus auf die Karte (siehe unten).

Neu in v3 (Branch `v3`, auf dem Mac noch zu bauen und zu prüfen, siehe [ABNAHME-V3.md](ABNAHME-V3.md)):

8. **Tippen bleibt in deiner App:** Die Karte gibt den Tastatur-Fokus sofort ab, sobald du woanders klickst, eine andere App aktiv wird oder 20 s keine Taste auf der Karte ankam (siehe [Tastatur](#tastatur)).
9. **Bildschirm an Claude:** Menü → *Bildschirm an Claude schicken* fotografiert den Bildschirm mit der Notch (ohne die Karte) und schickt den Pfad über den Mod in die zuletzt aktive Sitzung; Claude öffnet das Bild mit dem Read-Werkzeug. Ohne Mod kommen Bild und Pfad in die Zwischenablage.
10. **Plan-Karte:** `ExitPlanMode` erscheint als „Plan von Claude“ mit formatiertem Markdown. *Umsetzen* erlaubt, *Überarbeiten …* schickt dein Feedback zurück, und Claude bleibt im Plan-Modus.
11. **Immer erlauben (Projekt):** Schlägt Claude Code selbst eine Regel für `.claude/settings.local.json` vor, zeigt die Karte sie wörtlich (z. B. `Bash(git status:*)`) und übernimmt sie per 1,2 s Halten.
12. **Zurückspringen:** Klick auf den Projektnamen (Karte) oder die Sitzung (Menü) holt den richtigen Terminal-Tab bzw. das VS-Code-Fenster nach vorn.
13. **Mehr im Menü:** was das Werkzeug gerade tut („liest CLAUDE.md“), Git-Branch, Aufgabenliste als Balken, Nutzungslimits (5 Std. und Woche, über die Statuszeile), „Heute“ und „Letzte 30 Tage“ (Tokens und geschätzte Kosten).
14. **Nicht stören:** 1 Stunde, bis morgen 7:00, automatisch während einer Präsentation im Vollbild. Karten klappen dann nicht auf, der Hawara zeigt sie trotzdem. Ist das Fenster der Sitzung schon vorn, kommt keine Fertig-Karte.
15. **Erinnerung ohne Ton:** Wartet eine Karte 2 min, leuchtet ihr Rand kurz orange, und der Hawara winkt doppelt so schnell.

16. **OpenBot ausgeblendet:** Sitzungen mit Arbeitsordner unter `~/OpenBot/` (die Agenten von OpenBot laden die globalen Hooks mit) bekommen weder Karte noch Status. Bei Freigaben und Fragen antwortet die App leer, OpenBot entscheidet wie sonst selbst (`IgnoredProjects` in KarteCore).

## Tastatur

Tasten landen **nur** auf der Karte, wenn du sie mit **⌃⌥Leertaste** holst (oder in ein Textfeld der Karte klickst). Dann bekommt die Karte einen blauen Leuchtrand. Die App, mit der du gerade arbeitest, bleibt vorn. Ohne das Kürzel bleibt dein Tippen im Terminal, ein Klick auf einen Knopf der Karte holt keinen Tastatur-Fokus. Sobald keine Karte mehr offen ist, gibt die Karte den Fokus ab, und die Tastatur gehört wieder dem Terminal. Sind noch Karten offen, bleibt der Fokus. Nochmals ⌃⌥Leertaste gibt ihn sofort ab.

| Karte | Tasten |
| --- | --- |
| Freigabe | ↑↓ wählt *Erlauben / Ablehnen / Stoppen / Im Terminal* (ohne Umlauf), Enter bestätigt. Vorauswahl ist **Ablehnen**. Bei gefährlichen, langen oder gekürzten Befehlen erlaubt erst das **Loslassen von Enter nach mindestens 1,2 s Halten** (der Balken füllt sich, dann loslassen). Esc = Stoppen. |
| Frage | ↑↓ wählt die Zeile, **1–4** wählt direkt (Einfachauswahl sendet sofort, Mehrfachauswahl schaltet um), Leertaste schaltet bei Mehrfachauswahl um, Enter sendet. Die letzte Zeile „Eigene Antwort …“ öffnet mit Enter das Textfeld: Enter sendet, Esc verlässt das Feld. Esc = Abbrechen. |
| Immer erlauben (v3) | Bietet die Karte *Immer erlauben (Projekt)* an, steht die Zeile zwischen *Erlauben* und *Ablehnen*. Sie erlaubt **immer nur per Halten** (1,2 s), auch bei harmlosen Befehlen, weil die Regel dauerhaft gilt. ↓ läuft nie dorthin um. |
| Plan (v3) | ↑↓ wählt *Umsetzen / Überarbeiten / Stoppen / Im Terminal*, Vorauswahl ist **Überarbeiten**. Enter darauf öffnet das Feld „Was soll Claude ändern?“ (Enter schickt, Esc verlässt das Feld). *Umsetzen* per Tastatur nur mit 1,2 s Halten. Esc = Stoppen. |
| alle | ← → blättert zwischen offenen Karten. |

Wiederholte Tasten (gedrückt gehalten) bestätigen nie. Nach jedem Kartenwechsel und nach dem Wechsel zur nächsten Frage sind Enter, Leertaste, Ziffern und Esc 0,5 s gesperrt, genau wie Klicks. Die Fußzeile der Karte zeigt die Tasten an.

**Fokus abgeben (v3):** Die Karte gibt den Fokus sofort ab, wenn du irgendwo außerhalb klickst (globaler Maus-Monitor, nur solange die Karte den Fokus hat, ohne Bedienungshilfen-Recht), wenn eine andere App aktiv wird oder wenn 20 s keine Taste auf der Karte ankam. Danach aktiviert sie die App vorn gezielt wieder, damit deren Fenster wirklich die Tasten bekommt. Ein Textfeld der Karte nimmt den Fokus beim Öffnen nur, wenn die Karte ihn schon über das Kürzel hat. Die Regel steht als `FocusPolicy` in KarteCore; mit `--debug-focus` schreibt die App jedes Fokus-Ereignis nach stderr.

Das Kürzel nutzt Carbon `RegisterEventHotKey` und braucht kein Bedienungshilfen-Recht. macOS meldet der App nur genau dieses Kürzel, keine anderen Tasten. Ändern lässt es sich in der Datei `~/.claudekarte/hotkey`, z. B. `ctrl+cmd+k`. Mit `off` ist es aus. Erlaubt sind Leertaste, Buchstaben und Ziffern mit mindestens ⌃ oder ⌘. Die App liest die Datei beim Start. Das Menü zeigt, ob das Kürzel aktiv ist.

## Menüleiste

In der Menüleiste steht der Claude-Code-Hawara, eine kleine Pixel-Figur (Vorlage: `design/hawara/`). Er ist schwarz oder weiß wie die anderen Symbole der Menüleiste und passt sich hell und dunkel an. Nur wenn eine Frage oder Freigabe wartet, wird er orange und winkt mit einer Karte.

| Zustand | Wann | Was er tut |
| --- | --- | --- |
| Ruhe | Keine Sitzung arbeitet, nichts wartet. | Steht still und blinzelt alle 3,6 s. |
| Arbeitet | Mindestens eine Sitzung arbeitet. | Tippt abwechselnd mit den Armen, trippelt und schaut nach unten. |
| Frage / Freigabe | Eine Karte ist offen oder eine Sitzung wartet auf dich. | Wird orange (#D97757) und winkt mit einer weißen Karte mit orangem „!“. Daneben steht in Orange die Zahl offener Karten. |
| Fertig | Nach jedem Stop, etwa 3 s lang. | Hüpft, reißt die Arme hoch, Augen als ^ ^. Danach Ruhe. |
| Fehler | Der lokale Server läuft nicht (z. B. Port belegt). | Augen als x x, die Arme hängen, keine Bewegung. |
| Schläft | Seit fünf Minuten kam kein Hook an, keine Sitzung arbeitet und nichts wartet auf dich. | Steht mit waagerecht geschlossenen Augen still. Rechts neben dem Kopf steigen orange Z auf. Jedes wächst, schrumpft und verschwindet kurz. Der nächste Hook weckt den Hawara. |

Fragen, Fehler und Arbeit haben in dieser Reihenfolge Vorrang vor „fertig“, „bereit“ und „schläft“. Nach Ablauf der Ruhefrist steht „schläft“ im Menükopf, auch ohne offene Sitzung. Die Figur wird in doppelter Auflösung ohne Kantenglättung gezeichnet. Ein Rasterpixel misst in jedem Zustand 1,5 pt, und das Symbol ist jeweils 17,5 pt hoch. Im Schlaf ist es 34 pt breit. Drei Z durchlaufen versetzt die Größen 3×3, 4×4 und 5×5, wobei je zwei mit Abstand sichtbar sind. Neun Bilder à 400 ms ergeben eine Schleife von 3,6 s. Die App zeichnet nur, wenn sich das Bild ändert, in Ruhe also nur zum Blinzeln. Im Leerlauf braucht sie etwa 0,2 % CPU, während der Animation etwa 1,3 % (Messung: `scripts/cpu.py`, Belege in [ABNAHME-HAWARA.md](ABNAHME-HAWARA.md)). Ist in den Bedienungshilfen *Bewegung reduzieren* an, steht auch die Schlafanimation still.

### App-Icon

Es gibt vier App-Icons (`Resources/AppIcon-A…D.icns`, erzeugt mit `scripts/app-icons.sh` aus `design/hawara/AppIcons.dc.html`): **A** Orange auf Schwarz (Standard), **B** Weiß auf Orange, **C** Mit Karte, **D** Unter der Notch. Gewählt wird beim Bauen:

```bash
ICON=C scripts/build.sh
```

Das Menü zeigt unter *App-Icon* (nur mit ⌥ beim Öffnen) alle vier und welches gilt. Umschalten aus der laufenden App geht nicht: `NSWorkspace.setIcon` legt Dateien ins Bundle und bricht damit die Signatur (`codesign --verify` schlägt fehl, geprüft mit `scripts/icon-check.sh`).

### Sitzungen und Testmodus

Im Menü stehen nur Sitzungen, die arbeiten, auf dich warten oder seit höchstens 30 Minuten fertig sind (die Leerlauf-Meldung `idle_prompt` etwa 60 s nach dem letzten Zug zählt dafür nicht als Warten) (dazu jede Sitzung mit offener Karte). Sitzungen im Zustand „bereit“ stehen nicht da. „+ N weitere Sitzungen“ zählt nur sichtbare. *Demo* und *App-Icon* erscheinen nur, wenn beim Öffnen des Menüs ⌥ gedrückt ist.

### Küche (Sous Chef)

Im Untermenü *Küche · <Preset>* wählst du die Besetzung für **Berater** (`advisorModel`), **Chefkoch** (plant in `/sous-chef`), **Sous Chef** (Hauptmodell), **Koch**, **Commis**, **Prüfer** (Agents) und **Codex** (übernimmt abgegebene Bons). Die festen Presets heißen Ausgewogen, Sparsam und Volle Power. Eigene Presets kannst du speichern, umbenennen und löschen. Weicht die Besetzung von allen Presets ab, steht dort „Eigenes“. Die Zeile *Diese Woche* zeigt den Kostenanteil je Modell seit Montag.

Die Besetzung steht in `~/.claude/sous-chef/brigade.json`. Beim Umstellen ruft die App `kueche/anrichten.py` aus dem Bundle auf. Das Skript erzeugt `~/.claude/agents/{commis,koch,pruefer}.md` und die Skills `sous-chef` und `brigade` aus `kueche/vorlagen/`. In `~/.claude/settings.json` setzt es nur `model`, `advisorModel` und `modelSettings.<Modell>.effortLevel`. Beim Anrichten sichert es die bisherigen Fassungen geänderter Dateien unter `~/.claude/sous-chef/sicherungen/`.

```bash
python3 kueche/anrichten.py zeigen                  # Besetzung
python3 kueche/anrichten.py preset Sparsam          # Vorschau, schreibt nichts
python3 kueche/anrichten.py preset Sparsam --apply  # sichern, nachfragen, schreiben
```

Agents, Skills und Berater an/aus gelten sofort. Ein anderes Berater-Modell gilt nach `/clear`, das Hauptmodell ab der nächsten Sitzung.

#### Bons an Codex abgeben

Alle drei festen Presets und ältere Brigaden verwenden für Codex `gpt-6.2-sol` mit Aufwand `high` als Standard. Im Codex-Untermenü kannst du auch das oben in `~/.codex/config.toml` hinterlegte Modell auswählen oder eine Modell-ID frei eingeben. Ist `CODEX_HOME` gesetzt, liest das Menü die Datei dort. Die Aufwände sind `low`, `medium`, `high` und `ultra`. Anrichten schreibt diese Besetzung nach `~/.claude/sous-chef/codex.json`. Beim Umstellen allein der Codex-Rolle werden `brigade.json` und `codex.json` aktualisiert.

Aktualisiere die Skills einmal mit `python3 kueche/anrichten.py anrichten --apply`. Der Sous Chef gibt Bons der Station `codex` nach „los“ per Codex-CLI ab. Der Prüfer prüft danach die Abnahme im Projekt. Für einen echten Lauf muss `codex` im PATH der Claude-Code-Sitzung verfügbar und angemeldet sein. Das Skript nutzt `workspace-write` im gewählten Projektordner. Du kannst es auch direkt aufrufen.

```bash
kueche/codex_abgeben.py --trocken
kueche/codex_abgeben.py --projekt "$PWD" bon.md
kueche/codex_abgeben.py --projekt "$PWD" < bon.md
```

Ohne `codex.json` gilt die Standardbesetzung. Die Abgabe meldet Ergebnis, Exit-Code bei Fehlern und den Pfad zum Log mit Standardausgabe und Fehlerausgabe. Klick auf *Letzter Codex-Lauf* öffnet das neueste abgeschlossene Log unter `~/.claude/sous-chef/codex-laeufe/`. Wenn du eine Codex-Änderung zurücknehmen willst, kopiere die gesicherten Fassungen von `sous-chef/brigade.json` und `sous-chef/codex.json` aus demselben Sicherungsordner zurück. War eine Datei bei diesem Lauf neu, kannst du sie beim Zurücksetzen entfernen.

Die Checkliste für Menü und Live-Abgabe steht in [HANDTEST-KUECHE.md](HANDTEST-KUECHE.md).

## Kostet das Tokens?

Nein, die App selbst nicht. Claude Code schickt die Hook-Daten als normalen HTTP-Aufruf an `127.0.0.1`, also an deinen eigenen Mac, und dabei wird kein Modell gefragt. Es gibt keine `prompt`- oder `agent`-Hooks und keinen zusätzlichen Text in Claudes Kontext. Eine Antwort, die du über die Karte schickst, kostet so viel wie eine selbst getippte Nachricht. Das „Token“ in der Hook-URL ist ein zufälliges Passwort für den lokalen Server, kein API-Token.

## So funktioniert es

```
Claude Code ──HTTP-POST 127.0.0.1:53210/hook/<weg>?t=<Token>──▶ ClaudeKarte.app (Menüleiste, kein Dock-Symbol)
                                                                  │ lokaler Server (Network.framework)
                                                                  │ Zustand: Sitzungen, Warteschlange
                                                                  │ SwiftUI-Karte in einem NSPanel unter der Notch
Claude Code ◀──────────── JSON-Antwort (allow / deny / Antworten / leer) ┘
Mod karte-send ──GET /mod/next?session=<id>──▶ App ──▶ $.prompt.submit({ text, asUser: true })
```

| Weg | Hook | Antwort der App |
| --- | --- | --- |
| `/hook/permission` | `PermissionRequest` (Timeout 590 s) | wartet auf den Klick, dann `decision.behavior` = `allow` oder `deny`; *Stoppen*: `deny` mit `"interrupt": true` |
| `/hook/ask` | `PreToolUse` mit Matcher `AskUserQuestion` (590 s) | wartet auf die Auswahl, dann `permissionDecision: "allow"` mit `updatedInput` (`questions` unverändert plus `answers`); *Abbrechen*: `"continue": false` mit `permissionDecision: "deny"` |
| `/hook/status` | `PreToolUse`, `PostToolUse`, `Notification`, `Stop`, `SessionStart`, `SessionEnd`, `UserPromptSubmit`, seit v3 `TaskCreated`, `TaskCompleted` (5 s) | sofort leere 2xx-Antwort |
| `/mod/next` | Mod `karte-send` (Anmeldung per HMAC, ohne Token) | signierte Nachricht `{"text": …, "sig": …}` oder nach höchstens 25 s `204` |
| `/statusline` (v3) | `scripts/statusline.py` (Statuszeile, schickt nur `rate_limits`) | sofort leere 2xx-Antwort |

Neue Antworten in v3: *Immer erlauben* ist `allow` mit `updatedPermissions` = die von Claude Code vorgeschlagene Regel, unverändert; *Überarbeiten* bei der Plan-Karte ist `deny` mit deinem Feedback als `message` (ohne `interrupt`, Claude bleibt im Plan-Modus):

```json
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow","updatedPermissions":[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"git status:*"}],"behavior":"allow","destination":"localSettings"}]}}}
```

Die beiden neuen Antworten (laut [Hook-Doku](https://code.claude.com/docs/en/hooks): `continue: false` beendet die Verarbeitung auch bei PreToolUse; `interrupt` gilt nur für `deny` und hält Claude an):

```json
{"continue":false,"stopReason":"Frage in ClaudeKarte abgebrochen.","hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Der Nutzer hat die Frage abgebrochen."}}
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Abgelehnt in ClaudeKarte. Der Nutzer hat Claude angehalten.","interrupt":true}}}
```

Die Hooks in `settings.json` bleiben dafür gleich, v2 braucht keine Änderung daran. v3 trägt mit `scripts/install.sh --apply` zusätzlich `TaskCreated` und `TaskCompleted` ein (für die Aufgabenliste), wieder mit Vorschau und Sicherung.

**Fail-open:** Wenn die App nicht läuft, abstürzt oder du 9 Minuten nicht antwortest, verhält sich Claude Code normal (seine eigene Abfrage bzw. bei `claude -p` die übliche Ablehnung). Ohne deinen Klick gibt es nie eine Freigabe. Entscheidest du anderswo (Terminal, VS-Code-Panel), verschwindet die Karte, sobald Claude Code auflegt, das Werkzeug läuft (`PostToolUse`) oder die Sitzung weitergeht (`Stop`, `UserPromptSubmit`).

## Bauen und testen

Voraussetzungen: Xcode 27.1 (einmalig `sudo xcodebuild -license accept` und `sudo xcodebuild -runFirstLaunch`). Fremdbibliotheken gibt es keine.

```bash
scripts/build.sh                                   # baut build/ClaudeKarte.app (xcodebuild, sonst swift build), ad hoc signiert
xcodebuild test -scheme ClaudeKarte-Package -destination 'platform=macOS'   # Unit-Tests (Swift Testing)
python3 -m unittest discover -s Tests/scripts      # Tests der Installations-Skripte und von Anrichten
claude plugin validate mod/karte-send && claude plugin test mod/karte-send
scripts/screenshots.sh                             # Screenshots aller Demo-Zustände nach docs/screenshots
scripts/e2e.py                                     # Ende-zu-Ende mit echtem claude -p (kostet Kontingent)
swift test                                         # dieselben Unit-Tests ohne Xcode-Projekt
scripts/app-icons.sh                               # App-Icons A–D neu erzeugen (Resources/AppIcon-*.icns)
scripts/icon-check.sh                              # Icons, ICON=A…D-Builds und Signatur prüfen
scripts/cpu.py                                     # CPU je Zustand des Hawara (je 60 s)
scripts/abnahme.sh                                 # alle Belege nach docs/belege/hawara-*.txt
```

Der Ende-zu-Ende-Test startet die App mit eigenem Port und eigenem Datenordner (`.work/e2e`), schreibt eine temporäre Settings-Datei und lässt einen Testclient die Karte über die Test-Schnittstelle beantworten. Diese Schnittstelle ist nur mit `--test-api` aktiv. Eigene `~/.claude`-Einstellungen werden dabei nicht geladen (`--setting-sources project`).

Die Test-Schnittstelle kennt die Aktionen `allow`, `deny`, `terminal`, `answer`, `reply`, seit v2 `cancel`, `stop`, `select` und `key`, seit v3 `allow-always`, `plan-approve` und `plan-feedback` (mit `text`). `key` (z. B. `{"action":"key","key":"down"}`) läuft durch dieselbe Tastatur-Logik wie die echte Tastatur, mit Sperre und Halten.

Startargumente der App:
- `--port <n>` (oder `CLAUDEKARTE_PORT`)
- `CLAUDEKARTE_HOME=<Ordner>` statt `~/.claudekarte`
- `--demo <freigabe|frage|frage-text|gefahr|fertig|warteschlange|sitzungen|lang|breit|frage-abbrechen|freigabe-stoppen|blaettern|bildschirm|immer-erlauben|plan>`
- `--screenshots <Ordner>`
- `--no-hotkey`: kein globales Kürzel (Tests und Screenshots nehmen es dir so nicht weg)
- `--reduce-motion`: Hawara ohne Animation wie bei *Bewegung reduzieren*, ohne die Systemeinstellung zu ändern
- `--debug-focus`: Fokus-Ereignisse mit Key-Window und App vorn nach stderr (Handtest „Tippen in anderen Apps“)
- `--focus-status`: „Nicht stören“ auch während eines macOS-Fokus (braucht das Recht „Fokus-Status“, siehe Bekannte Grenzen)
- `--test-api` (nur für Tests)

Screenshots: `scripts/screenshots.sh` legt die v1/v2-Demos als 01–12 ab, Menüleiste, Hawara und Icons als 13–15 und die v3-Demos ab 20 (`20-bildschirm`, `21-immer-erlauben`, `22-plan`). Die v3-Bilder fehlen noch, weil v3 nicht auf einem Mac gebaut wurde.

## Installation (erst nach deinem Ok)

Nichts davon passiert automatisch:

1. `scripts/build.sh`, dann `build/ClaudeKarte.app` selbst nach `/Applications` kopieren.
2. Die App einmal starten. Sie legt `~/.claudekarte/hook-token` an (Ordner 0700, Datei 0600).
3. Die Hooks eintragen:
   ```bash
   scripts/install.sh            # Vorschau, schreibt nichts
   scripts/install.sh --apply    # Sicherung anlegen, nachfragen, eintragen
   ```
   Das Skript fügt nur ClaudeKarte-Einträge hinzu. Deine bestehenden Hooks (z. B. dein `SessionEnd`-Hook) bleiben unberührt; das prüft das Skript vor dem Schreiben. Die Datei bekommt danach die Rechte 0600, weil sie das Token enthält.
4. Optional ein Anmeldeobjekt: Systemeinstellungen → Allgemein → Anmeldeobjekte → ClaudeKarte.
5. Optional der Mod für „Antworten schreiben“: `scripts/install.sh --apply --with-mod`. Das trägt den Mod-Ordner in `env.CLAUDE_CODE_PLUGIN_DIRS` und das Token in `pluginConfigs.karte-send` ein, wieder mit Vorschau und Sicherung. Einzelheiten stehen in [mod/karte-send/README.md](mod/karte-send/README.md). Im Plan hieß der Mod „claude-karte-send“, aber `claude plugin validate` reserviert Namen mit `claude-` für Anthropic.
6. Optional die Statuszeile für die Nutzungslimits im Menü (v3): `scripts/install.sh --apply --with-statusline`. Sie trägt `statusLine` mit `scripts/statusline.py` ein (kein Token in der Zeile, das Skript liest die Token-Datei selbst). Eine eigene Statuszeile ersetzt das Skript nie, dann bricht es ab.

## Deinstallation

```bash
scripts/uninstall.sh            # Vorschau
scripts/uninstall.sh --apply    # Sicherung, nachfragen, alle ClaudeKarte-Hooks entfernen
```

Entfernt werden die Hooks, die eigene Statuszeile von ClaudeKarte und, falls eingetragen, der Mod (`CLAUDE_CODE_PLUGIN_DIRS`-Eintrag und `pluginConfigs.karte-send`). Hooks werden nur für den Standardport 53210 entfernt. Hast du die App mit einem anderen Port eingetragen, gib ihn an: `scripts/uninstall.sh --apply --port <n>`.

Danach die App beenden und aus `/Applications` löschen, das Anmeldeobjekt entfernen und bei Bedarf `~/.claudekarte` löschen. Sicherungen der Settings liegen neben der Datei als `settings.json.claudekarte-backup-<Zeit>`.

## Sicherheit

- Der Server hört nur auf `127.0.0.1`. Ein falsches oder fehlendes Token ergibt `401` ohne Details. Token, Host und Origin werden geprüft, sobald der Kopf der Anfrage da ist, also bevor ein Body gepuffert wird.
- Erlaubt ist nur `Host: 127.0.0.1:<Port>` oder `localhost:<Port>`. Anfragen mit `Origin` oder fremdem `Sec-Fetch-Site` werden abgelehnt, damit Webseiten den Server nicht ansprechen können.
- Feste Grenzen:
  - Header: 16 KiB und 64 Zeilen
  - Body: 2 MiB
  - Zeit: 3 s für den Kopf, 10 s für die ganze Anfrage
  - Verbindungen: 64 gleichzeitig, davon höchstens 16 unangemeldete (ältere werden verdrängt)
- Eingaben werden streng als JSON geprüft. Anzeigetexte werden gesäubert:
  - Steuer-, Richtungs-, Nullbreiten- und Füllzeichen werden sichtbar als `�` ersetzt, ebenso mehr als 2 gestapelte Kombinationszeichen.
  - Unicode-Zeilentrenner zählen als Zeilen.
  - Lange Leerzeichen- und Leerzeilen-Folgen erscheinen als `␣×600` bzw. `⏎×9`.
- **Erlauben mit einem Klick** gibt es nur, wenn der ganze Befehl auf einen Blick sichtbar ist und nichts gefährlich wirkt. Sonst muss man 1,2 s gedrückt halten. Das gilt für:
  - lange Befehle (im Rollfeld, „bitte ganz lesen“)
  - gekürzte Inhalte („+N Zeichen nicht angezeigt“)
  - gefährliche Befehle: `rm -rf`, `sudo`, `git push --force`, `git reset --hard`, auch versteckt hinter `\rm`, `eval`, `bash -c`, `$(…)` usw., sowie alles, was über eine Pipe oder `<<<` in eine Shell geht (`… | sh`)
  - Inhalte, die höher sind als sichtbar: Die Karte misst die echte Höhe (z. B. bei sehr breiten Schriftzeichen)
  - nicht auswertbare Befehle (`$(…)`/`$VAR` als Befehl, mehr als 4 Ebenen Verschachtelung, mehr als 256 Teilauswertungen oder über 20 000 Zeichen)
  - Schreiben außerhalb des Projekts (Symlinks werden aufgelöst, Groß-/Kleinschreibung egal), auf einen Symlink oder in `.git`, `.claude`, `.vscode`, `.githooks`, `.env*`

  Beim Schreiben von Dateien zeigt die Karte einen Ausschnitt und die Größe des Inhalts. Die Beschreibung, die Claude mitschickt, ist als „Claudes Beschreibung“ gekennzeichnet.
- Eine neue Karte nimmt Klicks und Tasten erst nach 0,5 s an, Doppelklicks nie. So trifft ein schneller zweiter Klick oder ein Enter nicht die nächste, ungelesene Karte.
- **Tastatur (v2):** Die Karte bekommt Tasten nur über das globale Kürzel. Ein Klick auf einen Knopf macht sie nicht zum Key-Window. Ein Klick in ein Textfeld schon, dann gehören die Tasten nur diesem Feld, und beim nächsten Kartenwechsel gibt die Karte den Fokus sofort ab. Vorauswahl ist immer *Ablehnen*, ↓ läuft nie zu *Erlauben* um, wiederholte Tasten bestätigen nie, Ziffern und Leertaste wirken bei Freigaben nicht. Erlauben per Enter verlangt bei denselben Befehlen wie beim Klick 1,2 s Halten. Erlaubt wird erst beim Loslassen, gemessen mit den Zeitstempeln der Tastenereignisse. Kommt das Loslassen nicht an (Fokuswechsel, Taste mit ⌘), wird nie erlaubt. Ein Halten, das vor einem Kartenwechsel oder Fokusverlust begann, zählt nicht. Kommt eine Freigabe neu nach vorn oder holst du den Fokus, ist wieder *Ablehnen* vorgewählt.
- Bei **Fragen** steht die Markierung wie in Claude Code auf der ersten Option. Enter oder eine Ziffer beantwortet die Frage. Der Fokus bleibt nach einer Antwort, solange Karten offen sind (Leuchtrand sichtbar). Wer den Fokus nicht mehr braucht, gibt ihn mit ⌃⌥Leertaste ab.
- **Demos** wirken nur auf ihre eigene Karte und holen nie den Tastatur-Fokus (nur das Kürzel tut das).
- **Abbrechen und Stoppen** sind immer Ablehnungen (`deny`). **Blättern** und der Klick auf eine Karte im Menü wählen nur aus, sie entscheiden nichts.
- **Menütexte** sind einzeilig, gekürzt und gesäubert wie alle Anzeigetexte (Steuer-, Richtungs- und Nullbreitenzeichen sichtbar als `�`, Zeilenumbrüche als `⏎`).
- Der Mod meldet sich per Challenge-Response an. Er schickt nie das Token, sondern `HMAC(Token, Zufallswert‖Zeit‖Sitzung)`, und prüft die HMAC-Signatur jeder Nachricht. Ein fremdes Programm auf dem Port erfährt so nichts und kann keine Eingaben unterschieben. Jeder Zufallswert gilt nur einmal und höchstens ±60 s.
- Ist der Port beim Start belegt oder musste das Token neu erzeugt werden, zeigt die App eine Warnkarte unter der Notch.
- Befehle und Antworten werden nicht gespeichert, es gibt kein Protokoll. Auf der Platte liegen nur:
  - die Bildschirmfotos, die du selbst anforderst (`~/.claudekarte/shots`, Ordner 0700, Dateien 0600, nach 24 h gelöscht, beim Abbrechen sofort),
  - Tageszähler in `~/.claudekarte/stats.json` (0600): je Tag Sitzungen, erlaubt, abgelehnt, Fragen, Arbeitszeit. Keine Befehle, keine Texte, keine Projektnamen.

  Tokens und Kosten der letzten 30 Tage liest die App aus den Protokollen von Claude Code (`~/.claude/projects`, nur die `usage`-Felder) und behält sie nur im Speicher, ebenso die Nutzungslimits aus der Statuszeile.
- Netzverbindungen nach außen, Analyse oder Update-Check gibt es nicht. Die Statuszeile spricht nur mit `127.0.0.1` und schickt nur `rate_limits`. Bewusst nicht benutzt: die interne OAuth-Schnittstelle mit dem Schlüsselbund-Token.
- **Immer erlauben (v3)** gibt nur eine Regel zurück, die Claude Code selbst vorschlägt, unverändert und nur mit Ziel `localSettings`. Angeboten wird sie nur, wenn der Befehl weder gefährlich noch lang noch gekürzt ist, die Regel für genau dieses Werkzeug gilt, keine versteckten Zeichen und keine unbekannten Felder enthält, keine Pfade außerhalb des Projekts oder in `.git`, `.claude`, `.env*` usw. betrifft und kein zu weites Präfix ist (`python3:*`, `bash -c:*`, `npx:*`, `git:*` …). Übernommen wird sie nur per 1,2 s Halten. **Rückgängig:** die Regel aus `<Projekt>/.claude/settings.local.json` (`permissions.allow`) löschen.
- **Plan-Karte (v3):** Der Plan ist gesäubert wie alle Anzeigetexte, Links sind nur Text, Code-Blöcke und Tabellen brechen um. *Umsetzen* per Klick erst, wenn bis zum Ende gerollt wurde (oder alles sichtbar ist); per Tastatur immer nur per Halten.
- **Zurückspringen (v3)** liest die Prozessliste (`ps`, Arbeitsverzeichnis per `proc_pidinfo`) und schickt Terminal nur ein festes AppleScript mit einem streng geprüften TTY (`/dev/ttysNNN`). Dafür fragt macOS einmal nach dem Recht „Automation → Terminal“.
- **Bildschirmfotos** gibt es nur auf Klick. Dafür braucht die App das Recht „Bildschirmaufnahme“; ohne Recht erscheint ein Hinweis mit Knopf zu den Einstellungen.
- `settings.json` wird nur über die Skripte geändert:
  - Trockenlauf ist Standard, vor dem Schreiben gibt es eine Rückfrage und eine Sicherung (0600).
  - Ist die Datei inzwischen geändert worden, bricht das Skript ab.
  - JSON wird streng gelesen (keine doppelten Schlüssel, kein `NaN`).
  - Entfernt werden nur Einträge in genau der ClaudeKarte-Form (Port, Weg, 64-stelliges Token).
  - Tokens erscheinen in keiner Vorschau.

**Restrisiko (Architektur der HTTP-Hooks):** Läuft die App *nicht*, könnte ein anderes lokales Programm (z. B. ein anderes Benutzerkonto) den Port belegen. Es bekäme dann die Hook-Anfragen von Claude Code samt Token in der URL und könnte Freigaben beantworten. Das liegt daran, dass Claude Code bei HTTP-Hooks die URL selbst aufruft. Ein Programm deines eigenen Benutzers könnte ohnehin `settings.json` ändern. Gegenmaßnahmen:
- die Warnkarte bei belegtem Port
- die App als Anmeldeobjekt immer laufen lassen
- bei Verdacht das Token neu erzeugen (Datei löschen, App neu starten, `scripts/install.sh --apply`)

Der Mod ist davon nicht betroffen (siehe oben).

## Bekannte Grenzen

- **VS-Code-Panel:** Hook und Panel laufen nebeneinander, wer zuerst entscheidet, gilt. Lehnt das Panel ab, legt Claude Code den Hook nicht sofort auf. Die Karte verschwindet dann erst mit dem nächsten Ereignis der Sitzung (im Test nach etwa 3 s mit `Stop`). Siehe [HANDTEST.md](HANDTEST.md).
- **Alcove:** Beide zeichnen an der Notch. Ob sie sich beim Aufklappen überschneiden, prüft nur der Handtest.
- **Mod-API:** Early Access, kann sich mit Claude-Code-Updates ändern. Die Karte funktioniert auch ohne Mod.
- **⌃⌥Leertaste** ist in macOS auch das Standardkürzel für „Nächste Eingabequelle“, wenn mehrere Tastaturbelegungen aktiv sind. Dann kann die Anmeldung scheitern (das Menü zeigt es), oder das Kürzel fehlt dort. Abhilfe: anderes Kürzel in `~/.claudekarte/hotkey`.
- Ob die Tastatur nach der Fokus-Abgabe wirklich wieder im Terminal bzw. in VS Code ankommt, prüft nur der Handtest. Automatisch belegt ist: Das Panel ist danach kein Key-Window mehr, die App ist nicht aktiv, vorn ist weiter die vorherige App.
- **Fokus-Status (v3):** Den macOS-Fokus gibt Apple laut Doku nur Apps mit der Berechtigung „Communication Notifications“. Eine ad hoc signierte App bekommt ihn darum vermutlich nicht; „Nicht stören“ bei Fokus gibt es deshalb nur mit `--focus-status` und ohne Gewähr. Präsentationen erkennt die App für Keynote, PowerPoint und die Canva-App, nicht für Canva im Browser.
- **Zurückspringen in VS Code (v3)** öffnet den Ordner der Sitzung wie `open -a "Visual Studio Code" <Ordner>`. Läuft Claude in einem Unterordner des offenen Ordners, kann VS Code ein neues Fenster öffnen (Handtest). Das Claude-Panel selbst wird noch nicht gezielt geöffnet.
- **Aufgabenliste (v3):** Für `TodoWrite` und die Hooks `TaskCreated`/`TaskCompleted` stehen die Felder in der Doku; bei `TaskCreate`/`TaskUpdate` liest die App die Kennung aus `tool_response` (`task.id`, `id` oder `taskId`), das ist eine Annahme (Handtest).
- Signiert ist die App nur ad hoc. Mit `CLAUDEKARTE_SIGN_IDENTITY=<Name> scripts/build.sh` lässt sich ein selbst erstelltes Zertifikat verwenden.

Weitere Unterlagen: [PLAN.md](PLAN.md), [ABNAHME.md](ABNAHME.md) (v1), [PLAN-V2.md](PLAN-V2.md), [ABNAHME-V2.md](ABNAHME-V2.md) (v2), [PLAN-V3.md](PLAN-V3.md), [ABNAHME-V3.md](ABNAHME-V3.md) (v3), [HANDTEST.md](HANDTEST.md).
