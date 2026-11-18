# Goal: Codex als siebte Rolle in der Küche der ClaudeKarte

Baue in die ClaudeKarte (Swift-Mac-App, Küche = Brigade aus `kueche/` und `Sources/KarteCore/Brigade.swift`) die Möglichkeit ein, Arbeit an **Codex** abzugeben. Du machst die ganze Arbeit selbst, von Plan bis Test. Sprache aller Texte in Code-Kommentaren, Menü und Doku: Deutsch, wie im Rest des Projekts.

## Entwurf (so gedacht, halte dich daran, außer du findest einen klaren Fehler und nennst ihn im Bericht)

1. **Neue Rolle `codex`** neben berater, chefkoch, sous, koch, commis, pruefer. Sie hat ein Modell und einen Aufwand wie die anderen, aber andere Werte als Claude-Kurznamen:
   - Modell: Freitext-Auswahl aus `gpt-6.2-sol` (Standard) und weiteren, die `~/.codex/config.toml` oder `codex --help` hergeben. Nicht raten, nichts erfinden.
   - Aufwand: `low`, `medium`, `high`, `ultra`. **Standard in allen drei Presets: `gpt-6.2-sol` auf `high`.**
   - `kueche/brigade.json` bekommt die Rolle in `rollen` und in allen Presets. Alte Dateien ohne `codex` müssen weiter laden (Standard einsetzen).
2. **Anrichten** (`kueche/anrichten.py`): schreibt für die Rolle `codex` nicht in settings.json, sondern eine kleine Datei `~/.claude/sous-chef/codex.json` mit `{"modell": ..., "aufwand": ...}`. Sicherung und Rückgängig wie bei den anderen Dateien. Es darf nie eine echte Datei unter `~/.claude` im Test verändert werden: Tests laufen gegen ein temporäres HOME.
3. **Aufruf-Skript** `kueche/codex_abgeben.py`: liest `codex.json`, nimmt eine Aufgabe (Datei oder stdin) und startet
   `codex exec -m <modell> -c model_reasoning_effort=<aufwand> --sandbox workspace-write -C <Projektordner> -` im Arbeitsordner, schreibt die Ausgabe in eine Logdatei unter `~/.claude/sous-chef/codex-laeufe/` und gibt Pfad und Ergebnis zurück. Kein `--dangerously-bypass-approvals-and-sandbox`, nie. Ohne `codex` im PATH: klare deutsche Fehlermeldung.
4. **Bon-Station `codex`** im Skill `sous-chef` (Vorlage unter `kueche/vorlagen/`): Bons mit Station „codex“ gibt der Sous Chef über `codex_abgeben.py` ab, der Prüfer prüft danach die Abnahme wie bei jedem anderen Bon. Ergänze die Vorlage und die Beschreibung im Skill, ohne bestehende Stationen zu ändern.
5. **Menü** (`Sources/ClaudeKarte/KuecheMenu.swift`, `Sources/KarteCore/MenuModel.swift`): die Rolle „Codex“ erscheint mit Modell und Aufwand in der Rollenliste wie die anderen und lässt sich dort wählen. Zusätzlich eine Zeile „Letzter Codex-Lauf: <Zeit> · <ok/Fehler>“, die aus dem neuesten Log kommt. Klick öffnet das Log.
6. **Doku**: `README.md` (Abschnitt Küche) und `HANDTEST-KUECHE.md` um Codex ergänzen, inklusive Checkliste, was nur du am Mac prüfen kannst.

## Regeln

- Arbeite nur im Ordner dieses Repos auf dem Branch `codex`. Nicht pushen, nicht committen (ich schaue erst drüber).
- Fasse nichts unter `~/.claude`, `~/.codex` oder `/Applications` an, außer in den Tests über ein temporäres HOME.
- Bestehende Tests dürfen nicht kaputtgehen. Zu jeder neuen Logik gehören neue Tests (Swift Testing bzw. die vorhandenen Python-Tests).
- Keine neuen Abhängigkeiten.
- Wenn etwas unklar ist, wähle die einfachste Variante und schreibe sie in den Bericht, statt zu raten oder stehenzubleiben.

## Fertig, wenn

- `swift test` grün (Zahl der Tests nennen) und alle Python-Tests grün
- `scripts/build.sh` baut ohne Fehler (nur bauen, nicht installieren)
- `kueche/codex_abgeben.py --trocken` zeigt den Befehl, ohne Codex wirklich zu starten, mit `gpt-6.2-sol` und `high`
- Am Ende ein kurzer Bericht in `GOAL-CODEX-BERICHT.md`: was geändert, was getestet, was offen, was nur ich prüfen kann
