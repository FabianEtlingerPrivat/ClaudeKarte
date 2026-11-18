# HANDTEST: Checkliste für dich

Alles hier ließ sich im automatischen Loop **nicht** prüfen und gilt deshalb noch nicht als erledigt. Hake ab, was klappt, und notiere Abweichungen direkt darunter.

> **Stand 22.10.2026:** Claude hat die Installation nach deinem Ok erledigt:
> - App in `/Applications`, läuft, Anmeldeobjekt eingetragen
> - Hooks und Mod in `~/.claude/settings.json`; Sicherungen `settings.json.claudekarte-backup-20261022-095944` (Original) und `…-100053`
> - geprüft: Die eingetragene URL antwortet mit 200, ein falsches Token wird mit 401 abgewiesen
>
> Die Punkte unten hakst du selbst ab.

Vorbereitung (einmalig, nach deinem Ok, siehe README → Installation):

- [ ] `scripts/build.sh` und `build/ClaudeKarte.app` nach `/Applications` kopiert
- [ ] App gestartet: Symbol in der Menüleiste, **kein** Dock-Symbol, Menü zeigt `Server: 127.0.0.1:53210`
- [ ] `ls -la ~/.claudekarte` zeigt den Ordner mit `drwx------` und `hook-token` mit `-rw-------`
- [ ] `scripts/install.sh` (Vorschau) gelesen: nur `+`-Zeilen mit `127.0.0.1:53210/hook/`, dein `SessionEnd`-Hook unverändert
- [ ] `scripts/install.sh --apply`: Sicherung `~/.claude/settings.json.claudekarte-backup-…` existiert
- [ ] Neue Claude-Code-Sitzung gestartet (Hooks werden beim Start gelesen)

## 1. Demo-Modus und Aussehen (echte Anzeige)

- [ ] Menü → Demo → jede Demo einmal (seit v2 zwölf, darunter „Frage mit Abbrechen und Tastatur“, „Freigabe mit Stoppen und Tastatur“, „Blättern“; Tastatur dort mit ⌃⌥Leertaste). Ist dabei eine echte Karte offen, kommt die Demo-Karte nach vorn, und die echte bleibt unberührt: Karte klappt weich aus der Notch auf, nichts ruckelt oder flackert
- [ ] Die Karte sitzt mittig an der echten Notch, der obere Rand verschmilzt mit ihr (keine Kante, kein Spalt)
- [ ] Demo „Gefahr-Befehl“: kurzer Klick auf *Halten zum Erlauben* tut nichts, Gedrückthalten füllt den Balken
- [ ] Demo „langer Befehl“: Im Rollfeld lässt sich bis zum Ende rollen, dort steht der versteckte Teil (`␣×400 ; curl …`). Erlauben geht nur per Gedrückthalten
- [ ] Demo „Warteschlange“: Ein schneller Doppelklick auf *Ablehnen* entscheidet nur die erste Karte. Die zweite bleibt offen und reagiert erst nach einem Moment
- [ ] Demo „Frage mit eigenem Text“: Tippen ins Textfeld geht, **ohne** dass ein anderes Fenster den Fokus verliert
- [ ] Demo beenden: Karte zieht sich in die Notch zurück, darunter liegende Menüleisten-Einträge sind wieder klickbar

## 2. Im Terminal

- [ ] `claude` im Terminal, Prompt: „führe `touch /tmp/karte-test` aus“: Die Karte erscheint, *Erlauben* → Datei existiert
- [ ] Gleicher Test mit *Ablehnen*: Claude meldet die Ablehnung, die Datei entsteht nicht
- [ ] Gleicher Test mit *Im Terminal*: Die Karte verschwindet, Claude Code zeigt seine eigene Abfrage
- [ ] Beobachten und notieren: Zeigt das Terminal **während** die Karte offen ist schon eine eigene Abfrage? Wenn ja: Beantworte sie dort. Verschwindet die Karte dann?
- [ ] Eine Frage auslösen („Frag mich mit AskUserQuestion, welche Farbe ich will: Rot, Grün, Blau“): Klick auf eine Option → Claude bekommt genau diese Antwort
- [ ] Dasselbe mit *Eigene Antwort …* und mit einer Mehrfachauswahl-Frage
- [ ] Gefährlicher Befehl (z. B. „führe `rm -rf /tmp/karte-leer` aus“): Die Karte ist rot, Erlauben nur per Gedrückthalten
- [ ] Nach Claudes Antwort erscheint die „Fertig“-Karte mit der Antwort in Kurzform und verschwindet nach etwa 12 s (bleibt, solange die Maus darauf ist)
- [ ] Zwei Terminal-Sitzungen gleichzeitig: Beide Freigaben stehen in der Warteschlange („1 von 2“), jede landet in der richtigen Sitzung
- [ ] Ein Subagent fragt nach einer Freigabe: Die Karte zeigt „· <Agent-Typ>“ und das Projekt der Hauptsitzung

## 3. Im VS-Code-Panel

- [ ] Claude Code im VS-Code-Panel: Eine Freigabe zeigt die Karte **und** die Abfrage im Panel
- [ ] Auf der Karte *Erlauben*: Der Befehl läuft und die Panel-Abfrage verschwindet
- [ ] Im Panel *Erlauben*: Der Befehl läuft und die Karte verschwindet (spätestens wenn das Werkzeug fertig ist)
- [ ] Im Panel *Ablehnen*: Die Karte verschwindet. Notieren, wie lange es dauert (automatischer Test mit nachgestelltem Host: etwa 3 s, beim nächsten Ereignis)
- [ ] `AskUserQuestion` im Panel: Die Antwort über die Karte kommt in Claude an

## 4. Mit Alcove gleichzeitig

- [ ] Alcove läuft. Eine Demo-Karte öffnen und dabei mit der Maus über die Notch fahren: Überdecken sich die Karte und Alcoves Ansicht? Bleibt alles bedienbar?
- [ ] Eine echte Bildschirmaufnahme (⇧⌘5) mit Alcove und offener Karte machen und hier ablegen: `docs/handtest/alcove.png`
- [ ] Alcove nach dem Test unverändert (Einstellungen, Verhalten)

## 5. App beenden mitten in einer Freigabe

- [ ] Freigabe auslösen, die Karte ist offen, dann App über das Menü *Beenden*: Claude Code zeigt sofort seine normale Abfrage
- [ ] Dasselbe mit `killall -9 ClaudeKarte` (Absturz): Claude Code macht normal weiter, nichts wird erlaubt
- [ ] App aus, neue Sitzung: Claude Code arbeitet ganz normal (Hooks scheitern still, keine spürbare Verzögerung)

## 6. Antworten schreiben (Mod)

- [ ] Der Mod ist dauerhaft eingetragen (`scripts/install.sh --apply --with-mod`). In einer neuen Sitzung prüfen, dass er geladen ist (`/plugin` oder `/config` zeigt „karte-send“) und keine Fehlerzeile erscheint
- [ ] Nach einer Antwort von Claude zeigt die „Fertig“-Karte das Feld „Antwort an Claude …“. Text tippen, Enter: Der Text erscheint als deine Eingabe in der Sitzung
- [ ] Nach `/clear` funktioniert es weiterhin
- [ ] Ohne Mod zeigt die „Fertig“-Karte den Hinweis statt des Textfelds

## 7. Sonstiges

- [ ] Port belegt: `python3 -m http.server 53210 --bind 127.0.0.1` starten, dann ClaudeKarte starten. Eine Warnkarte „Port 53210 ist belegt“ erscheint. Danach den Python-Server beenden und die App neu starten

- [ ] Zweiter Bildschirm angeschlossen: Die Karte erscheint auf dem eingebauten Display unter der Notch
- [ ] Vollbild-App im Vordergrund: Die Karte erscheint trotzdem
- [ ] Nach Ruhezustand/Aufwachen: Der Server läuft weiter (Menü zeigt den Port, Freigaben kommen an)
- [ ] Übersicht über das Menü „Sitzungen unter der Notch zeigen“: Alle laufenden Sitzungen mit Status

## 8. Deinstallation

- [ ] `scripts/uninstall.sh` (Vorschau): nur `-`-Zeilen mit `127.0.0.1:53210/hook/`
- [ ] `scripts/uninstall.sh --apply`: Danach ist `~/.claude/settings.json` inhaltlich wie vor der Installation (`diff` mit der ersten Sicherung, abgesehen von der Formatierung)
- [ ] App beendet und aus `/Applications` gelöscht, Anmeldeobjekt entfernt, `~/.claudekarte` gelöscht
- [ ] Neue Claude-Code-Sitzung: keine Fehlermeldungen zu Hooks, alles normal

## v2: Tastatur, Abbrechen, Stoppen, Blättern, Menü

> **Stand 22.10.2026, 11:24:** v2 ist nach deinem Ok installiert. Commit `cdd4307`, Build von 11:17.
> - v1 sauber beendet; Sicherung unter `.work/ClaudeKarte-v1-backup.app`
> - v2 nach `/Applications` kopiert und gestartet; Binärdatei identisch mit `build/`, Signatur gültig
> - `settings.json` und `~/.claudekarte/hook-token` unverändert
> - geprüft: gültiges Token 404 (unbekannter Weg) bzw. 422 (kaputter Hook-Body), falsches Token 401, Test-API aus (404)
>
> Zurück zu v1: App beenden, `.work/ClaudeKarte-v1-backup.app` nach `/Applications/ClaudeKarte.app` kopieren, starten. Automatisch geprüft sind Logik, Antwortformate und `claude -p` (siehe [ABNAHME-V2.md](ABNAHME-V2.md)). Was hier steht, gilt erst als erledigt, wenn du es abgehakt hast.

### 9. Echtes Menü

- [ ] Zwei Sitzungen mit offenen Freigaben: Neben dem Menüleisten-Symbol steht **2**, Symbol und Zahl sind orange. Sind alle Karten erledigt, verschwindet die Zahl, und das Symbol ist wieder normal (hell/dunkel passend zur Menüleiste)
- [ ] Klick aufs Symbol: Je Sitzung steht eine graue Zeile „Projekt – Status · N offen“ (z. B. „arbeitet · Bash“), darunter eingerückt die offenen Karten. Die vorn gezeigte Karte hat ein Häkchen
- [ ] Klick auf eine andere Karte im Menü: Genau diese kommt unter der Notch nach vorn („2 von 2“), nichts wird entschieden
- [ ] Ein Befehl mit sehr langem Text bzw. mehreren Zeilen erscheint im Menü einzeilig und gekürzt („…“, Zeilen als „⏎“)
- [ ] Die Zeile „Tastatur: ⌃⌥␣ holt den Fokus …“ steht im Menü. Falls stattdessen „nicht verfügbar“ steht: notieren (siehe Grenzen in README)

### 10. Globales Kürzel: Fokus holen und abgeben

- [ ] Im Terminal tippen, während eine Karte offen ist: Alle Tasten (auch Enter) landen im Terminal, die Karte reagiert nicht und hat **keinen** Leuchtrand
- [ ] Auf *Ablehnen* einer Karte klicken (Warteschlange mit 2 Karten), dann sofort im Terminal Enter tippen: Das Enter landet im Terminal, nicht auf der zweiten Karte
- [ ] ⌃⌥Leertaste: Die Karte bekommt den blauen Leuchtrand, die Fußzeile zeigt die Tasten. Das Terminal bleibt vorn (Menüleiste zeigt weiter „Terminal“)
- [ ] Nochmals ⌃⌥Leertaste: Leuchtrand weg, Tippen geht wieder ins Terminal
- [ ] Mit Fokus die **letzte** offene Karte per Enter erledigen: Leuchtrand weg, die nächste Taste landet wieder im Terminal, ohne vorher klicken zu müssen
- [ ] Mit Fokus eine von **zwei** Karten erledigen: Der Fokus bleibt, die zweite Karte zeigt den Leuchtrand. Ein sofortiges zweites Enter (innerhalb 0,5 s) tut nichts
- [ ] Mit Fokus ins Terminal klicken: Leuchtrand weg, Tippen geht ins Terminal
- [ ] Dasselbe mit VS Code statt Terminal: Nach der Fokus-Abgabe tippt man wieder im Editor bzw. im Claude-Panel
- [ ] Ohne offene Karte ⌃⌥Leertaste: kurzer Warnton, sonst passiert nichts

### 11. Tasten in der Karte

- [ ] Freigabe: Vorauswahl *Ablehnen* hat einen blauen Ring. ↑ → *Erlauben*, ↓ → *Stoppen* → *Im Terminal*. Weiter ↓ bleibt bei *Im Terminal* (kein Umlauf)
- [ ] Freigabe `touch /tmp/karte-v2`: Enter (Vorauswahl) lehnt ab. Neuer Versuch: ↑ Enter erlaubt, die Datei entsteht
- [ ] Gefährlicher Befehl (`rm -rf /tmp/karte-leer`): ↑, dann Enter kurz drücken → nichts. Enter gedrückt halten → der rote Balken füllt sich, die Fußzeile sagt „jetzt ↵ loslassen = erlauben“, Loslassen erlaubt. Vor 1,2 s loslassen → nichts
- [ ] Enter auf *Halten zum Erlauben* halten und dabei ins Terminal klicken (oder ⌘⇥), dann loslassen: Es wird **nicht** erlaubt, die Karte bleibt offen
- [ ] Auf den Befehlstext oder einen Knopf klicken (auch bei offenem Textfeld einer Frage), dann im Terminal tippen: Die erste Taste kommt im Terminal an
- [ ] Mit Fokus ↑ auf *Erlauben*, Fokus abgeben, Fokus wieder holen: markiert ist wieder *Ablehnen*
- [ ] Enter gedrückt halten, während eine neue Karte erscheint: Die neue Karte wird **nicht** entschieden
- [ ] Frage mit 3 Optionen: Ziffern 1–3 neben den Optionen. Ziffer 2 sendet sofort die zweite Option
- [ ] Frage: ↓ ↓ Enter sendet die dritte Option. ↓ bis „Eigene Antwort …“, Enter öffnet das Textfeld, Text tippen (auch Umlaute, ⌘V), Enter sendet. Esc im Feld schließt nur das Feld
- [ ] Mehrfachauswahl: Ziffern und Leertaste schalten um, Enter sendet die Auswahl. Ohne Auswahl tut Enter nichts
- [ ] Esc bei einer Frage: Die Frage wird abgebrochen und Claude hält an (Terminal zeigt den Abbruch, kein weiterer Werkzeugaufruf). Esc bei einer Freigabe: *Stoppen*
- [ ] ← → blättert bei mehreren Karten. Auswahl und getippter Text einer Karte bleiben beim Hin- und Zurückblättern erhalten
- [ ] Akzente/Eingabemethode im Textfeld (z. B. `´` + `e`): Enter während der Komposition schließt nur die Komposition ab und sendet nicht

### 12. Abbrechen und Stoppen in Terminal und VS-Code-Panel

- [ ] Terminal: Frage auslösen, auf der Karte *Abbrechen*: Claude hält an und wartet auf dich. Notieren, was das Terminal anzeigt
- [ ] Terminal: Freigabe auslösen, *Stoppen*: Der Befehl läuft nicht, Claude versucht es nicht erneut und wartet auf dich
- [ ] VS-Code-Panel: dieselben beiden Fälle. Verschwindet die Abfrage im Panel? Hält Claude an? Notieren
- [ ] Nach Abbrechen/Stoppen zeigt das Menü die Sitzung als „bereit“

## Hawara: Menüleiste und App-Icon

> **Stand 23.10.2026, 19:11:** Die Hawara-Version ist nach deinem Ok installiert: `build/ClaudeKarte.app` (Icon A) nach `/Applications` kopiert und gestartet, Binärdatei identisch mit `build/`, Signatur gültig, Port 53210, Token und Hooks unverändert.
> Zurück zu v2: App beenden, `.work/ClaudeKarte-v2-backup.app` nach `/Applications/ClaudeKarte.app` kopieren, starten.

Automatisch geprüft sind Bilder, Zustandswahl, Signatur und CPU (siehe [ABNAHME-HAWARA.md](ABNAHME-HAWARA.md)). Die Screenshots zeigen den echten Knopf, aber auf nachgezeichneten Menüleisten, weil das Recht „Bildschirmaufnahme“ fehlt. Darum von Hand:

- [ ] Helle Menüleiste (helles Hintergrundbild): Der Hawara ist schwarz und scharf. Bei einer Freigabe ist die weiße Karte mit ihrem grauen Rand gut zu erkennen
- [ ] Dunkle Menüleiste: Der Hawara ist weiß, die Karte bei Freigaben weiß mit orangem „!“
- [ ] *Demo Fertig*: Der Hawara hüpft etwa 3 s und steht dann wieder still
- [ ] Systemeinstellungen → Bedienungshilfen → Anzeige → *Bewegung reduzieren* an: Der Hawara steht in jedem Zustand still, wechselt aber weiter den Zustand
- [ ] Menü → *App-Icon*: Haken bei A, die vier Icons sind zu sehen. Finder (`/Applications`) und Aktivitätsanzeige zeigen Icon A

### Hawara schläft

- [ ] `build/ClaudeKarte.app` auf dem üblichen Hook-Port starten. Ohne Claude-Code-Sitzung fünf Minuten warten. Im Menükopf steht „schläft“. Die Figur steht gerade und still. Beide Arme, alle vier Beine und die waagerecht geschlossenen Augen sind erkennbar.
- [ ] Im Schlaf ist die Figur genauso groß wie in „Ruhe“. Das Symbol ist breiter und behält dieselbe Höhe. Die Figur und die Z passen vollständig in die Menüleiste.
- [ ] Rechts neben dem Kopf sind je zwei orangefarbene Z mit sichtbarem Abstand zu sehen. Jedes steigt nach rechts oben, wächst von 3×3 über 4×4 auf 5×5, schrumpft wieder und verschwindet kurz. Die kleinste Form bleibt als Z erkennbar. Nach etwa 3,6 s beginnt die Schleife von vorn.
- [ ] Aus dem Schlaf eine Claude-Code-Sitzung öffnen und einen Prompt abschicken. Der Hawara wacht beim ersten Hook auf und zeigt beim Prompt „arbeitet“.
- [ ] Eine Antwort fertig werden lassen und die Sitzung offen lassen. Nach fünf Minuten ab dem letzten Hook schläft der Hawara wieder. Falls Claude Code danach `idle_prompt` sendet, laufen die fünf Minuten ab dieser Meldung.
- [ ] Eine Frage oder Freigabe länger als fünf Minuten offen lassen. Nach zwei Minuten leuchtet der Kartenrand kurz orange und der Hawara winkt schneller. Er bleibt orange, bis die Karte erledigt ist.
- [ ] Bei heller Menüleiste ist die Figur schwarz, bei dunkler weiß. Die Z sind in beiden Fällen orange und gut zu erkennen. Die Farbe der Figur passt sich auch an, wenn die Menüleiste während des Schlafs ihr Erscheinungsbild wechselt.
- [ ] Mit *Bewegung reduzieren* stehen die Z still. Der Hawara schläft nach fünf Minuten ein und wacht beim nächsten Hook auf. Auch im Standbild folgt die Figurenfarbe der hellen oder dunklen Menüleiste.
- [ ] Bei *Nicht stören* eine Freigabe auslösen. Der Hawara wacht auf und winkt orange, die Karte bleibt eingeklappt. Aktivität in einem ausgeblendeten OpenBot-Projekt lässt den Hawara weiterschlafen.

## v3: Fokus, Bildschirm an Claude, Plan-Karte, Immer erlauben, Zurückspringen, Menü

> **Stand 24.10.2026:** v3 ist auf dem Branch `v3` umgesetzt, aber **nicht gebaut und nicht installiert**: Die Sitzung lief auf Linux ohne Xcode. Die Logik in KarteCore ist mit Swift-Testing-Tests abgedeckt (unter Linux mit Swift 6.0.3 gelaufen, siehe [ABNAHME-V3.md](ABNAHME-V3.md)). Alles mit AppKit, SwiftUI und ScreenCaptureKit ist ungeprüft. Darum zuerst: `scripts/build.sh`, Fehler beheben, `swift test`, dann diese Liste.

### 13. Fokus-Fehler: Tippen in anderen Apps (A)

**Vorbereitung:** Die installierte App beenden (Menü → *Beenden*), dann den neuen Build mit Fokus-Protokoll aus einem eigenen Terminal-Fenster starten:

```bash
build/ClaudeKarte.app/Contents/MacOS/ClaudeKarte --debug-focus 2>&1 | tee .work/fokus.log
```

Jede Zeile `[Fokus] …` nennt das Ereignis, die Entscheidung der `FocusPolicy` und wo die Tasten landen würden (`NSApp.keyWindow`, `panel.isKeyWindow`, App vorn). Getippt wird in einem **anderen** Fenster (zweites Terminal-Fenster bzw. VS Code).

**Erst nachstellen (alter Stand):** Dieselben vier Fälle einmal mit der installierten Hawara-Version (ohne `--debug-focus`) durchspielen und notieren, wo das Tippen landet. Erwartet laut Vermutung: b, c und d schlucken die Tasten, a nicht.

Dann mit dem neuen Build, je einmal mit **Terminal.app** und einmal mit **VS Code** vorn:

- [ ] a) Menü → Demo → *Demo Freigabe*. Nichts auf der Karte anklicken, im Terminal bzw. in VS Code tippen: Alles landet dort. Log: kein `becameKey`
- [ ] b) *Demo Frage*, auf *Eigene Antwort …* klicken: Das Feld öffnet sich **ohne** blinkenden Cursor. Ins Feld klicken, etwas tippen, dann zurück ins Terminal klicken und tippen: Die erste Taste landet im Terminal. Log: `becameKey(textField)`, dann `mouseDownOutside → release`, danach `panel.isKeyWindow=false`
- [ ] c) *Demo Warteschlange* (3 offen), ⌃⌥Leertaste, eine Karte mit Enter beantworten (Leuchtrand bleibt), dann ins Terminal klicken und tippen: landet im Terminal, Leuchtrand weg. Log: `mouseDownOutside → release`
- [ ] d) *Demo Fertig*, ins Feld „Antwort an Claude …“ klicken, tippen, dann ins Terminal klicken: Tippen landet im Terminal
- [ ] Wie b), aber statt zu klicken mit ⌘⇥ in eine andere App wechseln: Log `appActivated(isSelf: false) → release`, Tippen landet dort
- [ ] ⌃⌥Leertaste und dann 20 s nichts tippen: Der Leuchtrand verschwindet von selbst (Log `tick → release`), Tippen geht wieder in die App vorn
- [ ] Mit Fokus Enter auf *Halten zum Erlauben* halten und dabei in eine andere App klicken: Es wird **nicht** erlaubt (wie in 11.)
- [ ] Nach jedem Abgeben steht dieselbe App vorn wie vorher (Menüleiste zeigt sie), kein Fenster springt nach vorn
- [ ] Falls in einem Fall die Tasten trotzdem hängen bleiben: Log-Zeilen hier einfügen. Möglicher nächster Schritt wäre, statt `activate(options: [])` die App kurz über `NSApp.hide` / `unhideWithoutActivation` freizugeben

### 14. Bildschirm an Claude (B)

- [ ] Menü zeigt *Bildschirm an Claude schicken* mit Untertitel „an <Projekt> (zuletzt aktiv)“. Ohne laufende Sitzung ist der Punkt ausgegraut („keine Claude-Sitzung“)
- [ ] Erster Klick ohne Recht: Hinweiskarte „Recht „Bildschirmaufnahme“ fehlt“, *Einstellungen öffnen* führt zur richtigen Seite. ClaudeKarte einschalten, App neu starten. (Achtung: Jeder neue ad-hoc-signierte Build gilt für macOS als neue App, das Recht muss dann evtl. neu erteilt werden)
- [ ] Mit Recht, Terminal-Sitzung mit Mod: Klick → kurz nichts, dann unter der Notch das Feld „Was soll Claude sich ansehen?“ mit Vorschau. Die Karte selbst und der Hawara sind **nicht** auf dem Foto
- [ ] Text tippen (Cursor steht schon im Feld), Enter: In der Sitzung erscheint „Schau dir dieses Bildschirmfoto an: …/shots/<Datum>.png“ plus Text, Claude öffnet das Bild mit Read und beschreibt, was darauf ist
- [ ] Ohne Text Enter: nur die erste Zeile mit dem Pfad
- [ ] Esc im Feld bzw. ✕: Feld weg, die Datei in `~/.claudekarte/shots` ist gelöscht
- [ ] Nach dem Schicken landet Tippen wieder in der App vorn (Fokus aus Abschnitt 13)
- [ ] `ls -la ~/.claudekarte/shots`: Ordner `drwx------`, Dateien `-rw-------`, Bild höchstens 1568 px an der langen Kante (`sips -g pixelWidth -g pixelHeight <Datei>`)
- [ ] Sitzung **ohne** Mod als zuletzt aktive (z. B. VS-Code-Panel): Untertitel „<Projekt> ohne Mod: Pfad und Bild in die Zwischenablage“. Klick → Hinweis „Bildschirmfoto in der Zwischenablage“ (verschwindet nach 8 s). ⌘V im Terminal fügt den Text mit Pfad ein, ⌘V im VS-Code-Panel: Bild oder Text? Notieren
- [ ] **Zu prüfen laut Plan:** Läuft der Mod `karte-send` in der VS-Code-Erweiterung? (Fertig-Karte einer Panel-Sitzung zeigt das Antwortfeld = ja.) Ergebnis hier notieren
- [ ] Aufräumen: Eine Datei auf alt setzen (`touch -t 202601010000 ~/.claudekarte/shots/<Datei>`), App neu starten: Die Datei ist weg, neuere bleiben
- [ ] Menü → Demo → *Demo Bildschirm an Claude*: Feld ohne Vorschau, Enter schließt es, nichts wird geschickt

### 15. Immer erlauben (Projekt) (D)

- [ ] Menü → Demo → *Demo Immer erlauben (Projekt)*: Unter dem Befehl steht „Dauerhaft in .claude/settings.local.json:“ und wörtlich `Bash(git status:*)`, daneben der rote Halte-Knopf *Immer erlauben*. Kurzer Klick tut nichts, 1,2 s Halten entscheidet
- [ ] Tastatur (⌃⌥Leertaste): Vorauswahl *Ablehnen*, ↑ markiert *Immer erlauben*, nochmals ↑ *Erlauben*. ↓ von *Ablehnen* läuft nie dorthin. Enter auf *Immer erlauben* kurz: nichts; 1,2 s halten, loslassen: entschieden
- [ ] Echte Sitzung im Terminal in einem Git-Projekt: „führe `git status` aus“. Erscheint der Knopf? (Nur, wenn Claude Code eine `localSettings`-Regel vorschlägt; wenn nicht: hier notieren, welche `permission_suggestions` kamen, z. B. mit `--debug`)
- [ ] *Immer erlauben* halten: Der Befehl läuft, danach steht genau die angezeigte Regel in `<Projekt>/.claude/settings.local.json` unter `permissions.allow`
- [ ] Dasselbe nochmal fragen lassen: Es erscheint **keine** Karte mehr, Claude Code fragt auch selbst nicht
- [ ] Gefährlicher Befehl (`rm -rf /tmp/karte-leer`), langer Befehl (Demo „langer Befehl“): **kein** Knopf *Immer erlauben*
- [ ] Rückgängig: Regel aus `.claude/settings.local.json` löschen, dann fragt Claude Code wieder
- [ ] VS-Code-Panel: Gibt es dort auch Vorschläge (Knopf sichtbar)? Notieren

### 16. Plan-Karte (C)

- [ ] Menü → Demo → *Demo Plan von Claude*: Überschriften, nummerierte und eingerückte Liste, Aufgaben (☐), Tabelle, Code-Block und `Code` im Text sind formatiert. Die Karte wird höher als sonst (bis etwa 70 % des Bildschirms), sitzt aber weiter an der Notch
- [ ] Langer Plan (in einer echten Sitzung: Shift+Tab bis „plan mode“, eine größere Aufgabe planen lassen): Rechts oben „bis zum Ende lesen“, *Halten zum Umsetzen*. Nach dem Rollen bis ganz unten wird daraus *Umsetzen* (ein Klick)
- [ ] *Überarbeiten …* öffnet „Was soll Claude ändern?“ (ohne Cursor, erst ins Feld klicken), Text, Enter: Claude bleibt im Plan-Modus, berücksichtigt das Feedback und legt einen neuen Plan vor (neue Karte)
- [ ] *Umsetzen*: Claude verlässt den Plan-Modus und arbeitet los
- [ ] *Stoppen*: Claude hält an. *Im Terminal*: Claude Code zeigt seine eigene Plan-Abfrage
- [ ] Tastatur: Vorauswahl *Überarbeiten …*, Enter öffnet das Feld, Esc schließt es. ↑ auf *Umsetzen*: Enter kurz tut nichts, 1,2 s halten und loslassen setzt um
- [ ] Ein Link im Plan (`[x](https://example.com)`) ist nur Text, ein Klick öffnet nichts
- [ ] Menü zeigt die Karte als „Plan: <erste Überschrift>“
- [ ] VS-Code-Panel im Plan-Modus: Kommt die Plan-Karte, und verschwindet sie, wenn man im Panel entscheidet?

### 17. Zurückspringen (E)

- [ ] Zwei Terminal.app-Fenster mit je einem Tab mit `claude` in verschiedenen Projekten, plus ein dritter Tab. Freigabe in Projekt 1 auslösen, in ein anderes Fenster wechseln, auf der Karte auf den **Projektnamen** klicken: Erster Klick fragt nach dem Recht „ClaudeKarte möchte Terminal steuern“ → *Erlauben*. Danach kommt genau der Tab mit der Sitzung nach vorn
- [ ] Ohne das Recht (abgelehnt): Hinweiskarte „Recht „Automation → Terminal“ fehlt“ mit *Einstellungen öffnen*
- [ ] Menü: Klick auf die Zeile „<Projekt> – <Status>“ holt ebenfalls den richtigen Tab
- [ ] Fertig-Karte: Klick auf den Projektnamen springt genauso
- [ ] VS Code mit zwei Fenstern (zwei Ordner), Claude im Panel des einen: Klick holt das richtige VS-Code-Fenster nach vorn. Notieren: Öffnet sich dabei ein **neues** Fenster, wenn Claude in einem Unterordner des offenen Ordners läuft?
- [ ] **Zu prüfen laut Plan:** Lässt sich das Claude-Panel gezielt öffnen (URI `vscode://anthropic.claude-code/…`)? Bisher holt der Klick nur das Fenster
- [ ] Claude in VS Codes eingebautem Terminal: Klick holt das VS-Code-Fenster
- [ ] Zwei Sitzungen im selben Ordner: Klick holt nur die App nach vorn (kein falscher Tab)
- [ ] Sitzung in tmux oder iTerm: Klick tut nichts außer einem Warnton
- [ ] Klick auf den Projektnamen entscheidet **nichts**, die Karte bleibt offen; Tippen landet danach im geholten Fenster

### 18. Werkzeug, Branch und Aufgaben (F)

- [ ] **Neue Hooks:** `scripts/install.sh` (Vorschau) zeigt zusätzlich `TaskCreated` und `TaskCompleted` (nur `+`-Zeilen). Nach `--apply` eine neue Sitzung starten: **keine** Meldung über ungültige Einstellungen. Falls Claude Code die beiden Ereignisse nicht kennt und meckert: hier notieren, dann `scripts/install.sh --apply` mit einem Stand ohne die beiden Zeilen in `scripts/karte_hooks.py`
- [ ] Menü während Claude arbeitet: „<Projekt> · <Branch> – arbeitet · liest CLAUDE.md“ bzw. „führt `swift test` aus“, „sucht im Web“
- [ ] Branch stimmt (auch in einem Worktree, z. B. `git worktree add ../wt`), nach `git checkout -b test` und der nächsten Eingabe zeigt das Menü den neuen Branch. Ordner ohne Git: kein Branch
- [ ] Karte (Freigabe/Frage/Plan) zeigt im Kopf neben dem Projekt den Branch mit Zweig-Symbol, die Fertig-Karte ebenso
- [ ] Claude mit Aufgabenliste arbeiten lassen („mach eine Todo-Liste mit 5 Punkten und arbeite sie ab“): Unter der Sitzung im Menü „Aufgaben ▰▰▰▱▱▱▱▱▱▱ 2 von 5 · <aktuelle Aufgabe>“, die Zahl steigt mit
- [ ] Fertig-Karte danach: Zeile „Aufgaben: 5 von 5 erledigt“
- [ ] Mit der neueren Aufgaben-API (TaskCreate/TaskUpdate bzw. Hooks TaskCreated/TaskCompleted): zählt das Menü richtig? Falls nicht, mit `claude --debug` die Felder von `tool_response` bzw. des Hooks notieren (die App liest `task.id`/`id`/`taskId` und `task_id`/`task_subject`)
- [ ] Menü → Demo → *Demo mehrere Sitzungen*: Aufgabenzeile „2 von 4 · App anbinden“

### 19. Nutzungslimits (G)

- [ ] `scripts/install.sh --with-statusline` (Vorschau): zusätzlich `"statusLine": {"type": "command", "command": "/usr/bin/env python3 -I …/scripts/statusline.py --port 53210", …}`, kein Token darin. Dann `--apply --with-statusline`
- [ ] Neue Terminal-Sitzung: Unten steht die Statuszeile „Opus · 5 Std. 63 %“ (Modell und Prozent). Ohne Pro/Max nur das Modell
- [ ] Menü oben: „5 Std.: ▰▰▰▰▰▰▱▱▱▱ 63 % · neu um 18:40“ und „Woche: … · neu Mo 09:00“. Vergleichen mit `/usage` in Claude Code: gleiche Zahlen? Stimmen die Zeiten?
- [ ] Ab 80 % ist die Zeile orange; die Menüleiste selbst ändert sich dabei nicht
- [ ] 30 min keine Sitzung: Zeilen grau mit „Stand 14:02“
- [ ] App aus: Die Statuszeile erscheint trotzdem sofort (kein Hängen, höchstens 1 s)
- [ ] **Zu prüfen laut Plan:** Führt die VS-Code-Erweiterung die Statuszeile aus? Wenn nicht, kommen die Werte nur aus Terminal-Sitzungen (notieren)
- [ ] Hast du schon eine eigene Statuszeile, bricht `--with-statusline` ab und ändert nichts
- [ ] `scripts/uninstall.sh --apply` entfernt die Statuszeile wieder

### 20. Nicht stören (H)

- [ ] Menü → *Nicht stören: aus* → *1 Stunde*: Titel „Nicht stören: an bis HH:MM“ mit Haken. Freigabe auslösen: Die Karte klappt **nicht** auf, der Hawara wird orange mit Zahl
- [ ] Menü zeigt oben „1 zurückgehalten (Nicht stören) – zeigen“; Klick darauf (oder auf die Karte im Menü, oder ⌃⌥Leertaste) zeigt die Karte
- [ ] Nichts entschieden und 10 min gewartet: Claude Code fragt selbst (Fail-open), die Karte verschwindet
- [ ] Fertig-Karten erscheinen während „Nicht stören“ nicht
- [ ] *Aus*: Wartende Karten klappen sofort auf. *Bis morgen 7:00* zeigt die richtige Zeit
- [ ] Keynote (oder PowerPoint) im Präsentationsmodus auf dem Bildschirm mit der Notch bzw. am Beamer: Titel „Nicht stören: an (Präsentation)“, Karten bleiben zu. Nach dem Beenden der Präsentation klappen sie auf. Keynote im normalen Fenster: keine Ruhe
- [ ] Canva-Desktop-App im Präsentationsmodus ebenso (Canva im Browser wird nicht erkannt)
- [ ] macOS-Fokus: nur mit `--focus-status` gestartet. Fragt macOS nach dem Recht „Fokus-Status“? Wird der Fokus erkannt? (Apple gibt den Status nur Apps mit der Berechtigung „Communication Notifications“; mit ad-hoc-Signatur vermutlich nicht. Ergebnis notieren)
- [ ] Fenster der Sitzung schon vorn: Terminal-Tab der Sitzung vorn (und Recht „Automation → Terminal“ erteilt, siehe 17), Claude wird fertig: **keine** Fertig-Karte. Anderer Tab vorn: Fertig-Karte kommt. VS Code vorn mit dem Ordner der Sitzung: keine Fertig-Karte nur, wenn das Recht „Bildschirmaufnahme“ erteilt ist (Fenstertitel), sonst kommt sie

### 21. Erinnerung ohne Ton (I)

- [ ] Freigabe offen lassen: Nach 2 min leuchtet der Rand der Karte 1 s orange, dann alle 2 min wieder. Kein Ton
- [ ] Gleichzeitig winkt der Hawara in der Menüleiste doppelt so schnell; nach der Entscheidung wieder normal
- [ ] *Bewegung reduzieren* an: Der Rand wechselt nur kurz die Farbe (kein weiches Aufleuchten), der Hawara steht still
- [ ] Während „Nicht stören“: kein Leuchten, normales Winken
- [ ] CPU im Leerlauf weiter unter 0,5 % (`scripts/cpu.py`), auch mit einer Karte, die seit 2 min wartet (Zahl notieren)

### 22. Tagesstatistik (J)

- [ ] Menü → Abschnitt **Heute**: „N Sitzungen · Arbeitszeit X h Y min“ und „Freigaben: A erlaubt, B abgelehnt · C Fragen“. Nach einer Freigabe auf der Karte steigt die Zahl; *Im Terminal* zählt nicht
- [ ] Demos zählen **nicht** mit
- [ ] `cat ~/.claudekarte/stats.json`: nur Zahlen je Tag (keine Befehle, keine Texte, keine Projektnamen), `ls -l` zeigt `-rw-------`. App neu starten: Zahlen bleiben
- [ ] Untermenü **Letzte 30 Tage** (etwa 20 s nach dem Start bzw. beim zweiten Öffnen): je Tag „Fr 24.10.  1,2 Mio. Tokens · ~3,40 $“ und eine Summe. Mit `npx ccusage daily` vergleichen: Tokens etwa gleich? (Kosten sind eine Schätzung nach Listenpreisen; „+“ heißt: für ein Modell ohne bekannten Preis fehlt ein Teil)
- [ ] Großer `~/.claude/projects`-Ordner: Menü öffnet trotzdem sofort, CPU nur kurz beim Lesen (höchstens alle 10 min)
