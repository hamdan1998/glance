import Foundation
import SwiftUI

public enum ConnectionTransport: String, Codable, Hashable, Sendable {
    case usb
    case wifi

    public var label: String {
        switch self {
        case .usb: return "USB-C"
        case .wifi: return "Wi-Fi"
        }
    }

    public var symbolName: String {
        switch self {
        case .usb: return "cable.connector"
        case .wifi: return "wifi"
        }
    }
}

public enum ADBDeviceState: String, Codable, Hashable, Sendable {
    case device
    case unauthorized
    case offline
    case connecting
    case unknown

    public var isReady: Bool {
        self == .device
    }

    public var statusText: String {
        switch self {
        case .device: return "Ready"
        case .unauthorized: return "Tap 'Allow' on your Android device"
        case .offline: return "Offline — reconnect cable or Wi-Fi"
        case .connecting: return "Connecting…"
        case .unknown: return "Unavailable"
        }
    }
}

public struct AndroidDevice: Identifiable, Hashable, Sendable {
    public var id: String { serial }
    public let serial: String
    public let state: ADBDeviceState
    public let transport: ConnectionTransport
    public let modelCode: String?
    public let productCode: String?
    public let deviceCode: String?
    public let transportId: String?
    public let marketName: String?

    public init(
        serial: String,
        state: ADBDeviceState,
        transport: ConnectionTransport,
        modelCode: String? = nil,
        productCode: String? = nil,
        deviceCode: String? = nil,
        transportId: String? = nil,
        marketName: String? = nil
    ) {
        self.serial = serial
        self.state = state
        self.transport = transport
        self.modelCode = modelCode
        self.productCode = productCode
        self.deviceCode = deviceCode
        self.transportId = transportId
        self.marketName = marketName
    }

    public var displayName: String {
        if let marketName, !marketName.isEmpty {
            return marketName
        }
        if let modelCode {
            return AndroidDevice.friendlyModelName(for: modelCode)
        }
        return serial
    }

    public var isS25Ultra: Bool {
        let code = (modelCode ?? "").uppercased().replacingOccurrences(of: "_", with: "-")
        let name = displayName.lowercased()
        return code.hasPrefix("SM-S938") || name.contains("s25 ultra")
    }

    public var isMDNSWireless: Bool {
        serial.contains("_adb-tls-connect") || serial.hasSuffix("._tcp")
    }

    public var transportDetailLabel: String {
        switch transport {
        case .usb: return "USB-C"
        case .wifi: return isMDNSWireless ? "Wi-Fi TLS" : "Wi-Fi Fast"
        }
    }

    public static func friendlyModelName(for rawModel: String) -> String {
        let normalized = rawModel
            .replacingOccurrences(of: "_", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = normalized.uppercased()

        if upper.hasPrefix("SM-S938") { return "Galaxy S25 Ultra" }
        if upper.hasPrefix("SM-S936") { return "Galaxy S25+" }
        if upper.hasPrefix("SM-S931") { return "Galaxy S25" }
        if upper.hasPrefix("SM-S937") { return "Galaxy S25 Edge" }
        if upper.hasPrefix("SM-S928") { return "Galaxy S24 Ultra" }
        if upper.hasPrefix("SM-S926") { return "Galaxy S24+" }
        if upper.hasPrefix("SM-S921") { return "Galaxy S24" }
        if upper.hasPrefix("SM-S918") { return "Galaxy S23 Ultra" }
        if upper.hasPrefix("SM-F956") { return "Galaxy Z Fold6" }
        if upper.hasPrefix("SM-F966") { return "Galaxy Z Fold7" }
        if upper.hasPrefix("SM-F741") { return "Galaxy Z Flip6" }
        if upper.hasPrefix("SM-F766") { return "Galaxy Z Flip7" }
        if upper.hasPrefix("SM-X92") || upper.hasPrefix("SM-X91") { return "Galaxy Tab Ultra" }
        if upper.hasPrefix("PIXEL") { return normalized.replacingOccurrences(of: "-", with: " ") }
        if upper.hasPrefix("CPH265") || upper.hasPrefix("PJZ110") { return "OnePlus 13" }
        if upper.hasPrefix("CPH258") || upper.hasPrefix("PJD110") { return "OnePlus 12" }
        if upper.hasPrefix("A065") { return "Nothing Phone (2)" }
        if upper.hasPrefix("A142") { return "Nothing Phone (2a)" }

        return normalized.replacingOccurrences(of: "-", with: " ")
    }
}

public struct MDNSADBService: Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case connect = "_adb-tls-connect._tcp"
        case pairing = "_adb-tls-pairing._tcp"
        case legacy = "_adb._tcp"
        case other
    }

    public var id: String { "\(name)-\(host):\(port)" }
    public let name: String
    public let serviceType: String
    public let host: String
    public let port: Int
    public let kind: Kind

    public var address: String { "\(host):\(port)" }

    public init(name: String, serviceType: String, host: String, port: Int) {
        self.name = name
        self.serviceType = serviceType
        self.host = host
        self.port = port
        if serviceType.contains("_adb-tls-connect") {
            self.kind = .connect
        } else if serviceType.contains("_adb-tls-pairing") {
            self.kind = .pairing
        } else if serviceType.contains("_adb._tcp") {
            self.kind = .legacy
        } else {
            self.kind = .other
        }
    }
}

public struct SavedWiFiDevice: Identifiable, Codable, Hashable, Sendable {
    public var id: String { address }
    public let address: String
    public let host: String
    public let port: Int
    public var displayName: String
    public var lastConnected: Date

    public init(host: String, port: Int, displayName: String, lastConnected: Date = Date()) {
        self.host = host
        self.port = port
        self.address = "\(host):\(port)"
        self.displayName = displayName
        self.lastConnected = lastConnected
    }
}

public enum TitaniumFinish: String, CaseIterable, Codable, Identifiable, Sendable {
    case frameless = "Frameless"
    case titaniumBlack = "Obsidian Titanium"
    case titaniumGray = "Natural Titanium"
    case titaniumSilverblue = "Silverblue"
    case titaniumWhitesilver = "Whitesilver"

    public var id: String { rawValue }

    public var outerColors: [Color] {
        switch self {
        case .frameless:
            return [Color.clear]
        case .titaniumBlack:
            return [Color(red: 0.24, green: 0.25, blue: 0.28), Color(red: 0.10, green: 0.11, blue: 0.13), Color(red: 0.19, green: 0.20, blue: 0.23)]
        case .titaniumGray:
            return [Color(red: 0.56, green: 0.54, blue: 0.51), Color(red: 0.34, green: 0.33, blue: 0.31), Color(red: 0.48, green: 0.46, blue: 0.44)]
        case .titaniumSilverblue:
            return [Color(red: 0.62, green: 0.68, blue: 0.76), Color(red: 0.38, green: 0.43, blue: 0.50), Color(red: 0.52, green: 0.58, blue: 0.66)]
        case .titaniumWhitesilver:
            return [Color(red: 0.88, green: 0.89, blue: 0.91), Color(red: 0.68, green: 0.70, blue: 0.73), Color(red: 0.80, green: 0.82, blue: 0.84)]
        }
    }

    public var swatchColor: Color {
        switch self {
        case .frameless: return Color.white.opacity(0.18)
        case .titaniumBlack: return Color(red: 0.16, green: 0.17, blue: 0.19)
        case .titaniumGray: return Color(red: 0.46, green: 0.45, blue: 0.42)
        case .titaniumSilverblue: return Color(red: 0.52, green: 0.59, blue: 0.67)
        case .titaniumWhitesilver: return Color(red: 0.84, green: 0.85, blue: 0.87)
        }
    }

    public var buttonColor: Color {
        switch self {
        case .frameless: return Color.clear
        case .titaniumBlack: return Color(red: 0.26, green: 0.27, blue: 0.30)
        case .titaniumGray: return Color(red: 0.56, green: 0.54, blue: 0.51)
        case .titaniumSilverblue: return Color(red: 0.62, green: 0.68, blue: 0.76)
        case .titaniumWhitesilver: return Color(red: 0.88, green: 0.89, blue: 0.91)
        }
    }
}

public enum VideoCodecChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case h264 = "h264"
    case h265 = "h265"

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .h264: return "H.264 (Classic)"
        case .h265: return "H.265 (Crisp HD)"
        }
    }
}

public enum ResolutionPreset: Int, CaseIterable, Codable, Identifiable, Sendable {
    case fastWiFi = 1280
    case balanced = 1600
    case crisp = 1920
    case nativeUltra = 0

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .fastWiFi: return "Fast (1280p)"
        case .balanced: return "Balanced (1600p)"
        case .crisp: return "Crisp (1920p)"
        case .nativeUltra: return "Native Display"
        }
    }
}

public enum FrameRatePreset: Int, CaseIterable, Codable, Identifiable, Sendable {
    case fps60 = 60
    case fps90 = 90
    case fps120 = 120

    public var id: Int { rawValue }
    public var label: String { "\(rawValue) Hz" }
}

public enum BitRatePreset: Int, CaseIterable, Codable, Identifiable, Sendable {
    case mbps4 = 4
    case mbps8 = 8
    case mbps12 = 12
    case mbps16 = 16

    public var id: Int { rawValue }
    public var bitsPerSecond: Int { rawValue * 1_000_000 }
    public var label: String { "\(rawValue)M" }
}

public enum WindowScalePreset: Double, CaseIterable, Codable, Identifiable, Sendable {
    case compact = 0.60
    case medium = 0.72
    case large = 0.82
    case extraLarge = 0.91
    case doubleXL = 0.99
    case tripleXL = 1.08

    public var id: Double { rawValue }
    public var label: String {
        switch self {
        case .compact: return "S"
        case .medium: return "M"
        case .large: return "L"
        case .extraLarge: return "XL"
        case .doubleXL: return "2XL"
        case .tripleXL: return "3XL"
        }
    }

    /// 2XL and 3XL remove the bottom chrome strip so the mirrored screen fills virtually 100% of
    /// your MacBook height while keeping the floating top bar strictly above the phone frame.
    public var isEdgeToEdge: Bool {
        self == .doubleXL || self == .tripleXL
    }

    /// 3XL spans the full physical display height from the macOS Menu Bar to the bottom edge.
    public var usesFullDisplayHeight: Bool {
        self == .tripleXL
    }

    public func nextLarger() -> WindowScalePreset {
        switch self {
        case .compact: return .medium
        case .medium: return .large
        case .large: return .extraLarge
        case .extraLarge: return .doubleXL
        case .doubleXL: return .tripleXL
        case .tripleXL: return .tripleXL
        }
    }

    public func nextSmaller() -> WindowScalePreset {
        switch self {
        case .compact: return .compact
        case .medium: return .compact
        case .large: return .medium
        case .extraLarge: return .large
        case .doubleXL: return .extraLarge
        case .tripleXL: return .doubleXL
        }
    }

    public func cycled() -> WindowScalePreset {
        switch self {
        case .compact: return .medium
        case .medium: return .large
        case .large: return .extraLarge
        case .extraLarge: return .doubleXL
        case .doubleXL: return .tripleXL
        case .tripleXL: return .large
        }
    }
}

public enum AudioRoutingMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case macOnly = "MacBook Only"
    case both = "Mac & Phone"
    case phoneOnly = "Phone Only"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .macOnly: return "Mac Only"
        case .both: return "Both"
        case .phoneOnly: return "Phone"
        }
    }

    public var forwardsToMac: Bool {
        self != .phoneOnly
    }

    public var keepOnPhone: Bool {
        self == .both
    }
}

public struct BatteryStatus: Equatable, Sendable {
    public let level: Int        // 0...100
    public let isCharging: Bool

    public init(level: Int, isCharging: Bool) {
        self.level = max(0, min(100, level))
        self.isCharging = isCharging
    }

    public var symbolName: String {
        if isCharging { return "battery.100.bolt" }
        switch level {
        case 88...100: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 15..<38: return "battery.25"
        default: return "battery.0"
        }
    }
}

public enum AudioCodecChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case opus = "opus"
    case aac = "aac"
    case raw = "raw"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .opus: return "Opus (Low-Latency)"
        case .aac: return "AAC (128k)"
        case .raw: return "Raw PCM (USB)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .opus: return "Opus"
        case .aac: return "AAC"
        case .raw: return "Raw"
        }
    }
}

public enum AudioLatencyPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case ultraLow = "Ultra-Low"
    case balanced = "Balanced"
    case smooth = "Smooth Wi-Fi"

    public var id: String { rawValue }

    public var baseTargetMs: Int {
        switch self {
        case .ultraLow: return 26
        case .balanced: return 45
        case .smooth: return 85
        }
    }

    public var maxAdaptiveTargetMs: Int {
        switch self {
        case .ultraLow: return 85
        case .balanced: return 155
        case .smooth: return 220
        }
    }
}

public struct AndroidInstalledApp: Identifiable, Hashable, Sendable {
    public var id: String { packageName }
    public let name: String
    public let packageName: String
    public let isSystem: Bool

    public init(name: String, packageName: String, isSystem: Bool) {
        self.name = name
        self.packageName = packageName
        self.isSystem = isSystem
    }
}

public enum VideoPacingMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case direct = "Instant (0ms)"
    case balanced = "Responsive"
    case silky = "Cinema"

    public var id: String { rawValue }
}

/// Controls when Glance displays a silent, ongoing status-bar icon & notification on the Android device
/// so you always know at a glance that your phone screen is still being mirrored to your Mac.
public enum PhoneMirroringIndicatorMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case wifiOnly = "Wi-Fi Only"
    case always = "Always"
    case off = "Off"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .wifiOnly: return "Wi-Fi"
        case .always: return "Always"
        case .off: return "Off"
        }
    }

    public func shouldShow(for transport: ConnectionTransport) -> Bool {
        switch self {
        case .wifiOnly: return transport == .wifi
        case .always: return true
        case .off: return false
        }
    }
}

public struct MirrorSettings: Codable, Equatable, Sendable {
    public var codec: VideoCodecChoice = .h265
    public var resolution: ResolutionPreset = .crisp
    public var frameRate: FrameRatePreset = .fps120
    public var bitRate: BitRatePreset = .mbps8
    public var videoPacingMode: VideoPacingMode = .balanced
    public var audioMode: AudioRoutingMode = .macOnly
    public var audioCodec: AudioCodecChoice = .opus
    public var audioLatency: AudioLatencyPreset = .balanced
    public var audioVolume: Double = 1.0
    public var windowScale: WindowScalePreset = .doubleXL
    public var titaniumFinish: TitaniumFinish = .frameless
    public var language: AppLanguage = .english
    public var phoneIndicatorMode: PhoneMirroringIndicatorMode = .wifiOnly
    public var pinTopBar: Bool = false
    public var stayAwake: Bool = true
    public var lockPhone120Hz: Bool = true
    public var powerOffOnClose: Bool = false
    public var clipboardAutosync: Bool = true
    public var autoConnectUSB: Bool = false
    public var autoSwitchWiFiToUSB: Bool = true
    public var alwaysOnTop: Bool = false
    public var turnScreenOffOnStart: Bool = false
    public var wakeScreenOnPhysicalTouch: Bool = true
    public var showTouchIndicator: Bool = false
    public var showCameraCutout: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        codec = try c.decodeIfPresent(VideoCodecChoice.self, forKey: .codec) ?? .h265
        resolution = try c.decodeIfPresent(ResolutionPreset.self, forKey: .resolution) ?? .crisp
        frameRate = try c.decodeIfPresent(FrameRatePreset.self, forKey: .frameRate) ?? .fps120
        bitRate = try c.decodeIfPresent(BitRatePreset.self, forKey: .bitRate) ?? .mbps8
        videoPacingMode = try c.decodeIfPresent(VideoPacingMode.self, forKey: .videoPacingMode) ?? .balanced
        audioMode = try c.decodeIfPresent(AudioRoutingMode.self, forKey: .audioMode) ?? .macOnly
        audioCodec = try c.decodeIfPresent(AudioCodecChoice.self, forKey: .audioCodec) ?? .opus
        audioLatency = try c.decodeIfPresent(AudioLatencyPreset.self, forKey: .audioLatency) ?? .balanced
        audioVolume = try c.decodeIfPresent(Double.self, forKey: .audioVolume) ?? 1.0
        windowScale = try c.decodeIfPresent(WindowScalePreset.self, forKey: .windowScale) ?? .doubleXL
        titaniumFinish = try c.decodeIfPresent(TitaniumFinish.self, forKey: .titaniumFinish) ?? .frameless
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .english
        phoneIndicatorMode = try c.decodeIfPresent(PhoneMirroringIndicatorMode.self, forKey: .phoneIndicatorMode) ?? .wifiOnly
        pinTopBar = try c.decodeIfPresent(Bool.self, forKey: .pinTopBar) ?? false
        stayAwake = try c.decodeIfPresent(Bool.self, forKey: .stayAwake) ?? true
        lockPhone120Hz = try c.decodeIfPresent(Bool.self, forKey: .lockPhone120Hz) ?? true
        powerOffOnClose = try c.decodeIfPresent(Bool.self, forKey: .powerOffOnClose) ?? false
        clipboardAutosync = try c.decodeIfPresent(Bool.self, forKey: .clipboardAutosync) ?? true
        autoConnectUSB = try c.decodeIfPresent(Bool.self, forKey: .autoConnectUSB) ?? false
        autoSwitchWiFiToUSB = try c.decodeIfPresent(Bool.self, forKey: .autoSwitchWiFiToUSB) ?? true
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? false
        turnScreenOffOnStart = try c.decodeIfPresent(Bool.self, forKey: .turnScreenOffOnStart) ?? false
        wakeScreenOnPhysicalTouch = try c.decodeIfPresent(Bool.self, forKey: .wakeScreenOnPhysicalTouch) ?? true
        showTouchIndicator = try c.decodeIfPresent(Bool.self, forKey: .showTouchIndicator) ?? false
        showCameraCutout = try c.decodeIfPresent(Bool.self, forKey: .showCameraCutout) ?? false
    }

    /// Whether the Glance window should float above other applications right now.
    /// Floating strictly requires BOTH an active mirroring session and explicit pinning (`alwaysOnTop`).
    /// When disconnected, idle, connecting, or on error, the Device Hub always behaves as a normal window.
    public func shouldFloatWindow(isMirroring: Bool) -> Bool {
        isMirroring && alwaysOnTop
    }

    /// Stream-affecting configuration tuple used to auto-apply live stream changes cleanly.
    public var streamSignature: String {
        "\(codec.rawValue)-\(resolution.rawValue)-\(frameRate.rawValue)-\(bitRate.rawValue)-\(audioMode.rawValue)-\(audioCodec.rawValue)-\(audioLatency.rawValue)-\(stayAwake)-\(lockPhone120Hz)-\(powerOffOnClose)-\(clipboardAutosync)"
    }
}

public enum MirrorConnectionState: Equatable, Sendable {
    case idle
    case connecting(deviceName: String, step: String)
    case mirroring(device: AndroidDevice, width: Int, height: Int)
    case error(String)

    public var isMirroring: Bool {
        if case .mirroring = self { return true }
        return false
    }

    public var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }
}

/// Responsive layout tier for the floating mirror top bar so it NEVER overflows narrow
/// portrait windows (`S` / `M` / `L`) or shifts/clips the mirrored phone frame on hover.
public enum MirrorTopBarLayoutTier: Equatable, Sendable {
    /// Narrow windows (`< 330 pt`, e.g., `S` and compact `M`): compact FPS badge + essential
    /// controls (`Screen Off`, `Pin`, `More ···`, `Settings`) — guaranteed <= 212 pt intrinsic width.
    case compact
    /// Medium windows (`330..<430 pt`, e.g., `M` / `L` / compact `XL`): compact FPS badge +
    /// primary actions + `More ···` overflow — guaranteed <= 295 pt intrinsic width.
    case medium
    /// Wide windows (`>= 430 pt`, e.g., `XL` / `2XL` / `3XL` / Landscape): full telemetry pill
    /// and all quick-action buttons inline.
    case full

    public static func forAvailableWidth(_ width: CGFloat) -> MirrorTopBarLayoutTier {
        if width < 330 { return .compact }
        if width < 430 { return .medium }
        return .full
    }

    /// Maximum horizontal width needed by the controls in this tier (excluding flexible spacer).
    public var minimumControlWidth: CGFloat {
        switch self {
        case .compact: return 212
        case .medium: return 295
        case .full: return 426
        }
    }
}

public struct StreamMetrics: Equatable, Sendable {
    public var fps: Double = 0
    public var decodeMs: Double = 0
    public var bitrateMbps: Double = 0
    public var width: Int = 0
    public var height: Int = 0
    public var framesDecoded: UInt64 = 0
    public var decodeErrors: UInt64 = 0

    public init(
        fps: Double = 0,
        decodeMs: Double = 0,
        bitrateMbps: Double = 0,
        width: Int = 0,
        height: Int = 0,
        framesDecoded: UInt64 = 0,
        decodeErrors: UInt64 = 0
    ) {
        self.fps = fps
        self.decodeMs = decodeMs
        self.bitrateMbps = bitrateMbps
        self.width = width
        self.height = height
        self.framesDecoded = framesDecoded
        self.decodeErrors = decodeErrors
    }
}
