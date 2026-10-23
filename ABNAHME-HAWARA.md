# ABNAHME Hawara: Menüleisten-Symbol und App-Icons

Stand: 2026-10-23. Die Belege stammen aus einem Lauf von `scripts/abnahme.sh` (18:54–19:10 Uhr) und stehen vollständig in `docs/belege/hawara-*.txt`. Der Lauf zeigt als Commit `82d5f3d` (Punkt 3), denn er lief auf dem Arbeitsstand, der danach als Commit zu Punkt 4 eingecheckt wurde (Screenshot-Lauf, Abnahme-Skript, Dokumente). Ältere Belege (`0*.txt`, `v2-*.txt`) sind unverändert.

Vorlage ist `design/hawara/` (`Hawara.dc.html`, `Main.dc.html`, `AppIcons.dc.html`). Die Dateien sind byte-gleich mit der Live-Ansicht (https://claude.ai/artifact/6y9udthWznj8hZdhLdFdN9, gelesen mit dem Artifact-Tool, gleiche SHA-256).

Gerät: MacBook mit Notch (1470×956 pt), Xcode 27.1, Swift 6.4.

| Nr. | Punkt | Ergebnis | Commit | Beleg |
| --- | --- | --- | --- | --- |
| 1 | Sprite-Kern in KarteCore, Tests für jedes Bild und für die Zustandswahl | erfüllt (13 neue Tests, jedes Bild Pixel für Pixel gleich `renderVals`) | `cf0f93b` | [hawara-02-tests.txt](docs/belege/hawara-02-tests.txt) |
| 2 | Menüleiste: 1,5 pt/Pixel, @2x ohne Kantenglättung, Schablone bzw. farbig, Timer nur bei Bewegung, Bewegung reduzieren, Kontrast, CPU | erfüllt; Kontrast des Kartenrands siehe 2.4 | `29d5625` | [hawara-04-screenshots.txt](docs/belege/hawara-04-screenshots.txt), [hawara-08-cpu.txt](docs/belege/hawara-08-cpu.txt) |
| 3 | Vier App-Icons als .icns, Standard A, Untermenü, setIcon-Prüfung | erfüllt; setIcon bricht die Signatur, daher `ICON=A…D scripts/build.sh` | `82d5f3d` | [hawara-07-icons.txt](docs/belege/hawara-07-icons.txt) |
| 4 | `swift test`, `scripts/abnahme.sh`, Screenshots, README, diese Datei | erfüllt | Commit „Hawara 4“ | unten |
| 5 | Grenzen | eingehalten; die App wurde nach deinem Ok installiert | – | Abschnitt 5 |

---

## 1. Sprite-Kern (`Sources/KarteCore/HawaraSprite.swift`)

Ohne AppKit, nur Foundation, und ohne Abhängigkeit vom Rest von KarteCore (das Icon-Skript übersetzt die Datei allein mit). `HawaraSprite.frame(state, t:)` setzt `renderVals` Zeile für Zeile um:

- Raster 16×10: Körper Spalten 2–13 × Zeilen 0–7, Arme Spalten 0–1 und 14–15, Beine 3/5/10/12 ab Zeile 8, Augen als Löcher in Spalte 4 und gespiegelt 11.
- Sichtbare Zeilen −1…9 (11 Zeilen), bei „Frage“ 21 Spalten.
- Takt 150 ms. Ruhe blinzelt bei `t % 24 == 23`. Arbeitet wechselt alle 2 Takte Arme und Beine, die Augen schauen nach unten.
- Frage: Kartenhöhe −1/1/3/1 im 2-Takt-Wechsel, der rechte Arm hält die Karte (Zeile Karte + 2), dazu das „!“.
- Fertig: hüpft bei `t % 8` = 1…3, Arme hoch, Augen ^ ^. Fehler: Augen x x, Arme hängen (Zeile 6), keine Bewegung.

`nextChange` liefert den nächsten Takt, an dem sich das Bild ändert, oder `nil`. Danach plant die App ihren Timer. `HawaraSprite.state(...)` wählt den Zustand.

**Tests** (`Tests/KarteCoreTests/HawaraTests.swift`, 3 Suiten, 13 Tests):
- **Pixelzahl je Bild:** Ruhe 108, beim Blinzeln 110. Arbeitet 106 (beide Bilder), Frage 108/110, Fertig 106, Fehler 102, Hoch 108.
- **Augenlöcher je Zustand:** genaue Lochpositionen links und gespiegelt rechts, auch um den Hüpf-Versatz verschoben.
- **Kartenposition und „!“** für 48 Takte, dazu die Armposition, die die Karte hält.
- **Wechsel-Takte** (`nextChange`).
- **Vergleich mit der Vorlage:** `everyFrameMatchesRenderVals` führt das Skript aus `design/hawara/Hawara.dc.html` in JavaScriptCore aus. Für alle 6 Zustände × 48 Takte vergleicht er Figur, Karte, „!“, Breite, Höhe und Farbe Pixel für Pixel mit dem Swift-Kern.
- **Zustandswahl:** Vorrang Frage > Fehler > Arbeitet > Fertig > Ruhe, Fertig genau 3 s nach dem Stop, ein neuer Stop hüpft wieder, eine Frage hat immer Vorrang. Die Tests laufen auch über den echten `KarteStore`, mit einer Uhr, die der Test vorgibt.

**Reihenfolge geprüft:** In `updateStatusIcon` stand bisher *wartet > arbeitet > Serverfehler > Ruhe*. Arbeitet ging also vor Fehler. Übernommen ist jetzt die Reihenfolge aus dem Ziel, Fehler vor Arbeitet. Im Betrieb ändert das nichts: Läuft der Server nicht, kommen keine Hooks an, und keine echte Sitzung kann „arbeitet“ sein. Nur eine Demo könnte es. „Fertig“ ist neu: Der Store merkt sich dazu den letzten Stop (`lastStopAt`).

Aus `docs/belege/hawara-02-tests.txt`:

```
Exit-Code: 0
✔ Test run with 207 tests in 28 suites passed after 8.380 seconds.     (xcodebuild test)
Ran 31 tests in 0.027s
OK                                                                       (Python, Skripte)
stamp "swift test"
Exit-Code: 0
✔ Test run with 207 tests in 28 suites passed after 8.486 seconds.     (swift test)
```

## 2. Menüleiste (`HawaraImage.swift`, `AppController.updateStatusIcon`)

### 2.1 Bild

1,5 pt je Rasterpixel als Bitmap in doppelter Auflösung: 3 × 3 Gerätepixel je Rasterpixel, plus 1 Gerätepixel Rand rundum, damit die äußere Hälfte des Kartenrands nicht abgeschnitten wird. Gezeichnet wird ohne Kantenglättung (`setShouldAntialias(false)`). Ruhe, Arbeitet, Fertig und Fehler sind Schablonen (`isTemplate`). „Frage“ ist farbig: Figur #D97757, weiße Karte mit Rand rgba(0,0,0,0.3) 1 pt, „!“ #D97757, daneben die Zahl offener Karten in #D97757 (die Zahl mit geglätteter Schrift).

Aus `hawara-04-screenshots.txt`:

```
Hawara ruhe (Takt 0): Bild (25.0, 17.5) pt, Bitmap 50x35 px, Schablone true, Alphawerte {0,255}
Hawara arbeitet (Takt 0): Bild (25.0, 17.5) pt, Bitmap 50x35 px, Schablone true, Alphawerte {0,255}
Hawara frage (Takt 0): Bild (45.0, 17.5) pt, Bitmap 90x35 px, Schablone false, Alphawerte {0,77,255}
Hawara fertig (Takt 1): Bild (25.0, 17.5) pt, Bitmap 50x35 px, Schablone true, Alphawerte {0,255}
Hawara fehler (Takt 0): Bild (25.0, 17.5) pt, Bitmap 50x35 px, Schablone true, Alphawerte {0,255}
```

Im Bereich der Figur gibt es nur die Alphawerte 0 und 255, also keine geglätteten Kanten. Bei „Frage“ kommt 77 dazu: Das ist die äußere Hälfte des Kartenrands (0,3 × 255).

### 2.2 Screenshots

Der echte Menüleisten-Knopf, aufgenommen mit `cacheDisplay` und erzwungenem Erscheinungsbild (`aqua` / `darkAqua`), auf nachgezeichneten Menüleisten in den Farben der Vorlage (#E9E8E6 / #2C2B2A). Ein echtes Bildschirmfoto ging nicht: `screencapture` meldet „could not create image from rect“, weil das Recht „Bildschirmaufnahme“ fehlt. Das echte Aussehen steht deshalb in HANDTEST.md (Abschnitt Hawara).

- Übersicht wie `Main.dc.html` (je Zustand hell, dunkel, alle Bilder eines Durchlaufs vergrößert): [14-hawara-zustaende.png](docs/screenshots/14-hawara-zustaende.png)
- Je Zustand und Erscheinungsbild: `docs/screenshots/14-hawara-{ruhe,arbeitet,frage,fertig,fehler}-{hell,dunkel}.png` (10 Dateien)
- Knopf mit 3 offenen Karten auf dunkler Leiste: [13-menueleiste.png](docs/screenshots/13-menueleiste.png)

Angesehen: Hell ist die Schablone schwarz, dunkel weiß. Die Augenlöcher sind sichtbar, „Frage“ ist orange mit Karte und der Zahl „3“. Die vergrößerten Bilder stimmen mit `Main.dc.html` überein: blinzeln, abwechselnde Arme und trippelnde Beine, Karte auf −1/1/3/1, Hüpfen mit ^ ^, x x.

### 2.3 Timer und Bewegung reduzieren

`updateStatusIcon` plant **einen** Timer bis zum nächsten Bildwechsel (`nextChange`), bei „Fertig“ höchstens bis zum Ende der 3 s. In Ruhe läuft er also nur zum Blinzeln: zwei Wechsel alle 3,6 s. Bei Fehler und bei Bewegung reduzieren läuft gar keiner, außer für das Ende von „Fertig“. Bilder werden nur gesetzt, wenn sie sich ändern, und je Bild nur einmal gezeichnet. Der Timer läuft in `.common`, also auch bei offenem Menü. `accessibilityDisplayShouldReduceMotion` wird bei jedem Bild gelesen, Änderungen kommen über `accessibilityDisplayOptionsDidChangeNotification`. Zum Prüfen, ohne deine Systemeinstellung zu ändern, gibt es den Schalter `--reduce-motion`.

### 2.4 Kontrast der weißen Karte

Gemessen an den Pixeln des echten Bildes (rechte Kante der Karte) und über die Leistenfarbe gelegt:

```
Karte (Frage, Takt 2): Pixel rechts außen a=0.30, innen a=1.00, Karte #FFFFFF
Kontrast Karte auf Menüleiste hell #E9E8E6: Rand außen #A3A2A1 zur Leiste 2.08:1, Rand innen #B2B2B2 zur Karte 2.12:1, Karte zur Leiste 1.22:1
Kontrast Karte auf Menüleiste dunkel #2C2B2A: Rand außen #1F1E1D zur Leiste 1.18:1, Rand innen #B2B2B2 zur Karte 2.12:1, Karte zur Leiste 14.13:1
Kontrast Karte auf Menüleiste weiß (ungünstigster Fall) #FFFFFF: Rand außen #B2B2B2 zur Leiste 2.12:1, Rand innen #B2B2B2 zur Karte 2.12:1, Karte zur Leiste 1.00:1
```

**Ergebnis:** Auf heller Leiste ist die Karte allein nicht zu unterscheiden (1,22:1, auf reinem Weiß 1,00:1). Ihre Form kommt nur vom Rand, und der ist mit gut 2:1 sichtbar: Im Screenshot `14-hawara-frage-hell.png` ist er als graue Linie klar zu erkennen. Dazu kommen der orange Arm und das orange „!“. Die WCAG-Grenze für Grafiken (3:1) erreicht der Rand nicht. Er ist trotzdem 1:1 aus der Vorlage übernommen (rgba(0,0,0,0.3)). Soll er kräftiger werden, wäre das eine Änderung an der Vorlage: Ab 0,42 Deckkraft käme er auf weißer Leiste auf 3:1.

### 2.5 CPU

`scripts/cpu.py` startet `build/ClaudeKarte.app` mit eigenem Ordner und Port und schickt Status-Hooks wie Claude Code. Gemessen wird die CPU-Zeit (`ps`) über je 60 s. Zum Vergleich läuft dieselbe Messung mit der damals installierten v2 (SF-Symbols, ohne Animation). Aus `hawara-08-cpu.txt`:

| Zustand | Hawara | Hawara mit `--reduce-motion` | v2 (Vergleich, derselbe Lauf) |
| --- | --- | --- | --- |
| Ruhe (Leerlauf) | **0,58 %** | – | 0,10 % |
| Arbeitet | 3,40 % | 0,05 % | 0,72 % |
| Frage | 3,37 % | 0,02 % | 0,82 % |
| Ruhe nach Fertig | 0,57 % | – | 0,15 % |

Der Mac war während des Laufs ausgelastet (load average 6,6 direkt nach dem e2e-Lauf). Eine Messung davor auf ruhigem System (`DAUER=60 scripts/cpu.py`, Ausgabe in `.work/cpu-60.txt`) ergab Ruhe 0,22 %, Arbeitet 1,33 %, Frage 1,35 %, nach Fertig 0,27 %, mit `--reduce-motion` 0,02 %. **Leerlauf: unter 1 % CPU in beiden Läufen** (Ergebnis „ja“). Die Animation kostet etwa 1–3 % eines Kerns, solange Claude arbeitet oder etwas wartet. Fast alles davon geht ins Neuzeichnen der Menüleiste, ein Bild-Cache je Bild hat kaum etwas gebracht.

## 3. App-Icons

- `scripts/app-icons.sh` übersetzt `scripts/app-icons.swift` zusammen mit `HawaraSprite.swift`, die Bilder kommen also aus demselben getesteten Kern. Das Skript legt jede 220er Fläche der Vorlage auf das Apple-Raster: 824er Fläche mittig auf 1024, Eckradius 49/220, Hintergrund, Innenrand (C), Notch (D) und Lage der Figur wie in `AppIcons.dc.html`. Die Figur hat scharfe Kanten, die kleineren Größen entstehen durch Verkleinern. `iconutil` macht daraus `Resources/AppIcon-{A,B,C,D}.icns`.
- `build.sh` kopiert alle vier ins Bundle und setzt `CFBundleIconFile` auf `AppIcon-$ICON`. Standard ist A, `Info.plist` sagt ebenfalls `AppIcon-A`.
- **setIcon-Prüfung:** `NSWorkspace.setIcon` legt `Icon\r` und FinderInfo ins Bundle, danach schlägt `codesign --verify` fehl. Die Wahl läuft deshalb über `ICON=A…D scripts/build.sh`. Das Untermenü „App-Icon“ zeigt A–D mit Bild, einen Haken beim aktuellen Icon und den Hinweis.

Aus `hawara-07-icons.txt` (gekürzt):

```
AppIcon-A.icns: icon_128x128.png=128 icon_128x128@2x.png=256 icon_16x16.png=16 icon_16x16@2x.png=32 icon_256x256.png=256 icon_256x256@2x.png=512 icon_32x32.png=32 icon_32x32@2x.png=64 icon_512x512.png=512 icon_512x512@2x.png=1024
… (B, C, D ebenso)
ICON=A: CFBundleIconFile=AppIcon-A, Signatur: gültig, Icons im Bundle: AppIcon-A.icns AppIcon-B.icns AppIcon-C.icns AppIcon-D.icns
ICON=B: CFBundleIconFile=AppIcon-B, Signatur: gültig, …
ICON=C: CFBundleIconFile=AppIcon-C, Signatur: gültig, …
ICON=D: CFBundleIconFile=AppIcon-D, Signatur: gültig, …
ICON=X: Exit-Code 2 (erwartet 2)
NSWorkspace.setIcon: true
danach im Bundle: Contents Icon · Attribute: com.apple.FinderInfo
…/Kopie.app: resource fork, Finder information, or similar detritus not allowed
ERGEBNIS: setIcon bricht die Signatur → Wahl über ICON=A…D scripts/build.sh, im Menü nur der Hinweis
```

Aus `hawara-04-screenshots.txt`:

```
15-app-icons: Icons im Bundle A (1024/512/512/256/256/128/64/32/32/16 px), B (…), C (…), D (…); CFBundleIconFile AppIcon-A
Menü „App-Icon“: ✓ A · Orange auf Schwarz [Bild 16 pt] | B · Weiß auf Orange [Bild 16 pt] | C · Mit Karte [Bild 16 pt] | D · Unter der Notch [Bild 16 pt] | Wechseln beim Bauen: ICON=B scripts/build.sh | danach die App neu installieren (Signatur bleibt gültig)
```

Screenshot aus den .icns im Bundle, groß, im Dock (64) und im Finder (32) wie in der Vorlage: [15-app-icons.png](docs/screenshots/15-app-icons.png). Angesehen: Alle vier entsprechen `AppIcons.dc.html`. `NSWorkspace.icon(forFile:)` zeigt für die Builds mit ICON=C und ICON=D das jeweilige Icon (Probe in `.work/icon-check/finder-*.png`) und für die installierte App Icon A.

## 4. Belege, Build, Ende-zu-Ende, Mod

- `xcodebuild` (sauber): Exit 0, 0 Fehler, 0 Warnungen ([hawara-01-xcodebuild.txt](docs/belege/hawara-01-xcodebuild.txt))
- Ende-zu-Ende mit echtem `claude -p`: **22/22 bestanden** ([hawara-03-e2e.txt](docs/belege/hawara-03-e2e.txt))
- Mod `karte-send`: validate ok, 10 pass, 0 fail ([hawara-05-mod.txt](docs/belege/hawara-05-mod.txt))
- Screenshots: alle bisherigen Zustände neu erzeugt, dazu 14-hawara-* und 15-app-icons ([hawara-04-screenshots.txt](docs/belege/hawara-04-screenshots.txt))
- README: Tabelle oben um Hawara und App-Icons ergänzt, neuer Abschnitt *Menüleiste* mit *App-Icon*, Befehle und `--reduce-motion` unter *Bauen und testen*
- HANDTEST.md: neuer Abschnitt *Hawara* für das, was nur von Hand geht

## 5. Grenzen

- `~/.claude/settings.json` und die Hooks wurden nicht angefasst. Die Tests und der e2e-Lauf benutzen eigene Ordner, Ports und Settings-Dateien.
- Kein Push.
- **Installation nach deinem Ok** („passt machs fertig und machs in applications rein“), 23.10.2026, 19:11:
  - v2 nach `.work/ClaudeKarte-v2-backup.app` gesichert (Binärdatei gleich der installierten)
  - v2 mit SIGTERM beendet und `build/ClaudeKarte.app` (Icon A) nach `/Applications` kopiert
  - Signatur gültig, Binärdatei identisch mit `build/`
  - App gestartet, sie hört auf `127.0.0.1:53210`
  - `~/.claudekarte/hook-token` unverändert (vom 22.10.), die eingetragenen Hooks passen also weiter
  - `scripts/install.sh` lief nicht: Es trägt nur Hooks ein, und die sind schon eingetragen.
  - Rückweg steht in HANDTEST.md.
