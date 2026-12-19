# Third-Party Notices

Glance bundles and interacts with the following open-source components. Their respective licenses apply to those components.

---

## 1. scrcpy (`scrcpy-server`)

- **Project**: https://github.com/Genymobile/scrcpy
- **Copyright**: Copyright (C) 2018 Genymobile, Copyright (C) 2018–2026 Romain Vimont
- **License**: Apache License, Version 2.0 (full text included in `Resources/bin/SCRCPY-LICENSE` and bundled inside `Glance.app/Contents/Resources/bin/SCRCPY-LICENSE`)
- **Usage**: Glance bundles the unmodified `scrcpy-server` binary to capture hardware-encoded video/audio streams and inject input events over ADB tunnels.

---

## 2. Android SDK Platform Tools (`adb`)

- **Project**: https://developer.android.com/tools/releases/platform-tools
- **Copyright**: Copyright (C) The Android Open Source Project / Google LLC
- **License**: Apache License, Version 2.0 (https://www.apache.org/licenses/LICENSE-2.0)
- **Usage**: Glance bundles the unmodified macOS Universal (`arm64` + `x86_64`) `adb` binary inside `Glance.app/Contents/Resources/bin/adb` to discover devices, manage USB/wireless connections, forward local sockets, and transfer files without requiring users to install external command-line tools.
