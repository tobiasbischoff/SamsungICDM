# SamsungICDM

Experimentelles arm64-Gerätemodul für den Samsung M2070FW über Ethernet.
**Nur virtuelles Testgerät.** Der Treiber erzeugt Testmuster. Er liest noch
keine Daten vom physischen Scanner.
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

### Virtuelles Gerät im echten macOS

Der Systemtest lief mit dem separat kompilierten ImageCaptureCore-Client
`build/virtual` und dem temporär im Systemordner abgelegten Testbundle.
`sh check-virtual.sh` installierte nichts und bestand mit folgenden Aufrufen.

| Option | Ergebnis am Testgerät |
| --- | --- |
| `--scan` | RGB, 100 dpi, 640 × 800 Pixel, genau eine Seite |
| `--overview` | RGB-Vorschau, 640 × 800 Pixel |
| `--gray` | Graustufen, 200 dpi, 1280 × 1600 Pixel |
| `--file` | ein TIFF im Buildordner ohne doppelte Bildstreifen |
| `--adf` | zwei verschiedene virtuelle A4-Seiten als getrennte TIFFs |
| `--cancel` | Abbruch nach 128 von 800 Zeilen, Fehler −9924 |
| `--crop` | RGB-Ausschnitt, 300 dpi, 600 × 900 Pixel |
| `--scan` | erneute vollständige Seite nach dem Abbruch und Ausschnitt |

Nach jedem der acht Client-Aufrufe fand die erste Prozessprüfung kein
laufendes SamsungICDM mehr. Beim Abbruch lieferte ImageCaptureCore erst
einen Abschluss ohne Fehler für das Teilbild, dann die Abbruchmeldung.
Der Testclient wartet auf Letztere. Wie die Zielprogramme reagieren, ist offen.
Nur lokal getestet sind der leere Einzug nach zwei Seiten und simulierte
Transportfehler. Der virtuelle Einzug startet mit jeder Sitzung neu.
Bei einer ICA-Raw-Anforderung liefert das Modul Bildstreifen direkt.
Dateiübertragungen melden nur den Fortschritt und anschließend den Dateipfad.
Der lokale Test lief auch mit AddressSanitizer und UndefinedBehaviorSanitizer.

## Systemdiagnose wiederholen

Als angemeldeter Benutzer `sh system-probe.sh` ausführen. Das Skript benötigt
sudo, prüft das Bundle, legt es vorübergehend in /Library/Image Capture/Devices
ab, ruft die Testfolge auf und verschiebt die Kopie zurück unter build/.
Bei hartem Prozessabbruch den Ordner auf SamsungICDM.app prüfen.
Das Staging-Skript wurde syntaktisch geprüft. Der obige Systemtest nutzte
eine separat befristete Kopie und das gleiche `check-virtual.sh`.
Samsung Scanner.app bleibt unangetastet.

Für den manuellen Test `sh system-probe.sh --gui` verwenden. Die Anzeige
„Virtual M2070“ bleibt 180 Sekunden lokal sichtbar. Nur dieses Gerät in
„Digitale Bilder“ und PDFScanner auswählen, Vorschau und Bildabruf prüfen,
Programme schließen und erneut öffnen. Ohne Installation kann man mit
`make build/virtual && build/virtual` die lokale Anzeige für 20 Sekunden
starten und die Modulzuordnung prüfen. Ein Dienstfehler ergibt Exitcode 2,
eine fehlende Zuordnung oder ein fehlgeschlagener Scan Exitcode 1.

## Testpaket

`make test-pkg` baut das unsignierte Paket build/SamsungICDM-Test.pkg für das
virtuelle Modul. Der Build entpackt das Paket, prüft den Inhalt und die
Ad-hoc-Signatur des Bundles und installiert nichts. Das Paket ist für
lokale Entwicklung gedacht. Für eine Installation über Installer prüft
`sh uninstall-test.sh` den Beleg. Mit `--remove` entfernt es das zugeordnete
Testbundle und den Beleg. Paketbau und Prüfung ohne vorhandenen Beleg sind
getestet, Installation und Deinstallation stehen aus.

## Offene Abnahme

Computer Use erlaubte keinen Zugriff auf „Digitale Bilder“ oder PDFScanner.
Der Testclient kann deren Abnahme nicht ersetzen. Gemäß AGENTS.md erst nach
dem virtuellen Anwendungstest das reale Protokoll und Matching integrieren,
Offline-Gerät, Zeitüberschreitungen, ADF, Abbruch und Wiederverbindung am
M2070FW überprüfen. Kein produktives Paket freigeben, bevor diese Tests
und der reale Scan in PDFScanner bestanden sind.

## Vorprüfung von xerox_mfp

Im [Quellarchiv von sane-backends 1.4.0](https://deb.debian.org/debian/pool/main/s/sane-backends/sane-backends_1.4.0.orig.tar.bz2)
führt `doc/descriptions/xerox_mfp.desc` den M2070 nur mit USB auf.
Das Handbuch beschreibt auch TCP-Verbindungen für das Backend allgemein.
Daraus lässt sich keine Ethernet-Kompatibilität des M2070FW ableiten.
Der Bonjour-Port allein belegt das Scanprotokoll ebenfalls nicht.

Die Dateiköpfe von `backend/xerox_mfp.c`, `backend/xerox_mfp-tcp.c` und
`backend/xerox_mfp.h` nennen GPL mit SANE-Ausnahme. `COPYING` enthält GPLv2.
`LICENSE` beschreibt die Ausnahme für das Linken gegen eine Backend-Bibliothek.
Für kopierten oder angepassten Quellcode gehen wir daher nicht von einer
pauschalen Freistellung aus. Bei Übernahme wären vor Verteilung insbesondere
Lizenz- und Urheberhinweise, Kennzeichnung der Änderungen, Lizenzverträglichkeit
und Bereitstellung des zugehörigen Quellcodes nach GPLv2 §§ 1–3 zu klären.
Bisher enthält das Projekt keinen übernommenen SANE-Code und keine SANE-Laufzeit.
