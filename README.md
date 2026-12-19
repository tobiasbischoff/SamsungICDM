# SamsungICDM

Nativer arm64-Treiber für den Samsung Xpress SL-M2070FW über Ethernet.
Der physische Treiber heißt **M2070Network.app**. Die separate SamsungICDM.app
liefert ausschließlich Testmuster. Beide verwenden Apples ICADevices.framework.
Im Betrieb sind keine Hilfsprogramme, Startobjekte oder SANE-Dienste nötig.

## Treiber bauen und installieren

1. Im Repository `make pkg` ausführen. Der Build benötigt die Apple Command
   Line Tools. Er installiert nichts.
2. Für den lokalen Test **build/M2070Network.pkg** mit dem macOS-Installer
   installieren. Das Paket ist unsigniert, das enthaltene Bundle ad hoc
   signiert. Keine Notarisierung. SIP und Gatekeeper unverändert lassen.
3. Alle Scanprogramme schließen und bei unveränderter Gerätezuordnung
   ab- und wieder anmelden. Der Intel-Treiber darf am bisherigen Ort bleiben.
4. Optional `make build/client && build/client` ausführen. Ohne Argumente
   zeigt der Diagnoseclient nur den Modulpfad. Erwartet wird
   `/Library/Image Capture/Devices/M2070Network.app`. Bei Zuordnung zu
   Samsung Scanner.app öffnet er keine Sitzung.
5. In „Digitale Bilder“ oder PDFScanner den Samsung M2070 auswählen.

`sh uninstall.sh` prüft den Paketbeleg. `sh uninstall.sh --remove` entfernt
das zugehörige M2070Network-Bundle und den Beleg nach Prüfung des Pfads und
der Bundle-ID. Die Installation per Installer und die vollständige Entfernung
einer Paketinstallation wurden noch nicht am System ausgeführt.

## Physischer Test am M2070FW, macOS 27.3, 19.12.2026

Das lokal auf fünf Minuten bereitgestellte Bundle war bytegleich mit dem
geprüften Paketinhalt. Der Intel-Treiber blieb unverändert. Anfangs meldete
ImageCaptureCore dessen Pfad. Nach Neustart der benutzereigenen
Geräteerkennung icdd meldete es M2070Network.app. Nur das native Modul
wurde vom Diagnoseclient geöffnet. Ein erster Auftrag meldete null Zeilen.
Danach bestanden diese Einzelaufrufe mit jeweils neuer Sitzung.

| Aufruf | Gemessen am realen Flachbett |
| --- | --- |
| `build/client --gray` | Graustufen, 100 dpi, 850 × 1170 Pixel |
| `build/client --rgb` | RGB, 100 dpi, 850 × 1170 Pixel |
| `build/client --cancel` | Abbruch nach 64 Zeilen, Fehler −9924 |
| `build/client --overview` | Vorschau nach dem Abbruch, 1170 Zeilen |
| `build/client --gray200` | 200 dpi, Ausschnitt 400 × 600 Pixel |
| `build/client --rgb300` | 300 dpi, Ausschnitt 600 × 900 Pixel |
| `build/client --file` | TIFF mit 850 × 1170 Pixeln gelesen, Testordner entfernt |

Die Optionen starten **echte Scans**. Der Client prüft Geometrie, Zeilenfolge
und Sitzungsende. Er behält keine Bilder. Beim 100-dpi-Farbscan meldete
der Client um 14:47:31,240 den Abschluss und ICADevices um 14:47:31,242
das Prozessende. Auch nach Abbruch war der Prozess beim ersten Aufruf
von pgrep nach dem Clientende verschwunden.

Die Netzwerkadresse und den Port liefert Bonjour über ICA. Der Treiber prüft
bei jedem Auftrag Modell und Abmessungen, reserviert den Scanner nur für
den Auftrag und schließt anschließend den Socket. Graustufen werden roh
übertragen. Farbige JPEG-Streifen dekodiert Core Graphics im Speicher.
Wegen Zeitüberschreitungen mit kleinen Gerätefenstern liest der Treiber
die volle Fläche und schneidet die angeforderte Region im Speicher zu.
Ein Ausschnitt verkürzt deshalb die mechanische Scanzeit nicht.

`sh probe.sh info` prüft die Modellkennung per Bonjour und TCP.
`sh probe.sh adf` meldete am Gerät „Einzug leer“. Mit eingelegtem Papier
startet dieser Aufruf einen echten Einzug. Das Testprogramm zählt nur Zeilen.
`make test` prüft u. a. zwei simulierte ADF-Seiten über ein lokales Socketpaar,
ungültige Längen, Zeitüberschreitung und Verbindungsabbruch. Die Tests
bestanden auch mit AddressSanitizer und UndefinedBehaviorSanitizer.

Noch ausstehend sind ein echter mehrseitiger Einzug, mechanische Fehler,
das Aus- und Einschalten während eines Auftrags, die visuelle Kontrolle
der Bildqualität und die Abnahme in PDFScanner und „Digitale Bilder“.
Der ImageCaptureCore-Client prüft die macOS-Schnittstelle direkt. Die beiden
Anwendungen wurden nicht automatisiert. Bei einem unterbrochenen Versuch
blieb das Gerät vorübergehend belegt. Bei einem Fehler erst die Rückkehr
des Schlittens abwarten, dann einen neuen Auftrag starten.

## Lokale Tests und virtuelles Modul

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
MFG=Samsung, MDL=M2070 Series und Port 9400. Der physische Test bestätigte die Scanübertragung auf diesem Port.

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
