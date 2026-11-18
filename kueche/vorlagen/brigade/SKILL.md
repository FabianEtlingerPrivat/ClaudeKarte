---
name: brigade
description: "Küche: zeigt die Modelle und Aufwände für Berater, Chefkoch, Sous Chef, Koch, Commis, Prüfer und Codex und stellt Presets oder einzelne Rollen um. Verwenden bei /brigade oder wenn der User die Modelle der Küche ändern will."
model: {{MODELL}}
effort: {{AUFWAND}}
{{MARKER}}
---

# Brigade anzeigen und umstellen

Werkzeug: `python3 "{{ANRICHTEN}}"` (im Folgenden ANRICHTEN). Es schreibt `{{BRIGADE}}`, die Agents `commis`, `koch`, `pruefer` und die Skills `sous-chef` und `brigade`. Die Codex-Besetzung steht in `sous-chef/codex.json`. In `settings.json` setzt es `model`, `advisorModel` und `modelSettings.<Modell>.effortLevel`. Vorher legt es Sicherungen an.

1. Führ `ANRICHTEN zeigen` aus und zeig dem User die Tabelle.
2. Frag mit **AskUserQuestion**, was er ändern will. Optionen: „Preset wechseln“, „Eine Rolle ändern“, „Als Preset speichern“, „Nichts ändern“.
3. Je nach Antwort, wieder mit AskUserQuestion:
   - Preset: die Namen aus `ANRICHTEN zeigen --json` (Feld `presets`) zur Auswahl. Dann `ANRICHTEN preset "<Name>" --apply --yes`.
   - Rolle: zuerst zwischen Berater, Chefkoch, Sous Chef, Koch, Commis, Prüfer und Codex wählen. Für Claude gibt es fable, opus, sonnet und haiku, beim Berater auch „off“. Die Aufwände sind low, medium, high, xhigh und max, beim Sous Chef ohne max. Bei Codex biete gpt-6.2-sol (Standard), gpt-6.2-astra, gpt-6.1-sol, gpt-6.1-terra, gpt-6-sol, gpt-6-astra, gpt-6-luna, gpt-5.6-sol, gpt-5.6-terra und gpt-5.6-luna an, dazu die freie Eingabe einer Modell-ID aus der Codex-Konfiguration. Die Aufwände sind low, medium, high, xhigh, max und ultra (luna kennt kein ultra). Dann `ANRICHTEN rolle <berater|chefkoch|sous|koch|commis|pruefer|codex> --modell <m> --aufwand <a> --apply --yes`.
   - Speichern: den Namen frei eingeben lassen (Option „Other“). Dann `ANRICHTEN speichern "<Name>" --apply --yes`.
4. Zeig die Ausgabe von ANRICHTEN. Bricht es mit einem Fehler ab, zeig den Fehler und ändere nichts von Hand.
5. Sag dazu: Agents, Skills und Berater an/aus gelten sofort. Ein anderes Berater-Modell gilt nach `/clear`, das Hauptmodell (Sous Chef) ab der nächsten Sitzung (oder nach `/model`). Die Codex-Besetzung gilt ab der nächsten Abgabe.

Ändere die erzeugten Dateien nie von Hand. Sie werden beim nächsten Anrichten überschrieben.
