# ClaudeKarte v3: Fokus-Fehler, Bildschirm an Claude, Plan-Karte, Immer erlauben, Zurückspringen, Limits, Aufgaben, Ruhe, Statistik

Stand: 2026-10-24. **Nur Plan, noch nichts umgesetzt.** Grundlage: Recherche vergleichbarer Apps (siehe unten) und drei Fragerunden mit Fabian in dieser Sitzung. v1/v2 stehen in [PLAN.md](PLAN.md), [PLAN-V2.md](PLAN-V2.md) und [README.md](README.md), der Hawara in [ABNAHME-HAWARA.md](ABNAHME-HAWARA.md).

## Context

ClaudeKarte kann Freigaben, Fragen, Fertig-Karten, Abbrechen/Stoppen, Blättern, Tastatur und den Hawara. Was fehlt:

- **Fehler:** Wenn eine Karte offen ist, kommt das **Tippen in anderen Apps nicht mehr an** (VS Code, Terminal, Browser).
- **Neue Idee:** Ein Menüpunkt, der ein **Bildschirmfoto direkt an die laufende Claude-Sitzung schickt**, damit Claude sofort sieht, worum es geht.
- Funktionen, die die großen Vorbilder haben und Fabian will: Plan-Karte, Immer erlauben, Zurückspringen, Nutzungslimits, Werkzeug + Branch, Aufgabenliste, Nicht stören, Erinnerung (ohne Ton), Tagesstatistik.

### Recherche (Agent Reach: GitHub-Suche, READMEs, Issue-Tracker)

| App | Sterne | Was wir übernehmen wollen |
| --- | --- | --- |
| [wxtsky/CodeIsland](https://github.com/wxtsky/CodeIsland) | 2,5 k | Aufgabenliste als Fortschrittsbalken, Git-Branch auf der Karte, Plan-Limits, Always-allow, „Smart suppress“ (keine Meldung, wenn das Terminal der Sitzung schon vorn ist), Erinnerungen für Liegengebliebenes, Klick springt zum richtigen Tab |
| [Octane0411/open-vibe-island](https://github.com/Octane0411/open-vibe-island) | 2,1 k | Zurückspringen per TTY in Terminal.app, Nutzung über eine Statuszeilen-Brücke („status line bridge“) |
| [sk-ruban/notchi](https://github.com/sk-ruban/notchi) | 1,0 k | Kosten und Tokens der letzten 30 Tage, Maskottchen je Sitzung |
| [vibeislandapp/vibe-island](https://github.com/vibeislandapp/vibe-island) | — | Plan-Review: Markdown-Plan lesen und Feedback schicken, bevor Claude losschreibt |
| [kikudjira/notchify](https://github.com/kikudjira/notchify) | — | Pixel-Maskottchen mit eigenen Animationen je Zustand |

Häufige Wünsche in den Issue-Trackern: Nutzung ständig sichtbar, „verstecken, wenn nichts läuft“, Subagents unterscheidbar, mehrere Bildschirme. Töne will Fabian ausdrücklich **nicht**.

## Entscheidungen (Fabian, 2026-10-24)

1. **Reihenfolge:** zuerst der Tipp-Fehler, dann der Bildschirm-Knopf, dann der Rest.
2. **Bildschirm an Claude:** Foto vom **ganzen Bildschirm**, geht an die **zuletzt aktive Sitzung**.
3. **Immer erlauben:** **dauerhaft im Projekt** (Regel in `.claude/settings.local.json`, wie Claude Codes „Don't ask again“).
4. **Zurückspringen:** für **VS Code (Erweiterung)** und **Terminal.app**.
5. **Nutzungslimits:** **im Menü** (zwei Balken), die Menüleiste bleibt ruhig.
6. **Erinnerung:** **Karte pulsiert** nach 2 min orange, der Hawara winkt schneller, **kein Ton**.
7. **Auch rein:** Plan-Karte, Werkzeug + Branch, Aufgabenliste, Nicht stören, Tagesstatistik.
8. **Nicht rein:** Töne, Telegram-Push, eigene Kürzel für Erlauben/Ablehnen, Markdown in der Fertig-Karte, Hawara je Sitzung, mehr Hawara-Zustände, Einstellungsfenster.

## Anforderungen

### (A) Fehler: Tippen in anderen Apps geht nicht (zuerst)

**Vermutung aus dem Code** (noch nicht nachgestellt):
1. Ein Klick in ein Textfeld der Karte („Antwort an Claude …“ in der Fertig-Karte, „Eigene Antwort …“ mit `.onAppear { focused = true }` in `CardViews.swift`) macht das nicht aktivierende Panel zum Key-Window. Klickst du danach zurück in VS Code, bleibt VS Code die aktive App. macOS gibt dann das Key-Window nicht zurück, weil kein App-Wechsel stattfindet. Die Tasten landen weiter im Panel.
2. Nach ⌃⌥Leertaste bleibt der Fokus absichtlich, solange noch Karten offen sind (`keepOrReleaseFocus`). Auch ein Klick in eine andere App gibt ihn nicht ab.

**Schritte:**
- Erst nachstellen (Handtest, je mit VS Code und Terminal.app vorn): a) Karte erscheint, nichts anklicken; b) Klick in „Eigene Antwort“, dann zurück ins Terminal; c) ⌃⌥Leertaste, eine von zwei Karten beantworten, zurück ins Terminal; d) Fertig-Karte mit Mod, Klick ins Antwortfeld, zurück. Für jeden Fall festhalten, wo die Tasten landen (`NSApp.keyWindow`, `panel.isKeyWindow` ins Debug-Log).
- Beheben: Die Karte gibt den Fokus **sofort ab**, wenn
  - irgendwo außerhalb der Karte geklickt wird (`NSEvent.addGlobalMonitorForEvents(.leftMouseDown, .rightMouseDown)`, braucht für Mausereignisse kein Bedienungshilfen-Recht),
  - eine andere App aktiv wird (`NSWorkspace.didActivateApplicationNotification`),
  - 20 s lang keine Taste auf der Karte ankam.
- Nach dem Abgeben die vorher aktive App gezielt wieder aktivieren (`NSRunningApplication.activate()`), damit ihr Fenster wirklich Key-Window wird. Heute macht `releaseFocus()` nur `orderOut` + `orderFrontRegardless`.
- Das Textfeld „Eigene Antwort“ holt sich den Fokus nur, wenn die Karte ihn schon über das Kürzel hat (kein `focused = true` beim Erscheinen nach einem Mausklick).
- Regel als reine Funktion in KarteCore (`FocusPolicy`), mit Unit-Tests. Die Fälle a–d kommen in [HANDTEST.md](HANDTEST.md).

### (B) Bildschirm an Claude (zweitens)

- Neuer Menüpunkt **„Bildschirm an Claude schicken“** mit Untertitel, an welche Sitzung es geht (Projektname der zuletzt aktiven Sitzung). Ausgegraut, wenn keine Sitzung mit verbundenem Mod läuft.
- Ablauf:
  1. Das Menü schließt sich, die Karte wird kurz ausgeblendet, damit sie nicht im Bild ist.
  2. Aufnahme des Bildschirms mit der Notch über ScreenCaptureKit (`SCScreenshotManager`, macOS 14+). Das braucht einmalig das Recht **Bildschirmaufnahme** (Systemeinstellungen → Datenschutz). Ohne Recht: Hinweiskarte mit Knopf zu den Einstellungen.
  3. Auf höchstens 1568 px lange Kante verkleinern (so viel nutzt Claude ohnehin, spart Tokens: etwa 1,5 k pro Bild), als PNG nach `~/.claudekarte/shots/YYYY-MM-DD HH-MM-SS.png` speichern (Ordner 0700, Datei 0600).
  4. Unter der Notch erscheint ein kleines Feld „Was soll Claude sich ansehen?“ (optional, Enter schickt, Esc bricht ab, ohne Text schickt es nach 0 s mit Standardtext).
  5. Über den Mod `karte-send` geht in die Sitzung: `Schau dir dieses Bildschirmfoto an: <Pfad>` plus dein Text. Claude öffnet es mit dem Read-Werkzeug.
- Fallback ohne Mod: Pfad und Bild in die Zwischenablage, Hinweis „Mit ⌘V in Claude einfügen“.
- Aufräumen: Fotos älter als 24 h löscht die App beim Start und stündlich.
- Datenschutz: nur auf Klick, nie automatisch, nichts verlässt den Mac außer über die Claude-Sitzung selbst.
- **Zu prüfen:** Ob der Mod `karte-send` auch in der **VS-Code-Erweiterung** läuft (bisher nur im CLI getestet). Wenn nicht, ist dort der Zwischenablage-Weg der Standard.

### (C) Plan-Karte

- `ExitPlanMode` kommt heute als normale Freigabe „Plan umsetzen“ mit dem Plan als Rohtext.
- Neu: eigene Karte **„Plan von Claude“** mit dem Plan als formatiertem Markdown (Überschriften, Listen, Code, Tabellen; `AttributedString(markdown:)` plus eigene Blöcke), scrollbar, bis zu 70 % der Bildschirmhöhe.
- Knöpfe:
  - **Umsetzen** (= `allow`). Weil Pläne lang sind, gilt die bestehende Regel: erst nach Scrollen bis zum Ende oder 1,2 s Halten.
  - **Überarbeiten …** öffnet ein Textfeld, dein Feedback geht als `deny` mit `message` zurück, Claude bleibt im Plan-Modus und überarbeitet.
  - **Im Terminal** wie bisher.
- Test-API: `plan-approve`, `plan-feedback`. Demo `--demo plan`.

### (D) Immer erlauben (dauerhaft im Projekt)

- Laut [Hook-Doku](https://code.claude.com/docs/en/hooks) bekommt `PermissionRequest` ein `permission_suggestions`-Array, und die Antwort darf bei `allow` eines davon als `updatedPermissions` zurückgeben, Ziel `localSettings` = `.claude/settings.local.json` des Projekts.
- Neuer Knopf **„Immer erlauben (Projekt)“**. Er erscheint nur, wenn
  - eine Suggestion vom Typ `addRules` mit `destination: "localSettings"` dabei ist,
  - der Befehl weder gefährlich noch lang noch gekürzt ist (keine `requiresHold`/`mustHold`-Fälle),
  - nicht außerhalb des Projekts oder in `.git`, `.claude`, `.env*` usw. geschrieben wird.
- Die Karte zeigt die Regel wörtlich, z. B. `Bash(git status:*)`, damit man sieht, was dauerhaft erlaubt wird. Auch hier 1,2 s Halten, weil es dauerhaft ist.
- Die App erfindet keine eigenen Regeln, sie gibt nur eine von Claude Code vorgeschlagene unverändert zurück.
- Rückgängig: Regel in `.claude/settings.local.json` löschen. README beschreibt das.
- Tastatur: neue Zeile in der Freigabe-Auswahl unter *Erlauben*. Die Vorauswahl bleibt *Ablehnen*, ↓ läuft nie dorthin um.

### (E) Zurückspringen (VS Code und Terminal.app)

- Klick auf den Projektnamen in einer Karte und auf eine Sitzung im Menü holt das Fenster der Sitzung nach vorn.
- Sitzung → Prozess: Der Hook liefert `cwd` und `session_id`. Die App sucht mit `ps`/`proc_pidinfo` den `claude`-Prozess mit diesem Arbeitsverzeichnis und schaut im Elternbaum nach, wo er läuft:
  - **Terminal.app:** TTY des Prozesses, dann AppleScript `tell application "Terminal"` → Tab mit dieser `tty` auswählen und Fenster nach vorn. Braucht einmalig das Recht **Automation → Terminal**.
  - **VS Code:** `open -a "Visual Studio Code" <cwd>` holt das Fenster mit diesem Ordner nach vorn. Ob sich das Claude-Panel gezielt öffnen lässt (URI `vscode://anthropic.claude-code/…`), wird beim Bauen geprüft. Sonst nur das Fenster.
- Gibt es mehrere Treffer oder keinen, holt die App nur die passende App nach vorn.

### (F) Werkzeug, Branch und Aufgabenliste

- **Werkzeug:** Das Menü zeigt heute „arbeitet · Bash“. Neu kommt das Ziel dazu, gekürzt und gesäubert: „liest CLAUDE.md“, „führt `swift test` aus“, „sucht im Web“. Quelle: `tool_input` aus `PreToolUse`.
- **Branch:** aus `<cwd>/.git/HEAD` bzw. der `gitdir`-Datei bei Worktrees gelesen, ohne `git` aufzurufen. Steht im Kopf jeder Karte neben dem Projekt und im Menü. Kein Repo: nichts anzeigen.
- **Aufgabenliste:** Aus `PostToolUse` von `TodoWrite` bzw. `TaskCreate`/`TaskUpdate` und den Hooks `TaskCreated`/`TaskCompleted`. Im Menü je Sitzung „3 von 7“ als kleiner Balken plus die aktuelle Aufgabe, in der Fertig-Karte eine Zeile „Aufgaben: 7 von 7 erledigt“.
- `install.sh` trägt die beiden neuen Hooks `TaskCreated` und `TaskCompleted` ein, wie immer mit Vorschau und Sicherung.

### (G) Nutzungslimits im Menü

- Quelle: Die Statuszeile von Claude Code bekommt `rate_limits.five_hour` und `rate_limits.seven_day` (Prozent und `resets_at`, laut [Statusline-Doku](https://code.claude.com/docs/en/statusline), nur bei Pro/Max).
- Du hast noch keine eigene Statuszeile. `install.sh --with-statusline` trägt eine kleine Statuszeile ein, die das JSON an `127.0.0.1:53210/statusline?t=<Token>` schickt (1 s Zeitlimit, fail-open) und eine kurze Zeile ausgibt (Modell und 5-h-Prozent).
- Menü oben: zwei Balken „5 Std.: 63 % · neu um 18:40“ und „Woche: 41 % · neu Mo 09:00“, ab 80 % orange. Ältere Werte als 30 min werden grau mit „Stand 14:02“.
- **Zu prüfen:** ob die VS-Code-Erweiterung die Statuszeile ausführt. Wenn nicht, kommen die Werte nur aus Terminal-Sitzungen.
- Bewusst **nicht**: die interne OAuth-Schnittstelle mit dem Schlüsselbund-Token. ClaudeKarte bleibt ohne Verbindungen nach außen.

### (H) Nicht stören

- Menüschalter **„Nicht stören“**: 1 Stunde / bis morgen 7:00 / aus. Automatisch an, solange ein macOS-Fokus aktiv ist (`INFocusStatusCenter`, wenn das Recht erteilt ist) und solange eine App im Vollbild präsentiert (Keynote, PowerPoint, Canva-Präsentation im Vollbild).
- Während „Nicht stören“: keine Fertig-Karten, Fragen und Freigaben klappen **nicht** auf. Der Hawara wird trotzdem orange mit Zahl, ein Klick darauf zeigt die Karte. Eine Freigabe wird nie still verschluckt, Fail-open bleibt (nach 590 s fragt Claude Code selbst).
- Immer: Ist das Fenster der Sitzung schon vorn (aus E bekannt), kommt für diese Sitzung keine Fertig-Karte.

### (I) Erinnerung ohne Ton

- Wartet eine Frage oder Freigabe 2 min, leuchtet die Karte 1 s lang orange auf (Rand), der Hawara winkt doppelt so schnell. Das wiederholt sich alle 2 min.
- Mit *Bewegung reduzieren* nur ein Farbwechsel des Rands, kein Pulsieren.
- Nicht während „Nicht stören“.

### (J) Tagesstatistik

- Menüabschnitt **„Heute“**: Sitzungen, Freigaben (erlaubt/abgelehnt), Fragen, Arbeitszeit (Summe der Arbeitet-Phasen).
- Untermenü **„Letzte 30 Tage“**: Tokens und geschätzte Kosten je Tag, gelesen aus den lokalen `~/.claude/projects/*/*.jsonl` (nur die `usage`-Felder, wie ccusage), im Hintergrund und höchstens alle 10 min.
- Gespeichert werden nur Zähler je Tag in `~/.claudekarte/stats.json` (0600), **keine Befehle, keine Texte**. Die README-Zeile „kein Protokoll“ wird entsprechend genauer.

## Wiederverwenden

- `NotchPanel.swift`, `AppController.takeFocus/releaseFocus/keepOrReleaseFocus` für (A).
- Mod `karte-send` und `/mod/next` für (B), der Weg ist schon signiert (HMAC).
- `KarteStore`-Fall `ExitPlanMode` und `HookReply.permissionDeny` für (C).
- `HookReply` für `updatedPermissions` (D), die Gefahr-Erkennung (`requiresHold`/`mustHold`) als Sperre.
- `SessionInfo.statusText` und `MenuModel` für (E, F, G, J).
- `HawaraImage`/Takt für das schnellere Winken (I).
- `scripts/install.sh`/`settings_tool.py` (Vorschau, Sicherung, strenges JSON) für neue Hooks und die Statuszeile.

## Schritte (je ein Git-Commit, Belege in `ABNAHME-V3.md`)

1. **A** Fokus-Fehler nachstellen, `FocusPolicy` + Tests, Fix, Handtest a–d.
2. **B** Bildschirm an Claude: Aufnahme, Feld, Senden über den Mod, Fallback, Aufräumen, Demo.
3. **D** Immer erlauben (Projekt) inkl. Tastatur und E2E mit echtem `claude -p`.
4. **C** Plan-Karte mit Markdown, Überarbeiten, E2E.
5. **E** Zurückspringen Terminal.app + VS Code, Handtest.
6. **F** Werkzeug-Ziel, Branch, Aufgabenliste, neue Hooks in `install.sh`.
7. **G** Statuszeilen-Brücke, Limits im Menü.
8. **H + I** Nicht stören, Erinnerung.
9. **J** Tagesstatistik.
10. README, Screenshots, Sicherheits-Review, `ABNAHME-V3.md`.

## Abnahme

- (A) In allen vier Handtest-Fällen landet das Tippen nach einem Klick in die andere App sofort dort. Unit-Tests für `FocusPolicy` grün.
- (B) Ein Klick schickt ein Foto ohne Karte darauf in die zuletzt aktive Sitzung, und Claude beschreibt, was darauf ist. Ohne Recht bzw. ohne Mod klare Hinweise. Alte Fotos werden gelöscht.
- (C) Plan erscheint formatiert. „Überarbeiten“ lässt Claude im Plan-Modus mit deinem Feedback.
- (D) Nach „Immer erlauben“ steht genau die vorgeschlagene Regel in `.claude/settings.local.json`, und der gleiche Befehl fragt nicht mehr. Bei gefährlichen Befehlen gibt es den Knopf nicht (Test).
- (E) Klick holt bei Terminal.app den richtigen Tab, bei VS Code das richtige Fenster.
- (F–J) Menü-Screenshots mit Branch, Aufgaben, Limits, Nicht stören und Statistik, CPU im Leerlauf weiter unter 0,5 % (`scripts/cpu.py`).

## Regeln (gelten weiter)

- Nie ein `allow` ohne bewusste Bestätigung, Fail-open bleibt.
- `settings.json` und `settings.local.json` ändern nur die Skripte bzw. Claude Code selbst über `updatedPermissions`.
- Keine Netzverbindungen nach außen, keine Analyse, keine Inhalte auf der Platte außer den Bildschirmfotos (24 h) und Tageszählern.
- Installation nur nach Fabians Ok.
