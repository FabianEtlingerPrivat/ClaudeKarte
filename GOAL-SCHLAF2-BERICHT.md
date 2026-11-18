# Der schlafende Hawara

## Umsetzung

- Im Schlaf hat der Hawara die Silhouette der Ruhefigur mit gerader Stirn, zwei Armen und vier Beinen. Er steht still. Die geschlossenen Augen sind je zwei Rasterpixel breit und eine Zeile hoch.
- Vier zeitversetzte Z folgen derselben Bahn nach rechts oben. In jedem Bild ist je ein 3×3-, 4×4- und 5×5-Z erkennbar. Das älteste Z verliert erst die äußeren Pixel, dann bleiben zwei Pixel übrig, dann verschwindet es. Die elf Bilder dauern je 300 ms und wiederholen sich nach 3,3 s. Bei *Bewegung reduzieren* zeigt die App das erste Bild.
- Das Schlafsymbol nutzt den AppKit-Zeichenweg der Freigabe und dieselbe Akzentfarbe `#D97757`. Die Figur ist auf einer hellen Menüleiste schwarz, auf einer dunklen weiß. Ein Schatten von einem Gerätepixel macht die orangefarbenen Z auf der hellen Leiste deutlicher.
- Für Figur und Z gilt im Schlaf ein einheitliches Raster von 1 pt pro Rasterpixel. Das ganze Symbol misst 26 × 22 pt beziehungsweise 52 × 44 Gerätepixel bei doppelter Auflösung. Damit erreicht es die im bisherigen Screenshot-Bericht gemessene Knopfhöhe von 22 pt. Die Tests prüfen auch die bisherigen Maße der anderen Zustände. Die HTML-Vorlage zeigt die neue Darstellung. README und Handtest beschreiben sie.

## Geprüft

| Prüfung | Ergebnis |
| --- | --- |
| Vollständiger Swift-Testlauf | 355 Tests in 49 Suiten. 323 bestanden. Die Sandbox blockierte bei 32 Tests das Öffnen lokaler TCP-Ports mit `Operation not permitted`. Im Ausgangslauf mit 351 Tests scheiterten genau dieselben 32 Tests mit derselben Meldung. |
| Swift-Testlauf ohne die 32 blockierten TCP-Tests | 323 von 323 bestanden. Darunter sind 22 Hawara-Tests für Raster, Bewegung, Schleife, Farben, Bildmaße, Pixelvergleich mit der HTML-Vorlage, Einschlafen, Aufwachen und Vorrang. |
| Vergleich mit der bisherigen HTML-Vorlage | Alle 288 Rastervergleiche der übrigen sechs Zustände stimmen mit `HEAD` überein. |
| Sichtprüfung der Bitmaps | Alle elf Bilder auf hell und dunkel geprüft. Die Figur bleibt vollständig und die Z sind in beiden Varianten sichtbar. |
| `python3 -m unittest discover -s Tests/scripts` | 87 von 87 bestanden. |
| `scripts/build.sh` | Signiertes Release-Bundle unter `build/ClaudeKarte.app` gebaut. `codesign --verify --strict` war erfolgreich. |
| App-Icon-Compiler | `scripts/app-icons.swift` und `HawaraSprite.swift` zusammen erfolgreich kompiliert. |

Die Standardwahl `xcodebuild` scheiterte in der Arbeitsumgebung bei der Paketerkennung. Der Build lief über den vorhandenen Weg `BUILDER=swift`. Für Build und Tests lagen die Modul-Caches im Projektordner. Die SwiftPM-Aufrufe nutzten `--build-system native` und `--disable-sandbox`. Die zweite Option war nötig, weil die zusätzliche SwiftPM-Sandbox hier beim Start scheiterte.

## Offen am Mac

- `scripts/screenshots.sh` brach beim Start der App mit `Abort trap: 6` ab. Die vorhandenen PNGs zeigen den alten Stand. Bitte `14-hawara-schlaf-hell.png`, `14-hawara-schlaf-dunkel.png` und `14-hawara-zustaende.png` mit dem Skript in einer normalen Mac-Sitzung neu erzeugen.
- Der Sichttest an der echten Menüleiste steht aus. Die Prüfschritte für Hell und Dunkel, den Wechsel des Erscheinungsbilds und *Bewegung reduzieren* stehen im [Handtest](HANDTEST.md#hawara-schläft).
- Den vollständigen Swift-Testlauf in einer Umgebung wiederholen, in der die Integrationstests lokale TCP-Ports öffnen dürfen.
