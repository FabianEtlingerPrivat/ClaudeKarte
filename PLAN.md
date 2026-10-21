# ClaudeKarte: Plan

Arbeitsname: **ClaudeKarte**. Stand: 2026-10-22. Das hier ist nur ein Plan, es gibt noch keinen Code.

## 1. Ziel
Eine kleine Mac-App, die eine schwarze Karte direkt unter der Notch zeigt, sobald Claude Code etwas von mir braucht. Sie läuft **neben Alcove** und ersetzt es nicht. Alcove wird nicht verändert.

Die Karte kann:
1. **Befehle freigeben:** Erlauben oder Ablehnen, wenn Claude etwas ausführen oder ändern will.
2. **Fragen beantworten:** Claudes Auswahlfragen (`AskUserQuestion`) per Klick, mit eigenem Text als Alternative.
3. **Status und „Fertig"-Karte:** arbeitet, wartet auf mich, fertig, mit der letzten Antwort in Kurzform.
4. **Antworten schreiben:** Text aus der Karte in die laufende Session schicken.

Nicht-Ziele (Version 1): Kalender, Musik, Nutzungs-Statistik, Kosten-Anzeige, „Immer erlauben"-Regeln, andere Agenten (Codex, Cursor), Windows.

## 2. Kostet das Tokens?
- **Die App kostet keine API-Tokens.** Claude Code schickt die Hook-Daten als normalen HTTP-Aufruf an `127.0.0.1` (dein eigener Mac). Dabei wird kein Modell gefragt.
- Wer Tokens verbraucht: nur Claude selbst, so wie immer. Eine beantwortete Frage oder eine Nachricht aus der Karte ist genauso teuer, als hättest du sie im Chat getippt.
- Wir benutzen **nicht**: Hooks vom Typ `prompt` oder `agent` (die rufen ein Modell auf), `$.model.complete` im Mod und keinen zusätzlichen Text, der in Claudes Kontext geschrieben wird.
- Mit „Token" in der URL ist ein **zufälliges Passwort für den lokalen Server** gemeint, kein API-Token. Es verhindert, dass ein anderes Programm auf dem Mac Freigaben erteilen kann.
- Der Bau selbst (das /goal) verbraucht dagegen Kontingent deines Claude-Plans, weil Claude viele Stunden arbeitet. Deshalb gibt es Meilensteine, nach denen du abbrechen kannst.

## 3. So funktioniert es

```
Claude Code (Terminal / VS Code)
   | HTTP-POST an 127.0.0.1:<Port>/hook/<ereignis>?t=<Passwort>
   v
ClaudeKarte.app (Menüleiste, kein Dock-Symbol)
   | lokaler Server (Network.framework, keine Fremdbibliotheken)
   | Zustand: Sitzungen, offene Freigaben, offene Fragen
   | SwiftUI-Karte in einem NSPanel unter der Notch
   v
Antwort als JSON an Claude Code zurück

Mod "claude-karte-send" (nur für "Antworten schreiben")
   | fragt alle 1-2 s die App, ob für diese Session eine Nachricht wartet
   v
$.prompt.submit({ text, asUser: true })
```

### 3.1 Welche Hooks (alle `type: "http"`, laut offizieller Doku)
| Ereignis | Zweck | Antwort der App |
| --- | --- | --- |
| `PermissionRequest` | Befehl freigeben | wartet auf Klick, dann `hookSpecificOutput.decision.behavior` = `allow` oder `deny` (bei `deny` optional `message`) |
| `PreToolUse` mit Matcher `AskUserQuestion` | Frage beantworten | wartet auf Klick, dann `permissionDecision: "allow"` plus `updatedInput` mit den ursprünglichen `questions` und `answers` (Frage-Text als Schlüssel, gewählte Antwort als Wert; Mehrfachauswahl mit Komma verbunden) |
| `PreToolUse`, `PostToolUse` | Status (welches Tool läuft) | sofort leere 2xx-Antwort |
| `Notification` | Hinweis, dass Claude wartet | sofort leere 2xx-Antwort |
| `Stop` | „Fertig"-Karte | sofort leere 2xx-Antwort; Text kommt aus `last_assistant_message` |
| `SessionStart`, `SessionEnd` | Sitzungen verwalten | sofort leere 2xx-Antwort |
| `UserPromptSubmit` | merken, dass ich selbst tippe, Karte einklappen | sofort leere 2xx-Antwort |

Eintrag in `~/.claude/settings.json` (Beispiel):
```json
{ "type": "http", "url": "http://127.0.0.1:53210/hook/permission?t=<Token>", "timeout": 590 }
```
Das Token steht in der URL (nicht in einem Header), weil Header-Variablen nur funktionieren, wenn die Umgebungsvariable im Prozess von Claude Code gesetzt ist, und das ist bei VS Code nicht sicher.

### 3.2 Verhalten, wenn etwas schiefgeht (fail-open)
- **App läuft nicht oder ist abgestürzt:** Der HTTP-Aufruf scheitert. Laut Doku ist das ein nicht-blockierender Fehler, und Claude Code zeigt seine normale Abfrage. Es geht nichts kaputt.
- **Ich antworte nicht:** Nach etwa 9 Minuten (Timeout 590 s) antwortet die App mit leerem Body, dann erscheint die normale Abfrage.
- **Ich antworte im VS-Code-Panel statt auf der Karte:** Laut Doku läuft der Hook neben dem Panel, „whichever decides first applies". Die App erkennt, dass die Verbindung abgebrochen wurde oder dass ein `PostToolUse`/neues Ereignis der Sitzung kommt, und blendet die Karte aus.
- **Die App darf nie von sich aus erlauben.** Ohne Klick gibt es keine Freigabe.

### 3.3 Der Mod „claude-karte-send"
- Registriert sich in `session.start`, fragt per `$.http.fetch` (max. 30 s pro Aufruf) die App nach Nachrichten für `$.session.id`.
- Bei einer Nachricht ruft er `$.prompt.submit({ text, asUser: true })` auf. Das startet einen normalen Zug, sobald die Session frei ist.
- Er benutzt kein Modell, liest keine Dateien und startet keine Programme. `claude plugin validate` soll genau diese Aufrufe zeigen: `$.http.fetch`, `$.prompt.submit`, `$.session.id`, `$.clock.every`.
- Die API für Mods ist Early Access. Der Mod ist deshalb optional, die Karte funktioniert ohne ihn.

## 4. Technik und Werkzeuge
- Swift 6.4 und Xcode 27.1 (installiert). **Voraussetzung:** Du bestätigst die Xcode-Lizenz einmal mit `sudo xcodebuild -license accept`.
- Swift-Paket mit Ziel `ClaudeKarte` (App) und `KarteCore` (Protokoll, Zustand, Tests). Tests mit Swift Testing oder XCTest.
- Fenster: `NSPanel` (nicht aktivierend, `level` über dem Menü, `canJoinAllSpaces`, `fullScreenAuxiliary`), `LSUIElement`. Notch-Maße aus `NSScreen.safeAreaInsets` und `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`, damit es auf deinem Display exakt sitzt.
- Animation: SwiftUI-Feder (`spring`), Aufklappen aus der Notch, `matchedGeometry` für Wechsel zwischen Status und Karte. Ziel: so weich wie möglich, ohne dass etwas ruckelt.
- Server: `NWListener` nur auf `127.0.0.1`, eigener kleiner HTTP-Parser mit festen Grenzen (Header, Body-Größe, Timeouts).
- Screenshots für die Abnahme entstehen mit `ImageRenderer` bzw. einem Abbild des Fensters in der App selbst, damit das Recht „Bildschirmaufnahme" nicht nötig ist. Eine echte Aufnahme mit Alcove daneben macht nur der Handtest.
- Signieren: lokal mit selbst erstelltem Zertifikat, keine Notarisierung (nur für den eigenen Mac).
- Projektordner: `~/Projekte/claude-karte/`, eigenes Git-Repository, ein Commit pro Meilenstein.

## 5. Sicherheit
- Server hört **nur** auf `127.0.0.1`. Zufälliges 32-Byte-Token in `~/.claudekarte/hook-token` (Rechte 0600, Ordner 0700). Falsches oder fehlendes Token: 401, ohne Details.
- `Host`-Header prüfen (nur `127.0.0.1`/`localhost`) und Anfragen mit `Origin` ablehnen, damit eine Webseite im Browser den Server nicht ansprechen kann.
- Körpergröße begrenzen, Eingaben streng als JSON prüfen, Anzeigetexte kürzen.
- Gefährliche Befehle (`rm -rf`, `sudo`, `git push --force`, `git reset --hard`) rot markieren und nur per bewusstem Klick (gedrückt halten) erlauben.
- Befehle und Antworten nicht dauerhaft speichern. Optionales Protokoll nur mit Rechten 0600 und Rotation.
- Kein Netzwerkzugriff nach außen, keine Analyse, kein Update-Check.
- `settings.json`: nur über ein Skript, das vorher eine Sicherung anlegt, die Änderung als Vorschau zeigt, nur Einträge von ClaudeKarte hinzufügt (dein bestehender `SessionEnd`-Hook bleibt unberührt) und sich mit einem Deinstallations-Skript vollständig zurücknehmen lässt. **Das passiert erst nach deinem ausdrücklichen Ok**, nicht im /goal-Loop.

## 6. Meilensteine
| Nr. | Inhalt | Beleg |
| --- | --- | --- |
| M0 | Projektgerüst, Git, Build mit `xcodebuild`, leere Menüleisten-App | Build läuft |
| M1 | Protokoll: Server, Token, JSON-Modelle aus den offiziellen Hook-Schemas, Tests | Tests grün |
| M2 | Zustandsmodell: Sitzungen, Warteschlange der Freigaben und Fragen | Tests grün |
| M3 | Karten-Oberfläche mit Notch-Geometrie, Animation, Demo-Modus (Menü: Demo Freigabe / Frage / Fertig) | Screenshots geprüft |
| M4 | Freigaben und Fragen komplett (Hooks, Antworten, Abbruch, Timeout, fail-open) | End-to-End-Test grün |
| M5 | Status und „Fertig"-Karte, mehrere Sitzungen | Screenshots, Tests |
| M6 | Mod „claude-karte-send" mit Tests | `claude plugin validate` und `claude plugin test` grün |
| M7 | Installations- und Deinstallations-Skript (nur Trockenlauf), Sicherheits-Review, README, ABNAHME.md | siehe Abnahme |

## 7. Abnahme (alles mit Beleg in `ABNAHME.md`)
1. `xcodebuild` baut die App ohne Fehler und Warnungen der eigenen Dateien.
2. Alle Unit-Tests laufen grün (Protokoll, Zustand, Token, Header-Prüfung, Grenzen, Timeouts).
3. **End-to-End ohne Handarbeit:** `claude -p` mit `--settings <temporäre Datei>` (HTTP-Hooks auf die App) löst einen Befehl aus. Ein Testclient beantwortet die Karte automatisch. Geprüft wird: Erlauben führt den Befehl aus, Ablehnen nicht, eine `AskUserQuestion` bekommt genau die gewählte Antwort, App aus = normales Verhalten (fail-open).
4. Demo-Modus zeigt Freigabe, Frage mit 2 bis 4 Optionen, Frage mit eigenem Text, Gefahr-Befehl und „Fertig"-Karte. Von jedem Zustand liegt ein Screenshot vor, den Claude angesehen und beschrieben hat (Notch-Position stimmt, nichts abgeschnitten).
5. Der Mod besteht `claude plugin validate` (nur die oben genannten Aufrufe) und `claude plugin test`.
6. Ein unabhängiger Sicherheits-Review (Subagent) meldet keine offenen Punkte zu Token, Header, Eingaben, Datei-Rechten und `settings.json`-Änderung, oder alle Punkte sind behoben.
7. `README.md` und `HANDTEST.md` liegen vor. `HANDTEST.md` ist die Checkliste für **dich**: Test im Terminal, im VS-Code-Panel, mit Alcove gleichzeitig, App beenden mitten in einer Freigabe, Deinstallation.

Nicht Teil des automatischen Loops, sondern erst nach deinem Ok: Installation nach `/Applications`, Eintrag in `~/.claude/settings.json`, Anmeldeobjekt, Mod installieren.

## 8. Offene Risiken
- Verhalten der Freigaben im **VS-Code-Panel** (Hook läuft neben dem Panel). Nur durch den Handtest sicher.
- Positionsüberschneidung mit **Alcove** beim Aufklappen. Falls nötig weicht die Karte nach unten aus oder wird schmaler.
- `AskUserQuestion` mit Mehrfachauswahl und Freitext: Doku beschreibt `answers` nur kurz. Beim Test mit echtem Claude Code prüfen.
- Hooks von Subagenten und im Hintergrund laufenden Sitzungen: Karte muss sie der richtigen Sitzung zuordnen.
- Mod-API ist Early Access und kann sich ändern.
