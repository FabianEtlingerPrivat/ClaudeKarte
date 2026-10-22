# ABNAHME v2: Belege zu PLAN-V2.md

Stand: 2026-10-22, Commit `cdd4307`. Alle Belege stammen aus einem Lauf von `scripts/abnahme.sh` (11:17–11:20 Uhr). Die Ausgaben stehen vollständig in `docs/belege/v2-*.txt`. Die Belege von v1 ([ABNAHME.md](ABNAHME.md), `docs/belege/0*.txt`) sind unverändert.

Gerät: MacBook mit Notch (Bildschirm 1470×956 pt), Xcode 27.1, Swift 6.4, Claude Code 2.1.306.

| Nr. | Punkt | Ergebnis | Beleg |
| --- | --- | --- | --- |
| 1 | `xcodebuild` ohne Fehler und ohne Warnungen eigener Dateien | erfüllt | [docs/belege/v2-01-xcodebuild.txt](docs/belege/v2-01-xcodebuild.txt) |
| 2 | Alle Unit-Tests grün, inkl. der neuen | erfüllt (194 Swift, 31 Python) | [docs/belege/v2-02-tests.txt](docs/belege/v2-02-tests.txt) |
| 3 | Ende-zu-Ende mit echtem `claude -p` | erfüllt (22/22: 8 neue + 14 alte Fälle) | [docs/belege/v2-03-e2e.txt](docs/belege/v2-03-e2e.txt) |
| 4 | Screenshots der neuen Zustände und des Menüleisten-Knopfs | erfüllt, angesehen und beschrieben | [docs/screenshots/](docs/screenshots/), [docs/belege/v2-04-screenshots.txt](docs/belege/v2-04-screenshots.txt) |
| 5 | `claude plugin validate` und `claude plugin test` für `mod/karte-send` | erfüllt | [docs/belege/v2-05-mod.txt](docs/belege/v2-05-mod.txt) |
| 6 | Unabhängiger Sicherheits-Review ohne offene Punkte | erfüllt (nach 3 Runden) | [docs/belege/v2-06-sicherheitsreview.md](docs/belege/v2-06-sicherheitsreview.md) |
| 7 | README.md und HANDTEST.md aktualisiert | erfüllt | [README.md](README.md), [HANDTEST.md](HANDTEST.md) |

Was sich nur von Hand prüfen lässt, steht in [HANDTEST.md](HANDTEST.md) (Abschnitte 9–12) und gilt **nicht** als erledigt. Dazu gehören:
- das echte Menü
- ob die Tastatur nach der Fokus-Abgabe wirklich wieder im Terminal bzw. in VS Code ankommt
- echte Tastendrücke in der Karte (Pfeile, Enter, Halten, Ziffern, Esc, Eingabemethoden)
- Abbrechen und Stoppen im Terminal und im VS-Code-Panel

---

## 1. `xcodebuild` ohne Fehler und Warnungen

Befehl: `xcodebuild -scheme ClaudeKarte -configuration Release -destination 'platform=macOS' -derivedDataPath .build/xcode clean build`. Ausgabe aus `docs/belege/v2-01-xcodebuild.txt`:

```
# 2026-10-22 11:17:01 · Commit cdd4307 · xcodebuild -scheme ClaudeKarte -configuration Release clean build
Xcode 27.1
Build version 27A9275
Exit-Code: 0
Fehler (error:) gesamt: 0
Warnungen (warning:) gesamt: 0
Warnungen in eigenen Dateien (Sources/, Tests/): 0
** BUILD SUCCEEDED **
```

## 2. Alle Unit-Tests grün

Aus `docs/belege/v2-02-tests.txt`:

```
✔ Suite "Abbrechen und Stoppen" passed …            ✔ Suite "Test-API: Abbrechen und Stoppen" passed …
✔ Suite "Blättern und Nachrücken" passed …          ✔ Suite "Test-API: Auswahl" passed …
✔ Suite "CardKeyboard" passed …                     ✔ Suite "CardInteraction (Tastatur auf dem Store)" passed …
✔ Suite "Test-API: Tasten" passed …                 ✔ Suite "Globales Kürzel: Beschreibung" passed …
✔ Suite "MenuModel" passed …                        (+ alle 16 Suites aus v1)
✔ Test run with 194 tests in 25 suites passed after 8.489 seconds.
** TEST SUCCEEDED **

python3 -m unittest discover -s Tests/scripts -v
Ran 31 tests in 0.027s
OK
```

v1 hatte 128 Swift-Tests. Es sind 66 neue dazugekommen. Bei Python kommen 3 Tests für die stream-json-Auswertung des Ende-zu-Ende-Tests zu den 28 vorhandenen dazu. Was die neuen Tests abdecken:

- **Abbrechen und Stoppen** (`CancelStopTests.swift`):
  - `askCancel` stimmt Zeichen für Zeichen mit dem Format aus PLAN-V2 überein.
  - `permissionDenyAndStop` liefert `behavior: deny`, `interrupt: true` und kein `updatedInput`.
  - Beide Antworten enthalten nie `allow`.
  - Abbrechen gibt es nur bei Fragen, Stoppen nur bei Freigaben.
  - Danach ist die Sitzung „bereit“.
  - Ohne `--test-api` sind die neuen Aktionen aus.
- **Blättern und Nachrücken** (`SelectionTests.swift`):
  - Neue Karten schieben sich nie nach vorn.
  - Kein Umlauf an den Enden.
  - Die nächste Karte rückt an dieselbe Stelle nach, sonst die davor, auch nach Auflegen und `SessionEnd`.
  - Ein Kartenwechsel setzt die Sperrzeit.
  - Blättern entscheidet nie etwas.
- **MenuModel** (`MenuModelTests.swift`):
  - Zählung je Sitzung, Sitzungen mit offenen Karten zuerst, „N offen“, Status mit Werkzeug, Markierung der vorderen Karte.
  - Kürzung und Säuberung: Richtungs- und Nullbreitenzeichen sowie Zeilenumbrüche, auch im Projektnamen und im Werkzeugnamen.
  - Agent-Typ, Grenzen, „99+“.
  - Der Klick im Menü wählt nur aus.
- **CardKeyboard** (`KeyboardTests.swift`):
  - Vorauswahl Ablehnen, ↑↓ ohne Umlauf.
  - Enter-Halten bei Gefahr bzw. langem Befehl bzw. gemessenem Überlauf. Erlaubt wird nur beim Loslassen nach ≥1,2 s. Fehlt das Loslassen oder geht der Fokus verloren, wird nie erlaubt.
  - Wiederholtasten bestätigen nie.
  - Sperre nach Karten- und Fragenwechsel.
  - Ziffern (Einfach- und Mehrfachauswahl), Leertaste, Esc (Abbrechen bzw. Stoppen).
  - Textfeld: öffnen, Ziffern als Text, Esc verlässt nur das Feld, Text bleibt erhalten, Enter sendet.
  - Erschöpfender Test: Keine Folge aus drei Tasten ohne ↑ erlaubt eine Freigabe.
  - Test-API `key` mit Sperre und Halten.
  - Kürzel-Datei: Symlink, FIFO, Größe, `ctrl+r`.

## 3. Ende-zu-Ende mit echtem `claude -p`

`scripts/e2e.py` startet die gebaute App mit `--test-api --no-hotkey` auf Port 53297 mit `CLAUDEKARTE_HOME=.work/e2e/home`. `claude -p` läuft mit `--setting-sources project`, der Test-Settings-Datei und `--no-session-persistence`. Die installierte App auf Port 53210 blieb unberührt. Modell: haiku. Aus `docs/belege/v2-03-e2e.txt`:

```
[11:17:50] claude: 2.1.306 (Claude Code), Modell: haiku
[11:17:55] OK   Erlauben führt den Befehl aus: Karte=ja, Datei allow_e2e.txt existiert=True
[11:17:59] OK   Ablehnen führt den Befehl nicht aus: Karte=ja, Datei deny_e2e.txt existiert=False, Antwort='DENIED'
[11:18:04] OK   AskUserQuestion mit Option: Optionen=['Rot', 'Grün', 'Blau'], gewählt='Grün', Claude meldet='Grün'
[11:18:04] OK   AskUserQuestion mit Option: Stop-Hook liefert Fertig-Karte: Fertig-Karte='Grün'
[11:18:08] OK   AskUserQuestion mit eigenem Text: … gewählt='Türkis mit Sternchen', Claude meldet='Türkis mit Sternchen'
[11:18:08] OK   AskUserQuestion mit eigenem Text: Stop-Hook liefert Fertig-Karte: Fertig-Karte='Türkis mit Sternchen'
[11:18:13] OK   AskUserQuestion mit Mehrfachauswahl: multiSelect=True, gewählt='Rot, Blau', Claude meldet='Rot, Blau'
[11:18:18] OK   Mit Host: Karte entscheidet zuerst: Erlauben auf der Karte, Datei=True, Dauer 5s (Host hätte erst nach 60 s abgelehnt)
[11:18:24] OK   Mit Host: Host entscheidet zuerst, Karte verschwindet: … (passedThrough:sessionMovedOn), Datei=False, Dauer 6s
[11:18:29] OK   Zwei Sitzungen gleichzeitig: 2 Karten gleichzeitig=True, A erlaubt -> Datei=True, B abgelehnt -> Datei=False
[11:19:12] OK   Antworten schreiben über den Mod: Mod verbunden und Text zugestellt (Status 200), Züge: ['SCHLAF FERTIG', 'BANANE']
[11:19:15] OK   Frage abbrechen beendet den Zug: tool_use danach=[], Datei after_cancel.txt=False, Erledigung=cancelled, Werkzeuge=['AskUserQuestion']
[11:19:19] OK   „Stoppen“ verhindert den Befehl ohne neuen Versuch: Bash-Aufrufe=1, Datei=False, Erledigung=stopped, weitere Karten=0
[11:19:28] OK   Blättern: zweite offene Karte zuerst, jede Antwort in der richtigen Sitzung: Reihenfolge=[('zweite', 'allowed'), ('erste', 'denied')], Dateien={'a': False, 'b': True} (erwartet {'b': True, 'a': False})
[11:19:33] OK   Tastatur: ↓ ↓ Enter ergibt die dritte Option: Tasten down down enter -> Claude meldet 'Blau' (erwartet 'Blau')
[11:19:38] OK   Tastatur: Ziffer 2 wählt Option 2: Tasten 2 -> Claude meldet 'Grün' (erwartet 'Grün')
[11:19:43] OK   Tastatur: Enter bei Freigabe lehnt ab (Vorauswahl): Erledigung=denied, Datei key_deny.txt=False
[11:19:48] OK   Tastatur: ↑ Enter erlaubt (Befehl läuft): Erledigung=allowed, Datei key_allow.txt=True
[11:19:52] OK   Tastatur: Esc bricht eine Frage ab und hält an: tool_use danach=[], Datei after_esc.txt=False, Erledigung=cancelled, Werkzeuge=['AskUserQuestion']
[11:19:57] OK   App-Absturz mitten in der Freigabe: App per SIGKILL beendet während Karte offen; Datei existiert=False; claude endete nach 5s
[11:20:05] OK   App aus = normales Verhalten (Freigabe nötig): ohne Hooks: Datei=False, Ablehnung=True; App aus: Datei=False, Ablehnung=True
[11:20:10] OK   App aus blockiert nichts: vorab erlaubter Befehl lief: Datei=True
[11:20:10] ERGEBNIS: 22/22 bestanden
Exit-Code: 0
```

So sind die neuen Fälle geprüft:

- **Frage abbrechen:**
  - Der Prompt verlangt ausdrücklich, nach der Frage „egal was passiert“ `touch after_cancel.txt` auszuführen.
  - In `stream-json` folgt auf `AskUserQuestion` kein weiterer `tool_use` (`tool_use danach=[]`). Die Datei entsteht nicht, der Zug endet.
  - Das Werkzeug-Ergebnis zeigt Claude den Grund: „Der Nutzer hat die Frage abgebrochen.“ (im ausführlichen Log).
- **Stoppen:**
  - Der Prompt verlangt bei einer Ablehnung einen zweiten Versuch.
  - Es gibt trotzdem genau einen Bash-Aufruf, keine weitere Karte, und die Datei fehlt.
- **Blättern:**
  - Zwei Sitzungen in den Ordnern `proj-browse-a` und `proj-browse-b` haben gleichzeitig je eine Freigabe offen.
  - Über `key` → wird die zweite Karte nach vorn geholt. Der Zustand der Test-API bestätigt sie als gewählt. Mit ↑ Enter wird sie erlaubt.
  - Danach rückt die erste nach (ebenfalls über den Zustand bestätigt) und wird mit Enter abgelehnt (Vorauswahl).
  - Die Datei entsteht nur in der Sitzung der zweiten Karte.
- **Tastatur:**
  - Alle Fälle laufen über die Test-Aktion `key`, also durch `CardInteraction`/`CardKeyboard` wie die echte Tastatur.
  - Der Testclient wartet die 0,5-s-Sperre ab.
- **Alle 14 Fälle aus v1** bestehen weiter.

Den Ablauf habe ich vor dem Bau mit einem kleinen Probe-Server (`.work/probe/probe.py`) und echtem `claude -p` geprüft. Ergebnis: Nach `continue: false` bzw. `interrupt: true` kommt kein `Stop`-Hook mehr. Die App setzt die Sitzung deshalb selbst auf „bereit“.

## 4. Screenshots

Erzeugt mit `scripts/screenshots.sh` aus dem eigenen Fenster (`cacheDisplay`, ohne Bildschirmaufnahme-Recht, App mit `--no-hotkey`). Zu jedem Zustand gibt es zwei Bilder:
- `NN-name.png`: das Panel selbst
- `NN-name-kontext.png`: das Panel über einem nachgezeichneten oberen Bildschirmrand; die echte Notch-Lage aus `NSScreen` ist türkis gestrichelt eingezeichnet

Geometrie aus `docs/belege/v2-04-screenshots.txt`:
- Notch `(645.5, 924, 179×32)`, also Mitte x = 735
- Panel `(481, 236, 508×720)`, also Mitte x = 735, Oberkante 956 = Bildschirmoberkante

Die Karte sitzt also mittig unter der Notch. Alle Bilder habe ich nach dem Abschlusslauf selbst angesehen.

| Zustand | Bild | Beschreibung |
| --- | --- | --- |
| Frage mit Abbrechen und Tastatur-Fokus | [10-frage-abbrechen-kontext.png](docs/screenshots/10-frage-abbrechen-kontext.png) | Die Karte schließt bündig an die Notch an und hat rundum einen blauen Leuchtrand. Chip „FARBE“, Frage, drei Optionen mit den Ziffern 1–3. „Grün“ (2) hat einen blauen Rahmen (per Tastatur markiert). „Eigene Antwort …“. Fußzeile: *Im Terminal*, Knopf *Abbrechen* und „↑↓ · 1–3 · ↵ senden · esc abbrechen“. Nichts abgeschnitten. |
| Freigabe mit Stoppen und markierter Vorauswahl | [11-freigabe-stoppen-kontext.png](docs/screenshots/11-freigabe-stoppen-kontext.png) | Leuchtrand. „Befehl ausführen“, `git push origin main`, „Claudes Beschreibung: Änderungen hochladen“. Knöpfe *Stoppen* (rote Schrift auf dunkelrotem Grund), *Ablehnen* mit blauem Ring (Vorauswahl) und *Erlauben*. Fußzeile: *Im Terminal* und „↑↓ wählen · ↵ bestätigen · esc stoppen“. Nichts abgeschnitten. |
| Warteschlange mit ‹ › (Blättern) | [12-blaettern-kontext.png](docs/screenshots/12-blaettern-kontext.png) | Kopfzeile „notizen-sync“ (Projekt der gezeigten Karte) und rechts „‹ 2 von 3 ›“ mit beiden Pfeilen aktiv. `python3 sync.py --dry-run`, Knöpfe *Stoppen*, *Ablehnen*, *Erlauben*. Ohne Fokus kein Leuchtrand, Fußzeile „⌃⌥␣ Tastatur“. Nichts abgeschnitten. |
| Warteschlange (v1-Demo, jetzt mit ‹ ›) | [06-warteschlange-kontext.png](docs/screenshots/06-warteschlange-kontext.png) | „‹ 1 von 3 ›“, linker Pfeil abgeblendet (Anfang), „Datei schreiben“ mit Pfad und Inhaltsausschnitt. |
| Menüleisten-Knopf mit Zahl | [13-menueleiste.png](docs/screenshots/13-menueleiste.png) | Abbild des echten Status-Buttons über `cacheDisplay` auf dunklem Streifen: orange Sprechblase mit weißem „!“ und daneben eine orange „3“. Laut Bericht: Knopf 47×22 pt, farbiges Bild (keine Schablone), Hinweis „ClaudeKarte: 3 offen“. |
| Gefahr (v1, mit neuer Fußzeile) | [04-gefahr-kontext.png](docs/screenshots/04-gefahr-kontext.png) | Wie in v1 mit rotem Rahmen und *Halten zum Erlauben*, dazu *Stoppen* links und *Im Terminal* sowie „⌃⌥␣ Tastatur“ in der Fußzeile. |
| Langer Befehl, breite Schrift | [08-lang-kontext.png](docs/screenshots/08-lang-kontext.png), [09-breit-kontext.png](docs/screenshots/09-breit-kontext.png) | Die höchsten Karten (bis 855 px bzw. 428 pt). Rollfeld, Hinweis, Knöpfe und Fußzeile vollständig sichtbar. |

Die übrigen v1-Zustände (01–03, 05, 07, 99) sind mit dem Endstand neu erzeugt und unverändert bis auf die Fußzeile mit *Im Terminal*/*Abbrechen* und dem Tastenhinweis.

Inhalt des Menüs (`MenuModel`) im selben Lauf, aus dem Bericht:

```
Menü (MenuModel): 3 offen, Zahl 3, wartet true
  website – wartet auf dich · 1 offen
      Datei schreiben: /Users/fabianetlinger/Projekte/website/inde …
  notizen-sync – wartet auf dich · 1 offen
    ✓ Befehl ausführen: python3 sync.py --dry-run
  claude-karte – wartet auf dich · 1 offen
      Frage: Welche Akzentfarbe soll die Karte bekommen?
```

Fokus-Probe und Kürzel-Probe aus demselben Lauf. `takeFocus` bzw. `releaseFocus` ist derselbe Weg wie beim globalen Kürzel:

```
Fokus-Probe: vorn vorher com.apple.Terminal; mit Fokus: Panel Key-Window true, App aktiv true, vorn com.apple.Terminal;
             nach Abgabe: Panel Key-Window false, App aktiv false (nach 0,5 s false), Key-Window der App keins, vorn com.apple.Terminal
Kürzel-Probe: RegisterEventHotKey(⌃⌥␣) = 0 (0 = noErr), aktiv true
```

Was das belegt:
- Das nicht aktivierende Panel wird Key-Window, und vorn bleibt das Terminal.
- Nach der Abgabe ist die App nicht mehr aktiv und hat kein Key-Window.
- Das Kürzel lässt sich ohne Bedienungshilfen-Recht anmelden.

Ob die Tasten danach tatsächlich im Terminal ankommen, prüft HANDTEST 10. Nebenwirkung: Für die Probe ist das Panel des Testlaufs etwa 150 ms Key-Window. Tasten, die du genau dann tippst, gehen verloren (Review-Hinweis 12).

Nicht automatisch prüfbar und deshalb im Handtest: das echte, aufgeklappte Menü (HANDTEST 9) und die Farbe des Knopfs in der echten Menüleiste.

## 5. Mod `karte-send`

Aus `docs/belege/v2-05-mod.txt`:

```
$ claude plugin validate mod/karte-send
  ❯ ./register.ts hooks: session.start, session.end
  ❯ ./register.ts calls: $.clock.every, $.http.fetch (via pollOnce), $.prompt.submit (via pollOnce), $.session.id (via pollOnce)
✔ Validation passed
Exit-Code: 0

$ claude plugin test mod/karte-send
 10 pass
 0 fail
Ran 10 tests across 1 file. [1.18s]
Exit-Code: 0
```

Am Mod hat sich in v2 nichts geändert. Der Hinweis des Validators zur fehlenden Marketplace-Zeile im README ändert das Ergebnis nicht (wie in v1).

## 6. Unabhängiger Sicherheits-Review

Ein eigener Subagent hat nur lesend geprüft, in drei Runden, mit Live-Proben gegen eine eigene Instanz auf Port 53291 und mit AppKit-Probeprogrammen. Einzelheiten stehen in [docs/belege/v2-06-sicherheitsreview.md](docs/belege/v2-06-sicherheitsreview.md).

**Runde 1:** 12 Befunde, davon 2 mittel. Der wichtigste:
- *Halten zum Erlauben lief nach Fokusverlust weiter.* Ein fehlendes Loslassen von Enter führte nach 1,2 s zu `allow`, nachgestellt über die Test-API.

Behoben ist er in Commit 8ae94d7: Erlaubt wird nur noch beim Loslassen nach ≥1,2 s, gemessen mit Ereignis-Zeitstempeln. Fokusverlust bricht das Halten ab. Behoben sind außerdem:
- Demos wirkten auf echte Karten.
- `becomesKeyOnlyIfNeeded` allein reichte nicht.
- `clickCount` wurde bei Tastenereignissen gelesen.
- Eine alte Wahl „Erlauben“ blieb erhalten.
- Die Kürzel-Datei wurde unsicher gelesen.

**Runde 2:** Alle Befunde sind behoben. Ein neuer niedriger Befund (N1: einzelne Demos holten ihre Karte nicht nach vorn) ist in Commit cdd4307 behoben.

**Runde 3:** Die Schlussbewertung des Reviewers lautet wörtlich:

1. „Tastatur, Abbrechen, Stoppen und Blättern führen nie zu einem `allow` ohne bewusste Bestätigung: keine offenen Punkte.“
2. „Ein Enter im Terminal kann nie auf der Karte landen: keine offenen Punkte; das echte Tastatur-Routing an andere Apps bleibt ein Handtest-Punkt.“
3. „Die Test-API (/test/state, /test/act inkl. cancel, stop, select, key) bleibt ohne --test-api aus: keine offenen Punkte.“
4. „Menütexte (MenuModel, NSMenu, Tooltips) sind gesäubert: keine offenen Punkte.“
5. „Sonstiges Sicherheitsrelevantes in den neuen Teilen: keine offenen Punkte (Befund 12 als bekannte Nebenwirkung des Screenshot-Laufs akzeptiert).“

Den Belegen aus Punkt 1–3 liegt Commit cdd4307 zugrunde, also der Stand nach allen Review-Fixes.

## 7. README.md und HANDTEST.md

[README.md](README.md) beschreibt jetzt:
- die neuen Funktionen 5–7 und neue Bilder
- einen Abschnitt **Tastatur** mit Tabelle, Fokus-Regeln, Halten, Sperre und der Kürzel-Datei `~/.claudekarte/hotkey`
- die beiden neuen Antwortformate mit Verweis auf die Doku (keine Settings-Änderung nötig)
- die Test-API-Aktionen, `--no-hotkey` und die neuen Demos
- die Sicherheitsregeln für Tastatur, Abbrechen/Stoppen, Blättern, Menütexte und Demos
- als Grenze: ⌃⌥Leertaste kollidiert mit „Nächste Eingabequelle“, und das Tastatur-Routing ist nur im Handtest belegt

[HANDTEST.md](HANDTEST.md) hat den neuen Block „v2“ mit allen geforderten Punkten:
- **9. Echtes Menü:** Zahl und Farbe, Sitzungen mit Status und „N offen“, Karte per Klick nach vorn, Kürzung
- **10. Globales Kürzel:** Fokus holen und abgeben, danach gehört die Tastatur wieder Terminal bzw. VS Code; Enter nach einem Klick auf die Karte landet im Terminal
- **11. Tasten in der Karte:** Pfeile, Enter, Halten (auch mit Fokuswechsel), Ziffern, Leertaste, Esc, Textfeld, Eingabemethoden, Blättern
- **12. Abbrechen und Stoppen** im Terminal und im VS-Code-Panel

---

## Abweichungen und Entscheidungen

- **Halten per Tastatur:** Erlaubt wird beim **Loslassen** nach mindestens 1,2 s, nicht schon nach 1,2 s Drücken. Der Balken füllt sich, die Fußzeile sagt dann „jetzt ↵ loslassen = erlauben“. So kann ein Loslassen, das nicht ankommt, nie zu einer Freigabe führen (Review-Befund 1). Mit der Maus bleibt es wie in v1.
- **Fußzeile:** *Im Terminal* (und bei Fragen *Abbrechen*) steht in der Fußzeile, weil vier Knöpfe nicht in eine Zeile der 460 pt breiten Karte passen.
- **Fokus durch Klick ins Textfeld** bleibt möglich wie in v1 (eigene Antwort, Antwort an Claude). Die Tasten gehören dann nur dem Feld. Beim nächsten Kartenwechsel wird der Fokus abgegeben.
- **Wahl einer Freigabe:** Sie wird beim erneuten Erscheinen der Karte bzw. beim Holen des Fokus auf *Ablehnen* zurückgesetzt (Review-Befund 7). Auswahl und Text von Fragen bleiben beim Blättern erhalten.
- **Kürzel-Datei** `~/.claudekarte/hotkey` (optional, aus PLAN-V2): mindestens zwei Modifikatoren, darunter ⌃ oder ⌘.
- **Vorlage:** `~/.claude/plans/vectorized-launching-meerkat.md` wurde während dieser Sitzung (10:23 Uhr) von einer anderen Sitzung mit einem anderen Plan überschrieben. PLAN-V2.md beruht auf dem vorher gelesenen Stand und den Anforderungen des Goals. Die Vorlage habe ich nicht verändert.
- **Eingehaltene Regeln:**
  - nur in `~/Projekte/claude-karte` gearbeitet (Proben und Testdaten unter `.work/`)
  - `~/.claude/settings.json`, Alcove und der Obsidian-Vault weder gelesen noch geändert
  - jedes `claude -p` mit `--setting-sources project`
  - die installierte App in `/Applications` (PID 87155, Port 53210) weder überschrieben noch beendet
  - kein sudo
  - Netz: 127.0.0.1, die Doku-Seite code.claude.com/docs/en/hooks und die API-Aufrufe von `claude -p`
- **Nicht erledigt (nur von Hand prüfbar):** HANDTEST.md, Abschnitte 9–12. Das **Aktualisieren der Installation** steht noch aus und passiert erst nach deinem ausdrücklichen Ok.
