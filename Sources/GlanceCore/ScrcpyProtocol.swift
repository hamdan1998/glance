import Foundation

// MARK: - scrcpy v5.1 Wire Protocol Constants & Structures

public enum ScrcpyProtocol {
    public static let serverVersion = "5.1"
    public static let deviceNameFieldLength = 64

    // Video packet header flags (scrcpy v5.1 Streamer.java)
    public static let packetFlagSession: UInt64 = 1 << 63
    public static let packetFlagConfig: UInt64 = 1 << 62
    public static let packetFlagKeyFrame: UInt64 = 1 << 61
    public static let packetPTSMask: UInt64 = ~(packetFlagSession | packetFlagConfig | packetFlagKeyFrame)

    // 4-byte ASCII Codec IDs (VideoCodec.java & AudioCodec.java)
    public static let codecH264: UInt32     = 0x68323634 // "h264"
    public static let codecH265: UInt32     = 0x68323635 // "h265"
    public static let codecAV1: UInt32      = 0x00617631 // "\0av1"
    public static let codecAudioRaw: UInt32 = 0x00726177 // "\0raw" (48kHz 16-bit LE stereo PCM)
    public static let codecAudioOpus: UInt32 = 0x6F707573 // "opus"
    public static let codecAudioAAC: UInt32 = 0x00616163 // "\0aac"

    // Pointer IDs (Controller.java / control_msg.h)
    public static let pointerIDMouse: Int64 = -1
    public static let pointerIDGenericFinger: Int64 = -2

    // Android MotionEvent actions
    public enum TouchAction: UInt8, Sendable {
        case down = 0
        case up = 1
        case move = 2
        case cancel = 3
    }

    // Android KeyEvent actions
    public enum KeyAction: UInt8, Sendable {
        case down = 0
        case up = 1
    }

    // Control message types (ControlMessage.java v5.1)
    public enum ControlMessageType: UInt8, Sendable {
        case injectKeycode = 0
        case injectText = 1
        case injectTouchEvent = 2
        case injectScrollEvent = 3
        case backOrScreenOn = 4
        case expandNotificationPanel = 5
        case expandSettingsPanel = 6
        case collapsePanels = 7
        case getClipboard = 8
        case setClipboard = 9
        case setDisplayPower = 10
        case rotateDevice = 11
        case startApp = 16
        case resetVideo = 17
        case scanFile = 22
    }

    public enum CopyKey: UInt8, Sendable {
        case none = 0
        case copy = 1
        case cut = 2
    }

    // Incoming DeviceMessage types (DeviceMessage.java v5.1)
    public enum DeviceMessageType: UInt8, Sendable {
        case clipboard = 0
        case ackClipboard = 1
        case uhidOutput = 2
    }

    public static let injectTextMaxBytes = 300
    public static let clipboardMaxBytes = (1 << 18) - 14
}

// MARK: - Video Stream Packet Headers (v5.1)

public enum VideoPacketHeader: Equatable, Sendable {
    case sessionMeta(width: Int, height: Int, isClientResize: Bool)
    case frame(ptsUs: UInt64, isConfig: Bool, isKeyFrame: Bool, payloadSize: Int)

    /// Parses the 12-byte big-endian video packet header produced by `scrcpy-server v5.1` `Streamer.java`.
    public static func parse(_ data: Data) -> VideoPacketHeader? {
        guard data.count == 12 else { return nil }
        let w0 = data.readUInt32BE(at: 0)
        let w1 = data.readUInt32BE(at: 4)
        let w2 = data.readUInt32BE(at: 8)

        // Bit 63 (bit 31 of w0) marks a 12-byte session meta packet with NO trailing payload.
        if (w0 & 0x8000_0000) != 0 {
            let isClientResize = (w0 & 1) != 0
            return .sessionMeta(width: Int(w1), height: Int(w2), isClientResize: isClientResize)
        }

        let ptsAndFlags = (UInt64(w0) << 32) | UInt64(w1)
        let isConfig = (ptsAndFlags & ScrcpyProtocol.packetFlagConfig) != 0
        let isKeyFrame = (ptsAndFlags & ScrcpyProtocol.packetFlagKeyFrame) != 0
        let ptsUs = ptsAndFlags & ScrcpyProtocol.packetPTSMask
        return .frame(ptsUs: ptsUs, isConfig: isConfig, isKeyFrame: isKeyFrame, payloadSize: Int(w2))
    }
}

// MARK: - Device Meta Parsing

public extension ScrcpyProtocol {
    static func parseDeviceName(from64ByteMeta data: Data) -> String {
        let prefix = data.prefix(deviceNameFieldLength)
        let trimmed: Data
        if let zeroIdx = prefix.firstIndex(of: 0) {
            trimmed = prefix[..<zeroIdx]
        } else {
            trimmed = prefix
        }
        return String(data: trimmed, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Android Device"
    }
}

// MARK: - Control Message Binary Serialization (v5.1)

public enum ControlMessageBuilder {
    public static func injectKeycode(
        action: ScrcpyProtocol.KeyAction,
        keycode: Int32,
        repeatCount: Int32 = 0,
        metaState: Int32 = 0
    ) -> Data {
        var data = Data(capacity: 14)
        data.append(ScrcpyProtocol.ControlMessageType.injectKeycode.rawValue)
        data.append(action.rawValue)
        data.appendInt32BE(keycode)
        data.appendInt32BE(repeatCount)
        data.appendInt32BE(metaState)
        return data
    }

    public static func injectText(_ text: String) -> [Data] {
        let utf8 = Data(text.utf8)
        guard !utf8.isEmpty else { return [] }

        var packets: [Data] = []
        var start = 0
        while start < utf8.count {
            var end = min(start + ScrcpyProtocol.injectTextMaxBytes, utf8.count)
            // Avoid splitting multi-byte UTF-8 continuation sequences (0b10xxxxxx)
            while end < utf8.count && (utf8[end] & 0xC0) == 0x80 && end > start {
                end -= 1
            }
            if end == start {
                end = min(start + ScrcpyProtocol.injectTextMaxBytes, utf8.count)
            }
            let chunk = utf8[start..<end]
            var packet = Data(capacity: 5 + chunk.count)
            packet.append(ScrcpyProtocol.ControlMessageType.injectText.rawValue)
            packet.appendUInt32BE(UInt32(chunk.count))
            packet.append(chunk)
            packets.append(packet)
            start = end
        }
        return packets
    }

    public static func injectTouch(
        action: ScrcpyProtocol.TouchAction,
        pointerID: Int64 = ScrcpyProtocol.pointerIDGenericFinger,
        x: Int32,
        y: Int32,
        screenWidth: UInt16,
        screenHeight: UInt16,
        pressure: Float,
        actionButton: Int32 = 0,
        buttons: Int32 = 0
    ) -> Data {
        var data = Data(capacity: 32)
        data.append(ScrcpyProtocol.ControlMessageType.injectTouchEvent.rawValue)
        data.append(action.rawValue)
        data.appendInt64BE(pointerID)
        data.appendInt32BE(x)
        data.appendInt32BE(y)
        data.appendUInt16BE(screenWidth)
        data.appendUInt16BE(screenHeight)
        data.appendUInt16BE(floatToU16FixedPoint(pressure))
        data.appendInt32BE(actionButton)
        data.appendInt32BE(buttons)
        return data
    }

    public static func injectScroll(
        x: Int32,
        y: Int32,
        screenWidth: UInt16,
        screenHeight: UInt16,
        hScroll: Float,
        vScroll: Float,
        buttons: Int32 = 0
    ) -> Data {
        var data = Data(capacity: 21)
        data.append(ScrcpyProtocol.ControlMessageType.injectScrollEvent.rawValue)
        data.appendInt32BE(x)
        data.appendInt32BE(y)
        data.appendUInt16BE(screenWidth)
        data.appendUInt16BE(screenHeight)
        data.appendInt16BE(scrollFloatToI16FixedPoint(hScroll))
        data.appendInt16BE(scrollFloatToI16FixedPoint(vScroll))
        data.appendInt32BE(buttons)
        return data
    }

    public static func backOrScreenOn(action: ScrcpyProtocol.KeyAction) -> Data {
        Data([ScrcpyProtocol.ControlMessageType.backOrScreenOn.rawValue, action.rawValue])
    }

    public static func expandNotificationPanel() -> Data {
        Data([ScrcpyProtocol.ControlMessageType.expandNotificationPanel.rawValue])
    }

    public static func expandSettingsPanel() -> Data {
        Data([ScrcpyProtocol.ControlMessageType.expandSettingsPanel.rawValue])
    }

    public static func collapsePanels() -> Data {
        Data([ScrcpyProtocol.ControlMessageType.collapsePanels.rawValue])
    }

    public static func getClipboard(copyKey: ScrcpyProtocol.CopyKey) -> Data {
        Data([ScrcpyProtocol.ControlMessageType.getClipboard.rawValue, copyKey.rawValue])
    }

    public static func setClipboard(sequence: UInt64, text: String, paste: Bool) -> Data {
        var utf8 = Data(text.utf8)
        if utf8.count > ScrcpyProtocol.clipboardMaxBytes {
            utf8 = utf8.prefix(ScrcpyProtocol.clipboardMaxBytes)
        }
        var data = Data(capacity: 14 + utf8.count)
        data.append(ScrcpyProtocol.ControlMessageType.setClipboard.rawValue)
        data.appendUInt64BE(sequence)
        data.append(paste ? 1 : 0)
        data.appendUInt32BE(UInt32(utf8.count))
        data.append(utf8)
        return data
    }

    public static func setDisplayPower(on: Bool) -> Data {
        Data([ScrcpyProtocol.ControlMessageType.setDisplayPower.rawValue, on ? 1 : 0])
    }

    public static func rotateDevice() -> Data {
        Data([ScrcpyProtocol.ControlMessageType.rotateDevice.rawValue])
    }

    public static func resetVideo() -> Data {
        Data([ScrcpyProtocol.ControlMessageType.resetVideo.rawValue])
    }

    /// Launches an app on the Android device directly via `scrcpy-server v5.1` `TYPE_START_APP` (16).
    /// Wire format (`ControlMessageReader.parseStartApp`): 1-byte type + 1-byte UTF-8 length + string.
    /// Prefixing with `+` forces restart, or pass exact package name / app display name.
    public static func startApp(_ nameOrPackage: String) -> Data {
        let utf8 = Data(nameOrPackage.utf8.prefix(255))
        var data = Data(capacity: 2 + utf8.count)
        data.append(ScrcpyProtocol.ControlMessageType.startApp.rawValue)
        data.append(UInt8(utf8.count))
        data.append(utf8)
        return data
    }

    /// Triggers Android MediaScanner on a newly pushed file so it appears immediately in Gallery & Files.
    public static func scanFile(_ remotePath: String) -> Data {
        let utf8 = Data(remotePath.utf8)
        var data = Data(capacity: 5 + utf8.count)
        data.append(ScrcpyProtocol.ControlMessageType.scanFile.rawValue)
        data.appendUInt32BE(UInt32(utf8.count))
        data.append(utf8)
        return data
    }

    // MARK: - Fixed-point helpers matching Binary.java

    public static func floatToU16FixedPoint(_ value: Float) -> UInt16 {
        let clamped = max(0.0, min(1.0, value))
        if clamped >= 1.0 { return 0xFFFF }
        let scaled = Int(clamped * 65536.0)
        return UInt16(max(0, min(0xFFFF, scaled)))
    }

    /// Encodes a scroll delta in [-16, 16] into signed 16-bit fixed-point [-1, 1] expected by ControlMessageReader.java.
    public static func scrollFloatToI16FixedPoint(_ value: Float) -> Int16 {
        let normalized = max(-1.0, min(1.0, value / 16.0))
        if normalized >= 1.0 { return Int16.max }
        if normalized <= -1.0 { return Int16.min }
        let scaled = Int(normalized * 32768.0)
        return Int16(max(Int(Int16.min), min(Int(Int16.max), scaled)))
    }
}

// MARK: - Incoming Device Messages

public enum DeviceMessage: Equatable, Sendable {
    case clipboard(String)
    case ackClipboard(sequence: UInt64)
    case uhidOutput(id: UInt16, payload: Data)
}

// MARK: - Android Keycodes & MetaState

public enum AndroidKeycode {
    public static let home: Int32 = 3
    public static let back: Int32 = 4
    public static let dpadUp: Int32 = 19
    public static let dpadDown: Int32 = 20
    public static let dpadLeft: Int32 = 21
    public static let dpadRight: Int32 = 22
    public static let volumeUp: Int32 = 24
    public static let volumeDown: Int32 = 25
    public static let power: Int32 = 26
    public static let keyA: Int32 = 29
    public static let keyC: Int32 = 31
    public static let keyV: Int32 = 50
    public static let keyX: Int32 = 52
    public static let keyZ: Int32 = 54
    public static let tab: Int32 = 61
    public static let space: Int32 = 62
    public static let enter: Int32 = 66
    public static let del: Int32 = 67          // Backspace
    public static let mediaPlayPause: Int32 = 85
    public static let mediaNext: Int32 = 87
    public static let mediaPrevious: Int32 = 88
    public static let escape: Int32 = 111
    public static let forwardDel: Int32 = 112  // Forward delete
    public static let pageUp: Int32 = 92
    public static let pageDown: Int32 = 93
    public static let moveHome: Int32 = 122
    public static let moveEnd: Int32 = 123
    public static let volumeMute: Int32 = 164
    public static let appSwitch: Int32 = 187   // Recents / Overview
    public static let wakeup: Int32 = 224

    // Meta masks (android.view.KeyEvent)
    public static let metaShiftOn: Int32 = 0x1
    public static let metaCtrlOn: Int32 = 0x1000
    public static let metaCtrlLeftOn: Int32 = 0x2000

    /// Maps macOS Carbon virtual keycodes for special/non-printable navigation & editing keys.
    public static func fromMacSpecialKeyCode(_ macKeyCode: UInt16) -> Int32? {
        switch macKeyCode {
        case 36, 76: return enter       // Return / Numpad Enter
        case 48: return tab             // Tab
        case 51: return del             // Backspace
        case 53: return escape          // Escape
        case 117: return forwardDel     // Forward Delete
        case 123: return dpadLeft       // Left Arrow
        case 124: return dpadRight      // Right Arrow
        case 125: return dpadDown       // Down Arrow
        case 126: return dpadUp         // Up Arrow
        case 115: return moveHome       // Home
        case 119: return moveEnd        // End
        case 116: return pageUp         // Page Up
        case 121: return pageDown       // Page Down
        default: return nil
        }
    }
}

// MARK: - Big-Endian Data Helpers

public extension Data {
    mutating func appendUInt16BE(_ value: UInt16) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendInt16BE(_ value: Int16) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendUInt32BE(_ value: UInt32) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendInt32BE(_ value: Int32) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendUInt64BE(_ value: UInt64) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendInt64BE(_ value: Int64) {
        var v = value.bigEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    func readUInt16BE(at offset: Int) -> UInt16 {
        let base = startIndex + offset
        return (UInt16(self[base]) << 8) | UInt16(self[base + 1])
    }

    func readUInt32BE(at offset: Int) -> UInt32 {
        let base = startIndex + offset
        return (UInt32(self[base]) << 24)
            | (UInt32(self[base + 1]) << 16)
            | (UInt32(self[base + 2]) << 8)
            | UInt32(self[base + 3])
    }

    func readUInt64BE(at offset: Int) -> UInt64 {
        let hi = UInt64(readUInt32BE(at: offset))
        let lo = UInt64(readUInt32BE(at: offset + 4))
        return (hi << 32) | lo
    }
}
