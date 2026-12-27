# orguys.

Private Zeit- und Aufgabenorganisation für macOS: eine Startseite, ein Node-Board für Aufgaben und ihre Abhängigkeiten, ein Gantt-Zeitplan, Notizen mit Aufgaben- und Produkterkennung, eine Einkaufsliste, eine Island an der Notch, die aktuelle Aufgabe in der Menüleiste, Widgets und eine optionale Anbindung an Google Kalender.

![Projekte](docs/shell.png)
![Start](docs/home.png)
![Kalender](docs/calendar.png)
![Einstellungen](docs/settings.png)
![Cluster aller Projekte](docs/cluster.png)
![Board](docs/board.png)
![Zeitplan](docs/gantt.png)
![Rezept](docs/recipe.png)
![Island](docs/island.png)

## Funktionen

**Bedienung:** Aufgebaut wie ein shadcn/ui-Dashboard: links eine schmale Icon-Leiste (Start, Projekte, Kalender, Notizen, Rezepte, Einkaufsliste, Belege, Glücksrad, Filme, unten Einstellungen), daneben ein Seitenpanel mit Suche und Baum, oben eine Kopfzeile mit Brotkrumen und Aktionen. Neutrale Zinc-Töne, 1‑pt-Rahmen, kleine Radien, Orange als Primärfarbe und die Schrift Geist (falls installiert, sonst SF). Kurze Mikroanimationen bei Hover, Abhaken, Ein-/Ausklappen und Zahlenwechseln. `⌃⌘S` blendet das Seitenpanel aus. Die Symbole der Leiste ziehst du in jede Reihenfolge (oder Rechtsklick → „Nach oben“, „Nach unten“, „Standard-Reihenfolge“); beim Überfahren steht der Name mit Tastenkürzel in einer Pille daneben.

**Projekte:** Aufgaben gehören zu Projekten. Das Seitenpanel zeigt alle Projekte mit offenen Aufgaben und klappt jedes zu einem Aufgabenbaum auf (Doppelklick benennt um, Rechtsklick ändert Farbe, ordnet eine Google-Kalenderfarbe zu oder löscht). Ein Projekt öffnet sein Board. Die „Übersicht“ zeigt alle Projekte als kompakte Karten und darunter einen 3D-Cluster, der sich langsam dreht (Ziehen dreht, `⌥`-Ziehen verschiebt, Pinch zoomt, Knopf hält die Drehung an): jede Aufgabe ist eine Kugel in Projektfarbe, graue Linien sind Subtasks, farbige Abhängigkeiten, orange gestrichelte Abhängigkeiten über Projektgrenzen. Grün umrandet ist, was heute läuft; „Läuft heute“ blendet alles andere aus. Überfahren zeigt eine Aufgabe mit ihren Nachbarn, Klick öffnet sie im Board. Aufgaben wechseln per Rechtsklick → „In Projekt verschieben“ das Projekt.

**Glücksrad:** Entscheidet, wenn du nicht willst. Zur Wahl stehen die Liste „Date Night“ (62 Ideen mit Beschreibung, Kategorie, grobem Preis und Zeitrahmen), *Kochen* mit deinen Rezepten, *Filme* von der Watchlist, *Aufgaben*, die du sofort anfangen kannst, eigene Listen und ein freies Rad, in das du schnell etwas eintippst. Zuerst siehst du immer die Liste: Tippe an, was zur Wahl stehen soll; ohne Auswahl kommt alles ins Rad. Unten schweben zwei Knöpfe: „Hilf mir bei der Auswahl“ fragt kurz nach Zeit, Budget und Lust und wählt passend aus, „Dreh das Rad“ (`↩`) dreht. Nochmal geht es mit dem Knopf in der Mitte oder indem du das Rad mit der Maus anschubst. Bei Filmen läuft statt des Rads ein Highlight über die Cover, wird langsamer und bleibt stehen. Dazu gibt es Klänge, die der Lautsprecher oben rechts ausschaltet. Alle Felder sind gleich wahrscheinlich, die letzten Ergebnisse setzen ein paar Runden aus. Abgehakte Ideen bleiben mit Datum in der Liste und kommen erst wieder aufs Rad, wenn du sie zurückholst.

**Filme:** Watchlist im Stil einer Streaming-Seite: oben ein Vorschlag für heute, darunter Reihen („Meine Liste“, „Top bewertet“, Genres, „Schon gesehen“), jeder Film mit Cover, IMDb-Wertung und Genre. „Film“ oben rechts sucht nach Titel, auch auf Deutsch, oder nimmt einen IMDb-Link. Titel und Handlung kommen auf Englisch, den Titel kannst du ändern. Eigene Tags (zum Beispiel mit wem ihr schaut) vergibst du in den Details oder per Rechtsklick; sie stehen auf dem Cover, im Seitenpanel als Filter und zählen beim Glücksrad als Auswahl. „Was schauen wir?“ lässt das Glücksrad entscheiden.

**Zeitplan-Leiste:** Unter dem Board (und unter der Übersicht) liegt der Zeitplan als Leiste wie in Lightroom. Den Griff ziehst du nach oben oder unten; ganz nach unten gezogen, per Doppelklick, Pfeil oder `⌘J` verschwindet sie. Dann bleibt unten ein kleiner Griff „Zeitplan“, den du hochziehst oder anklickst. In der Übersicht sind die Balken nach Projekt gruppiert und eingefärbt, so dass man sieht, was gleichzeitig läuft.

**Rezepte:** Gleich hohe Karten mit Bild, Dauer, Kalorien, Portionen und den ersten Zutaten; „Zutaten & Makros“ klappt Mengen und eine grobe Makro-Rechnung (Eiweiß, Kohlenhydrate, Fett pro Portion) auf. „Rezept“ oben rechts nimmt einen Link (z. B. Chefkoch) oder eingefügten Text an. orguys liest Zutaten, Zeiten, Nährwerte und Schritte aus den Rezeptdaten der Seite (schema.org) und kürzt die Schritte auf einen Satz pro Schritt, Füllwörter und „Guten Appetit“ fallen weg. Mit eingeschaltetem Apple Intelligence formuliert das On-Device-Modell die Schritte zusätzlich kürzer. In der Kochansicht stehen links Bild, Zutaten mit Portionsrechner und „Auf Einkaufsliste“, rechts die Schritte groß zum Abhaken; der aktuelle Schritt ist hervorgehoben. Fehlen Nährwerte auf der Seite, schätzt orguys sie aus einer kleinen Nährwerttabelle („grob geschätzt“).
Jedes Rezept hat eine Kategorie (Hauptgericht, Vorspeise, Suppe, Beilage, Dessert, Backen, Frühstück, Snack, Getränk, Eingemachtes, Soße & Dip). Sie kommt aus den Rezeptdaten der Seite oder wird aus dem Titel geraten und lässt sich auf der Karte (⋯) oder in der Kochansicht ändern. Im Seitenpanel filterst du nach Kategorie und nach Zutaten: Die Zutaten-Chips zeigen nur Rezepte, die alle gewählten Zutaten enthalten.

**Start:** Kennzahlen (offen, läuft heute, erledigt, Konflikte), Fokus, die nächsten Aufgaben, Projekte mit Fortschritt, das letzte Rezept, Terminkonflikte mit Ein-Klick-Lösung, heutige Termine, letzte Notizen und die Einkaufsliste. Kennzahlen und Karten liegen auf einem gemeinsamen Raster. `⌘1` … `⌘9` öffnen die Bereiche in der Reihenfolge der Leiste, `⌘,` öffnet die Einstellungen.

**Kalender:** Deine Google-Kalenderwoche mit ganztägigen Terminen oben, überlappende Termine nebeneinander und eine Linie für jetzt. Klick wählt einen Termin, `⌘`-Klick mehrere. `⌘C` kopiert sie, `⌘V` im Board eines Projekts legt daraus Aufgaben an (Art „Termin“, mit Datum, Uhrzeit, Ort und Beschreibung in den Notizen). Alternativ „Als Aufgabe in …“ in der Leiste unten oder per Rechtsklick. Solche Aufgaben bleiben mit dem Termin verknüpft: Verschiebst du ihn in Google, wandert die Aufgabe beim nächsten Abgleich mit, und der Termin erscheint im Zeitplan nicht doppelt. Jedem Projekt kannst du eine Google-Farbe zuordnen (Seitenpanel des Kalenders, Einstellungen oder Rechtsklick aufs Projekt): Termine in dieser Farbe landen im Zeitplan des Projekts und beim Einfügen im Projekt, das Projekt übernimmt die Farbe in Board, Zeitplan und Cluster.

**Einstellungen:** Google Kalender (Anmeldung, Einrichtung, Kalender, Export, Farben je Projekt), iPhone, Island, Siri, Spotlight & Widgets, Allgemein, Personen, Datenschutz und Tastenkürzel.

**Board**
- Klick wählt einen Knoten. Darüber erscheint eine kleine Leiste für Art, Dringlichkeit, Zeitraum, Personen, Fokus, Details und Löschen. Datum, Dringlichkeit und Avatare auf dem Knoten sind selbst anklickbar. Doppelklick auf den Knoten benennt ihn um.
- Rechtsklick auf eine freie Fläche ordnet das Board: „Automatisch anordnen“ (Abhängigkeiten von links nach rechts, Subtasks darunter), „Nach Datum anordnen“ (eine Spalte pro Woche), „Am Raster ausrichten“, „Erledigte ausblenden“ und „Beim Ziehen einrasten“. Rechtsklick auf einen Knoten: „Subtasks darunter anordnen“. Jede Anordnung lässt sich mit `⌘Z` rückgängig machen.
- Doppelklick auf eine freie Fläche oder `⌘N` legt eine Aufgabe an, `⇧⌘N` einen Subtask der Auswahl.
- `⌥ Leertaste` öffnet die Schnelleingabe: `UI Design !! 2w @Anna #meilenstein`
  (`!` hoch, `!!` dringend, `3t`/`2w`/`1m` Zeitraum ab heute, `@Name` Person, `#meilenstein #termin #review #abgabe #phase`).
  `⌘ Leertaste` ist systemweit für Spotlight reserviert.
- Rechten Punkt eines Knotens ziehen: „danach“-Abhängigkeit (Pfeil). Unteren Punkt ziehen: Subtask (gestrichelt).
  Wenn du auf freier Fläche loslässt, entsteht dort gleich die neue Aufgabe.
- Zwei Finger verschieben das Board, Pinch oder `⌘`-Scrollen zoomt. Mit gedrückter `⌥`-Taste verschiebt das Ziehen eines Knotens auch alle seine Subtasks.
- `⌫` löscht, `⌘↩` hakt ab, `⌘Z` macht rückgängig.
- Aufgaben, die auf andere warten, bekommen ein Schloss und werden nie als „wichtigste Aufgabe“ vorgeschlagen.

**Details:** Öffnen sich nur auf Wunsch (Symbol in der Knotenleiste oder der Symbolleiste) und enthalten Status, Notizen, Aufwand und den Kalender-Export. Verbindungen siehst und bearbeitest du direkt über die Kanten auf dem Board.

**Terminkonflikte:** Endet ein Subtask nach seiner Überaufgabe, beginnt er vor ihr oder startet eine Aufgabe, bevor ihre Voraussetzung fertig ist, werden Knoten, Kante und Zeitplan-Balken rot markiert. Auf der Kante steht ein kleines Etikett mit der Abweichung, z. B. „Zeitlicher Konflikt · −1 Tag“. Ein Klick auf den Hinweis bietet die passende Korrektur an (z. B. „Überaufgabe verlängern“ oder „Subtask vorziehen“).

**Notizen:** Funktionieren wie Apple Notizen (erste Zeile ist der Titel, anheften, suchen). Beim Schreiben erkennt orguys Aufgaben („Folien vorbereiten bis Freitag !“, „- [ ] Mama anrufen“, Datumsangaben wie „morgen“, „am 3.1.“, „in 2 Wochen“) und Produkte („Milch und Schrauben kaufen“). Die Vorschläge stehen in einer einklappbaren Leiste rechts: Aufgaben werden per Klick zum Knoten (mit Rücklink zur Notiz), Produkte landen mit einer von ein bis zwei vorgeschlagenen Kategorien auf der Einkaufsliste. Die Erkennung läuft regelbasiert und lokal. Optional verfeinert das On-Device-Modell von Apple Intelligence die Vorschläge (Einstellungen → Allgemein, standardmäßig aus).

**Einkaufsliste:** Kacheln wie bei Bring, gruppiert nach Lebensmitteln, Haushalt & Drogerie, DIY & Garten, Technik & Büro. Antippen hakt ab, „Zuletzt gekauft“ holt Artikel mit einem Klick zurück. „Kopieren“ legt die offene Liste nach Kategorien mit Überschriften und Punkten in die Zwischenablage, so dass sie beim Einfügen in Notizen formatiert bleibt. „In Notizen“ legt in Apple Notizen die Notiz „Einkaufsliste“ an oder aktualisiert sie und öffnet sie (macOS fragt beim ersten Mal, ob orguys Notizen steuern darf). Abgehakte Artikel fehlen beim nächsten „In Notizen“ dann auch dort. Daneben öffnet der Teilen-Knopf das macOS-Menü.

**Gemeinsam einkaufen:** „Link erstellen“ über der Einkaufsliste teilt die offene Liste über dasselbe Vercel-Projekt wie „Gemeinsam kochen“ (Seite `/e/<id>`), mit PIN und Ende-zu-Ende verschlüsselt. Andere haken ab, ergänzen und entfernen im Browser, orguys gleicht live ab. Der Link gilt 24 Stunden und überlebt einen Neustart von orguys. Ohne Teilen bleibt es bei „In Notizen“.

**Essensplan und Vorrat:** *Rezepte → Essensplan* verteilt Rezepte auf die Woche; „Zutaten auf Einkaufsliste“ zählt gleiche Zutaten zusammen und lässt aus, was im Vorrat liegt. Der Vorrat (*Einkaufsliste → Vorrat*) kennt Ablaufdaten. „2 l Milch“ wird in Menge und Artikel getrennt, gleiche Artikel addieren sich.

**Was kann ich kochen?** *Rezepte → Aus dem Vorrat* sortiert deine Rezepte danach, was da ist. Was bald abläuft, steht vorn, Fehlendes geht mit einem Klick auf die Einkaufsliste. Abgelaufenes zählt nicht mit, Gewürze, Öl und Wasser setzt orguys voraus.

**Rezept aus Foto:** Beim Hinzufügen eines Rezepts *Foto* wählen und Kochbuchseiten (Fotos, Scans, PDF) hineinziehen. Die Texterkennung von macOS liest sie auf dem Mac, danach steht der Text zum Prüfen neben dem Bild. Das Foto selbst wird nicht gespeichert.

**Beim Kochen:** Timer aus den Schritten und eigene dazu, so viele gleichzeitig wie nötig; beim gemeinsamen Kochen laufen sie auf allen Geräten gleich. Mengen in Schritten und Hinweisen ändern sich mit den Portionen, und zwischen den Teilen eines Rezepts (Päckchen, Glasur, Salat) stehen Trenner. Bildschirm bleibt an, dazu Sterne, eigene Notiz und „zuletzt gekocht“.

**Planen:** Wiederkehrende Aufgaben („jeden Montag“), Checklisten, Dateien an Aufgaben, „Irgendwann“, gespeicherte Filter, Überfälliges gesammelt verschieben, Kanban als dritte Ansicht und ein 25-Minuten-Fokus-Timer. Im Kalender gibt es Tag, Woche und Monat; in der Tagesansicht ziehst du Aufgaben auf eine Uhrzeit. Termine lassen sich anlegen, ändern und verschieben, Videotermine haben „Beitreten“. Im Zeitplan markiert „Kritischer Pfad“ die Kette, die das Ende bestimmt, und „Plan festhalten“ zeigt spätere Abweichungen als Linie unter den Balken.

**Kurzbeschreibung und Links:** Jede Aufgabe kann eine Kurzbeschreibung und Links (Webseiten, Mailadressen) tragen. Beides steht auf der Karte, in der Liste und im Kanban und wird bei der Suche gefunden.

**Rückblick:** Projekte kommen in einem eigenen Abstand zur Durchsicht, ab Werk jede Woche. Die Startseite meldet sich, sobald etwas ansteht. *Rückblick* zeigt Überfälliges, Kommendes, Undatiertes und Geschafftes, „Durchgesehen“ setzt das nächste Datum.

**Projektvorlagen:** Rechtsklick auf ein Projekt sichert es als Vorlage, mit Subtasks, Verbindungen und Abständen zwischen den Terminen. *+ → Aus Vorlage* legt daraus ein neues Projekt an, gerechnet ab dem Start oder rückwärts vom Ende.

**Suche und Befehle:** `⌘K` durchsucht alles und führt Befehle aus. `⌥ Leertaste` öffnet die Schnelleingabe auch, wenn eine andere App vorn ist (abschaltbar).

**Notizen verbinden:** `[[` verlinkt andere Notizen; die Verweise stehen rechts unter „Verlinkt von“ und folgen, wenn sich ein Titel ändert. Dazu Inhaltsverzeichnis, Tabellen (`/tabelle`, `⇥` springt weiter und richtet Spalten aus), Dateien, eingefügte Bilder, Suchen und Ersetzen, Export als Markdown oder PDF und ein Papierkorb für 30 Tage.

**Backups und Start:** *Einstellungen → Allgemein*: Start beim Anmelden, Mitteilungen, Zahl am Dock, Backups mit einstellbarem Abstand (ab Werk aus), Export und Import aller Daten. Lässt sich die Datendatei nicht lesen, wird sie nie überschrieben, sondern beiseitegelegt.

**Verschlüsselte Backups:** *Einstellungen → Allgemein → Backups verschlüsseln* schreibt neue Stände nur noch mit Passwort (AES-256-GCM, Schlüssel aus dem Passwort per PBKDF2 mit 600.000 Runden). Das Passwort speichert orguys nicht, der Schlüssel liegt im Schlüsselbund. Ist das Passwort weg, öffnet die Dateien auf einem anderen Mac niemand mehr. Auch „Alles exportieren“ geht mit Passwort. Die Arbeitsdatei `data.json` und die Kopie vom letzten Start bleiben unverschlüsselt.

**Sperre:** Belege und einzelne Notizen lassen sich mit Touch ID oder dem Mac-Passwort sperren. Die Sperre schließt sich, wenn der Bildschirm sperrt, der Mac schläft oder orguys fünf Minuten im Hintergrund war. Titel gesperrter Notizen bleiben sichtbar. Sie verdeckt nur die Ansicht in orguys; die Dateien auf der Festplatte schützt FileVault, sofern es eingeschaltet ist.

**Tags für Notizen:** Unter dem Titel bekommt jede Notiz Tags wie DIY, Langzeitprojekt oder eigene. In der Seitenleiste filterst du danach. Wählst du bei einer Schnellnotiz in der Island eine Kategorie, wird sie Titel und Tag der Notiz.

**Belege:** Kassenzettel als Foto oder PDF hineinziehen oder auswählen. Die Texterkennung von macOS liest lokal Geschäft, Datum und Betrag und schlägt eine Steuerkategorie vor (Arbeitsmittel, Gesundheit, …). „Exportieren“ legt einen Ordner pro Jahr mit den Belegen nach Kategorie und einer CSV-Tabelle an. Das ist eine Ablage, keine Steuerberatung: Erkannte Werte bitte prüfen.

**Rezept teilen:** „Teilen“ im Rezept gibt ein PDF mit Bild, Zutaten und Schritten oder kopierbaren Text aus.

**Board-Tasten:** `⌘C`, `⌘X`, `⌘V` für Aufgaben nutzen eine eigene Zwischenablage von orguys, die des Systems bleibt unberührt. `⌫` löscht die Auswahl, `⌘Z` und `⇧⌘Z` machen rückgängig und wiederholen.

**Leistung:** *Einstellungen → Leistung* zeigt als Graph, wie viel Strom orguys im Hinter- und Vordergrund zieht. Die Messwerte bleiben lokal in `power.json`.

**Siri:** „Hey Siri, neue Aufgabe in orguys“ (oder „Aufgabe in orguys anlegen“). Siri fragt, was eingetragen werden soll, und du kannst frei reden, auch eine Minute lang. orguys macht daraus eine kurze Aufgabe: Titel in wenigen Worten, Termin („bis Freitag“, „ab Montag … bis zum 20.12.“), Priorität („dringend“, „wichtig“, „keine Eile“), bekannte Personen, das genannte Projekt und Subtasks bei Aufzählungen („erstens …, zweitens …“). Übrige wichtige Details landen als Stichpunkte in den Notizen der Aufgabe, Füllwörter und Begründungen fallen weg. Siri bestätigt kurz, was angelegt wurde. Mit eingeschaltetem Apple Intelligence fasst das On-Device-Modell zusammen, sonst läuft die Erkennung regelbasiert. Beides bleibt auf dem Mac. Der Befehl steht auch in der Kurzbefehle-App.

**iPhone (über Erinnerungen):** In *Einstellungen → iPhone* verbindest du orguys mit der Erinnerungen-Liste „orguys“ (wird bei Bedarf im iCloud-Konto angelegt). Was du auf dem iPhone dort einträgst, holt orguys ab, sobald iCloud es auf den Mac bringt, beim Aktivieren der App und zur Sicherheit alle 30 Minuten. Danach wird der Eintrag in Erinnerungen abgehakt.
- „Hey Siri, erinnere mich in orguys an Folien vorbereiten bis Freitag“ → Aufgabe mit Termin.
- „Hey Siri, füge Milch und Eier zu orguys hinzu“, „Einkauf: Milch, Eier“ oder „Schrauben kaufen“ → Einkaufsliste.
- Datum wird zum Zeitraum, `!!!` zu „dringend“, Uhrzeit und Notizen werden Stichpunkte. Nennst du ein Projekt („… für Masterarbeit“), landet die Aufgabe dort, sonst im gewählten Projekt.
orguys baut dafür keine eigene Verbindung auf und liest nur diese Liste.

**Gemeinsam kochen:** Im Rezept „Link erstellen“. orguys kopiert einen Link, den du per Nachricht schickst. Freunde öffnen ihn im Browser, geben das 6-stellige Passwort ein (gilt 30 Minuten, „Neues Passwort“ für Nachzügler), sehen Zutaten und Schritte und haken live mit; Haken und Portionen gleichen sich in beide Richtungen ab. Rezept und Haken sind Ende-zu-Ende verschlüsselt, der Schlüssel steht nur im Link hinter dem `#`. Dafür läuft ein kleines eigenes Vercel-Projekt ([orgize-share](https://github.com/InfernisVox/orgize-share)) als Weiterleitung; Einrichtung in *Einstellungen → Teilen*. Sitzungen enden nach 24 Stunden oder mit „Beenden“.

**Spotlight:** `⌘ Leertaste`, „Zu orguys hinzufügen“ eintippen, Text eingeben. Der Text landet in der angehefteten Notiz „Eingang“, erkannte Aufgaben erscheinen dort als Vorschläge. Alternativ `orguys://capture?text=…` (das alte `orgize://` geht weiter).

**Island:** Beim Überfahren der Notch (ohne Notch: oben mittig in der Menüleiste) klappt eine schwarze Island auf. Zugeklappt zeigt sie links nur die Zahl der offenen Aufgaben dieser Woche. Sie wächst aus der Notch nach unten auf und zieht sich beim Verlassen wieder hinein. Aufgeklappt zeigt sie die nächsten Aufgaben zum Abhaken, Subtasks eingerückt unter ihrer Aufgabe, und vier Schnellnotizen, die du über Dreieck, Kreis, Raute und Rechteck wechselst. Der Senden-Knopf unten rechts im Feld macht daraus eine vollständige Notiz mit Stichpunkten. Ein Klick auf eine Aufgabe öffnet sie in orguys. Abschaltbar in den Einstellungen. Dateien, die du auf die Island ziehst, bleiben dort als Ablage liegen, bis du sie woanders herausziehst; laufende Timer stehen auch dort.

**Nächster Termin in der Island:** Kurz vor einem Termin (ab Werk 15 Minuten) zählt der rechte Flügel herunter. Aufgeklappt stehen Titel, Zeit und Ort oben, bei Videokonferenzen mit „Beitreten“. Dafür läuft kein Dauer-Takt: orguys wacht nur auf, wenn sich die Anzeige ändert.

**Zeitplan:** Gestaltet nach der Figma-Vorlage. Gesamtaufgaben sind lila, Subtasks gelb bzw. hellgelb, Reviews orange, Abgaben rot, Termine grün. Meilensteine erscheinen als rote Raute, Präsentationen als blaue. Die Kopfzeile zeigt nur die Tageszahlen; Wochenenden sind etwas heller hinterlegt, Feiertage deines Bundeslands zartrot, Phasen lila. Einen Balken verschiebst du durch Ziehen, die rechte Kante ändert die Dauer. Ziehen in einer leeren Zeile setzt einen Zeitraum.

**Menüleiste:** Zeigt die Fokus-Aufgabe (oder automatisch die wichtigste), die Aufgaben dieser Woche mit ihren Subtasks (eingerückt), die heutigen Kalendertermine und eine Schnelleingabe. Alles lässt sich direkt abhaken.

**Widgets:** „Aktuelle Aufgabe“, „Diese Woche“ und „Einkaufsliste“, jeweils in klein, mittel und groß. Ein Klick öffnet die Aufgabe in der App. Hinzufügen: Rechtsklick auf den Schreibtisch → „Widgets bearbeiten …“ → „orguys“. Die Einstellungen zeigen eine Vorschau und den Weg dorthin.

**Google Kalender:** orguys liest Termine aus den gewählten Kalendern und schreibt Aufgaben mit „In Google Kalender eintragen“ als ganztägige Termine in einer Farbe deiner Wahl. Ändert sich die Aufgabe, wird der Termin aktualisiert; wird sie gelöscht, verschwindet er auch im Kalender.

## Datenschutz und Netzwerk

Alle Daten liegen in `~/Library/Application Support/Orgize/data.json` (der Ordner behält den alten Namen, Belege liegen daneben in `receipts`) (Ordner `0700`, Datei `0600`, also nur für deinen Benutzer lesbar). Beim Start legt orguys daneben eine Sicherungskopie `data.backup.json` an. Die App baut von sich aus nur Verbindungen zu `oauth2.googleapis.com` und `www.googleapis.com` auf und auch das nur, wenn der Kalender verbunden ist. Einzige Ausnahme: Fügst du bei den Rezepten einen Link ein, lädt orguys genau diese Seite und ihr Foto.

- **Nur HTTPS, TLS 1.2+.** Zertifikate prüft macOS. `http://` wird auf `https://` gehoben.
- **Google (`GoogleHTTP`):** jede Anfrage gegen die Host-Liste geprüft, keine Weiterleitungen, flüchtige Sitzung ohne Cookies, Cache und gespeicherte Zugangsdaten, Antworten höchstens 8 MB. Anmeldung mit PKCE und `state`, Rückleitung nur an `127.0.0.1`. Rechte: Kalenderliste lesen, Termine lesen/schreiben, sonst nichts. Token und Client-Secret liegen im Anmelde-Schlüsselbund dieses Macs, nur für orguys lesbar, kein iCloud-Abgleich. „Trennen“ widerruft den Zugang bei Google.
- **iPhone:** läuft über die Erinnerungen-Liste „orguys“, die Apple per iCloud abgleicht. orguys liest sie lokal über EventKit, nur diese Liste, und hakt übernommene Einträge ab.
- **Gemeinsam kochen:** nur während einer Koch-Sitzung und nur zur eingetragenen Adresse deines eigenen Vercel-Projekts, HTTPS mit TLS 1.2+, ohne Weiterleitungen, Cookies oder Cache. Übertragen werden Titel, Zutaten, Schritte, Portionen, Haken und der Link zum Originalrezept, verschlüsselt mit AES-256-GCM; kein Foto. Der Schlüssel zum Anlegen von Sitzungen liegt im Schlüsselbund.
- **Filmsuche:** nur wenn erlaubt. Suchtitel und IMDb-Nummern gehen an den offenen Katalog Cinemeta (`v3-cinemeta.strem.io`, `cinemeta-live.strem.io`), Bilder kommen von `images.metahub.space` und `live.metahub.space`. Andere Ziele und Weiterleitungen dorthin sind gesperrt, keine Cookies. Bilder werden verkleinert neu kodiert unter `images/` gespeichert.
- **Rezept-Links:** keine Adressen im lokalen Netz (localhost, 10.x, 192.168.x, `.local` …), Weiterleitungen nur zu anderen öffentlichen HTTPS-Adressen, Seite höchstens 5 MB, Bild 12 MB, Inhaltstyp wird geprüft, keine Cookies. Fotos werden verkleinert neu kodiert unter `images/` gespeichert, Metadaten des Originals fallen weg.

## Google Kalender einrichten (einmalig)

1. In der [Google Cloud Console](https://console.cloud.google.com/) ein Projekt anlegen und die **Google Calendar API** aktivieren.
2. Den OAuth-Zustimmungsbildschirm auf „Extern“ stellen und dich selbst als Testnutzer eintragen.
3. Unter *Anmeldedaten* eine **OAuth-Client-ID** vom Typ **Desktop-App** erstellen.
4. In orguys unter *Einstellungen → Google Kalender* Client-ID und Client-Secret eintragen und „Mit Google anmelden“ klicken. Die Anmeldung läuft im Browser, die Antwort kommt über `127.0.0.1` zurück.

## Bauen

Xcode ist nicht nötig, die Command Line Tools reichen (macOS 26 oder neuer).

```bash
scripts/build.sh            # baut build/orguys.app samt Widget-Extension
scripts/build.sh --install  # zusätzlich nach /Applications kopieren und starten
```

Danach findest du die Widgets über einen Rechtsklick auf den Schreibtisch → *Widgets bearbeiten* → *orguys*.

Tests (Swift Testing aus den Command Line Tools):

```bash
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks; swift test --build-system native -Xswiftc -F$F -Xlinker -F$F -Xlinker -rpath -Xlinker $F
```

Vorschaubilder der Views ohne Bildschirmaufnahme: `.build/debug/Orguys --render-previews <ordner>`

### Hinweise zum Build ohne Xcode

- Im macOS-27-SDK ist `@State` ein Compiler-Makro, dessen Plugin nur mit Xcode ausgeliefert wird. Das Projekt nutzt deshalb `@ViewState`, einen Alias auf den klassischen Property-Wrapper (`UI/Theme.swift`).
- `--build-system native` ist nötig, weil das neue SwiftPM-Buildsystem ohne Xcode nicht startet.
- Die App läuft mit Hardened Runtime: Andere Programme können keinen Code in orguys laden und so dessen Rechte (Mikrofon, Kalender, Erinnerungen) mitbenutzen. Sie ist ad hoc signiert. Nach einem neuen Build fragt macOS deshalb unter Umständen einmal nach, ob orguys auf den Schlüsselbund-Eintrag zugreifen darf.
- Die Metadaten für die Spotlight-Aktion erzeugt Xcode normalerweise mit `appintentsmetadataprocessor`, der in den Command Line Tools fehlt. `scripts/make-intents-metadata.py` schreibt sie stattdessen im selben Format.
- Das Widget läuft in der Sandbox und liest die Datendatei über eine schreibgeschützte Ausnahme (`Packaging/Widget.entitlements`), daher ist keine App Group mit Developer-Account nötig. Mit `ORGIZE_SIGN_IDENTITY="Developer ID Application: …"` signiert das Skript mit deinem eigenen Zertifikat.

## Aufbau

```
Sources/OrguysCore     Modell, Speicher, Planung (Fokus, Woche, Blockaden, Konflikte, Feiertage), Quick-Add-Parser,
                       Notiz-Erkennung, Produktkatalog, Rezept-Parser, Cluster-Layout, Widget-Ansichten, Farben
Sources/Orguys         App: Shell/, Home/, Projects/ (Übersicht, Cluster, Zeitplan-Leiste), Board/, Gantt/, Notes/,
                       Recipes/ (Import, Karten, Kochansicht), Shopping/, Wheel/ (Glücksrad), Movies/ (Watchlist), Island/, Intents/, Inspector/, MenuBar/,
                       Calendar/ (OAuth + REST), Settings/
Sources/OrguysWidget   WidgetKit-Extension
Packaging/             Info.plists und Entitlements
scripts/               build.sh, make-icon.swift, make-intents-metadata.py
```
