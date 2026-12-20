# Glance — Complete Setup & Troubleshooting Guide

This guide covers every step to get **Glance** running smoothly on macOS 14+ with any Android phone or tablet (Samsung Galaxy, Google Pixel, OnePlus, Xiaomi/Redmi/POCO, Nothing, Motorola, Sony, and Android tablets).

---

## 1. Installing Glance on macOS

![macOS Install Guide](images/guide-4-macos-install.png)

1. Download **`Glance-v1.1.1-macOS-universal.dmg`** from the GitHub Releases page.
2. Open the `.dmg` file and drag **`Glance.app`** into **`Applications`**.
3. Eject the disk image and open **Glance** from Applications or Spotlight.

> **Tip — Instant Language Switching:** Glance supports 8 in-app languages (English, العربية with native RTL layout, Türkçe, 简体中文, Русский, Українська, Español, and Deutsch). Switch anytime with zero restart via **Settings → Language** or the **Device → Language** menu.

### Clearing the macOS First-Launch Gatekeeper Notice
Because Glance is an independent open-source app distributed outside the Mac App Store (without a paid Apple Developer ID notarization certificate), macOS flags downloaded `.app` bundles with `com.apple.quarantine` on first launch.

**Option A — System Settings (Recommended):**
1. Open **Glance** once. If macOS displays *"Apple could not verify Glance is free of malware"*, click **Done**.
2. Open **System Settings → Privacy & Security**.
3. Scroll down to the **Security** section and click **Open Anyway** next to Glance, then authenticate with Touch ID or your Mac password.

**Option B — One-Line Terminal Command:**
```bash
xattr -dr com.apple.quarantine /Applications/Glance.app
```

**Verify Your Download Checksum (Optional):**
```bash
shasum -a 256 -c SHA256SUMS.txt
```

---

## 2. Unlocking Developer Options by Android Brand

![Unlock Developer Options](images/guide-1-dev-options.png)

### Samsung Galaxy (One UI)
1. Open **Settings → About phone → Software information**.
2. Tap **Build number** 7 times and enter your lock screen PIN.
3. Go back to the main **Settings** list — **Developer options** now appears at the very bottom.

### Google Pixel & Stock Android (Motorola, Sony, Nokia, Nothing)
1. Open **Settings → About phone**.
2. Scroll to the bottom and tap **Build number** 7 times.
3. Find **Developer options** inside **Settings → System → Developer options**.

### Xiaomi, Redmi & POCO (HyperOS / MIUI)
1. Open **Settings → About phone**.
2. Tap **OS version** (HyperOS) or **MIUI version** 7 times.
3. Open **Settings → Additional settings → Developer options**.
4. **Important**: Turn on BOTH:
   - **`USB debugging`**
   - **`USB debugging (Security settings)`** *(required by Xiaomi to allow mouse & keyboard touch injection)*

### OnePlus, OPPO & Realme (OxygenOS / ColorOS)
1. Open **Settings → About device → Version**.
2. Tap **Version number** 7 times.
3. Open **Settings → System & updates (or Additional settings) → Developer options**.
4. Turn on **`USB debugging`** (and if available, **`Disable permission monitoring`** for seamless input injection).

---

## 3. Connecting Over USB-C (Lowest Latency — ~0 ms)

![Enable USB Debugging](images/guide-2-usb-debugging.png)

1. Turn on **USB debugging** inside **Developer options**.
2. Connect your phone to your Mac using a **data-capable USB-C cable**.
3. Unlock your phone screen. When the **"Allow USB debugging?"** dialog pops up:
   - Check **"Always allow from this computer"**
   - Tap **Allow**
4. Glance automatically detects the phone in the Device Hub. Click **Mirror Now** (and leave *"Auto-connect on USB-C plug-in"* enabled in Settings for instant plug-and-play!).

---

## 4. Connecting Wirelessly Over Wi-Fi

![Wireless Wi-Fi Setup](images/guide-3-wireless-wifi.png)

### Method A — 1-Click USB → Wi-Fi (Fastest & Easiest)
1. Make sure your Mac and Android device are on the **same Wi-Fi network** (5 GHz or 6 GHz strongly recommended).
2. Connect once via USB-C and click **Go Wi-Fi** (in the Device Hub or top toolbar).
3. Glance activates Direct TCP Wi-Fi (`5555`), remembers your phone's LAN IP, and starts mirroring wirelessly. You can unplug the cable immediately.
4. Next time, click **Connect** next to your Saved Wi-Fi Device in the Device Hub or Menu Bar.

### Method B — Cable-Free Wireless Pairing (Android 11+, No Cable Required)
1. On your phone, open **Settings → Developer options → Wireless debugging** and switch it **ON**.
2. Tap **Wireless debugging** to open its details page, then tap **Pair device with pairing code**.
3. Note the **IP address & Port** (e.g., `192.168.1.42:37123`) and **6-digit Wi-Fi pairing code**.
4. In Glance, open **Wireless Wi-Fi Setup (`⇧⌘W`)** → **Cable-Free Pairing** tab:
   - Under **Step 1**, enter the Pairing IP:Port & 6-digit code (or click the orange auto-detected Pairing Port) and click **Pair Device**.
   - Under **Step 2**, enter the main Wireless Debugging IP:Port (or click the green auto-detected Connect Port) and click **Mirror**.
5. Once connected over TLS, Glance can automatically upgrade your session to **Direct Wi-Fi Fast (6× higher throughput)** via the ⚡ icon.

---

## 5. Performance & Video Pacing Guide

Open **Settings** (slider icon in the top bar) — all visual, pacing, and audio volume settings apply **live without disconnecting**:

| Video Pacing Mode | Best For | Behavior |
|---|---|---|
| **Responsive** *(Default)* | Everyday use (taps, scrolling + videos) | `0 ms` buffer & instant GPU wake while touching/scrolling/typing; smoothly engages jitter smoothing when passively watching videos (`> 0.65 s` idle). |
| **Instant (0ms)** | Gaming, fast typing, raw minimum latency | Zero frame buffering at all times. Presents every decoded frame immediately. |
| **Cinema** | Watching Reels / YouTube on noisy Wi-Fi | Larger Wi-Fi jitter buffer so 30/60/120 fps videos play with zero dropped frames. |

### Wi-Fi Speed & Smoothness Tips
- **Use 5 GHz or 6 GHz Wi-Fi**: If your router combines 2.4 GHz and 5 GHz under one SSID ("band steering"), make sure your Mac and phone are on the 5 GHz band.
- **Bitrate & Resolution**: The default **H.265 · 1920p · 8 Mbps · 120 fps** with Wi-Fi CBR gives crisp Retina clarity without congesting home routers. On weaker Wi-Fi signals (`< -75 dBm`), try **1600p** or **6 Mbps** in Settings.
- **USB-C for Zero Latency**: When editing, gaming, or recording high-bitrate demos, plugging in USB-C delivers virtually instantaneous response (`< 15–20 ms` end-to-end).

---

## 6. Diagnostic Logging (For Bug Reports)

Glance writes **zero** log files by default for privacy. If you'd like to attach performance metrics to a GitHub bug report, launch Glance from Terminal with opt-in diagnostics enabled:

```bash
GLANCE_DIAGNOSTICS=1 open /Applications/Glance.app
```

Sanitized telemetry (FPS, decode time, bitrate, buffer timing — **never** serial numbers or IP addresses) will be written to `~/Library/Logs/Glance/session.log`.
