# ClaudeKarte v2: Tastatur-Bedienung, Abbrechen, Blättern, Zähler in der Menüleiste

Stand: 2026-10-22. Grundlage: der Plan aus `~/.claude/plans/vectorized-launching-meerkat.md` (Stand vor 10:23, danach wurde die Datei von einer anderen Sitzung überschrieben) und die Anforderungen aus dem `/goal` dieser Sitzung. v1 ist in [PLAN.md](PLAN.md), [README.md](README.md) und [ABNAHME.md](ABNAHME.md) beschrieben.

## Context
ClaudeKarte (v1, `~/Projekte/claude-karte`, installiert in `/Applications`) zeigt Freigaben und Fragen unter der Notch. Zwei Dinge fehlen:
- Eine Frage lässt sich nicht **abbrechen** wie mit Esc im normalen Claude Code.
- Man **sieht nicht auf einen Blick, wie viele Karten offen sind** und welche Sitzung was will. Heute ändert sich nur das Menüleisten-Symbol, und die Karten kommen strikt „älteste zuerst“.

Dazu kommt die **Tastatur-Bedienung wie in Claude Code**.

## Entscheidungen
1. **Frage abbrechen = wie Esc:** Die Frage wird abgelehnt **und Claude hält an** (der Zug endet, Claude wartet auf dich).
2. **Freigaben:** zusätzlich **„Stoppen“** (ablehnen und Claude anhalten).
3. **Überblick:** **Zahl am Menüleisten-Symbol** (Anzahl offener Karten, orange, solange etwas wartet).
4. **Klick aufs Symbol:** ein Menü mit **Sitzungen und ihren offenen Karten**. Ein Klick auf eine offene Karte holt genau diese nach vorn.
5. **Je Sitzung im Menü:** **Status mit Werkzeug** (z. B. „arbeitet · Bash“) und **Anzahl offener Karten**.
6. **Mehrere offene Karten:** **Blättern „‹ 1 von 3 ›“** statt nur die älteste.
7. **Tastatur-Bedienung wie in Claude Code** (Einzelheiten unter Anforderung a).

## Anforderungen

**(a) Tastatur wie in Claude Code.**
- Den Fokus holt ein globales Kürzel **⌃⌥Leertaste** (Carbon `RegisterEventHotKey`, ohne Bedienungshilfen-Recht). Das nicht aktivierende Panel wird Key-Window, die App vorne bleibt vorne.
- Ohne Kürzel landet nie eine Taste auf der Karte.
- Hat die Karte den Fokus, zeigt sie einen sichtbaren **Leuchtrand**.
- Den Fokus gibt sie ab, wenn keine Karte mehr offen ist. Bei weiteren offenen Karten bleibt er.
- **Freigabe:** ↑↓ wählt *Erlauben / Ablehnen / Stoppen / Im Terminal*, Enter bestätigt. Vorauswahl ist **Ablehnen**. Bei gefährlichen oder langen Befehlen (`requiresHold` bzw. `mustHold`) erlaubt Enter nur nach **1,2 s Halten**.
- **Frage:** ↑↓ wählt die Option, **1–4** wählt direkt (Einfachauswahl sendet sofort, Mehrfachauswahl schaltet um), **Leertaste** schaltet bei Mehrfachauswahl um, **Enter** sendet. Die letzte Zeile „Eigene Antwort …“ öffnet mit Enter das Textfeld; Enter sendet, Esc verlässt das Feld.
- **Esc** = abbrechen (Frage: Abbrechen + anhalten, Freigabe: Stoppen). **← →** = blättern.
- Wiederholte Tasten (`isARepeat`) bestätigen nie. Die 0,5-s-Sperre nach einem Kartenwechsel gilt auch für Tasten.
- Die Logik steckt als reine, testbare Zustandsmaschine **`CardKeyboard`** in KarteCore. Die Fußzeile der Karte zeigt die Tasten an.

**(b) Frage abbrechen wie Esc:** neuer Knopf **„Abbrechen“**. Antwort der App:
```json
{"continue":false,"stopReason":"Frage in ClaudeKarte abgebrochen.","hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Der Nutzer hat die Frage abgebrochen."}}
```
Laut Doku (code.claude.com/docs/en/hooks) gilt: „`continue: false` … Claude stops processing entirely after the hook runs“, auch bei PreToolUse.

**(c) Freigaben:** neuer Knopf **„Stoppen“** (rot, Tooltip „Ablehnen und Claude anhalten“). Antwort der App: `decision: {"behavior":"deny","message":…,"interrupt":true}`. Laut Doku: „`interrupt`: For "deny" only: if true, stops Claude“.

**(d) Mehrere offene Karten:** Blättern „‹ 1 von 3 ›“ mit dem Projekt der jeweiligen Karte.
- Neu im Store: `selectedID`, `select`, `selectNext`, `selectPrevious`.
- Wird eine gewählte Karte erledigt, rückt die nächste nach.
- Der UI-Zustand (Auswahl, getippter Text) wird je Karte gespeichert und bleibt beim Blättern erhalten.

**(e) Menüleiste:**
- Die Zahl offener Karten steht neben dem Symbol; solange etwas wartet, ist das Symbol orange.
- Ein Klick öffnet ein Menü: je Sitzung Projekt, Status mit Werkzeug (`SessionInfo.statusText`) und „N offen“, darunter die offenen Karten (Texte gekürzt und gesäubert über `TextTools.display`). Ein Klick auf eine Karte ruft `select(id)` auf und holt sie nach vorn.
- Die Logik steckt als reines, testbares **`MenuModel`** in KarteCore.

**(f) Test-API** (nur mit `--test-api`): neue Aktionen `cancel`, `stop`, `select` und `key`. `key` läuft durch dieselbe `CardKeyboard`-Logik.

**(g) Demo-Menü und `scripts/screenshots.sh`** bekommen neue Zustände: Frage mit Abbrechen und Tastatur-Fokus, Freigabe mit Stoppen und markierter Vorauswahl, Warteschlange mit ‹ ›. Dazu ein Abbild des Menüleisten-Knopfs mit Zahl (`cacheDisplay`).

**(h) Grundregel aus v1:** nie ein `allow` ohne bewusste Bestätigung. Abbrechen und Stoppen sind immer Ablehnungen. Keine Änderung an `~/.claude/settings.json` nötig, die Hooks bleiben gleich.

## Wiederverwenden (bestehender Code)
- `Sources/KarteCore/KarteStore.swift`: `resolve(_:_:body:)` und `finish` für die neuen Aktionen; `Resolution` um `.cancelled` und `.stopped` erweitern; `allow`, `deny` und `answer` als Muster.
- `Sources/KarteCore/HookModels.swift` → `HookReply`: neue Bausteine `askCancel()` und `permissionDenyAndStop(message:)` im Stil von `permissionDeny`.
- `Sources/KarteCore/HookRouter.swift` → `TestAPI.act`: Aktionen `cancel`, `stop`, `select`, `key`; `state` zeigt die gewählte Karte.
- `Sources/ClaudeKarte/AppController.swift`: `currentDisplay` auf die gewählte Karte umstellen; `updateStatusIcon` und `rebuildMenu` für Zahl und Menü; `click(_:)` (0,5-s-Sperre) für alle neuen Knöpfe; Demo-Einträge `demoEntries` und `showDemo`.
- `Sources/ClaudeKarte/CardViews.swift`: `CardHeader` wird zu „‹ 1 von 3 ›“ mit Knöpfen; `QuestionView` und `PermissionView` bekommen die neuen Knöpfe; der Bedienzustand liegt **je Karte** (nach Karten-ID).
- `SessionInfo.statusText` und `KarteStore.sortedSessions` für das Menü.
- Tests: `StoreTests.swift` (`hook`, `CapturedSink`), `RouterTests.swift`, E2E `scripts/e2e.py` (`Responder`, `KarteApp`, `host_args`), `scripts/screenshots.sh`, `scripts/abnahme.sh`.

## Neue Teile
- **`KarteStore`:** `selectedID`, `select(_:)`, `selectNext()`, `selectPrevious()`; `current` liefert die gewählte Karte, sonst die älteste; wird die gewählte erledigt, rückt die nächste an derselben Stelle nach; `cancelQuestion(_:)`, `denyAndStop(_:)`, `pendingCount(sessionID:)`.
- **`MenuModel`** (rein, testbar): Zahl offener Karten; je Sitzung Projekt, `statusText`, Anzahl offen; darunter die offenen Karten (gekürzt und gesäubert).
- **Menüleiste:** Zahl neben dem Symbol, wenn mehr als 0 Karten offen sind; Symbol orange, solange etwas wartet; Klick auf eine offene Karte ruft `select(id)` auf.
- **Karte:** Frage mit Knopf „Abbrechen“ neben „Im Terminal“; Freigabe mit „Stoppen“ neben „Ablehnen“ (rot, Tooltip); Kopfzeile „‹ 1 von 3 ›“ mit Projekt der jeweiligen Karte; Tastatur-Hinweis in der Fußzeile, z. B. „⌃⌥␣ Tastatur · ↑↓ wählen · ↵ bestätigen · esc abbrechen“.
- **`CardKeyboard`** in KarteCore (reine Zustandsmaschine): nimmt Taste und aktuelle Karte und liefert eine Aktion (Auswahl bewegen, bestätigen, Ziffer, Umschalten, Abbrechen, Blättern, Textfeld öffnen, Enter-Halten beginnen oder enden). Vorauswahl „Ablehnen“; Erlauben per Enter bei `requiresHold`/`mustHold` nur nach 1,2 s Halten; `isARepeat` zählt nie als Bestätigung; 0,5-s-Sperre nach Kartenwechsel auch für Tasten.
- **Globales Kürzel** per Carbon `RegisterEventHotKey`; macht das nicht aktivierende Panel zum Key-Window. Ist die letzte Karte erledigt oder wird Esc ohne Karte gedrückt, gibt das Panel den Fokus ab; solange weitere Karten offen sind, bleibt er. Die Tastenbelegung ist im Menü sichtbar; das Kürzel lässt sich über eine Datei in `~/.claudekarte` ändern (kein Eingriff in Claude Code).
- **Test-API:** `key` (z. B. `{"action":"key","key":"down"}`) durch dieselbe Logik.
- **Demo:** Warteschlange mit Pfeilen, Frage mit „Abbrechen“ und Fokus, Freigabe mit „Stoppen“ und markierter Vorauswahl.

## Schritte (je ein Git-Commit)
| Nr. | Inhalt |
| --- | --- |
| V1 | Kern: `Resolution.cancelled/.stopped`, `HookReply.askCancel/permissionDenyAndStop`, `cancelQuestion`, `denyAndStop`, `pendingCount`, Test-API `cancel`/`stop`, Tests |
| V2 | Auswahl und Blättern im Store (`selectedID`, `select*`, Nachrücken), Test-API `select`, Tests |
| V3 | `CardKeyboard` + Bedienzustand je Karte, globales Kürzel, Fokus-Regeln, Test-API `key`, Tests |
| V4 | `MenuModel`, Zahl und Farbe in der Menüleiste, Menü mit Sitzungen und Karten, Tests |
| V5 | Oberfläche (Knöpfe, ‹ › , Leuchtrand, Fußzeile), Demo-Zustände, Screenshots inkl. Menüleisten-Knopf |
| V6 | Ende-zu-Ende mit echtem `claude -p` (neue Fälle + alle 14 alten) |
| V7 | Unabhängige Sicherheits-Nachprüfung, README.md, HANDTEST.md, ABNAHME-V2.md |

## Abnahme (Belege in `ABNAHME-V2.md`)
Fertig ist es erst, wenn `ABNAHME-V2.md` zu jedem Punkt einen echten Beleg enthält (Ausgabe des Befehls oder Pfad eines Screenshots, der angesehen und beschrieben wurde):
1. `xcodebuild` ohne Fehler und ohne Warnungen eigener Dateien.
2. Alle Unit-Tests grün (Swift und Python), inkl. neuer Tests für:
   - Abbrechen und Stoppen (Antwortformate laut Doku, nie `allow`)
   - Blättern und Nachrücken
   - `MenuModel`
   - `CardKeyboard`: Vorauswahl Ablehnen, Enter-Halten bei Gefahr, Wiederholtasten bestätigen nie, Sperre nach Kartenwechsel, Ziffern, Leertaste, Esc, Textfeld
3. Ende-zu-Ende mit echtem `claude -p` (`scripts/e2e.py`, eigener Port, `CLAUDEKARTE_HOME` unter `.work`):
   - Frage abbrechen beendet den Zug ohne weitere `tool_use` (`stream-json` prüfen)
   - „Stoppen“ verhindert den Befehl ohne neuen Versuch
   - Blättern beantwortet die zweite offene Karte zuerst, jede Antwort landet in der richtigen Sitzung
   - Tastatur über `key`: ↓ ↓ Enter ergibt die dritte Option, Ziffer 2 wählt Option 2, Enter bei Freigabe lehnt ab (Befehl läuft nicht), ↑ Enter erlaubt (Befehl läuft), Esc bricht eine Frage ab und hält an
   - Alle 14 bisherigen Fälle bleiben grün.
4. Screenshots der neuen Demo-Zustände und des Menüleisten-Knopfs mit Zahl, angesehen und beschrieben (Notch-Lage stimmt, nichts abgeschnitten).
5. `claude plugin validate` und `claude plugin test` für `mod/karte-send` weiter grün.
6. Ein unabhängiger Sicherheits-Review (Subagent, nur lesend) der neuen Teile meldet keine offenen Punkte oder alle sind behoben, insbesondere:
   - Tastatur, Abbrechen, Stoppen und Blättern führen nie zu einem `allow` ohne bewusste Bestätigung
   - ein Enter im Terminal kann nie auf der Karte landen
   - die Test-API bleibt ohne `--test-api` aus
   - Menütexte sind gesäubert
7. `README.md` und `HANDTEST.md` sind aktualisiert. Neue Handtest-Punkte: echtes Menü; globales Kürzel holt und gibt den Fokus richtig ab (danach gehört die Tastatur wieder dem Terminal); Pfeile/Enter/Halten/Ziffern/Esc in der Karte; Abbrechen im Terminal und im VS-Code-Panel.

## Regeln
- nur in `~/Projekte/claude-karte` arbeiten
- `~/.claude/settings.json`, Alcove und den Obsidian-Vault nicht anfassen; keine `claude`-Sitzung mit eigenen Einstellungen starten (immer `--setting-sources project`), weil der eigene `SessionEnd`-Hook sonst in den Vault schreibt
- die installierte App in `/Applications` nicht überschreiben und nicht beenden; Tests nur mit eigenem Port; das Aktualisieren der Installation passiert erst nach ausdrücklichem Ok ganz am Ende
- kein sudo
- keine Netzverbindungen außer 127.0.0.1, dem Lesen von Doku und den API-Aufrufen von `claude -p` im Ende-zu-Ende-Test
- was sich nicht automatisch prüfen lässt, kommt in `HANDTEST.md` und gilt nicht als erledigt
- bei einem Blocker erst eine andere Lösung versuchen und nie Belege erfinden
