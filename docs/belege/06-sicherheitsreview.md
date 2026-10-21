# Sicherheits-Review (unabhängiger Subagent)

Am 2026-10-22 hat ein eigener Subagent (`general-purpose`, nur lesend) den Code geprüft und seine Proben gegen eine eigene App-Instanz laufen lassen (127.0.0.1:53280, `CLAUDEKARTE_HOME=.work/review-home`). Geprüft hat er Token, Header, Eingaben, Datei-Rechte und die Änderung an `settings.json`. Er hat nichts committet und `~/.claude` nicht gelesen. Seine Prüfskripte liegen unter `.work/review/` (nicht versioniert).

Unten steht die Zusammenfassung seiner vier Berichte. Gekürzt sind sie, die Schlussaussagen sind wörtlich.

## Runde 1 (Commit d3edc17): 12 Befunde, 6 Hinweise

| ID | Schwere | Befund | Behoben in |
| --- | --- | --- | --- |
| S1 | hoch | Kürzung bzw. Leerzeichen-Füllung versteckt einen Teil des Befehls, Erlauben trotzdem mit einem Klick | c521097, 125d707, ab2cf5d |
| S2 | mittel | U+2028/2029/0085 und Füllzeichen umgehen die Zeilengrenze | c521097 |
| S3 | mittel | Deinstallation entfernt auch fremde HTTP-Hooks | c521097 |
| S4 | mittel | Gleichzeitige Änderung an settings.json geht verloren | c521097 |
| S5 | mittel | Fremder Prozess auf dem Port bekommt das Token, Mod nimmt untergeschobene Texte an | c521097 (Mod per HMAC; HTTP-Hooks: dokumentiertes Restrisiko) |
| S6 | mittel/niedrig | Schneller zweiter Klick trifft die nächste Karte | c521097 |
| S7 | niedrig | Gefahr-Erkennung umgehbar (`\rm`, `eval`, `bash -lc`, `$(…)` …) | c521097, 125d707, ab2cf5d, 73e336d |
| S8 | niedrig | Token im Klartext in der Deinstallations-Vorschau | c521097 |
| S9 | niedrig | Datei-Karten zeigen nur den Pfad | c521097 |
| S10 | niedrig | Body wird vor der Anmeldung gepuffert, Verbindungsflut | c521097, 125d707 |
| S11 | niedrig | Doppelte JSON-Schlüssel und `Infinity` gehen beim Umschreiben verloren | c521097 |
| S12 | niedrig | `agent_type` ungesäubert | c521097 |
| H1–H6 | Hinweis | doppeltes `Sec-Fetch-Site`, Vollbreiten-Hex im Token, fehlendes `fsync`, O_NOFOLLOW, Test-API, `.profraw`/`__pycache__` im Repo | c521097, 125d707 |

## Runde 2 (Commit c521097)

S1 war nur teilweise behoben (umbrochene Zeilen, andere Leerzeichen-Arten). Neu kamen hinzu:

- **S13** (mittel): Eine `eval`-Kette erzeugt exponentielle Laufzeit und friert die App ein.
- **S14** (niedrig): Pfade werden mit Groß-/Kleinschreibung verglichen.

Behoben in 125d707.

## Runde 3 (Commit 125d707)

Neu kamen hinzu:

- **S15** (niedrig): Sehr breite Schriftzeichen machen die Karte höher als das Panel.
- **S16** (niedrig): Viele `$(…)` belegen den Main-Thread bis zu 40 s.
- **S17** (Hinweis): Gestapelte Kombinationszeichen.
- Reste von **S7** und **S14**.

Behoben in ab2cf5d.

## Runde 4 (Commit ab2cf5d) und Bestätigung (Commit 73e336d)

Neu war **S18** (niedrig): Die Pipe-Regex hatte quadratische Laufzeit, bis 20 s. In 73e336d wurde sie durch eine Erkennung im Tokenizer ersetzt. Gemessen vorher → nachher:

- `"|"`×19 999: 20,5 s → 0,019 s
- gegen die laufende App: 19,5 s → 0,01 s

Der letzte Heuristik-Hinweis des Reviewers (Pipe in `(sh)`, `{ sh; }`, `|&`, `xargs sh`) ist zusätzlich in Commit „S7-Rest“ nach 73e336d umgesetzt und mit Tests belegt.

### Schlussaussage des Reviewers (wörtlich, Bestätigung zu 73e336d)

> **Ergebnis: S18 ist behoben.** Zu Token, Header-Prüfung, Eingaben, Datei-Rechten und settings.json bestehen keine offenen Punkte mehr. Aus meiner Sicht ist Abnahmekriterium 6 erfüllt.

| Bereich | Bewertung |
|---|---|
| Token | keine offenen Punkte; Restrisiko der HTTP-Hooks bei nicht laufender App dokumentiert und akzeptiert |
| Header | keine offenen Punkte |
| Eingaben | keine offenen Punkte |
| Datei-Rechte | keine offenen Punkte |
| settings.json-Änderung | keine offenen Punkte |

### Akzeptiertes Restrisiko (dokumentiert in README.md → Sicherheit)

Läuft die App nicht, könnte ein anderes lokales Programm den Port belegen und die HTTP-Hook-Anfragen samt Token in der URL bekommen. Das liegt an der Architektur der HTTP-Hooks: Claude Code ruft die URL auf und kann den Server nicht prüfen.

Gegenmaßnahmen:
- eine Warnkarte, wenn der Port belegt ist
- die App immer laufen lassen
- bei Verdacht das Token erneuern

Der Mod ist davon nicht betroffen (HMAC). Der Reviewer schlägt eine optionale Härtung vor: launchd-Socket-Aktivierung.
