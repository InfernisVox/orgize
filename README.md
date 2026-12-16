# Orgize

Private Zeit- und Aufgabenorganisation für macOS: ein Node-Board für Aufgaben und ihre Abhängigkeiten, ein Gantt-Zeitplan, die aktuelle Aufgabe in der Menüleiste, Widgets für Schreibtisch und Mitteilungszentrale und eine optionale Anbindung an Google Kalender.

![Board](docs/board.png)
![Zeitplan](docs/gantt.png)

## Funktionen

**Board**
- Doppelklick auf eine freie Fläche oder `⌘N` legt eine Aufgabe an, `⇧⌘N` einen Subtask der Auswahl.
- `⌥ Leertaste` öffnet die Schnelleingabe: `UI Design !! 2w @Anna #meilenstein`
  (`!` hoch, `!!` dringend, `3t`/`2w`/`1m` Zeitraum ab heute, `@Name` Person, `#meilenstein #termin #review #abgabe #phase`).
  `⌘ Leertaste` ist systemweit für Spotlight reserviert.
- Rechten Punkt eines Knotens ziehen: „danach“-Abhängigkeit (Pfeil). Unteren Punkt ziehen: Subtask (gestrichelt).
  Wenn du auf freier Fläche loslässt, entsteht dort gleich die neue Aufgabe.
- Zwei Finger verschieben das Board, Pinch oder `⌘`-Scrollen zoomt. Mit gedrückter `⌥`-Taste verschiebt das Ziehen eines Knotens auch alle seine Subtasks.
- `⌫` löscht, `⌘↩` hakt ab, `⌘Z` macht rückgängig.
- Aufgaben, die auf andere warten, bekommen ein Schloss und werden nie als „wichtigste Aufgabe“ vorgeschlagen.

**Inspector:** Art, Status, Dringlichkeit, Zeitraum mit Schnellwahl (1 T … 1 M), Aufwand in Stunden, beteiligte Personen mit Monogramm-Avatar, übergeordnete Aufgabe, Abhängigkeiten, Notizen, Fokus und Kalender-Export.

**Zeitplan:** Gestaltet nach der Figma-Vorlage. Gesamtaufgaben sind lila, Subtasks gelb bzw. hellgelb, Reviews orange, Abgaben rot, Termine grün. Meilensteine erscheinen als rote Raute, Präsentationen als blaue. Wochenenden, Feiertage in Baden-Württemberg und Phasen sind hinterlegt. Einen Balken verschiebst du durch Ziehen, die rechte Kante ändert die Dauer. Ziehen in einer leeren Zeile setzt einen Zeitraum.

**Menüleiste:** Zeigt die Fokus-Aufgabe (oder automatisch die wichtigste) mit abhakbaren Subtasks, die Aufgaben dieser Woche, die heutigen Kalendertermine und eine Schnelleingabe.

**Widgets:** „Aktuelle Aufgabe“ und „Diese Woche“, jeweils in klein, mittel und groß. Ein Klick öffnet die Aufgabe in der App.

**Google Kalender:** Orgize liest Termine aus den gewählten Kalendern und schreibt Aufgaben mit „In Google Kalender eintragen“ als ganztägige Termine in einer Farbe deiner Wahl. Ändert sich die Aufgabe, wird der Termin aktualisiert; wird sie gelöscht, verschwindet er auch im Kalender.

## Datenschutz und Netzwerk

Alle Daten liegen in `~/Library/Application Support/Orgize/data.json`. Beim Start legt Orgize daneben eine Sicherungskopie `data.backup.json` an. Die App baut nur Verbindungen zu `oauth2.googleapis.com` und `www.googleapis.com` auf und auch das nur, wenn der Kalender verbunden ist. Jede Anfrage wird gegen diese Liste geprüft (`GoogleHTTP`). Das Google-Token liegt im macOS-Schlüsselbund.

## Google Kalender einrichten (einmalig)

1. In der [Google Cloud Console](https://console.cloud.google.com/) ein Projekt anlegen und die **Google Calendar API** aktivieren.
2. Den OAuth-Zustimmungsbildschirm auf „Extern“ stellen und dich selbst als Testnutzer eintragen.
3. Unter *Anmeldedaten* eine **OAuth-Client-ID** vom Typ **Desktop-App** erstellen.
4. In Orgize unter *Einstellungen → Google Kalender* Client-ID und Client-Secret eintragen und „Mit Google verbinden“ klicken. Die Anmeldung läuft im Browser, die Antwort kommt über `127.0.0.1` zurück.

## Bauen

Xcode ist nicht nötig, die Command Line Tools reichen (macOS 26 oder neuer).

```bash
scripts/build.sh            # baut build/Orgize.app samt Widget-Extension
scripts/build.sh --install  # zusätzlich nach /Applications kopieren und starten
```

Danach findest du die Widgets über einen Rechtsklick auf den Schreibtisch → *Widgets bearbeiten* → *Orgize*.

Tests (Swift Testing aus den Command Line Tools):

```bash
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks; swift test --build-system native -Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F
```

Vorschaubilder der Views ohne Bildschirmaufnahme: `.build/debug/Orgize --render-previews <ordner>`

### Hinweise zum Build ohne Xcode

- Im macOS-27-SDK ist `@State` ein Compiler-Makro, dessen Plugin nur mit Xcode ausgeliefert wird. Das Projekt nutzt deshalb `@ViewState`, einen Alias auf den klassischen Property-Wrapper (`UI/Theme.swift`).
- `--build-system native` ist nötig, weil das neue SwiftPM-Buildsystem ohne Xcode nicht startet.
- Die App ist ad hoc signiert. Nach einem neuen Build fragt macOS deshalb unter Umständen einmal nach, ob Orgize auf den Schlüsselbund-Eintrag zugreifen darf.
- Das Widget läuft in der Sandbox und liest die Datendatei über eine schreibgeschützte Ausnahme (`Packaging/Widget.entitlements`), daher ist keine App Group mit Developer-Account nötig. Mit `ORGIZE_SIGN_IDENTITY="Developer ID Application: …"` signiert das Skript mit deinem eigenen Zertifikat.

## Aufbau

```
Sources/OrgizeCore     Modell, Speicher, Planung (Fokus, Woche, Blockaden, Feiertage), Quick-Add-Parser, Farben
Sources/Orgize         App: Board/, Gantt/, Inspector/, MenuBar/, Calendar/ (OAuth + REST), Settings/
Sources/OrgizeWidget   WidgetKit-Extension
Packaging/             Info.plists und Entitlements
scripts/               build.sh, make-icon.swift
```
