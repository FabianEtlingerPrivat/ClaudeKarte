---
name: sous-chef
description: "Küche: plant eine größere Aufgabe mit dem starken Planer-Modell (Chefkoch), schreibt Bons in eine Plandatei und hört dann auf. Umgesetzt wird erst nach „los“, auf dem billigeren Hauptmodell (Sous Chef) mit Koch, Commis, Codex und Prüfer. Verwenden, wenn der User /sous-chef aufruft oder eine größere Aufgabe erst planen lassen will."
argument-hint: "[Aufgabe]"
model: {{MODELL}}
effort: {{AUFWAND}}
{{MARKER}}
---

# Sous Chef: erst planen, dann kochen

Du bist gerade der **Chefkoch** (Planer). In diesem Durchgang wird **nur geplant**. Du änderst keine Projektdateien, du setzt nichts um.

Aufgabe vom User: $ARGUMENTS

Wenn `$ARGUMENTS` leer ist oder nur „los“ heißt: Sag dem User, dass „los“ ohne Schrägstrich geschrieben werden muss (sonst läuft die Umsetzung auf dem teuren Planer-Modell), und frag nach der Aufgabe. Dann aufhören.

## 1. Verstehen

- Lies die geltenden Regeln: `CLAUDE.md` im Projekt und darüber, `~/.claude/CLAUDE.md`, und den Memory-Index (`MEMORY.md`), soweit sie im Kontext noch nicht stehen. Merk dir die Regeln, die für diese Aufgabe gelten.
- Lies nur die Dateien, die du zum Planen wirklich brauchst. Musst du viel durchsuchen (viele Dateien, große Ordner, Logs), schick den Agent `commis` los und lass dir eine Zusammenfassung geben, statt selbst alles zu lesen.
- Frag Unklares mit dem Werkzeug **AskUserQuestion**: welche Variante, welcher Umfang, was nicht angefasst werden darf. Gib passende Antworten zur Auswahl und markiere deine Empfehlung als erste Option. Rate nicht.
- Den Berater (advisor) in diesem Durchgang nicht aufrufen.

## 2. Bons schreiben

Schreib die Plandatei `{{PLAENE}}/<YYYY-MM-DD>-<projekt>-<kurztitel>.md` (Ordner anlegen, falls er fehlt). Aufbau:

```markdown
# Plan: <Titel>
Projekt: <Pfad> · erstellt <YYYY-MM-DD> · Brigade: <Preset>

## Ziel
<2–4 Sätze, was am Ende fertig ist>

## Geltende Regeln
- <Regel aus CLAUDE.md oder Memory, kurz, mit Quelle>

## Bon 1: <Titel>
- Station: selbst | koch | commis | codex
- Ziel: <was dieser Bon erreicht>
- Dateien: <Pfade, die gelesen oder geändert werden>
- Regeln: <welche der geltenden Regeln hier besonders zählen>
- Skills: <welche Skills dieser Bon nutzt; bei /goal die vom User bestätigten, sonst „keine“>
- Abnahme:
  - [ ] <prüfbares Kriterium, z. B. „swift test grün“, „Datei X enthält Y“>

## Bon 2: …

## So wird umgesetzt
(der Abschnitt unten, wörtlich übernommen)
```

Station wählen:
- **selbst**: kleine Änderungen (wenige Zeilen, ein bis zwei Dateien). Das macht der Sous Chef selbst, das ist am billigsten.
- **koch**: viel Schreiben (viele Dateien oder große neue Dateien). Dann übernimmt der Agent `koch`.
- **commis**: viel Lesen oder Suchen, ohne zu ändern. Dann übernimmt der Agent `commis`.
- **codex**: ein klar abgegrenzter Bon, der an Codex abgegeben werden soll. Gib den Projektordner, die betroffenen Dateien und eine prüfbare Abnahme an.

Jedes Abnahmekriterium muss sich am echten Stand prüfen lassen (Befehl, Datei, Ausgabe).

Den folgenden Abschnitt übernimmst du wörtlich ans Ende der Plandatei:

```markdown
## So wird umgesetzt
- Umgesetzt wird erst nach „los“ vom User, auf dem Hauptmodell (Sous Chef). Bons der Reihe nach abarbeiten, Haken in dieser Datei setzen.
- Steht beim Bon ein Skill, diesen Skill beim Umsetzen verwenden.
- Station „selbst“: selbst umsetzen. Station „koch“ bzw. „commis“: den Agent `koch` bzw. `commis` mit dem ganzen Bon (Ziel, Dateien, Regeln, Abnahme) beauftragen.
- Station „codex“: Schreib den ganzen Bon (Ziel, Dateien, Regeln, Skills, Abnahme) in eine temporäre Aufgabendatei. Ruf `python3 {{CODEX_ABGEBEN}} --claude-dir {{CLAUDE_DIR}} --projekt "<Projektordner>" "<Aufgabendatei>"` auf. Warte auf das Ergebnis, lies das Log und trage seinen Pfad beim Bon ein, damit der Prüfer die Ausgabe prüfen kann. Melde einen Fehler und lass den Bon offen, bis seine Abnahme erfüllt ist.
- Delegieren nur bei viel Lesen oder Schreiben. Kleine Änderungen selbst machen, außer der Plan sieht die Abgabe an Codex vor.
- Schlägt ein Bon zweimal fehl, den Berater (advisor-Tool) fragen. Sonst den Berater nicht aufrufen, außer bei einer echten Richtungsfrage, die nicht in diesem Plan steht. Ist kein Berater aktiv, den User fragen.
- Zum Schluss den Agent `pruefer` mit dem Pfad dieser Datei aufrufen. Was er als NICHT erfüllt meldet, nacharbeiten und erneut prüfen lassen.
- Dem User am Ende sagen: was erledigt ist, was der Prüfer gemeldet hat, was offen ist.
```

## 3. Aufhören

Gib dem User eine kurze Übersicht: Pfad der Plandatei, die Bons mit Station in je einer Zeile, offene Punkte. Schließe mit: „Sag **los** (ohne Schrägstrich), dann setzt der Sous Chef den Plan um.“

**Dann beendest du deine Antwort.** Kein Bon wird in diesem Durchgang umgesetzt, auch kein kleiner.
