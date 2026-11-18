# Goal: Der Hawara schläft, wenn nichts los ist

Baue in die ClaudeKarte (Swift-Mac-App, Hawara = Pixel-Figur im Menüleisten-Symbol, siehe `Sources/KarteCore/HawaraSprite.swift`, `Sources/ClaudeKarte/HawaraImage.swift`, `Sources/KarteCore/MenuModel.swift`, `design/hawara/`) einen neuen Zustand **„schläft“** ein. Du machst die ganze Arbeit selbst, von Plan bis Test. Texte, Kommentare, Menü und Doku auf Deutsch, wie im Rest des Projekts.

## Entwurf (halte dich daran, außer du findest einen klaren Fehler und nennst ihn im Bericht)

1. **Neuer Zustand** `HawaraSprite.State.sleeping` (Rohwert `schlaf`): Augen zu (`Eyes.closed`), Kopf leicht gesenkt wie bei „ruhe“, dazu ein kleines „z“ bzw. „Zz“ aus Pixeln rechts über dem Kopf, das in 2–3 Bildern langsam hochwandert (Atmen/Schweben, ruhig, kein Hüpfen). Gleicher Pixelstil und gleiche Farben wie die anderen Zustände, auch als Template-Bild für helle und dunkle Menüleiste. `HawaraSprite` darf weiter von nichts anderem in KarteCore abhängen (`scripts/app-icons.sh` übersetzt die Datei allein).
2. **Wann er schläft:** Wenn keine Sitzung arbeitet und keine Karte wartet und seit **5 Minuten** kein Hook-Ereignis ankam (kein Prompt, keine Werkzeugnutzung, keine Antwort). Er schläft auch, wenn gar keine Sitzung offen ist. Jedes neue Hook-Ereignis weckt ihn sofort (dann gilt wieder der normale Zustand). Die 5 Minuten stehen als eine Konstante in KarteCore (testbar, mit injizierbarer Uhr wie bei den anderen Zeitregeln im Projekt), nicht verstreut.
3. **Reihenfolge der Zustände:** wartet auf dich, Fehler und arbeitet schlagen immer „schläft“. „Fertig“ und „bereit“ gehen nach der Ruhezeit in „schläft“ über. Die Erinnerung nach 2 Minuten (orange Rand, Winken) bleibt unverändert und hat Vorrang.
4. **Menü** (`MenuModel.swift`, `KuecheMenu.swift` nur wenn nötig): Kopfzeile zeigt „schläft“, wenn er schläft. Nicht stören und OpenBot-Ausblendung (`IgnoredProjects`) ändern sich nicht.
5. **Bild und Doku:** In `README.md` im Abschnitt Menüleiste den neuen Zustand mit einem Satz erklären. Ein Screenshot oder ein Vorschaubild des Schlaf-Hawaras (hell und dunkel) nach dem Muster der vorhandenen Bilder in `docs/screenshots/`, wenn sich das mit den vorhandenen Skripten erzeugen lässt (`ScreenshotRunner.swift`, `scripts/`). Wenn nicht, lass es weg und schreib das in den Bericht.
6. **HANDTEST.md:** Checkliste, was nur ich am Mac prüfen kann (z. B. „5 Minuten nichts tun, Hawara schläft; Prompt tippen, er ist sofort wach“).

## Regeln

- Arbeite nur in diesem Ordner (Git-Worktree) auf dem Branch `schlaf`. Nicht pushen, nicht committen.
- Fasse nichts unter `~/.claude`, `~/.codex` oder `/Applications` an.
- Bestehende Tests dürfen nicht kaputtgehen. Neue Logik bekommt Tests (Swift Testing, siehe `Tests/KarteCoreTests/HawaraTests.swift` und `MenuModelTests.swift`): Schlaf nach 5 Minuten, Wecken durch Hook, Vorrang von wartet/arbeitet/Fehler, Sprite-Raster des neuen Zustands.
- Keine neuen Abhängigkeiten. Wenn etwas unklar ist, wähle die einfachste Variante und schreib sie in den Bericht.

## Fertig, wenn

- `swift test` grün (Zahl der Tests nennen) und alle Python-Tests unter `Tests/scripts` grün
- `scripts/build.sh` baut ohne Fehler (nur bauen, nicht installieren)
- Bericht in `GOAL-SCHLAF-BERICHT.md`: was geändert, was getestet, was offen, was nur ich prüfen kann
