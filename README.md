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

## Grenzen

Das Bundle matcht absichtlich nur SamsungICDM Test / Virtual M2070.
Noch nicht installieren. Die Parameter- und Bildübergabe an ICA fehlt.
Start meldet explizit unsupported. Das Testbild wird ausschließlich lokal geschrieben.
Die Tests prüfen weder ICD_ScannerMain im Systembetrieb noch den realen Scanner.

Als Nächstes die ICA-Parameter und Bildübergabe implementieren, anschließend mit
temporärem Bonjour-Testgerät Registrierung, Modulpfad, Sitzungsende und Prozessende
in Digitale Bilder und PDFScanner prüfen. Erst danach die physische Scan-Engine
und echtes Matching aktivieren. Keine feste IP und kein LaunchAgent.
