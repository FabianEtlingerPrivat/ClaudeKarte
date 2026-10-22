# Sicherheits-Review v2 (Abnahme-Punkt 6)

Ein unabhängiger Subagent hat die neuen Teile von v2 (`git diff b85d0db..HEAD`) nur lesend geprüft. Seine Proben liefen gegen eine eigene App-Instanz (Port 53291, `--no-hotkey`, `CLAUDEKARTE_HOME=.work/review-v2/home`) und mit eigenen AppKit-Probeprogrammen unter `.work/review-v2/probe/`. Die installierte App (Port 53210), `/Applications` und `~/.claude/settings.json` hat er nicht angefasst.

Prüfpunkte laut PLAN-V2.md:
1. Tastatur, Abbrechen, Stoppen und Blättern führen nie zu einem `allow` ohne bewusste Bestätigung
2. Ein Enter im Terminal kann nie auf der Karte landen
3. Die Test-API bleibt ohne `--test-api` aus
4. Menütexte sind gesäubert
5. Sonstiges in den neuen Teilen

## Runde 1 (Stand Commit 374b388)

| Nr. | Schwere | Befund (kurz) | Behebung (Commit 8ae94d7) |
| --- | --- | --- | --- |
| 1 | mittel | Halten zum Erlauben lief nach Fokusverlust weiter. Nach 1,2 s erlaubte der Zeitgeber auch ohne Loslassen (per Test-API nachgestellt: `phase: down` ohne `up` → `allow`). | Erlaubt wird nur noch beim **Loslassen** nach ≥1,2 s. Der Zeitgeber zeigt nur „bereit“ an. Fokusverlust (`didResignKey`) und Fokus-Abgabe brechen das Halten ab. Tests: `missingKeyUpNeverAllows`, `focusLossDuringHoldNeverAllows`, `holdViaTestAPINeedsRelease`. |
| 2 | niedrig–mittel | keyUp mit ⌘/⌃/⌥ wurde verschluckt und beendete das Halten nicht. | keyUp geht immer an die Logik. keyDown mit Modifier bricht das Halten ab. |
| 3 | Hinweis | Rennen zwischen Zeitgeber und keyUp bei hängendem Hauptthread. | Halten und Sperre werden mit den Zeitstempeln der Tastenereignisse gemessen. Der Zeitgeber erlaubt nie. |
| 4 | mittel | Demo-Einträge wirkten auf echte offene Karten (Markierung, Fokus, eigener Text). | `frontDemoCard`: Die Demo-Karte kommt nach vorn, alle Zugriffe gehen nur auf ihre ID. Demos holen keinen Fokus (nur im Screenshot-Lauf rein optisch). |
| 5 | niedrig | `becomesKeyOnlyIfNeeded` allein reichte nicht. Mit einem Textfeld oder auswählbarem Text machte jeder Klick das Panel zum Key-Window. | `FirstClickHostingView.needsPanelToBecomeKey = false`, `.textSelection` entfernt. Probe `.work/probe-v2/keyprobe.swift`: Klick auf Knopf → Key-Window `false`, Klick ins Textfeld → `true`. |
| 6 | niedrig | `clickCount` wurde bei Tastenereignissen gelesen (ObjC-Ausnahme, Enter im Textfeld sendete nie). | `clickCount` nur noch bei `leftMouseDown/Up`. |
| 7 | niedrig | Eine Wahl „Erlauben“ blieb über Fokuswechsel erhalten (unsichtbar). | `appear(id)`: Kommt eine Freigabe nach vorn oder wird der Fokus geholt, gilt wieder Ablehnen. Test `appearResetsChoiceForTheCard`. |
| 8 | Hinweis | Fragen haben keine sichere Vorauswahl (Enter = erste Option, wie in Claude Code). | Gewollt. In README unter Sicherheit dokumentiert. |
| 9 | Hinweis | Mausklick ohne 0,5-s-Sperre nach dem Wechsel zur nächsten Frage. | `click(id)` prüft auch `pageShownAt`. |
| 10 | niedrig | `~/.claudekarte/hotkey` folgte Symlinks, las FIFOs blockierend, erlaubte `ctrl+r`. | `open(O_NOFOLLOW\|O_NONBLOCK)`, nur reguläre Datei bis 256 Byte, mindestens zwei Modifikatoren inkl. ⌃ oder ⌘. Tests für Symlink, FIFO, Größe und `ctrl+r`. |
| 11 | Hinweis | `GlobalHotKey` ohne Abmelden beim Freigeben (Carbon hält einen nicht zählenden Zeiger). | `isolated deinit { unregister() }` |
| 12 | Hinweis | Der Screenshot-Lauf holt sich für etwa 150 ms echt den Fokus (Fokus-Probe). | Bleibt so, weil es den Beleg für Key-Window und „App vorn bleibt vorn“ liefert. Steht in ABNAHME-V2.md als Nebenwirkung. |

Bewertung des Reviewers in Runde 1:
- Prüfpunkte 3 und 4: keine offenen Punkte.
- Prüfpunkte 1, 2 und 5: offen, wegen der Befunde oben.

## Runde 2 (Nachprüfung, Stand Commit 8ae94d7)

Gemacht hat der Reviewer:
- `CONFIG=release scripts/build.sh`: ohne Fehler, keine Warnungen in eigenen Dateien
- `swift test`: 194 Tests grün
- Live-Proben gegen eine eigene Instanz
- AppKit-Probe `probe6.swift`

Ergebnis je Befund:

| Nr. | Ergebnis (gekürzt) |
| --- | --- |
| 1 | behoben. Live: Enter `phase:down` ohne `up` und 2 s warten → keine Entscheidung, Karte bleibt offen (früher kam nach 1,5 s `allow`). |
| 2 | behoben. keyUp geht immer an die Logik, keyDown mit Modifier bricht das Halten ab. |
| 3 | behoben. Live: Loslassen nach 0,5 s → `holdCancelled`, nach 1,4 s → `allow`. |
| 4 | zum größten Teil behoben (Rest: N1) |
| 5 | behoben. probe6: Ein Klick auf einen Knopf macht das Panel trotz Textfeld nicht zum Key-Window, ein Klick ins Textfeld schon. |
| 6, 7, 9, 10, 11 | behoben. Zu 7 live: ↑ auf Karte 1, zu Karte 2 und zurück, Enter → `denied`. |
| 8, 12 | als gewollt bzw. als bekannte Nebenwirkung akzeptiert |

Neuer Befund:
- **N1, niedrig:** Sechs Demo-Einträge (`freigabe`, `gefahr`, `frage`, `warteschlange`, `lang`, `breit`) holten ihre Karte nicht nach vorn. Bei offener echter Karte stand diese weiter vorn.
- Behoben in Commit cdd4307: Am Ende von `showDemo` kommt die erste Demo-Karte nach vorn, sobald die vordere Karte keine Demo-Karte ist.

## Runde 3 (Nachprüfung N1, Stand Commit cdd4307)

> **N1 behoben: ja.** … **Neue Probleme: nein.** … `select` setzt `currentShownAt` neu (0,5-s-Sperre greift) und `storeChanged` ruft `appear` auf (Vorauswahl Ablehnen) – beides sicherheitsgerichtet.

Schlussbewertung des Reviewers (wörtlich):

1. „Tastatur, Abbrechen, Stoppen und Blättern führen nie zu einem `allow` ohne bewusste Bestätigung: keine offenen Punkte.“
2. „Ein Enter im Terminal kann nie auf der Karte landen: keine offenen Punkte; das echte Tastatur-Routing an andere Apps bleibt ein Handtest-Punkt.“
3. „Die Test-API (/test/state, /test/act inkl. cancel, stop, select, key) bleibt ohne --test-api aus: keine offenen Punkte.“
4. „Menütexte (MenuModel, NSMenu, Tooltips) sind gesäubert: keine offenen Punkte.“
5. „Sonstiges Sicherheitsrelevantes in den neuen Teilen: keine offenen Punkte (Befund 12 als bekannte Nebenwirkung des Screenshot-Laufs akzeptiert).“

> Der Hinweis zum Handtest bei Punkt 2 schränkt die Bewertung nicht ein, sondern benennt nur, was sich lesend und per Test-API nicht prüfen lässt.

Die Handtest-Punkte, die der Reviewer nennt, stehen in HANDTEST.md, Abschnitte 10 und 11:
- Fokus-Abgabe an Terminal bzw. VS Code
- Enter halten und dabei ⌘⇥ oder Klick ins Terminal
- Klick auf Knöpfe bei offenem Textfeld
- IME-Enter

Eigene Probe zu Befund 5 (`.work/probe-v2/keyprobe.swift`, Ausgabe):

```
Host needsPanelToBecomeKey: false
Knopf ausgelöst
nach Klick auf Knopf (Textfeld vorhanden): Key-Window = false
nach Klick ins Textfeld: Key-Window = true Erster Responder ist NSTextView: true
```
