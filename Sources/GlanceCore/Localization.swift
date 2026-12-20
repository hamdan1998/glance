import Foundation
import SwiftUI

/// Supported in-app UI languages (English default; switches instantaneously with zero restart).
public enum AppLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english = "en"
    case arabic = "ar"
    case turkish = "tr"
    case chineseSimplified = "zh-Hans"
    case russian = "ru"
    case ukrainian = "uk"
    case spanish = "es"
    case german = "de"

    public var id: String { rawValue }

    /// Native display name shown in the Language picker so any speaker recognizes their language immediately.
    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .arabic: return "العربية"
        case .turkish: return "Türkçe"
        case .chineseSimplified: return "简体中文"
        case .russian: return "Русский"
        case .ukrainian: return "Українська"
        case .spanish: return "Español"
        case .german: return "Deutsch"
        }
    }

    public var isRTL: Bool {
        self == .arabic
    }

    public var layoutDirection: LayoutDirection {
        isRTL ? .rightToLeft : .leftToRight
    }
}

/// Zero-dependency, 100% unit-tested localization catalog supporting instant live switching
/// and positional `{0}`, `{1}` arguments (allowing natural word order in every language).
public enum L10n {
    /// Complete canonical list of all UI translation keys (verified by unit tests across all 8 languages).
    public static let allKeys: [String] = [
        // Brand & General
        "Your Android, natively on Mac",
        "Your Android, natively on Mac.",
        "Android Device",
        "Close",
        "Cancel",
        "Open",
        "Connect",
        "Mirror",
        "Mirror Now",
        "Go Wi-Fi",
        "Use",
        "Settings",
        "Minimize",
        "Disconnect",
        "Language",

        // Device States & Transport
        "Ready",
        "Tap 'Allow' on your Android device",
        "Offline — reconnect cable or Wi-Fi",
        "Connecting…",
        "Unavailable",
        "Wi-Fi Fast",
        "Wi-Fi TLS",

        // App Menu & Commands
        "About Glance",
        "About Glance…",
        "Quit Glance",
        "Device",
        "Wireless Wi-Fi Setup…",
        "Refresh Devices",
        "Larger Phone Size",
        "Smaller Phone Size",
        "Reset to 2XL Fit",
        "Unpin Top Bar (Auto-Hide)",
        "Pin Top Bar & FPS Visible",
        "Capture Screenshot",
        "Stop Screen Recording",
        "Record Screen + Audio (MP4)",
        "Send Files or APK to Device…",
        "Launch Android App…",
        "Copy Screen Text / 2FA Code (OCR)",
        "Type Mac Clipboard (Bypass Paste Lock)",
        "Unmute MacBook Audio",
        "Mute MacBook Audio",
        "Toggle Phone Screen Off",
        "Expand Notifications",
        "Expand Quick Settings",
        "Rotate Display",

        // Menu Bar
        "Stop Recording MP4",
        "Record Screen to MP4",
        "Copy Screen Text / 2FA (Live OCR)",
        "Send Files / APK to Device…",
        "Grab Latest Camera Photo",
        "Turn Phone Screen On",
        "Turn Phone Screen Off",
        "Switch to Wireless Wi-Fi",
        "Unpin from Top",
        "Pin Window on Top",
        "Detected Devices",
        "Saved Wi-Fi",
        "Plug in any Android device via USB-C or pair over Wi-Fi.",
        "Connecting to {0}…",
        "Disconnected",
        "No phone connected",
        "{0} device ready",
        "{0} devices ready",

        // Idle Device Hub & Stages
        "Close Window (Menu Bar stays active)",
        "Wireless Wi-Fi Setup (⇧⌘W)",
        "Refresh Devices (⇧⌘R)",
        "Missing Bundled Tools",
        "DETECTED DEVICES",
        "{0} online",
        "Waiting for Android device…",
        "Plug in any Android phone via USB-C or connect over Wi-Fi below.",
        "SAVED WI-FI DEVICES",
        "NEARBY WIRELESS DEBUGGING",
        "Android Wireless Debugging",
        "Connect or Pair Over Wi-Fi",
        "First time? Enable debugging on your Android phone",
        "Unlock Developer Options",
        "Settings → About phone → tap Build number (or OS version) 7 times.",
        "Enable USB / Wireless Debugging",
        "Settings → Developer options → turn on USB debugging or Wireless debugging.",
        "Trust this Mac",
        "Tap 'Allow' and check 'Always allow from this computer' on your phone.",
        "Cancel Connection",
        "Connection Interrupted",
        "Back to Devices",
        "Wi-Fi Setup",

        // Live Mirroring HUD & Tooltips
        "Press and hold to move window",
        "Disconnect Mirroring",
        "Cycle Phone Size (S / M / L / XL / 2XL / 3XL)",
        "Unmute MacBook Audio (⇧⌘M)",
        "Mute MacBook Audio (⇧⌘M)",
        "Stop Recording MP4 (⇧⌘E)",
        "Record Screen + Audio to MP4 (⇧⌘E)",
        "Send / Pull Files & Links (⇧⌘U)",
        "Device Tools — Live OCR, Dark Mode, Media & Controls",
        "Switch to Wireless Wi-Fi Mode",
        "Boost to High-Speed Direct Wi-Fi (6× faster than TLS)",
        "Turn Phone Screen On (⌥⌘O)",
        "Turn Phone Screen Off (⌥⌘O)",
        "Unpin Top Bar (Auto-Hide) (⌥⌘P)",
        "Pin Top Bar & FPS Always Visible (⌥⌘P)",
        "Float Window Above Other Apps",
        "More Actions",
        "Stream, Audio & Frame Settings",
        "Back (Right-Click / Esc)",
        "Home",
        "Recents",
        "Quick App Launcher (⌘K)",
        "Copy Text / 2FA Code from Screen (⇧⌘T)",
        "Capture Lossless Screenshot (⇧⌘S)",
        "Rotate Display (⌘R)",
        "Notifications (⌘N)",
        "Decode {0} · Drag to move",

        // Device Frame / Drop Overlay
        "Drop to Send to {0}",
        "Photos index in Gallery · APKs install directly",
        "Phone Display Off · Touch phone to wake",
        "Phone Display Off",
        "Volume Up",
        "Volume Down",
        "Side / Power Button",

        // Settings Popover & Presets
        "Mirror Settings",
        "Live Auto-Apply",
        "FRAME STYLE & SIZE",
        "Phone Size",
        "Full Display Height",
        "Edge-to-Edge",
        "LOW-LATENCY STREAM",
        "Codec",
        "Resolution",
        "Target FPS",
        "Bitrate",
        "Video Pacing",
        "MACBOOK AUDIO FORWARDING",
        "Audio Output",
        "Audio Codec",
        "Sync Buffer",
        "Pin top bar & FPS always visible",
        "Lock high refresh rate (120 Hz)",
        "Auto-connect on USB-C plug-in",
        "Auto-switch Wi-Fi to USB-C on plug-in",
        "Switching to USB-C…",
        "Switched to USB-C",
        "Keep phone awake while mirroring",
        "Turn phone screen off on connect",
        "Wake phone display on physical touch",
        "Lock & sleep phone on disconnect",
        "Two-way clipboard sync",
        "Float window above other apps",
        "Show touch feedback dot",
        "Show camera cutout",
        "Raw 0 ms buffer at all times (lowest possible latency)",
        "0 ms while interacting · smooth pacing for videos",
        "Extra Wi-Fi smoothing buffer for uninterrupted video",
        "Frameless",
        "Obsidian Titanium",
        "Natural Titanium",
        "Silverblue",
        "Whitesilver",
        "H.264 (Classic)",
        "H.265 (Crisp HD)",
        "Fast (1280p)",
        "Balanced (1600p)",
        "Crisp (1920p)",
        "Native Display",
        "Instant (0ms)",
        "Responsive",
        "Cinema",
        "Mac Only",
        "Both",
        "Phone",
        "Ultra-Low",
        "Balanced",
        "Smooth Wi-Fi",
        "Phone Indicator",
        "Wi-Fi",
        "Always",
        "Off",
        "Mirroring via Wi-Fi",
        "Mirroring via USB-C",
        "Tap to stop · {0}",
        "Mirroring stopped from phone",

        // Device Tools Popover
        "Device Tools",
        "SCREEN & CLIPBOARD INTELLIGENCE",
        "Copy Text from Screen (Live OCR)",
        "Extracts visible text & 2FA codes offline (⇧⌘T)",
        "Type Mac Clipboard on Phone",
        "Works in apps that block Paste (⌥⌘V)",
        "QUICK CONTROLS",
        "Notifications",
        "Quick Settings",
        "Collapse",
        "Android Dark Mode",
        "Show Touch Taps (Demos / Recording)",
        "MEDIA & HARDWARE KEYS",
        "Prev",
        "Play/Pause",
        "Next",
        "Vol −",
        "Vol +",
        "Mute",
        "Power",

        // Quick Transfer Popover
        "Quick Transfer",
        "SEND TO {0}",
        "Send Files or Install APK…",
        "Or drag & drop directly onto the phone",
        "Open Clipboard Link on Phone",
        "Launches copied URL directly on your phone",
        "PULL FROM {0}",
        "Grab Latest Camera Photo / Video",
        "Copies photo to clipboard & saves to Downloads",
        "Grab Latest Phone Screenshot",
        "Pulls newest phone screenshot to Mac",
        "Grab Latest Download",
        "Pulls newest file from phone's Download folder",
        "Transfers",
        "Recordings",

        // Quick App Launcher
        "Launch App",
        "Refresh Installed Apps",
        "Filter apps on {0}…",
        "Loading apps from device…",
        "No launchable apps found",
        "No apps matching \"{0}\"",

        // Wireless Setup Sheet
        "USB → Wi-Fi",
        "Cable-Free Pairing",
        "Wireless Wi-Fi Mirroring",
        "The fastest way to go wireless. Plug in your Android device once via USB-C on the same Wi-Fi network — Glance enables wireless mode, saves your device's IP, and lets you unplug the cable.",
        "USB-C connected ({0})",
        "Enabling Wireless Mode…",
        "Enable Wireless & Mirror Now",
        "No USB-C device detected",
        "Plug in your Android phone with a USB-C cable, or switch to the Cable-Free Pairing tab to pair directly over Wi-Fi.",
        "On your Android device (Android 11+), open Settings → Developer options → Wireless debugging (make sure both devices are on the same Wi-Fi).",
        "AUTO-DETECTED ON WI-FI",
        "Pairing Port",
        "Connect Port",
        "STEP 1 — PAIR ONCE (TAP 'PAIR DEVICE WITH PAIRING CODE')",
        "Pairing IP:Port (e.g. 192.168.1.42:37123)",
        "6-digit code",
        "Pairing…",
        "Pair Device",
        "STEP 2 — CONNECT & MIRROR (IP ADDRESS & PORT ON MAIN SCREEN)",
        "Connect IP:Port (e.g. 192.168.1.42:41327)",
        "Paired successfully! Now enter the main IP & Port in Step 2 (or click an auto-detected Connect Port above) to mirror.",

        // About Sheet
        "Version {0} ({1}) · {2}",
        "Opus Audio",
        "Offline OCR",
        "OPEN SOURCE & CREDITS",
        "Released under the MIT License",
        "Apache License 2.0 · High-speed Android capture & control protocol",
        "Apache License 2.0 · Google LLC",

        // Media Sources & Session Connecting Steps
        "Camera",
        "Screenshots",
        "Downloads",
        "Preparing {0}…",
        "Opening low-latency tunnel…",
        "Launching 120Hz hardware encoder…",
        "Establishing video & audio stream…",

        // Status & Toast Messages
        "Top bar & FPS pinned visible",
        "Top bar set to auto-hide",
        "ADB tools unavailable.",
        "Boosting Wi-Fi to High-Speed Direct mode…",
        "Initializing…",
        "Connecting over Wi-Fi ({0})…",
        "Applying stream settings…",
        "Boosted to High-Speed Direct Wi-Fi (6×)",
        "Size: {0}",
        "Connect your Android device with a USB-C cable first.",
        "Switching {0} to Wi-Fi mode…",
        "Connected over Wi-Fi — you can unplug USB-C",
        "Wireless ready at {0}",
        "Paired with Android device!",
        "Phone display off · touch phone to wake",
        "Phone display turned off",
        "Phone display turned on",
        "Phone display woke on touch",
        "Mac audio muted",
        "Mac audio unmuted",
        "No video frame ready yet",
        "Copied 2FA code: {0}",
        "Copied {0} line from screen",
        "Copied {0} lines from screen",
        "No readable text found on screen",
        "OCR failed: {0}",
        "Mac clipboard is empty",
        "Typed clipboard onto device",
        "Android Dark Mode enabled",
        "Android Light Mode enabled",
        "Touch taps visible on phone",
        "Touch taps hidden",
        "Could not load apps: {0}",
        "Opening {0}…",
        "Saved {0}",
        "Recording stopped",
        "Recording MP4 + Audio…",
        "Recording MP4…",
        "Send to Device",
        "Select photos, videos, documents, or APK files to send to your Android device.",
        "Connect an Android device first",
        "Installing {0}…",
        "Sending ({0}/{1}) {2}…",
        "Sending {0}…",
        "Installed APK on {0}",
        "Installed {0} APKs",
        "Sent {0} to {1}",
        "Sent {0} files to {1}",
        "Pulling latest from {0}…",
        "Pulled & copied {0}",
        "Copy an http/https link on Mac first",
        "Opened link on {0}",
        "Screenshot saved & copied",
        "Pasted to {0}",
        "Copied from {0}",
        "Mirroring ended: {0}"
    ]

    public static func table(for language: AppLanguage) -> [String: String] {
        switch language {
        case .english: return [:]
        case .arabic: return TranslationsAR.strings
        case .turkish: return TranslationsTR.strings
        case .chineseSimplified: return TranslationsZHHans.strings
        case .russian: return TranslationsRU.strings
        case .ukrainian: return TranslationsUK.strings
        case .spanish: return TranslationsES.strings
        case .german: return TranslationsDE.strings
        }
    }

    public static func t(_ key: String, _ language: AppLanguage) -> String {
        if language == .english { return key }
        return table(for: language)[key] ?? key
    }

    public static func fmt(_ key: String, _ language: AppLanguage, _ args: [String]) -> String {
        var result = t(key, language)
        for (index, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(index)}", with: arg)
        }
        return result
    }

    public static func missingKeys(for language: AppLanguage) -> [String] {
        guard language != .english else { return [] }
        let dict = table(for: language)
        return allKeys.filter { key in
            guard let val = dict[key], !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return true
            }
            return false
        }
    }
}
