# Goal: Schlaf-Hawara größer, mit drei Z wie die drei Funken in der Claude-App

Bilder zum Ansehen, bevor du anfängst:
- `design/hawara/referenz-claude-app.png`: die Figur der Claude-App mit **drei blauen Funken** über dem Kopf (ein großer, ein mittlerer, ein kleiner Punkt, unterschiedlich weit oben). Nur Aufbau und Verteilung abgucken, keine Farben.
- `design/hawara/referenz-menueleiste-zu-klein.png`: so sieht der jetzige Schlaf-Hawara in der echten Menüleiste aus. **Die Figur ist zu klein** (deutlich kleiner als bei „Ruhe“), die Z sind winzig.

Du machst die ganze Arbeit selbst. Texte, Kommentare und Doku auf Deutsch. Stand: Branch `codex` ist sauber, der letzte Commit hat den jetzigen Schlafzustand (siehe `Sources/KarteCore/HawaraSprite.swift`, `Sources/ClaudeKarte/HawaraImage.swift`, `Sources/ClaudeKarte/ScreenshotRunner.swift`, `design/hawara/Hawara.dc.html`, `Tests/KarteCoreTests/HawaraTests.swift`, `Tests/ClaudeKarteTests/HawaraImageTests.swift`).

## Was sich ändern soll

1. **Figur so groß wie bei „Ruhe“:** Im Menüleisten-Symbol hat ein Rasterpixel der Figur im Schlafzustand **genau dieselbe Größe in Punkten** wie bei „Ruhe“ (heute wird das Symbol herunterskaliert, damit alles in die Höhe passt). Dafür darf das Symbol **breiter** werden, aber **nicht höher** als die Symbole der anderen Zustände. Die Zeilen −1…9 und die Symbolhöhe der anderen Zustände gelten weiter. Die Z kommen deshalb **rechts neben den Kopf**, nicht darüber (Spalten ab 14 bis etwa 21, wie das Symbol „Frage“ mit seinen 21 Spalten). Schreibe einen Test, der die Pixelgröße pro Rasterpunkt von Schlaf und Ruhe vergleicht.
2. **Figur unverändert:** gerade, voller Körper mit Armen und vier Beinen, Augen als flache waagerechte Striche, Schablonenbild (schwarz/weiß je nach Menüleiste), nicht orange. Nur die Z sind orange.
3. **Drei Z wie die drei Funken:** immer bis zu drei Z gleichzeitig mit **drei Größen**: 5×5 (groß), 4×4 (mittel), 3×3 (klein), mit sauber lesbaren Pixel-Z (Entwurf: 5×5 `#####/...#./..#../.#.../#####`, 4×4 `####/..#./.#../####`, 3×3 `###/.#./###`, prüfe, ob die kleinen gut aussehen, und verbessere sie, wenn nicht).
4. **Lebenszyklus je Z (9 Bilder):** weg, klein, mittel, groß, groß, mittel, klein, weg, weg. Dabei wandert es von unten links (neben dem Kopf) nach oben rechts. Das heißt: **es wird größer, dann wieder kleiner und verschwindet kurz**, dann beginnt es unten neu. Die drei Z laufen um je 3 Bilder versetzt, so dass immer eins entsteht, eins groß ist und eins verschwindet. **Sie dürfen sich nie überlappen oder berühren** (mindestens 1 Rasterpunkt Abstand): ein erster Versuch von mir mit festen Wegen überlappte; leg die Wege deshalb so, dass es auf dem Raster garantiert nicht passiert, und **prüfe das in einem Test über alle Bilder**. Eine Schleife dauert etwa 3,6 s (9 Bilder à 0,4 s).
5. **Alles in den Zeilen −1…9** (keine Z, die über den Symbolrand ragen oder abgeschnitten werden), die Z liegen rechts vom Kopf (Spalte ≥ 14), nie über der Figur.
6. Alles andere bleibt: Einschlafen nach 5 Minuten, Aufwachen, Vorrang der Zustände, Menüzeile „schläft“, die Konstante für das Orange der Z.
7. **Doku und Bilder:** `design/hawara/Hawara.dc.html` (der Pixelvergleich im Test nutzt sie), `README.md`, `HANDTEST.md` anpassen. Die Vorschaubilder in `docs/screenshots/14-hawara-*` erzeugt `scripts/screenshots.sh`; in deiner Arbeitsumgebung bricht es ab, dann lass sie unverändert und schreib das in den Bericht. Ich erzeuge sie dann selbst.

## Regeln

- Arbeite nur in diesem Ordner auf dem Branch `codex`. Nicht pushen, nicht committen. Fasse nichts unter `~/.claude`, `~/.codex` oder `/Applications` an.
- Bestehende Tests dürfen nicht kaputtgehen (Zahl nennen), neue Logik bekommt Tests (siehe oben). Alte Tests für Größe und Z-Bilder darfst du an die neue Vorgabe anpassen.
- `HawaraSprite.swift` darf weiter von nichts anderem in KarteCore abhängen (`scripts/app-icons.sh` übersetzt die Datei allein).
- Keine neuen Abhängigkeiten. Bei Unklarheit einfachste Variante, im Bericht nennen.

## Fertig, wenn

- `swift test` und alle Python-Tests unter `Tests/scripts` grün, `scripts/build.sh` baut (nur bauen, nicht installieren)
- Bericht in `GOAL-SCHLAF3-BERICHT.md`: was geändert, was getestet, die genauen Z-Wege (Tabelle Bild → Größe, Position) und was offen ist
