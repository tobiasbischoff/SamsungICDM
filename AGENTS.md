# SamsungICDM – Vorgaben für die Weiterentwicklung

Diese Vorgaben gelten im gesamten Repository. Lies zu Beginn README.md, prüfe
`git status -sb` und die letzten Commits. Arbeite im bestehenden Git-Repository,
auch nach einem Umzug nach ~/code/SamsungICDM. Keine absoluten Buildpfade.
Kommuniziere auf Deutsch. Halte Änderungen in nachvollziehbaren Commits fest.
Bewahre fremde Änderungen. Aktualisiere README.md bei neuem Teststand.

## Ziel und verbindliche Grenzen

Der Samsung Xpress SL-M2070FW hängt per Ethernet im LAN. Der Nutzer scannt
ungefähr zweimal jährlich und will direkt in PDFScanner auf Apple Silicon scannen.
„Digitale Bilder“ ist die zweite Testanwendung.

- Schlankes natives arm64-ICDM für Apples Image Capture. C/Objective-C und
  Systemframeworks bevorzugen. Kein Rosetta, keine Intel-Laufzeitkomponenten.
- macOS soll das Modul bei Bedarf laden. Keine eigene dauerhaft laufende App,
  kein Login-Item, LaunchAgent, Daemon, Container, Scanserver oder AirScan-Proxy.
  Kein Polling im Leerlauf. Nach Sitzungsende Verbindungen und Ressourcen
  freigeben. Tatsächliches Prozessende nach dem letzten Client messen.
  Falls macOS das verhindert, offen melden und vor Architekturwechsel abstimmen.
- Automatische Erkennung ohne IP-Eingabe. Keine feste IP im Treiber.
  Kein Homebrew, separater SANE-Dienst oder manuell gestartetes Tool im Betrieb.
- Den vorhandenen Intel-Treiber Samsung Scanner.app unverändert lassen.
  Kein automatisches Installieren durch Build oder Tests. Kein Abschalten
  von SIP oder Gatekeeper. Später eigenes PKG mit sauberer Deinstallation.
- Flachbett und ADF, Farbe/Graustufen, Auflösung und Abbruch berücksichtigen.
  Keine echten Scans, personenbezogenen Daten oder Buildprodukte committen.

## Technische Orientierung

- ImageCaptureCore ist die Clientseite. Treiberseitig ICADevices.framework,
  ICD_ScannerCalls.h, gICDScannerCallbackFunctions und ICD_ScannerMain nutzen.
  Die Header im aktiven SDK prüfen. Linkbarkeit belegt keine Systemregistrierung.
- Das Original nennt _scanner._tcp. mit Bonjour-TXT MFG=Samsung und
  MDL=M2070 Series. Diese Angaben am Gerät verifizieren. Die bisherige
  Testkonfiguration bewusst getrennt halten, um Treiberkonflikte zu vermeiden.
- Nur für lokale Diagnosen war die Geräteadresse 192.168.2.107. TCP 9400
  ist ein Kandidat für xerox_mfp. Weder Port noch Protokoll sind vor Ort
  bestätigt. Fehlgeschlagene eSCL-Tests schließen Bonjour nicht aus.
  Vor Übernahme von SANE-Code Lizenz und Verteilungspflichten prüfen.

## Übergabe und Reihenfolge der Tests

Ausgangsstand dd721bd. Die README und spätere Tests dokumentieren den Fortschritt.

1. `make test` prüft Ad-hoc-Signatur, direkte Callback-Aufrufe und lokale
   PGM-Erzeugung. Start meldet noch unsupported. Nächster Schritt ist die
   ICA-Parameter- und Bildübergabe für das virtuelle Gerät inklusive Fehlerpfaden.
2. Mit zeitlich begrenztem Bonjour-Testgerät im echten macOS prüfen, welches
   Modul geladen wird (ICDevice.modulePath). Testbild in „Digitale Bilder“
   und PDFScanner abrufen. Schließen, Prozessende und erneutes Öffnen testen.
3. `make discover` ist eine einmalige Diagnose. Der bisherige Fehler -65563
   bedeutet, dass Bonjour hier nicht verfügbar war. Das ist kein Negativbefund
   über den Scanner. Bei Bedarf direkt `build/discover` für Exitcodes nutzen.
4. Erst nach erfolgreichem virtuellem Test das reale Netzwerkprotokoll und
   Matching integrieren. Timeouts, Offline-Gerät, leeren ADF, mehrseitigen
   Einzug, Abbruch und Wiederverbindung testen. Vor Freigabe mit dem echten
   M2070FW in PDFScanner prüfen. Getestete Ergebnisse und Annahmen trennen.
