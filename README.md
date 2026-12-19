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
und Übertragungsfehler. Lokale Dateitests erzeugen TIFF, PNG, JPEG und PDF und prüfen Namenskollisionen.
Die Implementierung orientiert sich am [Apple-Beispiel VirtualScanner](https://github.com/fruitsamples/VirtualScanner).
Die reale Bonjour-Suche außerhalb der Sandbox bestätigte am 19.12.2026
MFG=Samsung, MDL=M2070 Series und Port 9400. Das Scanprotokoll ist noch offen.

Im Systemordner erkannte macOS die lokale Testanzeige und meldete
`/Library/Image Capture/Devices/SamsungICDM.app`. Bei drei Durchläufen
protokollierte ICADevices innerhalb von 0 bis 1 ms nach der letzten getrennten
XPC-Verbindung „Terminated“. Die Prozesse verschwanden und ein erneutes
Öffnen startete jeweils einen neuen Prozess. Das betraf den Diagnoseclient,
nicht die beiden Zielanwendungen. Beim Öffnen übergibt macOS zunächst
Sitzungs-ID 0. Das Modul bindet die nachgereichte ID beim ersten Aufruf.

## Manuelle Systemdiagnose

`make build/virtual && build/virtual` veröffentlicht nur auf diesem Mac
SamsungICDM Test / Virtual M2070 für 20 Sekunden und beobachtet ImageCaptureCore.
Exit 0 bedeutet passender Modulpfad, 1 kein beobachteter Treffer, 2 Dienstfehler.
Der Port ist ein Platzhalter ohne Listener. Die Sichtbarkeit einer rein lokalen
Anzeige für den Systembrowser ist noch offen.

Mit `--scan` bzw. `--overview` prüft der Client die Bildstreifen einer ganzen
Seite und das Schließen der Sitzung. `--file` fordert ein TIFF unter build/
an. `--gui` hält die lokale Anzeige für 180 Sekunden ohne Sitzungsöffnung.

Für einen Test im Systemordner als angemeldeter Benutzer
`sh system-probe.sh` ausführen. Das Skript benötigt sudo, prüft das Bundle,
legt es vorübergehend in /Library/Image Capture/Devices ab und verschiebt es
beim Verlassen zurück unter build/. Bei hartem Prozessabbruch den Ordner auf
SamsungICDM.app prüfen. Samsung Scanner.app bleibt unangetastet.
Das Skript selbst wurde bisher nur syntaktisch geprüft.

Bei erfolgreicher Zuordnung anschließend Bildabruf in Digitale Bilder und
PDFScanner, Schließen des letzten Clients, Prozessende und Wiederöffnung
prüfen. Erst danach reales Matching und Netzwerkprotokoll integrieren.
Keine feste IP, kein LaunchAgent. Ein produktives PKG steht noch aus.
