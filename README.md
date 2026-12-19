# SamsungICDM

Experimentelles ARM64-Gerätemodul für den Samsung M2070FW über Ethernet.
Ziel ist die Nutzung in PDFScanner über Image Capture ohne eigenen Hintergrunddienst.

## Lokale Tests

- `make test` erzeugt ein ad hoc signiertes Bundle, prüft die Signatur und ruft die
  TCP/IP- und Sitzungs-Callbacks mit Testdaten im Prozess auf. Die Graustufenvorlage
  landet in build/page.pgm. Es erfolgt keine Installation.
- `make discover` sucht einmalig per Bonjour nach _scanner._tcp mit MFG=Samsung und
  MDL=M2070 Series. Exitcode von build/discover ist 0 bei Treffer, 1 ohne Treffer,
  2 bei Dienstfehler. Der Bonjour-Port ist nicht zwingend der Scan-Port.

## Teststand vom 19.12.2026

Auf macOS 27.3 besteht `make test` mit arm64 und Ad-hoc-Signatur.
Das virtuelle Flachbett liefert eine ganze Seite über
`ICDAddBandInfoToNotificationDictionary`. Der Test ersetzt den Versand an ICA
und schreibt die PGM-Datei aus den erzeugten Bildstreifen. Geprüft sind
Graustufen bei 100 dpi, RGB bei 200 und 300 dpi, Streifenfolge, Seiten- und
Scanende, ungültige Einstellungen, Sitzungswechsel, simulierte Abbruchantwort
und Übertragungsfehler. Der Aufbau der Parameterdicts und die Interpretation
der Antwortcodes sind noch mit einem echten ICA-Client zu verifizieren.
Ausschnitte, Dateitransfer und ADF fehlen.

In der Sandbox lieferten die reale Suche und die virtuelle Anmeldung den
Dienstfehler -65563. Außerhalb gelang die lokale Bonjour-Anmeldung zweimal.
Weder ohne Installation noch bei temporärer Ablage im Benutzerordner wurde
innerhalb von jeweils 20 Sekunden ein passender ICDevice.modulePath beobachtet.
Der Systemordner erforderte ein Administratorpasswort. Ein negativer Test
belegt weder fehlende Bonjour-Unterstützung noch die Abwesenheit des Scanners.

## Manuelle Systemdiagnose

`make build/virtual && build/virtual` veröffentlicht nur auf diesem Mac
SamsungICDM Test / Virtual M2070 für 20 Sekunden und beobachtet ImageCaptureCore.
Exit 0 bedeutet passender Modulpfad, 1 kein beobachteter Treffer, 2 Dienstfehler.
Der Port ist ein Platzhalter ohne Listener. Die Sichtbarkeit einer rein lokalen
Anzeige für den Systembrowser ist noch offen.

Für den noch ausstehenden Test im Systemordner als angemeldeter Benutzer
`sh system-probe.sh` ausführen. Das Skript benötigt sudo, prüft das Bundle,
legt es vorübergehend in /Library/Image Capture/Devices ab und verschiebt es
beim Verlassen zurück unter build/. Bei hartem Prozessabbruch den Ordner auf
SamsungICDM.app prüfen. Samsung Scanner.app bleibt unangetastet.
Das Skript selbst wurde bisher nur syntaktisch geprüft.

Bei erfolgreicher Zuordnung anschließend Bildabruf in Digitale Bilder und
PDFScanner, Schließen des letzten Clients, Prozessende und Wiederöffnung
prüfen. Erst danach reales Matching und Netzwerkprotokoll integrieren.
Keine feste IP, kein LaunchAgent. Ein produktives PKG steht noch aus.
