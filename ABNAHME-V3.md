# ABNAHME v3: Stand zu PLAN-V3.md

Stand: 2026-10-24, Branch `v3` (elf Commits über `main`: je einer für die Schritte 1–9 aus PLAN-V3.md, Schritt 10 in zwei Teilen).

**Wichtig vorweg:** v3 ist geschrieben, aber **weder gebaut noch auf einem Mac ausgeführt**. Die Sitzung lief auf einer Linux-VM ohne Xcode, AppKit, SwiftUI und ScreenCaptureKit. Deshalb:

- Die **Logik** steht als reine Typen in KarteCore und ist mit Swift-Testing-Tests abgedeckt. Diese Tests liefen hier unter Linux (Swift 6.0.3) und sind grün, siehe unten. Sie laufen auf dem Mac mit `swift test` bzw. `xcodebuild test` wie die alten.
- Alles in `Sources/ClaudeKarte/` (App, Ansichten, Fenster, Rechte) ist **ungeprüft, auch nicht kompiliert**. Ich habe es im Stil des vorhandenen Codes geschrieben und zweimal durchgelesen, aber Kompilierfehler sind möglich.
- `scripts/e2e.py` habe ich wie gewünscht **nicht ausgeführt**; die neuen Fälle sind geschrieben, aber ungeprüft.
- Alles, was einen Mac braucht, steht als Handtest in [HANDTEST.md](HANDTEST.md), Abschnitte **13–22**.
- `settings.json` wurde nicht angefasst. Installiert ist nichts.

## Kurz: fertig, ungetestet, auf dem Mac zu prüfen

| Teil | Fertig (Logik + Tests grün) | Ungetestet (App-Code, nur geschrieben) | Auf dem Mac prüfen |
| --- | --- | --- | --- |
| **A** Fokus-Fehler | `FocusPolicy` (12 Tests: Fälle a–d, 20 s, Kürzel, Textfeld) | globaler Maus-Monitor, `didActivateApplication`, Zeitgeber, `activate(options:)`, kein Autofokus im Textfeld, `--debug-focus` | **Erst nachstellen**, dann Handtest 13 a–d mit Terminal.app und VS Code |
| **B** Bildschirm an Claude | Ziel, Größe 1568 px, Text, Ablage 0700/0600, Aufräumen 24 h (10 Tests) | ScreenCaptureKit, Rechte-Hinweis, Feld, Zwischenablage, Menüpunkt, Demo | Handtest 14; ob `karte-send` im VS-Code-Panel läuft |
| **C** Plan-Karte | Markdown-Zerleger, Plan-Karte, Überarbeiten, Tastatur, Test-API (17 Tests) | SwiftUI-Ansicht (rollbar bis 70 %), Panelhöhe, Demo; E2E-Fall `plan` | Handtest 16, `scripts/e2e.py --only plan` |
| **D** Immer erlauben | Angebot nur bei passender Suggestion, Antwortformat laut Doku, Tastatur, Test-API (16 Tests, davon 2 mit vielen Parameterfällen) | Zeile mit Halte-Knopf, Demo; E2E-Fall `always` | Handtest 15, `scripts/e2e.py --only always` |
| **E** Zurückspringen | `ps` lesen, Sitzung → Prozess → App, TTY-Prüfung, AppleScript (9 Tests) | `proc_pidinfo`, NSAppleScript, VS Code öffnen, Klickziele | Handtest 17 |
| **F** Werkzeug, Branch, Aufgaben | Ziel-Texte, Branch aus `.git/HEAD`/Worktree, Aufgabenliste (13 Tests), neue Hooks in `install.sh` (Python-Test) | Anzeige in Karte und Menü | Handtest 18 (vor allem: meckert Claude Code über die neuen Hook-Namen?) |
| **G** Limits | Lesen laut Statusline-Doku, Menüzeilen, 80 %, 30 min (10 Tests), Statuszeilen-Skript und `--with-statusline` (11 Python-Tests) | Menüzeilen in Farbe | Handtest 19 (auch: läuft die Statuszeile im VS-Code-Panel?) |
| **H + I** Nicht stören, Erinnerung | Ruhe von Hand/Präsentation/Fokus, „Fenster schon vorn“, Erinnerungstakt (5 Tests) | Menü, Zurückhalten, Prüfung der Fertig-Karte, oranger Rand, schnellerer Hawara | Handtest 20 und 21, CPU mit `scripts/cpu.py` |
| **J** Tagesstatistik | Zähler, `stats.json`, Tokens/Kosten aus `~/.claude/projects` (11 Tests) | Menü „Heute“ und „Letzte 30 Tage“, Speichern, Lesen im Hintergrund | Handtest 22, Vergleich mit `npx ccusage daily` |

## Belege

| Nr. | Punkt | Ergebnis | Beleg |
| --- | --- | --- | --- |
| 1 | KarteCore-Tests (Linux, Swift 6.0.3) | **261 von 261 grün**, darunter alle 103 neuen v3-Tests | [docs/belege/v3-01-linux-tests.txt](docs/belege/v3-01-linux-tests.txt) |
| 2 | Python-Tests der Skripte | **44 von 44 grün** (31 alte + 13 neue) | [docs/belege/v3-02-python-tests.txt](docs/belege/v3-02-python-tests.txt) |
| 3 | `xcodebuild`, `swift test` auf dem Mac | **grün** (2026-10-24, Mac): Build ohne Fehler, **310 von 310** Swift-Tests in 42 Suiten, 44 von 44 Python-Tests | – |
| 4 | Ende-zu-Ende `scripts/e2e.py` | **offen** (nicht ausgeführt; neue Fälle `always`, `plan`) | – |
| 5 | Screenshots der v3-Zustände | **erledigt** (Mac): `20-bildschirm`, `21-immer-erlauben`, `22-plan` angesehen; Symbol der Bildschirm-Karte fehlte (`camera.viewfinder` wurde nicht gezeichnet) → `camera` | [docs/screenshots/](docs/screenshots/) |
| 6 | Sicherheits-Review | Eigen-Review, 3 Befunde behoben, 3 offene Punkte; **kein unabhängiger Review** | [docs/belege/v3-06-sicherheitsreview.md](docs/belege/v3-06-sicherheitsreview.md) |
| 7 | README.md, HANDTEST.md | aktualisiert | [README.md](README.md), [HANDTEST.md](HANDTEST.md) |

### Wie die Linux-Prüfung lief (und was sie nicht zeigt)

Swift für Linux war nur als Ubuntu-Paket erreichbar (`swiftlang 6.0.3`, download.swift.org ist hier gesperrt). Geprüft wurde ein Abbild von KarteCore im Scratchpad, nicht das Repo-Paket (`Package.swift` verlangt Tools-Version 6.2):

- `HookServer.swift`: nur `ResponseSink`, `HookRequestHandler` und `LockedBox` (ohne Network.framework);
- `Security.swift`: CryptoKit und `SecRandomCopyBytes` durch einen Ersatz ohne echtes HMAC ersetzt;
- `import CoreGraphics` → `Foundation` (CGRect/CGFloat gibt es dort auch);
- ausgelassen: alle Test-Suiten, die einen echten `HookServer` starten (u. a. `ReviewServerTests`, Teile von `RouterTests`, `CancelStopTests`, `KeyboardTests`) und `HawaraTests` (JavaScriptCore). Diese laufen nur auf dem Mac.

Vor v3 liefen in diesem Abbild 158 Tests grün, danach 261. Unterschiede zwischen Foundation auf Linux und auf macOS sind möglich, also bitte auf dem Mac `swift test` laufen lassen.

## Entscheidungen beim Umsetzen (bitte prüfen)

- **A:** `releaseFocus()` aktiviert danach die App vorn mit `activate(options: [])`. Ob das reicht, zeigt nur Handtest 13. Falls nicht, steht dort ein möglicher nächster Schritt.
- **B:** Der Plan sagt „ausgegraut ohne Sitzung mit Mod“ **und** „ohne Mod Zwischenablage“. Umgesetzt: Ziel ist immer die zuletzt aktive Sitzung; mit Mod geht das Foto dorthin, ohne Mod in die Zwischenablage (der Untertitel sagt, was passiert). Ausgegraut ist der Punkt nur ohne jede Sitzung. Ohne Text schickt Enter nur die Zeile mit dem Pfad. Die Karte wird ausgeblendet **und** die eigenen Fenster sind im Filter von ScreenCaptureKit ausgeschlossen (dadurch fehlt auch der Hawara im Bild).
- **C:** Per Tastatur ist *Überarbeiten* vorgewählt, *Umsetzen* geht nur per Halten. Zusätzlich gibt es *Stoppen* (wie bei Freigaben, Esc). Das Panel wird nur für die Plan-Karte höher (bis 70 % der Bildschirmhöhe), sonst bleibt es 720 pt.
- **D:** Strenger als im Plan: keine Suggestions mit unbekannten Feldern, keine zu weiten Präfix-Regeln (siehe Sicherheits-Review). Ganze Werkzeuge ohne `ruleContent` nur bei MCP-Werkzeugen.
- **E:** Das Claude-Panel in VS Code wird nicht gezielt geöffnet (URI ungeprüft), nur das Fenster.
- **F:** Formate von `TaskCreated`/`TaskCompleted` stehen in der Hook-Doku (`task_id`, `task_subject`). Bei `TaskCreate`/`TaskUpdate` ist die Kennung in `tool_response` eine Annahme. Subagents zählen bei der Aufgabenliste nicht mit.
- **G:** Format laut Statusline-Doku geprüft (`used_percentage`, `resets_at` in Unix-Sekunden); ISO-Zeiten werden zusätzlich verstanden.
- **H:** macOS-Fokus nur mit `--focus-status`: Laut Apple braucht `INFocusStatusCenter` die Berechtigung „Communication Notifications“, die eine ad hoc signierte App vermutlich nicht bekommt. Präsentation: Keynote, PowerPoint, Canva-App, je mit einem Fenster über den ganzen Bildschirm (ohne besonderes Recht). „Fenster schon vorn“ unterdrückt die Fertig-Karte nur, wenn es sicher ist (Terminal-Tab per AppleScript nur mit schon erteiltem Recht, VS Code per Fenstertitel nur mit Recht „Bildschirmaufnahme“).
- **I:** Maßgeblich ist die älteste offene Karte.
- **J:** Kosten nach Listenpreisen (Stand Oktober 2026, z. B. Opus 5.5 4/20 $ je Mio., Cache schreiben 1,25 × Input), `costUSD` aus dem Protokoll hat Vorrang. Sitzungen zählen bei `SessionStart` außer nach `/clear` und `/compact`; Arbeitszeit sind die Arbeitet-Phasen, höchstens 2 h am Stück. Demos zählen nicht.
- **Screenshots:** Die Nummern sind jetzt fest (01–12 alte Demos, 13–15 Menüleiste/Hawara/Icons, ab 20 neue Demos), damit die Bilder der README nicht verrutschen.

## Was du auf dem Mac prüfen musst (Reihenfolge)

1. `scripts/build.sh` – Kompilierfehler in `Sources/ClaudeKarte/` beheben (am ehesten: Concurrency-Hinweise von Swift 6, `NSMenuItem.sectionHeader`, `proc_pidinfo`, `AEDeterminePermissionToAutomateTarget`, `onScrollGeometryChange`).
2. `swift test` bzw. `xcodebuild test -scheme ClaudeKarte-Package -destination 'platform=macOS'` – auch die Server-Tests, die unter Linux fehlten.
3. `python3 -m unittest discover -s Tests/scripts` (lief hier grün).
4. Handtest 13 (Fokus) zuerst: **erst mit der installierten Version nachstellen**, dann mit dem neuen Build.
5. `scripts/screenshots.sh` und die Bilder ansehen (v3-Demos 20–22, Menü mit Limits/Branch/Aufgaben/Statistik).
6. `scripts/install.sh` (Vorschau) mit den neuen Hooks und ggf. `--with-statusline` ansehen; erst nach deinem Ok `--apply`.
7. `scripts/e2e.py --only always,plan` (kostet Kontingent), danach den ganzen Lauf.
8. Handtests 14–22, `scripts/cpu.py` (Leerlauf weiter unter 0,5 %?).
9. Ein unabhängiger Sicherheits-Review des laufenden Stands.

## Abnahme laut Plan (Stand)

| Plan | Erfüllt? |
| --- | --- |
| (A) Tippen landet in allen vier Fällen sofort in der anderen App; Unit-Tests `FocusPolicy` grün | Tests grün; Handtest offen |
| (B) Foto ohne Karte in der zuletzt aktiven Sitzung, Claude beschreibt es; klare Hinweise ohne Recht/Mod; alte Fotos gelöscht | Logik und Aufräumen getestet; Rest offen |
| (C) Plan formatiert; „Überarbeiten“ lässt Claude im Plan-Modus | Antwortformat getestet; Anzeige und E2E offen |
| (D) Genau die vorgeschlagene Regel in `settings.local.json`, gleicher Befehl fragt nicht mehr; kein Knopf bei Gefahr (Test) | Gefahr-Test und Antwortformat grün; E2E offen |
| (E) Terminal-Tab bzw. VS-Code-Fenster kommt nach vorn | Zuordnung getestet; Handtest offen |
| (F–J) Menü-Screenshots, CPU < 0,5 % | offen |

## Push

Der Branch `v3` liegt auf GitHub: `FabianEtlinger/claude-karte`, Branch `v3` (abgezweigt von `main` bei `c2826ed`). Einen Pull Request gibt es noch nicht.

## Installation (2026-10-24, nach Ok)

- `v3` per Fast-Forward nach `main`, beide Branches gepusht.
- `build/ClaudeKarte.app` nach `/Applications` (Signatur geprüft), alte v2 als Sicherung im Scratchpad der Sitzung.
- `scripts/install.sh --apply --with-statusline`: neue Hooks `TaskCreated`, `TaskCompleted` und die Statuszeile; Sicherung `~/.claude/settings.json.claudekarte-backup-20261024-225450`. Statuszeile mit Beispiel-JSON geprüft: `Claude · 5 Std. 12 %`.
- Offen: Handtests 13–22, `scripts/e2e.py` (kostet Kontingent).
