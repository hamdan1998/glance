# Changelog

All notable changes to **Glance** will be documented in this file.

## [1.0.0] — Initial Public Release

### Highlights
- **Universal macOS App (Apple Silicon & Intel, macOS 14+)** — Native SwiftUI & Metal app with zero external dependencies (`adb` and `scrcpy-server` bundled inside `Glance.app`).
- **120 Hz Zero-Copy Metal NV12 Renderer** — Direct `VTDecompressionSession` hardware decoding into a double-buffered `CVDisplayLink`-synced Metal layer with 5-tap GPU Contrast-Adaptive Sharpening (CAS).
- **Ultra-Low-Latency Input & Pacing** — Zero-lookahead hardware encoder tuning (`latency=1, max-bframes=0, low-latency=1, complexity=0`), `0 ms` interactive frame presentation in **Responsive** mode, live-switchable **Responsive / Instant (0ms) / Cinema** pacing, uncoalesced mouse drags, axis-locked trackpad swipes, pinch-to-zoom, and universal **`↑` / `↓`** keyboard app scrolling.
- **Native MacBook Opus Audio Forwarding** — 48 kHz stereo Opus/AAC/PCM CoreAudio decoding with adaptive jitter control, smooth fractional resampling, and **Mac Only / Both / Phone** routing.
- **Frameless Edge-to-Edge Design** — Frameless default across 6 size presets (`S` to `3XL`), optional metallic frames, pinnable top bar & live FPS (`⌥⌘P`), and full top-edge drag handle.
- **Built-In Productivity Tools** — Offline Apple Vision Live OCR & 6-digit 2FA/OTP auto-copy (`⇧⌘T`), Type Mac Clipboard (`⌥⌘V`), Quick App Launcher (`⌘K`), Phone Screen Off (`⌥⌘O`), Drag-and-Drop File & `.apk` Transfer (`⇧⌘U`), 1-Click Pull Latest Camera Photo/Screenshot/Download, Zero-Reencode MP4 + AAC Screen Recording (`⇧⌘E`), and Menu Bar companion.
- **USB-C & Cable-Free Wi-Fi** — Automatic USB-C detection, 1-click USB → Direct Wi-Fi handoff, Android 11+ Wireless Debugging mDNS pairing, and automatic 6× Direct TCP speed boost.
