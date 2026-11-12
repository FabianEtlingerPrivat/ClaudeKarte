---
name: brigade
description: "Küche: zeigt die Besetzung der Brigade (welches Modell und welcher Aufwand für Berater, Chefkoch, Sous Chef, Koch, Commis und Prüfer) und stellt Preset oder einzelne Rollen um. Verwenden bei /brigade oder wenn der User die Modelle der Küche ändern will."
model: {{MODELL}}
effort: {{AUFWAND}}
{{MARKER}}
---

# Brigade anzeigen und umstellen

Werkzeug: `python3 "{{ANRICHTEN}}"` (im Folgenden ANRICHTEN). Es schreibt nur `{{BRIGADE}}`, die Agents `commis`, `koch`, `pruefer`, die Skills `sous-chef` und `brigade` und in `~/.claude/settings.json` nur `model`, `advisorModel` und `modelSettings.<Modell>.effortLevel`. Vorher legt es Sicherungen an.

1. Führ `ANRICHTEN zeigen` aus und zeig dem User die Tabelle.
2. Frag mit **AskUserQuestion**, was er ändern will. Optionen: „Preset wechseln“, „Eine Rolle ändern“, „Als Preset speichern“, „Nichts ändern“.
3. Je nach Antwort, wieder mit AskUserQuestion:
   - Preset: die Namen aus `ANRICHTEN zeigen --json` (Feld `presets`) zur Auswahl. Dann `ANRICHTEN preset "<Name>" --apply --yes`.
   - Rolle: zuerst die Rolle (Berater, Chefkoch, Sous Chef, Koch, Commis, Prüfer), dann das Modell (fable, opus, sonnet, haiku; beim Berater auch „off“), dann den Aufwand (low, medium, high, xhigh, max; beim Sous Chef ohne max). Dann `ANRICHTEN rolle <berater|chefkoch|sous|koch|commis|pruefer> --modell <m> --aufwand <a> --apply --yes`.
   - Speichern: den Namen frei eingeben lassen (Option „Other“). Dann `ANRICHTEN speichern "<Name>" --apply --yes`.
4. Zeig die Ausgabe von ANRICHTEN. Bricht es mit einem Fehler ab, zeig den Fehler und ändere nichts von Hand.
5. Sag dazu: Agents, Skills und Berater an/aus gelten sofort. Ein anderes Berater-Modell gilt nach `/clear`, das Hauptmodell (Sous Chef) ab der nächsten Sitzung (oder nach `/model`).

Ändere die erzeugten Dateien nie von Hand. Sie werden beim nächsten Anrichten überschrieben.
