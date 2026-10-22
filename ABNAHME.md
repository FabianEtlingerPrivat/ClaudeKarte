# ABNAHME: Belege zu PLAN.md, Abschnitt 7

Stand: 2026-10-22, Commit `082c2c7` und folgende (nur Doku). Alle Belege stammen aus echten Läufen. `scripts/abnahme.sh` erzeugt sie in einem Durchgang neu.

Gerät: MacBook mit Notch (Bildschirm 1470×956 pt), macOS 27.0.1, Xcode 27.1, Swift 6.4, Claude Code 2.1.306.

| Nr. | Punkt | Ergebnis | Beleg |
| --- | --- | --- | --- |
| 1 | `xcodebuild` ohne Fehler und Warnungen | erfüllt | [docs/belege/01-xcodebuild.txt](docs/belege/01-xcodebuild.txt) |
| 2 | Alle Unit-Tests grün | erfüllt (128 Swift, 25 Python) | [docs/belege/02-tests.txt](docs/belege/02-tests.txt) |
| 3 | Ende-zu-Ende mit `claude -p` | erfüllt (14/14) | [docs/belege/03-e2e.txt](docs/belege/03-e2e.txt) |
| 4 | Screenshots aller Demo-Zustände geprüft | erfüllt | [docs/screenshots/](docs/screenshots/), [docs/belege/04-screenshots.txt](docs/belege/04-screenshots.txt) |
| 5 | Mod: `claude plugin validate` und `claude plugin test` | erfüllt | [docs/belege/05-mod.txt](docs/belege/05-mod.txt) |
| 6 | Unabhängiger Sicherheits-Review ohne offene Punkte | erfüllt (nach 4 Runden) | [docs/belege/06-sicherheitsreview.md](docs/belege/06-sicherheitsreview.md) |
| 7 | README.md und HANDTEST.md | erfüllt | [README.md](README.md), [HANDTEST.md](HANDTEST.md) |

Was sich nur von Hand prüfen lässt, steht in [HANDTEST.md](HANDTEST.md) und gilt **nicht** als erledigt. Dazu gehören:
- die echte Anzeige mit Alcove
- das VS-Code-Panel
- die Terminal-Sitzung mit echten Klicks
- die Feder-Animation
- die Deinstallation an deiner echten `settings.json`

---

## 1. `xcodebuild` baut ohne Fehler und Warnungen

Befehl: `xcodebuild -scheme ClaudeKarte -configuration Release -destination 'platform=macOS' -derivedDataPath .build/xcode clean build`. Ausgabe aus `docs/belege/01-xcodebuild.txt`:

```
Xcode 27.1
Build version 27A9275
Exit-Code: 0
Fehler (error:) gesamt: 0
Warnungen (warning:) gesamt: 0
Warnungen in eigenen Dateien (Sources/, Tests/): 0
--- alle Warnungszeilen (falls vorhanden):
--- Ende des Logs:
** BUILD SUCCEEDED **
```

Zu Beginn scheiterte `xcodebuild` an der fehlenden Xcode-Einrichtung (`xcodebuild -runFirstLaunch`, CoreSimulator). Die braucht sudo, und sudo durfte ich nicht benutzen. Ich habe versucht, das Apple-Paket ins Projekt zu entpacken und xcodebuild mit `DYLD_FRAMEWORK_PATH` darauf zeigen zu lassen. Das ging nicht, weil xcodebuild als Prozess mit privaten Berechtigungen solche Pfade ignoriert. Bis M3 habe ich deshalb mit `swift build` gebaut (gleicher Compiler). Danach meldete `xcodebuild -checkFirstLaunchStatus` den Wert 0, die Einrichtung war also erledigt (nicht durch mich). Seitdem baut `scripts/build.sh` mit xcodebuild.

## 2. Alle Unit-Tests grün

Aus `docs/belege/02-tests.txt` (`xcodebuild test -scheme ClaudeKarte-Package`, Swift Testing):

```
✔ Suite "HTTP-Parser" passed …            ✔ Suite "Header- und Token-Prüfung" passed …
✔ Suite "Token-Datei" passed …            ✔ Suite "Hook-JSON" passed …
✔ Suite "Server" passed …                 ✔ Suite "Router über echten Server" passed …
✔ Suite "Zustand" passed …                ✔ Suite "Status mehrerer Sitzungen" passed …
✔ Suite "Gefahr-Erkennung" passed …       ✔ Suite "Anzeigetext" passed …
✔ Suite "Notch-Geometrie" passed …        ✔ Suite "Review-Befunde: Server, Token, Mod-Anmeldung" passed …
✔ Suite "Review-Befunde: Anzeige und Gefahr" passed …   (+ zweite, dritte, vierte Runde)
✔ Test run with 128 tests in 16 suites passed after 1.614 seconds.
** TEST SUCCEEDED **
```

und für die Installations-Skripte (`python3 -W error -m unittest discover -s Tests/scripts -v`):

```
Ran 25 tests in 0.019s
OK
Exit-Code: 0
```

Was die Tests abdecken:
- **Protokoll:** HTTP-Parser, Antwort-Format laut Doku für `allow`, `deny` und AskUserQuestion mit `questions` + `answers`, strenge JSON-Prüfung.
- **Zustand:** Warteschlange, mehrere Sitzungen, Abbruch, „entschieden anderswo“, Stop/SessionEnd, Mod-Postfach.
- **Token:** 32 Zufallsbytes, Rechte 0700/0600, Symlinks, ersetztes Token, Vergleich in konstanter Zeit.
- **Header-Prüfung:** Host, Origin, Sec-Fetch-Site, Duplikate.
- **Grenzen:** Header- und Body-Größe, Verbindungen, Anmeldung schon nach dem Kopf, Laufzeit feindlicher Eingaben.
- **Timeouts:** Kopf-Frist, Lese-Frist, Hold-Timeout ohne Freigabe.
- **HMAC des Mods:** gemeinsamer Testvektor mit dem Mod.

## 3. Ende-zu-Ende ohne Handarbeit mit `claude -p`

Ablauf von `scripts/e2e.py`:
1. Die gebaute App startet mit `--test-api` auf Port 53297 und eigenem Datenordner `.work/e2e/home`.
2. Das Skript schreibt eine temporäre Settings-Datei mit HTTP-Hooks auf die App (`--settings`). Deine eigenen Einstellungen werden nicht geladen (`--setting-sources project`), und `--no-session-persistence` ist gesetzt.
3. Ein Testclient beantwortet die Karte über `POST /test/act`. Das löst dieselben Aktionen aus wie die Knöpfe.

Modell: haiku. Ausgabe aus `docs/belege/03-e2e.txt`:

```
[01:49:29] claude: 2.1.306 (Claude Code), Modell: haiku
[01:49:36] OK   Erlauben führt den Befehl aus: Karte=ja, Datei allow_e2e.txt existiert=True
[01:49:40] OK   Ablehnen führt den Befehl nicht aus: Karte=ja, Datei deny_e2e.txt existiert=False, Antwort='DENIED'
[01:49:44] OK   AskUserQuestion mit Option: Optionen=['Rot', 'Grün', 'Blau'], gewählt='Grün', Claude meldet='Grün'
[01:49:44] OK   AskUserQuestion mit Option: Stop-Hook liefert Fertig-Karte: Fertig-Karte='Grün'
[01:49:49] OK   AskUserQuestion mit eigenem Text: Optionen=['Rot', 'Grün', 'Blau'], gewählt='Türkis mit Sternchen', Claude meldet='Türkis mit Sternchen'
[01:49:49] OK   AskUserQuestion mit eigenem Text: Stop-Hook liefert Fertig-Karte: Fertig-Karte='Türkis mit Sternchen'
[01:49:53] OK   AskUserQuestion mit Mehrfachauswahl: multiSelect=True, gewählt='Rot, Blau', Claude meldet='Rot, Blau'
[01:49:58] OK   Mit Host: Karte entscheidet zuerst: Erlauben auf der Karte, Datei=True, Dauer 5s (Host hätte erst nach 60 s abgelehnt)
[01:50:04] OK   Mit Host: Host entscheidet zuerst, Karte verschwindet: Karte erschien und verschwand ohne Klick (passedThrough:sessionMovedOn), Datei=False, Dauer 6s
[01:50:10] OK   Zwei Sitzungen gleichzeitig: 2 Karten gleichzeitig=True, A erlaubt -> Datei=True, B abgelehnt -> Datei=False
[01:50:52] OK   Antworten schreiben über den Mod: Mod verbunden und Text zugestellt (Status 200), Züge: ['SCHLAF FERTIG', 'BANANE']
[01:50:56] OK   App-Absturz mitten in der Freigabe: App per SIGKILL beendet während Karte offen; Datei existiert=False; claude endete nach 4s
[01:51:05] OK   App aus = normales Verhalten (Freigabe nötig): ohne Hooks: Datei=False, Ablehnung=True; App aus: Datei=False, Ablehnung=True
[01:51:09] OK   App aus blockiert nichts: vorab erlaubter Befehl lief: Datei=True
[01:51:09] ERGEBNIS: 14/14 bestanden
Exit-Code: 0
```

Die vier geforderten Fälle sind damit belegt:
- **Erlauben** führt den Befehl aus: Die Datei entsteht.
- **Ablehnen** führt ihn nicht aus.
- **AskUserQuestion** bekommt genau die gewählte Antwort, auch eigenen Text und Mehrfachauswahl.
- **App aus** verhält sich wie ganz ohne Hooks: Bei `-p` wird abgelehnt, ein vorab erlaubter Befehl läuft normal.

Dazu kommen der Absturz mitten in der Freigabe und „Antworten schreiben“ über den Mod.

Hinweis zu AskUserQuestion: `claude -p` bietet das Werkzeug laut Doku nur an, wenn ein „Permission-Host“ da ist. Der Test stellt deshalb mit `scripts/e2e_permission_host.py` einen Host nach, der erst nach 60 s ablehnt; so läuft auch das VS-Code-Panel neben dem Hook. Laut Protokoll wurde dieser Host bei den Fragen nie aufgerufen (`Aufrufe des Test-Hosts: keine`). Die Antwort kam also über die Karte.

Nebenwirkung: `claude -p` spricht wie immer mit der Anthropic-API. Das ist die einzige Verbindung außer 127.0.0.1, und sie kostet Kontingent.

## 4. Screenshots der Demo-Zustände

Erzeugt mit `scripts/screenshots.sh` aus dem eigenen Fenster der App (`cacheDisplay`, ohne das Recht „Bildschirmaufnahme“). Zu jedem Zustand gibt es zwei Bilder:
- `NN-name.png`: das Panel selbst
- `NN-name-kontext.png`: das Panel an der berechneten Stelle über einem nachgezeichneten oberen Bildschirmrand; die echte Notch-Lage aus `NSScreen` ist türkis gestrichelt eingezeichnet

Geometrie laut `docs/belege/04-screenshots.txt`:
- Notch `(645.5, 924, 179×32)`, also Mitte x = 735
- Panel `(481, 236, 508×720)`, also Mitte x = 481 + 254 = 735, Oberkante 236 + 720 = 956 = Bildschirmoberkante

Ich habe jedes Bild selbst angesehen.

| Zustand | Bild | Beschreibung |
| --- | --- | --- |
| Freigabe | [01-freigabe-kontext.png](docs/screenshots/01-freigabe-kontext.png) | Die Karte steht mittig unter der Notch und schließt oben bündig an. Inhalt beginnt erst unterhalb der Notch: Projekt „claude-karte“, „Befehl ausführen“ mit Terminal-Symbol, Befehl `swift test --filter KarteCoreTests`, „Claudes Beschreibung: …“, Knöpfe *Im Terminal*, *Ablehnen*, *Erlauben* vollständig sichtbar. Nichts abgeschnitten. |
| Frage mit 3 Optionen | [02-frage-kontext.png](docs/screenshots/02-frage-kontext.png) | Chip „FARBE“, Frage, drei Optionen (Blau, Grün, Violett) mit Beschreibung, „Eigene Antwort …“, *Im Terminal*. Die Karte ist 372 pt hoch, das Panel 720 pt. Nichts abgeschnitten. |
| Frage mit eigenem Text | [03-frage-text-kontext.png](docs/screenshots/03-frage-text-kontext.png) | Wie oben, das Textfeld ist offen und enthält „Lieber Orange, passend zum Logo“ (markiert, mit Fokus), daneben der Senden-Pfeil. Nichts abgeschnitten. |
| Gefahr-Befehl | [04-gefahr-kontext.png](docs/screenshots/04-gefahr-kontext.png) | Rotes Warndreieck, Etikett „Gefährlich · rm -rf“, roter Rahmen um `rm -rf build .build/xcode`, Knopf *Halten zum Erlauben* statt *Erlauben*. Nichts abgeschnitten. |
| „Fertig“-Karte | [05-fertig-kontext.png](docs/screenshots/05-fertig-kontext.png) | Grüner Punkt, „Fertig“ und Projekt, Schließen-Knopf, zweizeilige Kurzfassung der Antwort, Feld „Antwort an Claude …“ (Demo mit Mod). Nichts abgeschnitten. |
| Warteschlange (zusätzlich) | [06-warteschlange-kontext.png](docs/screenshots/06-warteschlange-kontext.png) | „1 von 3“, „Datei schreiben“ mit Pfad, Inhaltsausschnitt „ClaudeKarte“ und Größe „1 Zeile, 11 Zeichen“. |
| Sitzungen (zusätzlich) | [07-sitzungen-kontext.png](docs/screenshots/07-sitzungen-kontext.png) | Drei Sitzungen: „arbeitet · Bash“ (blau), „wartet auf dich“ (orange), „fertig“ (grün) mit letzter Antwort. |
| Langer Befehl (zusätzlich, Review S1) | [08-lang-kontext.png](docs/screenshots/08-lang-kontext.png) | Rollfeld mit dem Skript, Hinweis „Langer Inhalt: bitte ganz lesen (rollen). Erlauben nur per Gedrückthalten.“, Knopf *Halten zum Erlauben*. |
| Breite Schrift (zusätzlich, Review S15) | [09-breit.png](docs/screenshots/09-breit.png) | 260 Keilschrift-Zeichen stehen im Rollfeld. Erkannt wird „Gefährlich · Ausführung über Pipe“, der Hinweis erscheint, Knöpfe vollständig sichtbar. |
| Eingeklappt | [99-eingeklappt.png](docs/screenshots/99-eingeklappt.png) | Nur eine schwarze Fläche von 166×27 pt, kleiner als die Notch (179×32 pt). Sie liegt also unsichtbar hinter der Notch. |

Die Frage-Demo zeigt 3 Optionen. Erlaubt sind 1 bis 4 Optionen wie beim Werkzeug (`Question.parseList`). Die Unit-Tests decken 2 und 3 Optionen ab und lehnen 0 Optionen ab. Im Ende-zu-Ende-Test liefen Fragen mit 3 Optionen, mit eigenem Text und mit Mehrfachauswahl.

Nicht automatisch prüfbar und deshalb im Handtest:
- wie weich die Animation wirkt
- echte Bildschirmaufnahme mit Alcove (HANDTEST Punkt 1 und 4)

## 5. Mod besteht `claude plugin validate` und `claude plugin test`

Der Mod heißt **`karte-send`**. Den geplanten Namen „claude-karte-send“ lehnt `claude plugin validate` ab: *„Plugin name "claude-karte-send" is reserved … A third party's plugin name cannot start with "claude-"“*. Aus `docs/belege/05-mod.txt`:

```
$ claude plugin validate mod/karte-send
  ❯ ./register.ts hooks: session.start, session.end
  ❯ ./register.ts calls: $.clock.every, $.http.fetch (via pollOnce), $.prompt.submit (via pollOnce), $.session.id (via pollOnce)
✔ Validation passed
Exit-Code: 0

$ claude plugin test mod/karte-send
(pass) karte-send > reicht eine signierte Nachricht der App als eigene Eingabe ein
(pass) karte-send > das Token steht nie in der Anfrage, jeder Abruf hat einen neuen Zufallswert
(pass) karte-send > gefälschte Nachrichten (fremdes Programm auf dem Port) werden nicht eingereicht
(pass) karte-send > ohne Token fragt der Mod nie nach
(pass) karte-send > App nicht erreichbar: still bleiben und später neu versuchen
(pass) karte-send > falsche oder fremde Antworten werden nicht eingereicht
(pass) karte-send > nie zwei Abrufe gleichzeitig
(pass) karte-send > nach dem Sitzungsende ist Schluss, nach /clear geht es mit neuer ID weiter
(pass) karte-send > HMAC-SHA256 stimmt mit RFC 4231 überein
(pass) karte-send > Signatur passt zur App (gleiches Format und gleiche Werte)
 10 pass
 0 fail
Exit-Code: 0
```

Bei der Schlussprüfung schlug ein Mod-Test gelegentlich fehl (etwa 1 von 5 Läufen). Ursache war der Test, nicht der Mod: Die HMAC-Berechnung wird außerhalb der simulierten Test-Uhr fertig, und der Test prüfte manchmal zu früh. Seit dem Fix wartet der Test nach jedem Uhr-Schritt darauf. Beleg: `Fehlläufe: 0 von 30`, ebenfalls in `docs/belege/05-mod.txt`. Die Swift-Tests liefen 15-mal hintereinander ohne Fehler.

Der Validator meldet genau die vier geplanten Aufrufe: `$.http.fetch`, `$.prompt.submit`, `$.session.id`, `$.clock.every`. Der Validator gibt dazu zwei Hinweise, die das Ergebnis nicht ändern: Für das Plugin-Verzeichnis fehle eine Marketplace-Installationszeile im README, und `hooks.json` nenne ein Code-Modul. Der Mod soll nicht veröffentlicht werden.

Eine Typprüfung mit `tsc` habe ich nicht gemacht: TypeScript ist nicht installiert, und ein Download war nicht erlaubt. Der Mod läuft aber echt, das zeigt der Ende-zu-Ende-Fall „Antworten schreiben über den Mod“ unter Punkt 3.

## 6. Unabhängiger Sicherheits-Review

Ein eigener Subagent hat in vier Runden nur lesend geprüft und seine Proben gegen eine eigene App-Instanz laufen lassen. Insgesamt meldete er 18 Befunde (einer hoch, sonst mittel bis niedrig) und 6 Hinweise. Alle sind behoben; Einzelheiten, Commits und Messwerte stehen in [docs/belege/06-sicherheitsreview.md](docs/belege/06-sicherheitsreview.md). Seine wörtliche Schlussaussage zu Commit `73e336d`:

> **Ergebnis: S18 ist behoben.** Zu Token, Header-Prüfung, Eingaben, Datei-Rechten und settings.json bestehen keine offenen Punkte mehr. Aus meiner Sicht ist Abnahmekriterium 6 erfüllt.

| Bereich | Bewertung des Reviewers |
|---|---|
| Token | keine offenen Punkte; Restrisiko der HTTP-Hooks bei nicht laufender App dokumentiert und akzeptiert |
| Header | keine offenen Punkte |
| Eingaben | keine offenen Punkte |
| Datei-Rechte | keine offenen Punkte |
| settings.json-Änderung | keine offenen Punkte |

Nach dieser Aussage kam nur noch eine Ergänzung dazu (Commit `082c2c7`): Die Pipe-Erkennung greift jetzt auch bei `| (sh)`, `| { sh; }`, `|& sh` und `| xargs sh`, so wie der Reviewer es angeregt hatte. Sie ist mit Tests belegt, hat der Reviewer aber nicht mehr eigens geprüft.

Das akzeptierte Restrisiko steht in README.md unter „Sicherheit“: Läuft die App nicht, könnte ein fremdes Programm den Port belegen. Das liegt an der Architektur der HTTP-Hooks. Der Mod ist dagegen durch HMAC geschützt.

Beleg für die Installations-Skripte, nur an einer Übungsdatei in `.work/dryrun`: [docs/belege/install-trockenlauf.txt](docs/belege/install-trockenlauf.txt). Er zeigt:
- Der Trockenlauf ändert nichts (`Datei unverändert? ja`).
- `--apply` legt eine Sicherung mit `-rw-------` an.
- Die Datei hat danach `-rw-------`.
- Der eigene `SessionEnd`-Hook bleibt erhalten.
- Nach der Deinstallation ist der Inhalt gleich dem Original (`True`).
- Tokens erscheinen nur als `<TOKEN>`.

## 7. README.md und HANDTEST.md

- [README.md](README.md): Zweck, Kosten (keine API-Tokens), Aufbau und Hook-Wege, Bauen und Testen, Installation nach deinem Ok, Deinstallation, Sicherheit mit Restrisiko, bekannte Grenzen.
- [HANDTEST.md](HANDTEST.md): Checkliste für dich mit 8 Abschnitten. Enthalten sind alle im Plan geforderten Punkte: Terminal (2), VS-Code-Panel (3), Alcove gleichzeitig (4), App beenden mitten in einer Freigabe (5), Deinstallation (8). Dazu kommen Demo und Aussehen, Mod, mehrere Bildschirme, Vollbild und belegter Port.

---

## Abweichungen vom Plan und Regeln

- **Mod-Name:** `karte-send` statt `claude-karte-send`. Der Validator reserviert das Präfix `claude-`.
- **Mod-Anmeldung:** Statt des Tokens in der URL nutzt der Mod HMAC-Challenge-Response (Ergebnis des Sicherheits-Reviews). Er braucht weiterhin das Token als `userConfig` (sensitive).
- **AskUserQuestion bei `claude -p`:** Der Test braucht einen Permission-Host (siehe Punkt 3). Im Terminal und in VS Code ist der Weg derselbe Hook.
- **Status-Anzeige:** „arbeitet / wartet“ zeigt das Menüleisten-Symbol, die Übersicht gibt es auf Abruf unter der Notch. Eine dauerhafte Statusanzeige an der Notch gibt es bewusst nicht, damit sie nicht mit Alcove kollidiert.
- **Signieren:** ad hoc. Ein selbst erstelltes Zertifikat ist über `CLAUDEKARTE_SIGN_IDENTITY` möglich, wurde aber nicht angelegt, weil das den Schlüsselbund ändern würde.
- **Eingehaltene Regeln:**
  - nur in `~/Projekte/claude-karte` gearbeitet (Temp- und Testdateien unter `.work/`, nicht versioniert)
  - nichts nach `/Applications` installiert
  - `~/.claude/settings.json`, Alcove und der Obsidian-Vault von mir weder gelesen noch geändert (`claude -p` lief mit `--setting-sources project`)
  - kein sudo
  - Netz: nur 127.0.0.1, Doku-Seiten von code.claude.com und die API-Aufrufe von `claude -p` im Ende-zu-Ende-Test
- **Nicht erledigt, weil nur von Hand prüfbar:** siehe HANDTEST.md.
