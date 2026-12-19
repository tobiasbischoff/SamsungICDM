# SamsungICDM

A native **Apple Silicon scanner driver** for the **Samsung Xpress SL-M2070FW** connected to your local network over Ethernet. It lets macOS discover the scanner through Bonjour and use it in apps that support Apple's Image Capture framework, including Image Capture and PDFScanner.

**[Download M2070Network.pkg for Apple Silicon](https://github.com/tobiasbischoff/SamsungICDM/releases/download/v3.0.0/M2070Network.pkg)** · [Release notes and checksum](https://github.com/tobiasbischoff/SamsungICDM/releases/tag/v3.0.0) · [All releases](https://github.com/tobiasbischoff/SamsungICDM/releases)

The v3.0.0 package targets **macOS 27.2 or later**. Physical testing used macOS 27.3. The installer is unsigned and the driver is ad hoc signed. Neither is notarized. See [installation](#installation) before downloading.

This is an independent community project. It provides scanning only. Your existing printer queue and print driver stay in place.

## What works

| Feature | Evidence |
| --- | --- |
| Automatic discovery | The Mac discovered the physical M2070FW and selected the native module. No IP address was entered. |
| Flatbed | Full-page grayscale and RGB scans at 100 dpi, each measuring 850 × 1170 pixels. |
| Resolution and cropping | A 2 × 3 inch selection produced 400 × 600 pixels in grayscale at 200 dpi and 600 × 900 pixels in RGB at 300 dpi. |
| Preview and cancellation | A color scan stopped after 64 rows. Opening a new session and requesting a preview succeeded. |
| File transfer | The test client received a TIFF, decoded it and verified its dimensions. |
| Automatic document feeder (ADF) | The physical device reported an empty feeder correctly. Two-page transfers passed with simulated input. **Physical multi-page feeding is still unverified.** |
| Idle behavior | The driver exited after the last test client disconnected. A subsequent scan started a fresh process. |

The tests above used Apple's ImageCaptureCore API on a real Mac and scanner. They checked transfer behavior and dimensions. Image quality, OCR, PDF assembly and the controls exposed by individual scanning apps depend on the app and have not been independently evaluated.

## Requirements

- A Mac with Apple Silicon. The release contains an arm64 executable.
- A Samsung Xpress **SL-M2070FW** connected by Ethernet. Other M2070 variants may advertise the same model name but have not been tested. USB scanning is outside the scope of this driver.
- A trusted local network where the Mac can discover the scanner using Bonjour and reach its advertised TCP port. The Mac itself can use Wi-Fi if both devices can communicate.
- Administrator privileges to install or remove the driver.

The driver needs no Rosetta, Homebrew, SANE installation, login item or separate scan server. You only need Apple's developer tools if you want to build from source or run the optional diagnostics.

## Installation

1. Close all scanning apps. Turn on the scanner and connect it to the network.
2. Download [M2070Network.pkg](https://github.com/tobiasbischoff/SamsungICDM/releases/download/v3.0.0/M2070Network.pkg) from the release. You only need this file for normal use.
3. Optionally compare its SHA-256 digest with the [release checksum](https://github.com/tobiasbischoff/SamsungICDM/releases/download/v3.0.0/M2070Network.pkg.sha256). If both files are in Downloads, run the following in Terminal.

   ```sh
   cd ~/Downloads
   shasum -a 256 -c M2070Network.pkg.sha256
   ```

   The expected result is `M2070Network.pkg: OK`. A checksum verifies the bytes against the published file. It does not authenticate the publisher.

4. Open the package in macOS Installer and review its prompts. macOS may block the downloaded package because it lacks a Developer ID signature and notarization. If you prefer to inspect the code first, [build the package locally](#build-from-source). Leave Gatekeeper and System Integrity Protection enabled.
5. Open **Image Capture** and look for the Samsung M2070 under the shared or network devices. If it does not appear or the old driver still opens, close the apps, sign out of macOS and sign back in to refresh device discovery.

Installer places the module at `/Library/Image Capture/Devices/M2070Network.app`. macOS launches it when a client opens the scanner. You do not need to launch the bundle yourself.

### First scan

Place a page face down on the flatbed. In Image Capture, select the Samsung, choose the flatbed and request an overview. For a quick first test, select grayscale and 100 dpi. Choose a destination and scan. Once that works, close Image Capture and select the same device in PDFScanner or another Image Capture client. For text documents, try 300 dpi.

The app controls which settings, file formats and PDF options are available. If you use the feeder, try a short non-sensitive document first and check the number and order of pages.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The printer works but no scanner appears | Printing and scanning use different services. Check Bonjour visibility, network isolation and whether the scanner is awake. Try `make discover` from the source directory. |
| The old Samsung driver opens | Close scanning apps and sign out and back in. Run `build/client` as described below to check the selected module. The package leaves Samsung's original driver in place. |
| The scanner is busy or returns an empty first scan | Close other scanning clients, wait for the carriage to return and reopen the device. One early test returned zero rows before a successful retry. |
| A small crop takes as long as a page | The driver reads the full scan area and crops in memory. Small hardware windows caused timeouts during development. |
| A scan stops after cancellation | Let the scanner return to idle before starting another job. An interrupted transfer can leave the device temporarily busy. |
| The feeder reports no paper | Check that the paper engages the feeder sensor. Confirm that the flatbed works separately. |
| The package will not open | Check the Mac architecture, macOS version, checksum and the signing information above. A build made on a newer SDK can have a higher deployment target. |

### Optional diagnostics

From a source checkout with Apple's Command Line Tools installed, run the following without starting a scan.

```sh
make discover
sh probe.sh info
make build/client
build/client
```

- **Discovery** searches once for `_scanner._tcp.` with TXT values `MFG=Samsung` and `MDL=M2070 Series`. Run `build/discover` directly for exit codes 0 (match), 1 (no match) or 2 (service error).
- **Probe** connects to the advertised endpoint and checks the scanner identity and feeder status. The tested scanner advertised TCP port 9400. Only use this on your local network.
- **Client** prints the module path chosen by macOS. Look for `/Library/Image Capture/Devices/M2070Network.app`. With no arguments it does not open a scan session.

If you [report an issue](https://github.com/tobiasbischoff/SamsungICDM/issues), include your model, macOS version, app, scan settings and the failing step. Redact network addresses, device identifiers, private paths and document contents.

## Uninstall

Close scanning apps. Download the [source archive for v3.0.0](https://github.com/tobiasbischoff/SamsungICDM/archive/refs/tags/v3.0.0.zip), extract it and open Terminal in its top-level directory. The first command checks the package receipt. The second removes the driver and forgets its receipt.

```sh
sh uninstall.sh
sh uninstall.sh --remove
```

The script verifies the bundle identifier, installation location and executable entry in the receipt. It refuses to remove a running module. It targets only `M2070Network.app` and `local.samsungicdm.m2070`. The receipt check was verified against an installed copy. Full removal was not exercised on that installation.

## Build from source

Install the Apple Command Line Tools, then run the following in Terminal.

```sh
git clone https://github.com/tobiasbischoff/SamsungICDM.git
cd SamsungICDM
git checkout v3.0.0
make pkg
```

The installer is written to **`build/M2070Network.pkg`**. The build runs local tests, signs the bundle ad hoc, expands the package and compares its payload with the built bundle. It does not install anything.

| Command | Purpose |
| --- | --- |
| `make driver` | Build and verify the physical arm64 module. |
| `make test` | Run local session, image, cancellation and transport tests without contacting a scanner. |
| `make pkg` | Test and package the physical driver. |
| `make` | Build the separate virtual scanner used for development. |
| `make test-pkg` | Package the virtual scanner as `SamsungICDM-Test.pkg`. It only produces test patterns. |

### Hardware tests

**These commands operate the physical scanner.** Use a non-sensitive test sheet. Run one command at a time after installing the driver and building `build/client`. The client checks that macOS selected the native module before it opens a session.

| Command | Operation |
| --- | --- |
| `build/client --gray` | Full grayscale page at 100 dpi |
| `build/client --rgb` | Full color page at 100 dpi |
| `build/client --cancel` | Cancel a color transfer after its first band arrives |
| `build/client --overview` | Preview the flatbed |
| `build/client --gray200` | Grayscale crop at 200 dpi |
| `build/client --rgb300` | Color crop at 300 dpi |
| `build/client --file` | Decode a temporary TIFF and remove its test directory |
| `sh probe.sh adf` | Read the physical feeder directly if loaded and count transferred rows |

The memory tests check band order, dimensions, bit depth and row count. The client closes its session after the transfer. Use `pgrep -x M2070Network` after closing every client to check for a remaining driver process.

### Virtual scanner and regression tests

The virtual module registers a different Bonjour identity, **Virtual M2070**, to keep test patterns separate from physical scans. The local transport tests use a socket pair to exercise invalid lengths, a timeout, a dropped connection and a simulated two-sheet feeder. Local file tests cover TIFF, PNG, JPEG, PDF and filename collisions.

For an end-to-end virtual test, run `sh system-probe.sh` as your regular user. It requests administrator access to stage the test bundle temporarily in the system device directory. It runs `check-virtual.sh` and moves the bundle back under `build/` on exit. Use `sh system-probe.sh --gui` to advertise the test device locally for three minutes. Select **Virtual M2070** for that test. After a forced interruption, check the device directory for a leftover `SamsungICDM.app`.

The eight virtual ImageCaptureCore checks passed with a separately staged test bundle on macOS 27.3. They covered full-page RGB, overview, grayscale, TIFF, two simulated ADF pages, cancellation, cropping and reopening. The local suite also passed under AddressSanitizer and UndefinedBehaviorSanitizer.

## How it works

- [module.m](module.m) implements the ICADevices scanner callbacks, functional units, session state and parameter validation. [hardware.inc](hardware.inc) translates device data into ICA image bands and page notifications.
- [m2070.c](m2070.c) opens a bounded TCP connection using the address and port supplied by macOS. It checks the device identity, reserves the scanner for the job and releases it on completion. Grayscale blocks arrive as raw samples. Core Graphics decodes the scanner's individual color JPEG blocks in memory.
- [image.m](image.m) handles file output. The driver sends image bands for memory transfers and progress plus a file path for file-based transfers.
- [client.m](client.m) is a test client for ImageCaptureCore. Normal use requires only the installed device module.

The scanner protocol uses plain TCP. Keep the device on a trusted network. The module does not poll while idle, install a background service or proxy scans through another machine.

## References

The [Apple VirtualScanner sample](https://github.com/fruitsamples/VirtualScanner) illustrates the device-module interface. The [SANE backends 1.4.0 source archive](https://deb.debian.org/debian/pool/main/s/sane-backends/sane-backends_1.4.0.orig.tar.bz2) was consulted for the Xerox MFP protocol. The driver uses its own transport implementation and links only to macOS system libraries and frameworks.

SamsungICDM is an independent project with no affiliation with Samsung, HP, Apple or PDFScanner.
