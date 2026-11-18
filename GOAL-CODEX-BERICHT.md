# Codex als siebte Rolle

## Geändert

- Die Brigade lädt Codex auch in älteren Besetzungen und Presets mit `gpt-6.2-sol` und `high`. Diese Besetzung gilt in allen drei festen Presets. Im Menü stehen der Standard, die aktuelle Auswahl, das Modell aus dem obersten `model`-Eintrag der lokalen Codex-Konfiguration und die freie Eingabe einer Modell-ID zur Verfügung. Die lokale CLI-Hilfe listet keine wählbaren IDs auf.
- Anrichten schreibt und sichert `sous-chef/codex.json` zusammen mit der Brigade. Ein Wechsel allein der Codex-Rolle aktualisiert diese beiden Dateien. Das Rückgängigmachen verwendet die gesicherten Fassungen. Ein vollständiges Anrichten aktualisiert auch die Skills.
- Nach „los“ übergibt der Sous Chef einen Codex-Bon mit `workspace-write` im Projektordner. Der Lauf meldet Ergebnis und Logpfad. Der Prüfer erhält den Logpfad über den Bon und prüft dessen Abnahme. Das Menü zeigt den neuesten abgeschlossenen Lauf und öffnet sein Log per Klick.

## Geprüft

- **Swift** — 343 Tests ausgeführt. 311 bestanden, darunter alle fünf neuen. Dieselben 32 Bestandstests scheitern auf dem unveränderten Branch-Stand und mit der Änderung, weil die Arbeitsumgebung den Start von Loopback-Servern mit `Operation not permitted` blockiert. Mit diesen 32 Tests ausgenommen ist der Lauf grün. SwiftPM lief mit deaktivierter eigener Manifest-Sandbox in der weiterhin eingeschränkten Arbeitsumgebung.
- **Python** — 87 Tests bestanden, mit macOS-Python 3.9 und Python 3.14. Die Codex-Tests verwenden ein temporäres `HOME` und ein lokales Ersatzprogramm. Sie decken auch Sicherung und Wiederherstellung, Fehlercodes und fehlendes Codex im PATH ab.
- **Build** — `scripts/build.sh` hat das Release-Bundle `build/ClaudeKarte.app` erzeugt. Hier lief der SwiftPM-Pfad mit eigenem Build-Ordner und `-debug-info-format none`, nachdem die Standardwerkzeuge an der Umgebung scheiterten. Die Signatur und der gepackte Abgabeweg wurden mit einem Ersatzprogramm geprüft.
- **Trockenlauf** — `kueche/codex_abgeben.py --trocken` zeigte `codex exec -m gpt-6.2-sol -c model_reasoning_effort=high --sandbox workspace-write -C <Projektordner> -` und beendete sich erfolgreich. Der Testordner blieb dabei frei von Laufdateien.

## Offen auf deinem Mac

- Die vollständige Swift-Suite mit erlaubtem Loopback ausführen.
- Den Menüdialog, das Öffnen des Logs und den Ablauf von `/sous-chef` bis zur Abnahme mit deiner Codex-Anmeldung prüfen. Die Schritte stehen in [HANDTEST-KUECHE.md](HANDTEST-KUECHE.md).

Die Änderungen liegen im Arbeitsbaum auf Branch `codex`. Die App liegt im lokalen Build-Ordner.
