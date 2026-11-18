# HANDTEST Küche: Checkliste für dich

Hier steht, was sich automatisch **nicht** prüfen ließ. Hake ab, was klappt, und schreib Abweichungen direkt darunter.

> **Stand 2026-11-12 (Branch `kueche`, nicht gepusht):**
> - 338 Swift-Tests grün (310 alte + 28 neue) und 79 Python-Tests grün, davon 35 für Anrichten
> - Die App ist mit `scripts/build.sh` gebaut und in `/Applications` installiert. Die alte v3-App liegt in `.work/app-backup-20261112-122039/`
> - Eine Küche-Probe in der echten App hat im Testordner `.work/kueche-probe` „Sparsam“ und danach „Sous Chef → hoch“ angeklickt. Das Menü zeigte dann „Küche · Eigenes“. In der Kopie deiner settings.json haben sich nur `model`, `advisorModel` und `modelSettings` geändert
> - Erstes echtes Anrichten nach deinem Ok: Preset Ausgewogen. Die Sicherung liegt in `~/.claude/sous-chef/sicherungen/20261112-122132/settings.json`
> - Danach hast du entschieden, den Berater vorerst auszuschalten, wegen OpenBot (Punkt 5 der damaligen Testergebnisse). Seitdem ist `"advisorModel": "off"` gesetzt und die Küche zeigt „Eigenes“. Wieder einschalten: Küche → Berater → Fable 5.2, wenn OpenBot geklärt ist
> - Terminal-`claude` ist auf 2.1.322 aktualisiert. Die VS-Code-Erweiterung 2.1.322 ist installiert, das offene Fenster lief aber noch mit 2.1.319
>
> **Ergebnis der damaligen Tests** (echte Aufrufe mit claude 2.1.322):
> 1. Sonnet als Hauptmodell mit Fable als Berater geht. Fable wurde wirklich gefragt. Jeder Aufruf schickt aber den ganzen Verlauf mit (im Test 35K Tokens, ca. 0,30 $). Darum soll /sous-chef den Berater sparsam einsetzen.
> 2. Ein Skill mit `model: fable` läuft wirklich auf Fable (`claude-fable-5-2`), aber nur bis zu deinem nächsten Prompt.
> 3. `model` gilt erst ab der nächsten Sitzung. Beim Berater gilt **an/aus sofort**, auch in laufenden Sitzungen: Direkt nach dem ersten Anrichten hatte die laufende Sitzung das advisor-Werkzeug. Ein **Wechsel** des Berater-Modells gilt erst nach `/clear` oder `/compact`. Agents und Skills gelten sofort, nur der allererste Agent in einem neuen `~/.claude/agents` braucht einmal einen Neustart.
> 4. Berater „aus“ wird als `"advisorModel": "off"` geschrieben. Ohne den Schlüssel nimmt Claude Code Opus als Berater.
> 5. `advisorModel` gilt für **jede** Claude-Code-Sitzung, auch für OpenBot. OpenBot startet mit `--model haiku --effort low` und Claude 2.1.312. Dort heißt `fable` noch Fable 5.1 (10/50 $).
> 6. Sparsam und Volle Power hat Claude selbst besetzt (vorgegeben war nur Ausgewogen). Ändern geht über `kueche/brigade.json`. Die Tests prüfen nur, dass dabei kein Berater schwächer ist als der Sous Chef.

## 0. Vorbereitung

- [ ] **Offen:** VS Code einmal neu laden (⌘⇧P → „Developer: Reload Window“), damit die Erweiterung 2.1.322 läuft. Im Terminal muss `claude --version` 2.1.322 zeigen
- [ ] Alle offenen Claude-Sitzungen einmal neu starten. Erst dann gelten Sonnet als Hauptmodell, Fable als Berater und die neuen Agents

## 1. Menü aufgeräumt

- [ ] Menü öffnen, ohne Taste: Es gibt **kein** „Demo“ und **kein** „App-Icon“. Kopfzeilen, Limits, „Nicht stören“, „Heute“, „Letzte 30 Tage“, „Bildschirm an Claude schicken“ und „Beenden“ sind da
- [ ] Menü mit gedrückter ⌥-Taste öffnen (⌥ halten, dann auf den Hawara klicken): „Demo“ und „App-Icon“ sind da und funktionieren wie bisher
- [ ] Eine neue Sitzung starten und noch nichts tippen („bereit“): Sie steht **nicht** im Menü
- [ ] Etwas fragen: Während Claude arbeitet, steht die Sitzung da („arbeitet · …“). Bei einer Frage oder Freigabe steht „wartet auf dich“
- [ ] Nach der Antwort steht „fertig“. Etwa eine Minute später meldet Claude Code den Leerlauf. Dann steht „wartet auf dich“ und der Hawara wird orange (wie bisher). Nach 30 Minuten ab der Antwort ist die Sitzung beim nächsten Öffnen des Menüs trotzdem weg
- [ ] Bei mehr als 8 sichtbaren Sitzungen zählt „+ N weitere Sitzungen“ nur die sichtbaren mit (fertige Sitzungen, die älter als 30 Minuten sind, und Sitzungen auf „bereit“ zählen nicht)
- [ ] Ein Klick auf eine Sitzung holt wie bisher ihr Fenster nach vorn

## 2. Menü „Küche“

- [ ] Bei ausgeschaltetem Berater steht „Küche · Eigenes“. Darunter sind die Presets mit „✓ Eigenes“, „Als Preset speichern …“, die sieben Rollen mit Modell und Aufwand sowie „Diese Woche: …“.
- [ ] „Diese Woche“ zeigt Anteile (z. B. „Opus 80 % · Sonnet 15 % · Haiku 5 %“). Direkt nach dem Start steht dort ein paar Minuten lang „wird im Hintergrund gelesen …“
- [ ] Preset „Sparsam“ anklicken: Beim nächsten Öffnen steht „Küche · Sparsam“. `~/.claude/agents/koch.md` enthält `model: haiku`, und `~/.claude/settings.json` hat `"model": "haiku"` und `"advisorModel": "opus"`
- [ ] Rolle ändern: Prüfer → Modell → Opus 5.5. Danach steht „Küche · Eigenes“ und unter Presets „✓ Eigenes“ (grau)
- [ ] Beim Berater gibt es „aus“ und statt Aufwand den Hinweis „Aufwand legt Claude Code fest“. Beim Sous Chef fehlt „maximal“
- [ ] „Als Preset speichern …“ mit dem Namen „Test“: Es erscheint unter den Presets mit Haken, dazu „Presets verwalten …“ mit „Test“
- [ ] Ungültige Namen werden im Fenster abgefangen und nachgefragt („Eigenes“, „sparsam“, leer, mehr als 40 Zeichen, „-x“)
- [ ] Noch einmal „Test“ speichern: Vorher kommt die Frage „Preset „Test“ überschreiben?“
- [ ] Presets verwalten → Test → Umbenennen … → „Test 2“, danach Löschen … → bestätigen: Das Preset ist weg
- [ ] Ausgewogen wieder anklicken: „Küche · Ausgewogen“, settings.json wieder `"model": "sonnet"`, `"advisorModel": "fable"`
- [ ] Nach jedem Klick liegt eine neue Sicherung in `~/.claude/sous-chef/sicherungen/` (es bleiben höchstens 30)
- [ ] Es gibt keine Töne
- [ ] Fehlerfall: `~/.claude/sous-chef/brigade.json` kurz kaputt machen (z. B. eine Klammer löschen). Das Menü zeigt „Küche · ?“ und „Nicht lesbar“. Datei aus der Sicherung zurückholen

## 3. /brigade

- [ ] In einer neuen Sitzung `/brigade`: Es zeigt die Tabelle und fragt mit Auswahlknöpfen, was du ändern willst
- [ ] Ein Preset darüber umstellen: Das Menü „Küche“ zeigt danach dasselbe Preset

## 4. /sous-chef (der eigentliche Test)

- [ ] In einer neuen Sitzung (Hauptmodell Sonnet) `/sous-chef <eine kleine echte Aufgabe>`: Der Chefkoch fragt Unklares mit Auswahlknöpfen, schreibt die Plandatei nach `~/.claude/sous-chef/plaene/` und **hört dann auf**, ohne etwas umzusetzen
- [ ] Die Plandatei hat Ziel, geltende Regeln und Bons mit Station, Dateien, Regeln und Abnahme, am Ende den Abschnitt „So wird umgesetzt“
- [ ] „los“ (ohne Schrägstrich) schreiben: Die Umsetzung läuft auf Sonnet. Kleine Bons macht der Sous Chef selbst, große gehen an `koch` bzw. `commis`
- [ ] Am Ende ruft er den `pruefer` auf und meldet je Kriterium erfüllt oder nicht erfüllt
- [ ] Im Menü unter „Letzte 30 Tage“ bzw. „Diese Woche“ ist nach ein paar Tagen weniger Opus-Anteil zu sehen (damit misst du, ob es spart)

## 5. Codex auf deinem Mac

- [ ] Starte die aus diesem Branch gebaute App aus `build/ClaudeKarte.app`. Prüfe unter *Küche → Codex*, dass alle drei festen Presets `gpt-6.2-sol` und „hoch“ anzeigen. Wähle „äußerst hoch“ und prüfe, dass beim nächsten Öffnen „Küche · Eigenes“ erscheint.
- [ ] Wähle das in deiner Codex-Konfiguration hinterlegte Modell, sofern es vom Standard abweicht. Gib auch eine bekannte ID über „Modell-ID eingeben …“ ein und prüfe Haken und Rollenbeschriftung. Stelle danach dein gewünschtes Preset wieder ein.
- [ ] Richte die aktualisierten Skills an. Starte in einem Git-Projekt `/sous-chef` mit einem Bon für die Station `codex`, zum Beispiel „Lass Codex den aktuellen Git-Branch ausgeben und prüfe ihn danach.“ Vor „los“ bleibt es beim Plan. Nach „los“ muss der Sous Chef den Logpfad nennen und der Prüfer die Abnahme am Projekt prüfen.
- [ ] Öffne das Menü nach dem Lauf erneut. „Letzter Codex-Lauf“ zeigt Ortszeit und „ok“. Klick auf die Zeile und prüfe, ob sich das richtige Log mit der Antwort öffnet.
- [ ] Prüfe den Fehlerfall mit einer Abgabe ohne `codex` im PATH. Bei Homebrew-Installation eignet sich `printf 'Testbon\n' | PATH=/usr/bin:/bin /usr/bin/python3 kueche/codex_abgeben.py`. Der Aufruf meldet „Codex fehlt im PATH“. Beim nächsten Öffnen zeigt das Menü „Fehler“ und öffnet dieses Log.

## 6. Zurück auf den alten Stand (falls nötig)

- settings.json zurück: `cp ~/.claude/sous-chef/sicherungen/20261112-122132/settings.json ~/.claude/settings.json`
- Agents und Skills entfernen: `rm ~/.claude/agents/{commis,koch,pruefer}.md` und `rm -r ~/.claude/skills/{sous-chef,brigade}`
- Alte App: `.work/app-backup-20261112-122039/ClaudeKarte.app` nach `/Applications` kopieren
