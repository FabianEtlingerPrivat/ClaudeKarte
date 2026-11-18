# Schlaf-Hawara in Ruhegröße

## Umsetzung

- Ein Rasterpixel misst auch im Schlaf 1,5 pt beziehungsweise 3 × 3 Gerätepixel bei doppelter Auflösung. Das Schlafsymbol misst 34 × 17,5 pt auf 22 Spalten und den Zeilen −1 bis 9. Die gerade Figur mit beiden Armen, vier Beinen und waagerecht geschlossenen Augen erscheint je nach Menüleiste schwarz oder weiß. Die Z behalten das Orange `#D97757`.
- Die drei Z starten um 0, 3 und 6 Bilder versetzt. Jedes durchläuft die Folge weg, klein, mittel, groß, groß, mittel, klein, weg, weg. Damit sind in jedem Bild zwei Z sichtbar. Leicht versetzte Positionen ergeben neun verschiedene sichtbare Bilder. Sie dauern jeweils 400 ms, zusammen 3,6 s.
- In der Bitmap-Vorschau habe ich die vorgeschlagene 3×3-Form mit vollen Balken und mehrere Varianten geprüft. Die Form `.## / .#. / ##.` behält die fallende Diagonale und nimmt sich neben den größeren Z sichtbar zurück.
- Die HTML-Vorlage, der Screenshot-Lauf, die README und der Handtest folgen der neuen Darstellung.

## Z-Wege

Jede Tabellenzelle nennt die Größe und die linke obere Ecke als `(Spalte, Zeile)`. Zeilen zählen von oben nach unten. Zwischen den beiden sichtbaren Z liegt immer mindestens eine vollständig freie Rasterzeile.

| Bild | Z 1 | Z 2 | Z 3 |
| --- | --- | --- | --- |
| 0 | weg | 5×5 `(17, 4)` | 3×3 `(19, 0)` |
| 1 | 3×3 `(14, 7)` | 5×5 `(17, 1)` | weg |
| 2 | 4×4 `(17, 5)` | 4×4 `(18, −1)` | weg |
| 3 | 5×5 `(17, 3)` | 3×3 `(19, −1)` | weg |
| 4 | 5×5 `(17, 1)` | weg | 3×3 `(16, 7)` |
| 5 | 4×4 `(18, 0)` | weg | 4×4 `(17, 5)` |
| 6 | 3×3 `(19, −1)` | weg | 5×5 `(17, 4)` |
| 7 | weg | 3×3 `(15, 7)` | 5×5 `(17, 1)` |
| 8 | weg | 4×4 `(17, 6)` | 4×4 `(18, 0)` |

## Prüfungen

| Prüfung | Ergebnis |
| --- | --- |
| Vollständiger Swift-Testlauf | 325 von 357 Tests bestanden. Bei 32 TCP-Integrationstests verweigerte die Arbeitsumgebung das Öffnen lokaler Ports mit `Operation not permitted`. Am Ausgangscommit `4ea48eb` scheiterten dieselben 32 von 355 Tests mit derselben Meldung. |
| Swift-Testlauf ohne die 32 blockierten Tests | 325 von 325 bestanden. Geprüft sind der Abstand auch diagonal über alle neun Bilder, Lebenszyklus, Schleife, Figur, Farben, Bildmaße und Pixelgleichheit mit der HTML-Vorlage. Die Rastergröße wird am linken Bein im gerenderten Bild gemessen und mit „Ruhe“ verglichen. |
| Python-Tests unter `Tests/scripts` | 87 von 87 bestanden. |
| `scripts/build.sh` | Release-Bundle über `BUILDER=swift` unter `build/ClaudeKarte.app` gebaut und mit `codesign --verify --strict` geprüft. |
| App-Icon-Compiler | `scripts/app-icons.swift` und `HawaraSprite.swift` gemeinsam als eigenständiges Programm kompiliert. |
| Sichtprüfung der Bitmaps | Alle neun Schlafbilder und „Ruhe“ auf hellem und dunklem Hintergrund geprüft. |

Die automatische Build-Auswahl scheiterte bei der Paketerkennung durch `xcodebuild`. Der Swift-Bauweg und die Swift-Tests liefen mit projektlokalem Modul-Cache und `--build-system native --disable-sandbox`, weil sich die zusätzliche SwiftPM-Sandbox hier nicht starten ließ.

## Offen

- `scripts/screenshots.sh` brach beim App-Start mit `Abort trap: 6` ab. Die vorhandenen Dateien unter `docs/screenshots/14-hawara-*` bleiben auf dem bisherigen Stand.
- Der Sichttest in der echten Menüleiste und der vollständige Swift-Testlauf mit Zugriff auf lokale TCP-Ports stehen aus.
