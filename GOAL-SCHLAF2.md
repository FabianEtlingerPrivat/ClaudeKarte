# Goal: Der schlafende Hawara sieht aus wie das Claude-Maskottchen, mit aufsteigenden Z

Referenzbild: `design/hawara/referenz-claude-app.png` (so sieht die Figur in der Claude-App für Mac aus; dort mit blauen Funken darüber, orange Figur: **nur die Form und die Haltung übernehmen, nicht die Farben**). Schau es dir an, bevor du anfängst.

Der jetzige Zustand „schläft“ (`HawaraSprite.State.sleeping`, siehe `Sources/KarteCore/HawaraSprite.swift`, `Sources/ClaudeKarte/HawaraImage.swift`, `Sources/ClaudeKarte/ScreenshotRunner.swift`, `design/hawara/Hawara.dc.html`) sieht schlecht aus: gesenkte Stirn, abgeschnittene rechte Ecke, ein klobiges „Z“. Das soll weg. Du machst die ganze Arbeit selbst, von Plan bis Test. Texte, Kommentare und Doku auf Deutsch.

## Entwurf (halte dich daran, außer du findest einen klaren Fehler und nennst ihn im Bericht)

1. **Figur:** exakt die normale, gerade Figur wie im Referenzbild und wie im Zustand „ruhe“: voller Körper (Spalten 2–13, Zeilen 0–7), Arme links und rechts, vier Beine. **Keine** gesenkte Stirn, nichts abgeschnitten, keine verschobene Figur. Sie steht ganz ruhig.
2. **Farbe:** Die Figur selbst bleibt wie bei den anderen Zuständen (außer „Frage“): schwarz bzw. weiß als Schablonenbild, das macOS passend zur hellen oder dunklen Menüleiste färbt. **Nicht orange.** Nur die **Z sind orange** (gleiches Orange wie bei „Frage / Freigabe“). Das Orange muss auf heller und dunkler Menüleiste lesbar sein; weil die Z farbig sind, ist das Symbol dann kein reines Schablonenbild mehr. Mach das so, wie es schon beim Zustand „Frage“ mit seiner orangen Figur gelöst ist (gleicher Weg, gleiche Orange-Konstante).
3. **Augen zu:** die Augen sind geschlossen, als flache waagerechte Striche (statt der senkrechten Balken im Referenzbild). Nutze oder ergänze dafür `Eyes.closed` so, dass es deutlich nach „schläft“ aussieht (zwei Pixel breit, eine Zeile hoch, an der Stelle des Auges).
4. **Die Z:** über dem Kopf steigen Z auf, wie die blauen Funken im Referenzbild, nur als Pixel-Buchstaben „Z“. Mindestens drei Z gleichzeitig in unterschiedlichen Größen und Abständen (kleines 3×3-Z, mittleres 4×4 oder 5×5, größeres 5×5), rechts über dem Kopf. In der Animation wandert jedes Z nach oben rechts, **wird dabei größer oder kleiner und verschwindet am Ende** (ausblenden über 2–3 Bilder, etwa durch Verkleinern und zuletzt Weglassen von Pixeln), dann beginnt es unten neu. Die Z sind zeitlich versetzt, so dass immer eins gerade entsteht und eins verschwindet. Mindestens 6 Bilder in einer Schleife von insgesamt etwa 3 Sekunden. Farbe der Z: orange (siehe 2.), nicht blau.
5. **Platz:** Das Symbol darf dafür höher werden (mehr Zeilen über dem Kopf) und rechts etwas breiter, sofern es in die Menüleiste passt. Prüfe die Höhe der Menüleisten-Bilder und halte dich daran, notfalls skalierst du die ganze Figur gleichmäßig. Die Maße der anderen Zustände dürfen sich nicht ändern.
6. **Weiter wie bisher:** wann er einschläft (5 Minuten ohne Hook), Aufwachen, Vorrang der anderen Zustände, Menüzeile „schläft“.
7. **Doku und Bilder:** `design/hawara/Hawara.dc.html` (der Pixelvergleich im Test nutzt sie), `README.md` und `HANDTEST.md` anpassen, soweit sie den alten Zustand beschreiben. Die Vorschaubilder in `docs/screenshots/14-hawara-schlaf-*.png` und `14-hawara-zustaende.png` erzeugt `scripts/screenshots.sh`; in deiner Arbeitsumgebung bricht das Skript ab. Versuche es, und wenn es abbricht, lass die Bilder unverändert und schreib in den Bericht, dass ich sie neu erzeugen muss.

## Regeln

- Arbeite nur in diesem Ordner auf dem Branch `codex`. Nicht pushen, nicht committen.
- Fasse nichts unter `~/.claude`, `~/.codex` oder `/Applications` an.
- Bestehende Tests dürfen nicht kaputtgehen (Zahl der Tests nennen). Neue Logik bekommt Tests: Raster der Figur im Schlafzustand gleich dem von „ruhe“ (ohne Augen), Z-Bilder wandern nach oben und werden zuletzt leer, Schleifenlänge, Z orange und Figur nicht orange. Passe die alten Tests für den jetzigen Schlafzustand an.
- `HawaraSprite.swift` darf weiter von nichts anderem in KarteCore abhängen (`scripts/app-icons.sh` übersetzt die Datei allein).
- Keine neuen Abhängigkeiten. Bei Unklarheit die einfachste Variante wählen und im Bericht nennen.

## Fertig, wenn

- `swift test` und alle Python-Tests unter `Tests/scripts` grün, `scripts/build.sh` baut ohne Fehler (nur bauen, nicht installieren)
- Bericht in `GOAL-SCHLAF2-BERICHT.md`: was geändert, was getestet, was offen
