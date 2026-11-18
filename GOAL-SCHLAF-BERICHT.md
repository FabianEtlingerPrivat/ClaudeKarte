# Der Hawara schläft

## Umsetzung auf `schlaf`

- Der Hawara schläft fünf Minuten nach dem letzten Hook ein, wenn keine Sitzung arbeitet und nichts auf eine Entscheidung wartet. Ohne Hook läuft die Frist ab dem App-Start. Jeder berücksichtigte Hook startet sie neu, auch ein Sitzungsende ohne verbleibende Sitzung. Der Menüleisten-Timer wechselt den Zustand auch bei aktivem *Bewegung reduzieren*.
- Der neue Zustand `sleeping` (`schlaf`) zeigt gesenkte Stirn und geschlossene Augen. In zwei Bildern steigt das Z um eine Rasterzeile. Die Figur bleibt stehen. macOS färbt das Schablonenbild passend zur Menüleiste. Im Menükopf und im Hinweis am Symbol steht „schläft“.
- Offene Karten, echtes Warten, Serverfehler und Arbeit haben Vorrang. Die Zwei-Minuten-Erinnerung folgt ihrer bisherigen Regel. Hooks aus ausgeblendeten OpenBot-Projekten erreichen den Store weiterhin nicht.
- Claude Codes `idle_prompt` würde eine fertige oder bereite Sitzung dauerhaft als wartend markieren. Die Leerlauf-Meldung zählt deshalb weiter als Hook und färbt den Hawara während der Ruhefrist wie bisher orange. Nach fünf Minuten ab dieser Meldung darf er einschlafen, wenn sie das einzige Warten war. Damit kann eine übliche Claude-Code-Sitzung nach einer Antwort offen bleiben und der Hawara trotzdem schlafen.

## Prüfung

| Prüfung | Ergebnis |
| --- | --- |
| Swift Testing, vollständiger Lauf | 345 Tests in 47 Suiten. 313 bestanden. 32 Integrationstests scheiterten beim Öffnen eines lokalen Ports mit `Operation not permitted`. Dieselben 32 Tests scheiterten mit derselben Meldung am unveränderten `HEAD` (338 Tests). |
| Swift Testing ohne die 32 blockierten Socket-Tests | 313 Tests bestanden, darunter die sieben neuen Tests für Schlafgrenze, Aufwachen, Vorrang, Menü, OpenBot und Sprite. Der Pixelvergleich mit der HTML-Vorlage war ebenfalls grün. |
| `python3 -m unittest discover -s Tests/scripts` | 79 Tests bestanden. |
| `scripts/build.sh` | Release-Bundle unter `build/ClaudeKarte.app` erstellt. `codesign --verify --strict` war erfolgreich. |
| App-Icon-Compiler | `scripts/app-icons.swift` zusammen mit `HawaraSprite.swift` allein erfolgreich kompiliert. |
| `scripts/screenshots.sh` | Der App-Start brach mit `Abort trap: 6` vor der Bilderzeugung ab. Die Vorschau fehlt deshalb. Der Screenshot-Runner erfasst den Schlafzustand bei einem erfolgreichen Lauf in Hell und Dunkel und nimmt beide Animationsbilder in die Übersicht auf. |

Für SwiftPM lagen die Modul-Caches im Worktree. `--disable-sandbox` schaltete SwiftPMs eigene Unterprozess-Sandbox ab, weil sie sich innerhalb der Codex-Sandbox nicht starten ließ. Der Release-Build verwendete den vorhandenen Weg `BUILDER=swift` und `--build-system native`, nachdem `xcodebuild` das Paket nicht erkannt hatte und SwiftPMs Standard-Buildsystem an `dsymutil` gescheitert war.

## Offen am Mac

- Den vollständigen Swift-Testlauf in einer Umgebung mit Zugriff auf lokale TCP-Ports wiederholen.
- Die echte Menüleiste mit einem Claude-Code-Hook prüfen. [HANDTEST.md](HANDTEST.md#hawara-schläft) enthält die Checkliste für Einschlafen, Aufwachen, Karten-Erinnerung, helle und dunkle Menüleiste, *Bewegung reduzieren*, *Nicht stören* und OpenBot.
