<div align="center">

<img src="../images/logo-mark.png" alt="Glance Logo" width="96" height="96" />

# Glance

**Dein Android, nativ auf dem Mac.**

Eine native macOS-App auf Basis von SwiftUI & Metal für abhängigkeitsfreie, rahmenlose 120-Hz-Bildschirmspiegelung, Steuerung mit extrem geringer Latenz, Opus-Audio-Weiterleitung, Offline-OCR und Drag-and-Drop-Dateiübertragungen für **jedes Android-Smartphone oder -Tablet** über **USB-C** oder **Wi-Fi**.

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-1F6FEB?style=flat-square)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10%20%7C%20Metal%20%7C%20CoreAudio-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)

<br />

[English](../../README.md) · [العربية](README.ar.md) · [Türkçe](README.tr.md) · [简体中文](README.zh-CN.md) · [Русский](README.ru.md) · [Українська](README.uk.md) · [Español](README.es.md) · **Deutsch**

<br />

<img src="../images/hero.png" alt="Glance-Vorschau" width="100%" />

</div>

---

## Warum Glance?

- **Keine externen Abhängigkeiten** — Enthält universelles `adb` und `scrcpy-server` direkt in `Glance.app`. Kein Homebrew, keine Terminal-Befehle, keine zu installierende Android-App.
- **Native 120-Hz-Metal-NV12-Pipeline** — Hardware-Dekodierung per `VTDecompressionSession`, direkt weitergeleitet an einen doppelt gepufferten, `CVDisplayLink`-synchronisierten Metal-Renderer mit dezentem 5-Tap-GPU-Contrast-Adaptive-Sharpening (CAS).
- **Nahezu verzögerungsfreies USB-C & smarte Wi-Fi-Taktung** — Sofortiges `0 ms`-Aufwachen bei Klicks, Ziehen, Tippen und Scrollen (`latency=1, max-bframes=0, complexity=0`) sowie automatisches Upgrade von langsamem Kabellosem Debugging über TLS (`~4,5 Mbps`) auf High-Speed-Direkt-Wi-Fi per TCP (`30+ Mbps`).
- **Native MacBook-Audio-Weiterleitung (`Android → Mac`)** — 48-kHz-Stereo-Opus-Dekodierung über Apple `AudioToolbox`, adaptiver Jitter-Puffer, tonhöhenneutrales fraktionales Resampling und `2,67 ms` CoreAudio-HAL-Tuning. Wähle zwischen **Nur Mac**, **Beide** oder **Telefon**.
- **Rahmenloses, randfüllendes schwebendes Fenster** — Öffnet standardmäßig randlos für jedes Smartphone-, Foldable- oder Tablet-Seitenverhältnis in sechs wählbaren Größen (`S / M / L / XL / 2XL / 3XL`), mit anheftbarer Kopfleiste (`⌥⌘P`) und vollständig ziehbarer oberer Fensterkante.
- **Integrierte Produktivitätswerkzeuge** — Offline-Apple-Vision **Live-Bildschirm-OCR** (`⇧⌘T`, erkennt automatisch 6-stellige 2FA-/OTP-Codes), **Mac-Zwischenablage tippen** (`⌥⌘V`, umgeht Einfügesperren in Banking-Apps), **App-Schnellstarter** (`⌘K`), **Telefonbildschirm aus mit automatischem Aufwecken bei Berührung** (`⌥⌘O`), **Drag-and-Drop für Dateien & `.apk`-Installationen**, **1-Klick-Abruf des neuesten Kamerafotos** sowie **verlustfreie MP4 + AAC-Bildschirmaufnahme ohne Neukodierung** (`⇧⌘E`).
- **8 Sprachen + vollständiges arabisches RTL** — Sofortiger Live-Sprachwechsel zwischen **English, العربية, Türkçe, 简体中文, Русский, Українська, Español und Deutsch** direkt unter **Einstellungen → Sprache** oder **Gerät → Sprache** — ganz ohne Neustart.
- **100 % lokal & privat** — Keine Konten, keine Cloud-Relays, keine Telemetrie. Alles bleibt direkt zwischen deinem Android-Gerät und deinem Mac.

<div align="center">
  <img src="../images/features-overview.png" alt="Glance-Funktionsübersicht" width="100%" />
</div>

---

## Download & Installation (macOS 14+)

1. Öffne die **[Releases](https://github.com/hamdan1998/glance/releases/latest)**-Seite und lade **`Glance-v1.2.0-macOS-universal.dmg`** herunter (läuft nativ auf **Apple Silicon M1–M4** und **Intel-Macs**).
2. Doppelklicke auf die `.dmg`-Datei und ziehe **Glance** in deinen Ordner **Programme**.
3. Starte **Glance** aus dem Ordner „Programme“ oder über Spotlight.

<div align="center">
  <img src="../images/guide-4-macos-install.png" alt="Anleitung zur macOS-Installation und zum ersten Start" width="100%" />
</div>

> [!NOTE]
> **Hinweis zu macOS Gatekeeper beim ersten Start**: Glance ist eine unabhängige Open-Source-App mit Ad-hoc-Signatur (nicht mit einem kostenpflichtigen Apple-Developer-Zertifikat notarisiert). Beim ersten Öffnen zeigt macOS möglicherweise *„Apple konnte Glance nicht überprüfen“* an. Klicke auf **Fertig**, öffne anschließend **Systemeinstellungen → Datenschutz & Sicherheit**, scrolle nach unten und klicke auf **Dennoch öffnen** — oder führe im Terminal aus:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> ```
> Jedes Release enthält eine `SHA256SUMS.txt`-Datei, mit der du deinen Download vor dem Start überprüfen kannst.

---

## Ersteinrichtung unter Android (in unter 2 Minuten)

Glance funktioniert mit **jedem Gerät ab Android 11** (Samsung Galaxy, Google Pixel, OnePlus, Xiaomi / Redmi / POCO, Nothing, Motorola, Sony, Foldables und Tablets). Du musst lediglich einmalig den integrierten Debugging-Schalter in Android aktivieren — auf deinem Telefon muss keine App installiert werden.

### Schritt 1 — Entwickleroptionen freischalten

<div align="center">
  <img src="../images/guide-1-dev-options.png" alt="Schritt 1: Android-Entwickleroptionen freischalten" width="100%" />
</div>

| Hersteller | Genauer Pfad (7× tippen) |
|---|---|
| **Samsung Galaxy (One UI)** | `Einstellungen` → `Telefoninfo` → `Softwareinformationen` → 7× auf **`Buildnummer`** tippen |
| **Google Pixel / Stock Android** | `Einstellungen` → `Über das Telefon` → nach unten scrollen → 7× auf **`Build-Nummer`** tippen |
| **Xiaomi / Redmi / POCO (HyperOS / MIUI)** | `Einstellungen` → `Über das Telefon` → 7× auf **`Betriebssystemversion`** (oder `MIUI-Version`) tippen |
| **OnePlus / OPPO / Realme** | `Einstellungen` → `Über das Gerät` → `Version` → 7× auf **`Versionsnummer`** tippen |
| **Nothing / Motorola / Sony** | `Einstellungen` → `Über das Telefon` → 7× auf **`Build-Nummer`** tippen |

---

### Schritt 2 — USB-Debugging aktivieren & per USB-C verbinden

<div align="center">
  <img src="../images/guide-2-usb-debugging.png" alt="Schritt 2: USB-Debugging aktivieren und verbinden" width="100%" />
</div>

1. Öffne **`Einstellungen` → `Entwickleroptionen`** (auf Pixel/Stock Android: `Einstellungen` → `System` → `Entwickleroptionen`).
2. Schalte **`USB-Debugging`** ein und tippe auf **OK**.
   - **Nutzer von Xiaomi / Redmi / POCO**: Aktiviere direkt darunter auch **`USB-Debugging (Sicherheitseinstellungen)`**, damit Mausklicks und Tastatureingaben zugelassen werden.
3. Verbinde dein Android-Gerät über ein **USB-C-Datenkabel** mit deinem Mac (reine Ladekabel stellen keine Verbindung her).
4. Aktiviere auf deinem Telefon **`Immer von diesem Computer zulassen`** und tippe auf **Zulassen**.
5. Glance erkennt dein Telefon automatisch — klicke auf **Jetzt spiegeln** (oder lass die automatische USB-Verbindung direkt starten!).

---

### Schritt 3 — Kabellos über Wi-Fi verbinden (optional)

<div align="center">
  <img src="../images/guide-3-wireless-wifi.png" alt="Schritt 3: Kabellose Wi-Fi-Einrichtung" width="100%" />
</div>

- **Am schnellsten (1-Klick USB → Wi-Fi)**: Klicke bei bestehender USB-C-Verbindung im selben Wi-Fi-Netzwerk wie dein Mac auf **Zu Wi-Fi** (oder das Wi-Fi-Symbol in der Kopfleiste). Glance aktiviert High-Speed-Direkt-Wi-Fi über TCP, speichert die IP deines Geräts und du kannst das Kabel abziehen.
- **Kabellose Kopplung (Android 11+, ganz ohne Kabel)**:
  1. Öffne auf deinem Telefon **`Einstellungen` → `Entwickleroptionen` → `Kabelloses Debugging`** und schalte es **EIN**.
  2. Tippe auf **`Kabelloses Debugging`** → **`Gerät über Kopplungscode koppeln`**.
  3. Drücke in Glance **`⇧⌘W`** (oder klicke auf das **Wi-Fi-Symbol**), wechsle zum Tab **Kabellose Kopplung**, gib die Kopplungs-`IP:Port` + den 6-stelligen Code ein und klicke auf **Gerät koppeln**.
  4. Gib die Haupt-`IP:Port` aus „Kabelloses Debugging“ ein (oder klicke auf den automatisch erkannten mDNS-Eintrag) und klicke auf **Spiegeln**.

> Benötigst du herstellerspezifische Hilfe oder Tipps zur Wi-Fi-Optimierung? Sieh dir das vollständige **[Einrichtungs- & Fehlerbehebungs-Handbuch](../SETUP.md)** an.

---

## Steuerung & Tastaturkurzbefehle

- **Trackpad-Scrollen mit zwei Fingern**: Achsengesperrtes 1:1-Wischen (verhindert versehentliches seitliches Wischen in Instagram Reels sowie Mehrfach-Sprünge in TikTok).
- **Trackpad-Pinch-to-Zoom**: Flüssiges Zwei-Finger-Multitouch-Zoomen in Fotos, Karten und Browsern.
- **Schwebendes Fenster bewegen**: Halte eine beliebige Stelle im freien Bereich über der FPS- & Akkuleiste (oder direkt auf der Status-Pille) gedrückt, um das Fenster frei in jede Richtung zu ziehen.
- **Drag & Drop**: Ziehe Fotos, Videos, PDFs oder `.apk`-Dateien direkt auf den gespiegelten Telefonbildschirm, um sie zu übertragen (mit sofortiger Indexierung in der Android-Galerie) oder APKs direkt zu installieren.

| Tastaturkurzbefehl | Aktion |
|---|---|
| `↑` / `↓` *(oder `Bild ↑` / `Bild ↓`)* | Flüssiges vertikales Scrollen in jeder Android-App, in Feeds, Reels oder TikTok (`⌥↑`/`⌥↓` für den Textcursor) |
| Rechtsklick / `Esc` | Android Zurück / Bildschirm aufwecken |
| `⌘+` / `⌘-` / `⌘0` | Vergrößern / Verkleinern / Auf `2XL` zurücksetzen (`S / M / L / XL / 2XL / 3XL`) |
| `⌥⌘P` | Kopfleiste & Live-FPS dauerhaft anheften / lösen |
| `⌘K` | App-Schnellstarter (installierte Android-Apps suchen & starten) |
| `⇧⌘T` | Live-Offline-Bildschirm-OCR (kopiert Bildschirmtext oder extrahiert automatisch 6-stellige 2FA-/OTP-Codes) |
| `⌥⌘V` | Mac-Zwischenablage als Tastatureingaben tippen (funktioniert in Apps mit Einfügesperre) |
| `⇧⌘M` | Weitergeleitetes MacBook-Audio stummschalten / aktivieren |
| `⇧⌘E` | MP4 + AAC-Aufnahme ohne Neukodierung starten / stoppen (`~/Movies/Glance`) |
| `⇧⌘U` | Dateien senden oder `.apk` auf Android installieren (`/sdcard/Download/Glance`) |
| `⇧⌘S` | Verlustfreies PNG-Bildschirmfoto aufnehmen (in die Zwischenablage kopiert & in `~/Pictures/Glance` gesichert) |
| `⌥⌘O` | Physisches Android-Display ausschalten / einschalten (wacht sofort automatisch auf, sobald du das Telefon berührst!) |
| `⌘N` / `⇧⌘N` | Mitteilungen / Schnelleinstellungen öffnen |
| `⌘V` / `⌘C` / `⌘X` | Vom Mac einfügen / Von Android kopieren oder ausschneiden |
| `⌘R` | Display drehen |
| `⇧⌘W` | Kabellose Wi-Fi-Einrichtung öffnen |
| `⌘.` | Spiegelungssitzung trennen |

---

## Schnelle Fehlerbehebung

<details>
<summary><strong>Mein Telefon wird beim Anschließen über USB-C nicht erkannt</strong></summary>

- Stelle sicher, dass du ein **datenfähiges USB-C-Kabel** verwendest (viele reine Ladekabel besitzen keine Datenleitungen).
- Prüfe, ob **`USB-Debugging`** in den Android-**Entwickleroptionen** aktiviert ist.
- Entsperre dein Telefon und tippe im Dialog *„USB-Debugging zulassen?“* auf **Zulassen** (falls verpasst, tippe in den Entwickleroptionen auf **USB-Debugging-Autorisierungen aufheben** und stecke das Kabel neu an).
- Stelle bei manchen Telefonen den USB-Modus in der Benachrichtigung von *Nur laden* auf **Dateiübertragung (MTP)** um.

</details>

<details>
<summary><strong>Mausklicks oder Scrollen reagieren auf Xiaomi / Redmi / POCO nicht</strong></summary>

HyperOS / MIUI von Xiaomi blockiert simulierte Touch-Eingaben standardmäßig. Öffne **Einstellungen → Entwickleroptionen**, aktiviere **`USB-Debugging (Sicherheitseinstellungen)`** (direkt unter *USB-Debugging*) und verbinde das Gerät neu.

</details>

<details>
<summary><strong>Wi-Fi fühlt sich im Vergleich zu USB-C leicht verzögert an</strong></summary>

- Verbinde sowohl deinen Mac als auch dein Android-Gerät mit **5-GHz- oder 6-GHz-Wi-Fi** (vermeide 2,4 GHz).
- Probiere unter **Einstellungen → Video-Taktung** die Option **`Sofort (0ms)`** für null Videopufferung (wird live ohne Neuverbindung übernommen) oder belasse **`Reaktiv`** (Standard: `0 ms` bei Bedienung, flüssige Taktung bei Videos).
- Falls Glance im Geräte-Badge `Wi-Fi TLS` anzeigt, klicke in der Kopfleiste auf das **⚡ Boost**-Symbol, um auf `Wi-Fi Schnell` (Direkt-TCP, ca. 6× schneller) zu wechseln.

</details>

<details>
<summary><strong>Kein Ton auf dem MacBook oder Ton läuft auf beiden Geräten gleichzeitig</strong></summary>

- Die Audio-Weiterleitung erfordert **Android 11+**.
- Öffne **Einstellungen → Audioausgabe** und wähle **Nur Mac** (schaltet das Telefon stumm), **Beide** (Mac + Telefonlautsprecher) oder **Telefon**.
- Hinweis: Manche DRM-geschützte Apps (wie Netflix oder bestimmte Banking-/Telefonie-Apps) schränken die Android-Audioerfassung auf Betriebssystemebene ein.

</details>

Ausführlichere Anleitungen und gerätespezifische Hinweise findest du in **[docs/SETUP.md](../SETUP.md)**.

---

## Aus dem Quellcode kompilieren

Erfordert **macOS 14+** und Swift 5.10+ (Xcode oder Apple Command Line Tools).

```bash
# 1. Repository klonen
git clone https://github.com/hamdan1998/glance.git
cd glance

# 2. Offizielle Android Platform Tools (adb) nach Resources/bin/ herunterladen
./scripts/fetch-tools.sh

# 3. Eigenständige, signierte Glance.app bauen (Universal arm64 + x86_64)
./scripts/build-app.sh

# Optional: Gestyltes Drag-to-Applications-DMG + ZIP + SHA256SUMS.txt erstellen
./scripts/build-dmg.sh

# Unit-Tests ausführen
swift test
```

---

## Architektur

- **`Sources/GlanceCore/`** — Reines Swift-Kernframework: `scrcpy v5.1`-Binärprotokoll, POSIX-`TCP_NODELAY`-Sockets, Hardware-`VTDecompressionSession`-H.264/H.265-NV12-Decoder, `CVDisplayLink`-synchronisierter Zero-Copy-Metal-NV12- + CAS-Renderer mit adaptivem `VideoFramePacer`, nativer CoreAudio-`AudioToolbox`-Opus/AAC/PCM-Player mit PI-Drift-Resampling, achsengesperrte `TrackpadGestureEngine` + Tastatur-Wisch-Synthesizer, Passthrough-`AVAssetWriter`-MP4-Recorder und Offline-Apple-Vision-OCR.
- **`Sources/GlanceApp/`** — Native macOS-SwiftUI-Oberfläche: rahmenloses schwebendes Fenster, an der Oberkante ziehbare Fensterleiste, Menüleisten-Begleiter, Live-Einstellungen, Geräte-Werkzeuge, Schnellübertragung, App-Schnellstarter, kabellose Einrichtung und „Über Glance“-Ansicht.
- **`Tests/GlanceCoreTests/`** — Umfassende Unit-Tests für binäre Wire-Serialisierung, Annex-B/CoreMedia-Dekodierung, Metal-Shader-Kompilierung, Trackpad-/Tastatur-Gestenphysik, Opus-Dekodierung & Ringpuffer-Resampling, OTP-OCR-Extraktion, Frame-Pacer-Jitter-/Latenzgarantien, Parsing physischer Touch-Wake-Ereignisse sowie 100 % Verifikation aller Lokalisierungsschlüssel und Platzhalter in 8 Sprachen.

---

## Lizenz & Danksagungen

Glance steht unter der **[MIT-Lizenz](../../LICENSE)**.

Glance baut auf herausragender Open-Source-Software auf — vollständige Lizenztexte findest du in **[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md)**:
- **[scrcpy](https://github.com/Genymobile/scrcpy)** von Genymobile (Apache License 2.0) — leistungsstarker Android-Erfassungs- und Steuerungsserver.
- **[Android SDK Platform Tools (`adb`)](https://developer.android.com/tools/releases/platform-tools)** von Google LLC (Apache License 2.0).
