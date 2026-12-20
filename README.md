<div align="center">

<img src="docs/images/logo-mark.png" alt="Glance Logo" width="96" height="96" />

# Glance

**Your Android, natively on Mac.**

A native macOS SwiftUI & Metal app for zero-dependency, 120 Hz frameless screen mirroring, ultra-low-latency control, Opus audio forwarding, offline OCR, and drag-and-drop file transfers for **any Android phone or tablet** over **USB-C** or **Wi-Fi**.

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-1F6FEB?style=flat-square)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10%20%7C%20Metal%20%7C%20CoreAudio-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)

<br />

**English** · [العربية](docs/i18n/README.ar.md) · [Türkçe](docs/i18n/README.tr.md) · [简体中文](docs/i18n/README.zh-CN.md) · [Русский](docs/i18n/README.ru.md) · [Українська](docs/i18n/README.uk.md) · [Español](docs/i18n/README.es.md) · [Deutsch](docs/i18n/README.de.md)

<br />

<img src="docs/images/hero.png" alt="Glance Hero Showcase" width="100%" />

</div>

---

## Why Glance?

- **Zero External Dependencies** — Bundles universal `adb` and `scrcpy-server` right inside `Glance.app`. No Homebrew, no Terminal commands, no Android app to install.
- **Native 120 Hz Metal NV12 Pipeline** — Hardware `VTDecompressionSession` decoding piped directly into a double-buffered `CVDisplayLink`-synced Metal renderer with subtle 5-tap GPU Contrast-Adaptive Sharpening (CAS).
- **Near-Zero Latency USB-C & Seamless Wi-Fi Handoff** — Instant `0 ms` interactive wake on clicks, drags, typing, and scrolling (`latency=1, max-bframes=0, complexity=0`), automatically upgrading slow Wireless Debugging TLS (`~4.5 Mbps`) to high-speed Direct Wi-Fi TCP (`30+ Mbps`) and **automatically switching from Wi-Fi to USB-C** the moment you plug in your cable.
- **On-Phone Mirroring Indicator with 1-Tap Stop** — Displays a single, silent **Glance** status-bar icon & notification on your Android phone (zero APK installed, default on Wi-Fi) so you never forget mirroring is active — tap the notification on your phone anytime to stop mirroring immediately.
- **Native MacBook Audio Forwarding (`Android → Mac`)** — 48 kHz stereo Opus decoding via Apple `AudioToolbox`, adaptive jitter cushion, pitch-imperceptible fractional resampling, and `2.67 ms` CoreAudio HAL tuning. Choose **Mac Only**, **Both**, or **Phone**.
- **Frameless Edge-to-Edge Floating Window** — Opens borderless by default for any phone, foldable, or tablet aspect ratio across six distinct sizes (`S / M / L / XL / 2XL / 3XL`), with a pinnable top bar (`⌥⌘P`) and full top-edge drag support.
- **Built-In Productivity Tools** — Offline Apple Vision **Live Screen OCR** (`⇧⌘T`, auto-detects 6-digit 2FA/OTP codes), **Type Mac Clipboard** (`⌥⌘V` to bypass paste-locked banking apps), **Quick App Launcher** (`⌘K`), **Phone Screen Off with Auto-Wake on Touch** (`⌥⌘O`), **Drag-and-Drop Files & `.apk` Installs**, **1-Click Pull Latest Camera Photo**, and **Zero-Reencode MP4 + AAC Screen Recording** (`⇧⌘E`).
- **8 Languages + Full Arabic RTL** — Instant live UI switching across **English, العربية, Türkçe, 简体中文, Русский, Українська, Español, and Deutsch** directly from **Settings → Language** or **Device → Language** — no restart required.
- **100% Local & Private** — Zero accounts, zero cloud relays, zero telemetry. Everything stays directly between your Android device and your Mac.

<div align="center">
  <img src="docs/images/features-overview.png" alt="Glance Feature Overview" width="100%" />
</div>

---

## Download & Install (macOS 14+)

1. Open the **[Releases](https://github.com/hamdan1998/glance/releases/latest)** page and download **`Glance-v1.2.0-macOS-universal.dmg`** (works natively on both **Apple Silicon M1–M4** and **Intel Macs**).
2. Double-click the `.dmg` and drag **Glance** into your **Applications** folder.
3. Launch **Glance** from Applications or Spotlight.

<div align="center">
  <img src="docs/images/guide-4-macos-install.png" alt="macOS Installation and First-Launch Guide" width="100%" />
</div>

> [!NOTE]
> **First-Launch macOS Gatekeeper Notice**: Glance is an independent open-source app signed ad-hoc (not notarized with a paid Apple Developer certificate). The first time you open it, macOS may show *"Apple could not verify Glance"*. Click **Done**, then open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** — or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> ```
> Every release includes `SHA256SUMS.txt` so you can verify your download before launching.

---

## First-Time Android Setup (Under 2 Minutes)

Glance works with **any Android 11+ device** (Samsung Galaxy, Google Pixel, OnePlus, Xiaomi / Redmi / POCO, Nothing, Motorola, Sony, foldables, and tablets). You only need to enable Android's built-in debugging toggle once — no app installation on your phone required.

### Step 1 — Unlock Developer Options

<div align="center">
  <img src="docs/images/guide-1-dev-options.png" alt="Step 1: Unlock Android Developer Options" width="100%" />
</div>

| Brand | Exact Path to Tap 7 Times |
|---|---|
| **Samsung Galaxy (One UI)** | `Settings` → `About phone` → `Software information` → tap **`Build number`** 7× |
| **Google Pixel / Stock Android** | `Settings` → `About phone` → scroll down → tap **`Build number`** 7× |
| **Xiaomi / Redmi / POCO (HyperOS / MIUI)** | `Settings` → `About phone` → tap **`OS version`** (or `MIUI version`) 7× |
| **OnePlus / OPPO / Realme** | `Settings` → `About device` → `Version` → tap **`Version number`** 7× |
| **Nothing / Motorola / Sony** | `Settings` → `About phone` → tap **`Build number`** 7× |

---

### Step 2 — Enable USB Debugging & Connect via USB-C

<div align="center">
  <img src="docs/images/guide-2-usb-debugging.png" alt="Step 2: Enable USB Debugging and Connect" width="100%" />
</div>

1. Open **`Settings` → `Developer options`** (on Pixel/Stock Android: `Settings` → `System` → `Developer options`).
2. Turn ON **`USB debugging`** and tap **OK**.
   - **Xiaomi / Redmi / POCO users**: Also enable **`USB debugging (Security settings)`** directly below it so mouse clicks and keyboard typing are allowed.
3. Plug your Android device into your Mac with a **USB-C data cable** (charge-only cables won't connect).
4. On your phone, check **`Always allow from this computer`** and tap **Allow**.
5. Glance detects your phone automatically — click **Mirror Now** (or let USB auto-connect launch instantly!).

---

### Step 3 — Go Wireless Over Wi-Fi (Optional)

<div align="center">
  <img src="docs/images/guide-3-wireless-wifi.png" alt="Step 3: Wireless Wi-Fi Setup" width="100%" />
</div>

- **Fastest (1-Click USB → Wi-Fi)**: While plugged in via USB-C on the same Wi-Fi network as your Mac, click **Go Wi-Fi** (or the top-bar Wi-Fi icon). Glance enables high-speed Direct Wi-Fi TCP, saves your device's IP, and lets you unplug the cable.
- **Cable-Free Pairing (Android 11+, no cable needed)**:
  1. On your phone, go to **`Settings` → `Developer options` → `Wireless debugging`** and toggle it **ON**.
  2. Tap **`Wireless debugging`** → **`Pair device with pairing code`**.
  3. In Glance, press **`⇧⌘W`** (or click the **Wi-Fi icon**), switch to **Cable-Free Pairing**, enter the Pairing `IP:Port` + 6-digit code, and click **Pair Device**.
  4. Enter the main Wireless Debugging `IP:Port` (or click the auto-discovered mDNS entry) and click **Mirror**.

> Need brand-specific help or Wi-Fi tuning tips? See the full **[Setup & Troubleshooting Guide](docs/SETUP.md)**.

---

## Controls & Keyboard Shortcuts

- **Trackpad Two-Finger Scroll**: Axis-locked 1:1 capacitive swipes (prevents accidental sideways swipes on Instagram Reels and multi-video skips on TikTok).
- **Trackpad Pinch-to-Zoom**: Smooth dual-finger multi-touch zoom in photos, maps, and browsers.
- **Move Floating Window**: Press and hold anywhere in the empty area above the FPS & battery bar (or on the status pill itself) to drag freely in any direction.
- **Drag & Drop**: Drop any photo, video, PDF, or `.apk` directly onto the mirrored phone screen to transfer (with instant Android Gallery indexing) or install APKs.

| Shortcut | Action |
|---|---|
| `↑` / `↓` *(or `Page Up` / `Page Down`)* | Smooth vertical scroll in any Android app, feed, Reels, or TikTok (`⌥↑`/`⌥↓` for text cursor) |
| Right-Click / `Esc` | Android Back / Wake Screen |
| `⌘+` / `⌘-` / `⌘0` | Larger / Smaller / Reset to `2XL` size (`S / M / L / XL / 2XL / 3XL`) |
| `⌥⌘P` | Pin / Unpin Top Bar & Live FPS always visible |
| `⌘K` | Quick App Launcher (search & launch installed Android apps) |
| `⇧⌘T` | Live Offline Screen OCR (copies screen text or auto-extracts 6-digit 2FA/OTP code) |
| `⌥⌘V` | Type Mac Clipboard as keystrokes (works in apps that block Paste) |
| `⇧⌘M` | Mute / Unmute MacBook forwarded audio |
| `⇧⌘E` | Start / Stop zero-reencode MP4 + AAC recording (`~/Movies/Glance`) |
| `⇧⌘U` | Send files or install `.apk` on Android (`/sdcard/Download/Glance`) |
| `⇧⌘S` | Capture lossless PNG screenshot (copied to clipboard & saved to `~/Pictures/Glance`) |
| `⌥⌘O` | Turn physical Android display Off / On (auto-wakes instantly when you physically touch the phone!) |
| `⌘N` / `⇧⌘N` | Expand Notifications / Quick Settings |
| `⌘V` / `⌘C` / `⌘X` | Paste from Mac / Copy or Cut from Android |
| `⌘R` | Rotate display |
| `⇧⌘W` | Open Wireless Wi-Fi Setup |
| `⌘.` | Disconnect mirroring session |

---

## Troubleshooting Quick Reference

<details>
<summary><strong>My phone isn't detected when plugged into USB-C</strong></summary>

- Make sure you're using a **data-capable USB-C cable** (many charging cables lack data wires).
- Verify **`USB debugging`** is enabled in Android **Developer options**.
- Unlock your phone screen and tap **Allow** on the *"Allow USB debugging?"* dialog (if missed, tap **Revoke USB debugging authorizations** in Developer options and replug).
- On some phones, switch the USB notification mode from *Charging only* to **File Transfer (MTP)**.

</details>

<details>
<summary><strong>Mouse clicks or scrolling don't register on Xiaomi / Redmi / POCO</strong></summary>

Xiaomi's HyperOS / MIUI blocks simulated touch input by default. Open **Settings → Developer options** and enable **`USB debugging (Security settings)`** (directly below *USB debugging*), then reconnect.

</details>

<details>
<summary><strong>Wi-Fi feels slightly laggy compared to USB-C</strong></summary>

- Connect both your Mac and Android device to **5 GHz or 6 GHz Wi-Fi** (avoid 2.4 GHz).
- In **Settings → Video Pacing**, try **`Instant (0ms)`** for zero video buffering (applies live without reconnecting), or keep **`Responsive`** (default: `0 ms` while interacting, smooth pacing during videos).
- If Glance shows `Wi-Fi TLS` in the device badge, click the **⚡ Boost** icon in the top bar to upgrade to `Wi-Fi Fast` (Direct TCP, ~6× faster).

</details>

<details>
<summary><strong>No audio on MacBook, or audio plays on both devices</strong></summary>

- Audio forwarding requires **Android 11+**.
- Open **Settings → Audio Output** to choose **Mac Only** (mutes phone), **Both** (Mac + phone speakers), or **Phone**.
- Note: Some DRM-protected apps (such as Netflix or certain banking/call apps) restrict Android playback capture at the OS level.

</details>

For deeper guides and device-specific notes, read **[docs/SETUP.md](docs/SETUP.md)**.

---

## Build From Source

Requires **macOS 14+** and Swift 5.10+ (Xcode or Apple Command Line Tools).

```bash
# 1. Clone the repository
git clone https://github.com/hamdan1998/glance.git
cd glance

# 2. Fetch official Android Platform Tools (adb) into Resources/bin/
./scripts/fetch-tools.sh

# 3. Build self-contained signed Glance.app (Universal arm64 + x86_64)
./scripts/build-app.sh

# Optional: Build styled drag-to-Applications DMG + ZIP + SHA256SUMS.txt
./scripts/build-dmg.sh

# Run unit tests
swift test
```

---

## Architecture

- **`Sources/GlanceCore/`** — Pure Swift core framework: `scrcpy v5.1` binary wire protocol, POSIX `TCP_NODELAY` sockets, hardware `VTDecompressionSession` H.264/H.265 NV12 decoder, `CVDisplayLink`-locked zero-copy Metal NV12 + CAS renderer with adaptive `VideoFramePacer`, native CoreAudio `AudioToolbox` Opus/AAC/PCM player with PI drift resampling, axis-locked `TrackpadGestureEngine` + keyboard swipe synthesizer, passthrough `AVAssetWriter` MP4 recorder, offline Apple Vision OCR, `PhysicalTouchWakeMonitor`, `PhoneMirroringIndicator`, and zero-polling `USBHandoffMonitor`.
- **`android-indicator/`** — Tiny zero-APK Java helper (`glance-indicator.jar`, ~8 KB) providing the silent on-phone **Glance** status-bar indicator, 1-tap stop listener, and automatic self-cancellation on disconnect.
- **`Sources/GlanceApp/`** — Native macOS SwiftUI interface: frameless floating window, top-edge draggable window bar, Menu Bar companion, Live Settings, Device Tools, Quick Transfer, App Launcher, Wireless Setup, and About sheet.
- **`Tests/GlanceCoreTests/`** — 38 unit tests covering binary wire serialization, Annex-B/CoreMedia decoding, Metal shader compilation, trackpad/keyboard gesture physics, Opus decoding & ring-buffer resampling, OTP OCR extraction, frame pacer jitter/latency guarantees, physical touch-wake parsing, phone indicator shell safety, `adb track-devices` USB handoff state machine, window float rules, and 100% 8-language localization key & placeholder verification.

---

## License & Credits

Glance is released under the **[MIT License](LICENSE)**.

Glance stands on the shoulders of extraordinary open-source software — see **[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)** for full license texts:
- **[scrcpy](https://github.com/Genymobile/scrcpy)** by Genymobile (Apache License 2.0) — high-performance Android capture & control server.
- **[Android SDK Platform Tools (`adb`)](https://developer.android.com/tools/releases/platform-tools)** by Google LLC (Apache License 2.0).
