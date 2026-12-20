# Changelog

All notable changes to **Glance** will be documented in this file.

## [1.2.1] - 2026-12-20

### Fixed
- **Width-Adaptive Hover Bars on Small & Medium (`S` / `M`) Windows**:
  - Added a 3-tier responsive layout (`MirrorTopBarLayoutTier`: `.compact`, `.medium`, `.full`) for `floatingTopBar` and `floatingBottomNavPill` with strict `GeometryReader` bounds locking so hovering the top bar on narrow portrait windows never shifts, widens, or clips the right side of the panel or mirrored phone display.
  - On narrow widths, essential controls (Traffic Lights, live FPS, Screen Off, Pin, and Settings) always stay 100% visible while secondary actions fold cleanly into a localized **`···` (`More Actions`)** popover across all 8 languages.
  - Relaxed `window.minSize` on narrow scales so `S` portrait windows keep their exact target aspect ratio without horizontal clipping.
- **Non-Overlapping Top Bar Strictly Above the Phone on `2XL` & `3XL`**:
  - Moved the `2XL` and `3XL` floating top bar into a dedicated header strip strictly **above** `DeviceFrameView` in both auto-hide and pinned modes so it never overlays the phone's top status bar, battery indicator, or Android notification pull-down zone.
  - Tightened top hover activation across all sizes (`S`–`3XL`) to strictly above the phone display (`pt.y <= topDragZoneHeight + topChromeStripHeight`), eliminating accidental hover triggers while pulling down Android notifications.
  - Reserved the top header strip height consistently in `applyOptimalFrame` so toggling **Pin Top Bar** (`⌥⌘P`) keeps the window rock-steady with zero vertical jump.
- **Automated Test Coverage**: Expanded unit test suite to 39 tests including width-tier regression coverage (`MirrorTopBarLayoutTier`) and full 8-language localization parity for the new **More Actions** overflow menu.

## [1.2.0] - 2026-12-20

### Added
- **On-Phone Mirroring Indicator with 1-Tap Stop (`Settings → Phone Indicator`)**:
  - Displays a single, silent, native Android status-bar icon (custom monochrome phone+Mac Glance emblem) and notification labeled **Glance** with a live elapsed chronometer — with **zero Android APK installation** required (powered by a tiny 8 KB ephemeral `app_process` helper with open-source MIT code in `android-indicator/`).
  - **1-Tap Stop from Your Phone**: Tapping the notification on your Android phone immediately collapses the shade, dismisses the notification, and cleanly disconnects mirroring on your Mac at 0% idle CPU via `NotificationListenerService.registerAsSystemService` (`REASON_CLICK`), showing a *"Mirroring stopped from phone"* toast. Tapping *"Clear all"* silently preserves the reminder while mirroring stays active, and swiping it away won't accidentally interrupt mirroring.
  - **Bulletproof Auto-Cleanup**: Immediately dismisses the notification when Glance disconnects — and self-cancels directly on the phone even if Wi-Fi drops, your Mac sleeps, or Glance quits (`trap '' HUP` + stdin EOF).
  - **Live Mode Picker**: Switch live between **Wi-Fi** *(default)*, **Always** *(Wi-Fi + USB-C)*, or **Off** in **Settings → Phone Indicator**, fully localized across all 8 languages.
- **Automatic Wi-Fi → USB-C Handoff (`Settings → Auto-switch Wi-Fi to USB-C on plug-in`)**:
  - Event-driven USB-C hot-plug monitor via local `adb track-devices -l` (`127.0.0.1:5037`, 0% idle CPU, zero Wi-Fi polling) matching your active device by exact hardware serial (`ro.serialno`).
  - Plugging your phone into your MacBook while mirroring over Wi-Fi automatically switches the session to zero-latency USB-C (and clears the Wi-Fi phone indicator), while capturing a baseline on connect so 1-click **Go Wi-Fi** never bounces back to USB-C.
  - Unplugging the USB-C cable later turns mirroring off cleanly as usual with no unexpected fallback to Wi-Fi.

### Fixed
- **Device Hub No Longer Stays Floating After Disconnect**: Always-on-top pinning (`Float window above other apps`) now applies strictly while actively mirroring (`isMirroring && alwaysOnTop`). Disconnecting immediately restores the Glance Device Hub to normal macOS window layering (`layer = 0`, `[.fullScreenNone]`) while remembering your pin preference for your next mirroring session.
- **Automated Test Coverage**: Expanded unit test suite to 38 tests covering Base64 shell-safe notification commands, remote stop markers, `adb track-devices -l` chunked frame decoding, Wi-Fi → USB-C handoff baseline/matching state machine, active-mirroring-only window floating, and 100% 8-language localization key & placeholder parity.

## [1.1.2] - 2026-12-20

### Fixed
- **Window Pinning (`Float window above other apps`) in `3XL` Mode**: Fixed a bug where selecting the `3XL` size preset forced `NSWindow.Level.floating` even when **Float window above other apps** was turned off, causing Glance to stay permanently on top of other apps regardless of the pin toggle.
- **Full-Screen Compatibility When Pinned**: When you explicitly enable **Float window above other apps**, Glance now adds `.fullScreenAuxiliary` and `.canJoinAllSpaces` so it stays reliably above full-screen apps (such as Adobe Premiere Pro), and immediately returns to standard `.normal` window layering (`layer = 0`) across all sizes (`S–3XL`) when unpinned.

## [1.1.1] - 2026-12-20

### Fixed
- **Reliable Physical Touch Wake Over Wi-Fi & Long Idle Sessions**: Hardened `PhysicalTouchWakeMonitor` with an automatic restart supervisor (bounded exponential backoff + automatic node cache invalidation on fast exit), multi-attempt touchscreen discovery retries on busy Wi-Fi startups, and a chunk-safe TCP line buffer (`PhysicalTouchLineSplitter`) so split packets never drop a touch event.
- **Broader Screen-Off Gesture & Display Wake Coverage**: Added detection for Samsung One UI low-power screen-off touch gestures (`KEY_BLACK_UI_GESTURE` / `02be DOWN`), `BTN_TOOL_FINGER DOWN`, and active `ABS_MT_TRACKING_ID` touches, and paired `setDisplayPower(on: true)` with `KEYCODE_WAKEUP` + a 120 ms OLED display-on confirmation so the screen always lights up immediately when you touch your phone.

## [1.1.0] - 2026-12-19

### Added
- **Full 8-Language In-App UI Localization**: Instant, zero-restart UI localization supporting **English** (default), **العربية** (Arabic), **Türkçe** (Turkish), **简体中文** (Simplified Chinese), **Русский** (Russian), **Українська** (Ukrainian), **Español** (Spanish), and **Deutsch** (German) — switchable live in **Settings → Language** and the **Device → Language** menu.
- **Native Arabic Right-to-Left (`RTL`) Layout Mirroring**: Full RTL layout mirroring across UI panels, popovers, sheets, and the menu bar while preserving exact LTR touch coordinates and numeric HUD telemetry.
- **Translated GitHub Documentation (`docs/i18n/`)**: Added 7 localized GitHub READMEs in `docs/i18n/` with a top-of-page language switcher bar.
- **Automated Localization Unit Tests**: Added unit tests verifying 100% key coverage, zero missing translations, exact positional placeholder (`{0}`, `{1}`, `{2}`) parity across all 8 languages, Arabic RTL layout direction, and backwards-compatible language settings persistence.

## [1.0.1] — Auto-Wake Phone Screen on Physical Touch

### New & Fixed
- **Automatic Phone Screen Wake on Physical Touch**: When you turn off your phone's display from Glance (`⌥⌘O` or *Turn phone screen off on connect*), Glance now monitors your Android device's hardware touchscreen at 0% idle CPU and **automatically turns your phone screen back ON** the moment your finger (or stylus/S-Pen) physically touches the phone — while clicks from your MacBook keep the display dark. Enabled by default with a toggle in **Settings → Wake phone display on physical touch**.
- **Backwards-Compatible Settings Migration**: Safely preserves existing user preferences when upgrading between Glance versions.

## [1.0.0] — Initial Public Release

### Highlights
- **Universal macOS App (Apple Silicon & Intel, macOS 14+)** — Native SwiftUI & Metal app with zero external dependencies (`adb` and `scrcpy-server` bundled inside `Glance.app`).
- **120 Hz Zero-Copy Metal NV12 Renderer** — Direct `VTDecompressionSession` hardware decoding into a double-buffered `CVDisplayLink`-synced Metal layer with 5-tap GPU Contrast-Adaptive Sharpening (CAS).
- **Ultra-Low-Latency Input & Pacing** — Zero-lookahead hardware encoder tuning (`latency=1, max-bframes=0, low-latency=1, complexity=0`), `0 ms` interactive frame presentation in **Responsive** mode, live-switchable **Responsive / Instant (0ms) / Cinema** pacing, uncoalesced mouse drags, axis-locked trackpad swipes, pinch-to-zoom, and universal **`↑` / `↓`** keyboard app scrolling.
- **Native MacBook Opus Audio Forwarding** — 48 kHz stereo Opus/AAC/PCM CoreAudio decoding with adaptive jitter control, smooth fractional resampling, and **Mac Only / Both / Phone** routing.
- **Frameless Edge-to-Edge Design** — Frameless default across 6 size presets (`S` to `3XL`), optional metallic frames, pinnable top bar & live FPS (`⌥⌘P`), and full top-edge drag handle.
- **Built-In Productivity Tools** — Offline Apple Vision Live OCR & 6-digit 2FA/OTP auto-copy (`⇧⌘T`), Type Mac Clipboard (`⌥⌘V`), Quick App Launcher (`⌘K`), Phone Screen Off (`⌥⌘O`), Drag-and-Drop File & `.apk` Transfer (`⇧⌘U`), 1-Click Pull Latest Camera Photo/Screenshot/Download, Zero-Reencode MP4 + AAC Screen Recording (`⇧⌘E`), and Menu Bar companion.
- **USB-C & Cable-Free Wi-Fi** — Automatic USB-C detection, 1-click USB → Direct Wi-Fi handoff, Android 11+ Wireless Debugging mDNS pairing, and automatic 6× Direct TCP speed boost.
