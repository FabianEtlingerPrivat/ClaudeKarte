# karte-send

Mod für Claude Code, der zur Mac-App **ClaudeKarte** gehört. Die App zeigt unter der Notch eine „Fertig“-Karte, sobald Claude eine Antwort beendet hat. In dieser Karte kannst du direkt eine Antwort tippen. Dieser Mod holt solche Antworten für die eigene Sitzung bei der App ab und reicht sie ein, als hättest du sie selbst im Chat getippt.

Ursprünglich hieß der Mod „claude-karte-send“. `claude plugin validate` lehnt Namen ab, die mit `claude-` beginnen, weil sie Anthropic vorbehalten sind. Deshalb heißt er jetzt `karte-send`.

## Was er tut, und was nicht

- Fragt alle 1,5 Sekunden (höchstens ein Abruf gleichzeitig, jeder höchstens 25 Sekunden) `http://127.0.0.1:<Port>/mod/next` nach einer Nachricht für `$.session.id()`.
- Meldet sich per Challenge-Response an: Das Token verlässt den Mod nie. Jede Anfrage trägt einen Zufallswert, die Zeit und `HMAC-SHA256(Token, Anfrage)`. Jede Nachricht der App trägt `HMAC-SHA256(Token, Antwort)` und wird nur mit gültiger Signatur eingereicht. Ein fremdes Programm auf dem Port erfährt so nichts und kann nichts unterschieben. Weil die Mod-Umgebung nur `crypto.subtle.digest` bietet, ist HMAC nach RFC 2104 selbst gebaut und mit den Testvektoren aus RFC 4231 geprüft.
- Bei einer Nachricht ruft er `$.prompt.submit({ text, asUser: true })` auf. Das kostet genauso viel wie eine selbst getippte Nachricht.
- Er benutzt kein Modell, liest keine Dateien, startet keine Programme und spricht nur mit `127.0.0.1`.
- Läuft die App nicht, bleibt er still.

## Einrichtung

1. ClaudeKarte starten (legt `~/.claudekarte/hook-token` an).
2. Mod installieren, z. B. für eine Sitzung: `claude --plugin-dir <Pfad>/mod/karte-send`.
3. Unter `/config` beim Mod das Feld **Token** setzen: Inhalt von `~/.claudekarte/hook-token`. Den Port nur ändern, wenn die App nicht auf 53210 läuft.

Ohne Token macht der Mod nichts.

## Prüfen

```
claude plugin validate mod/karte-send
claude plugin test mod/karte-send
```
