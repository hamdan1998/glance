import Foundation
import Darwin

public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let rawStdout: Data

    public var succeeded: Bool { exitCode == 0 }
}

public enum ADBError: LocalizedError, Sendable {
    case commandFailed(command: String, message: String)
    case ipAddressNotFound
    case wirelessConnectFailed(String)
    case wirelessPairFailed(String)
    case screenshotFailed(String)
    case noFreeLocalPort

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let cmd, let message):
            return "ADB \(cmd) failed: \(message)"
        case .ipAddressNotFound:
            return "Couldn't detect your Android device's Wi-Fi IP address. Make sure both your phone and MacBook are connected to the same Wi-Fi network."
        case .wirelessConnectFailed(let msg):
            return "Wireless connection failed: \(msg)"
        case .wirelessPairFailed(let msg):
            return "Wireless pairing failed: \(msg)"
        case .screenshotFailed(let msg):
            return "Screenshot failed: \(msg)"
        case .noFreeLocalPort:
            return "Unable to allocate a local port for ADB forwarding."
        }
    }
}

public final class ADBService: @unchecked Sendable {
    public let tools: ToolPaths
    private let cacheLock = NSLock()
    private var marketNameCache: [String: String] = [:]
    private var hardwareSerialCache: [String: String] = [:]

    public init(tools: ToolPaths) {
        self.tools = tools
    }

    // MARK: - Running ADB Commands

    public func run(_ arguments: [String], timeout: TimeInterval = 15) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = self.tools.adbURL
                process.arguments = arguments
                var env = ProcessInfo.processInfo.environment
                env["ADB_BURST_MODE"] = "1"
                process.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                var didTimeout = false
                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                timer.schedule(deadline: .now() + timeout)
                timer.setEventHandler {
                    didTimeout = true
                    if process.isRunning {
                        process.terminate()
                    }
                }

                do {
                    try process.run()
                    timer.resume()

                    // Read pipes concurrently so large outputs (like screenshots) never deadlock
                    var outData = Data()
                    var errData = Data()
                    let group = DispatchGroup()

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    process.waitUntilExit()
                    group.wait()
                    timer.cancel()

                    let stdout = String(data: outData, encoding: .utf8) ?? ""
                    let stderr = String(data: errData, encoding: .utf8) ?? ""

                    if didTimeout {
                        continuation.resume(throwing: ADBError.commandFailed(
                            command: arguments.first ?? "adb",
                            message: "Timed out after \(Int(timeout))s"
                        ))
                        return
                    }

                    continuation.resume(returning: ProcessResult(
                        exitCode: process.terminationStatus,
                        stdout: stdout,
                        stderr: stderr,
                        rawStdout: outData
                    ))
                } catch {
                    timer.cancel()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Device Discovery

    public func listDevices() async throws -> [AndroidDevice] {
        let result = try await run(["devices", "-l"], timeout: 8)
        let parsed = Self.parseDevicesOutput(result.stdout)

        // Enrich ready devices without hammering Wi-Fi with redundant `adb shell getprop` calls.
        var enriched: [AndroidDevice] = []
        for device in parsed {
            if device.state.isReady {
                let marketName: String?
                if device.isS25Ultra {
                    marketName = "Galaxy S25 Ultra"
                } else {
                    marketName = await fetchCachedMarketingName(serial: device.serial)
                }
                enriched.append(AndroidDevice(
                    serial: device.serial,
                    state: device.state,
                    transport: device.transport,
                    modelCode: device.modelCode,
                    productCode: device.productCode,
                    deviceCode: device.deviceCode,
                    transportId: device.transportId,
                    marketName: marketName
                ))
            } else {
                enriched.append(device)
            }
        }

        // Deduplicate slow or offline TLS-mDNS entries when a 6× faster Direct IP (tcpip 5555)
        // transport is already online for the exact same phone model.
        let directWiFiModels = Set(
            enriched
                .filter { $0.transport == .wifi && !$0.isMDNSWireless && $0.state.isReady }
                .compactMap { $0.modelCode }
        )
        let deduplicated = enriched.filter { dev in
            if dev.isMDNSWireless {
                if let model = dev.modelCode, directWiFiModels.contains(model) {
                    return false
                }
                if dev.state == .offline && !directWiFiModels.isEmpty {
                    return false
                }
            }
            return true
        }

        // Prioritize USB-C > Direct Wi-Fi TCP > mDNS TLS proxy for lowest latency
        return deduplicated.sorted { a, b in
            let rank: (AndroidDevice) -> Int = { dev in
                if dev.transport == .usb { return 0 }
                if !dev.isMDNSWireless { return 1 }
                return 2
            }
            return rank(a) < rank(b)
        }
    }

    public func listMDNSServices() async -> [MDNSADBService] {
        guard let result = try? await run(["mdns", "services"], timeout: 4), result.succeeded else {
            return []
        }
        return Self.parseMDNSOutput(result.stdout)
    }

    private func fetchCachedMarketingName(serial: String) async -> String? {
        if let cached = cacheLock.withLock({ marketNameCache[serial] }) {
            return cached.isEmpty ? nil : cached
        }
        let keys = [
            "ro.product.marketname",
            "ro.vendor.oplus.market.name",
            "ro.config.marketing_name",
            "ro.product.vendor.marketname",
            "ro.product.odm.marketname"
        ]
        for key in keys {
            if let res = try? await run(["-s", serial, "shell", "getprop", key], timeout: 2),
               res.succeeded {
                let value = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    cacheLock.withLock { marketNameCache[serial] = value }
                    return value
                }
            }
        }
        cacheLock.withLock { marketNameCache[serial] = "" }
        return nil
    }

    /// Reads the device's physical USB hardware serial (`ro.serialno`) and caches it per ADB serial,
    /// allowing exact 1-to-1 matching when a Wi-Fi device is plugged into USB-C.
    public func fetchHardwareSerial(serial: String) async -> String? {
        if let cached = cacheLock.withLock({ hardwareSerialCache[serial] }) {
            return cached.isEmpty ? nil : cached
        }
        if let res = try? await run(["-s", serial, "shell", "getprop", "ro.serialno"], timeout: 3),
           res.succeeded {
            let value = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                cacheLock.withLock { hardwareSerialCache[serial] = value }
                return value
            }
        }
        return nil
    }

    // MARK: - Wireless Wi-Fi Helpers

    public func getDeviceWiFiIP(serial: String) async throws -> String {
        // 1. Primary: `ip route` gives the exact active Wi-Fi interface IP cleanly on Android 11–16
        if let res = try? await run(["-s", serial, "shell", "ip", "route"], timeout: 5),
           res.succeeded,
           let ip = Self.parseWiFiIPFromRoute(res.stdout) {
            return ip
        }

        // 2. Fallback: `ip -f inet addr show wlan0`
        if let res = try? await run(["-s", serial, "shell", "ip", "-f", "inet", "addr", "show", "wlan0"], timeout: 5),
           res.succeeded,
           let ip = Self.parseWiFiIPFromAddr(res.stdout) {
            return ip
        }

        throw ADBError.ipAddressNotFound
    }

    /// Enables ADB over Wi-Fi (TCP/IP port 5555) on a USB-connected phone and connects wirelessly.
    public func switchUSBDeviceToWiFi(serial: String, port: Int = 5555) async throws -> (host: String, port: Int, address: String) {
        let ip = try await getDeviceWiFiIP(serial: serial)

        let tcpip = try await run(["-s", serial, "tcpip", "\(port)"], timeout: 10)
        if !tcpip.succeeded {
            let msg = (tcpip.stderr + " " + tcpip.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.wirelessConnectFailed(msg.isEmpty ? "Could not enable TCP/IP mode" : msg)
        }

        // Give adbd on the phone a brief moment to restart in TCP/IP mode
        try await Task.sleep(nanoseconds: 1_200_000_000)

        let address = "\(ip):\(port)"
        var lastError = ""
        for attempt in 1...4 {
            do {
                try await connectWiFi(address: address)
                return (ip, port, address)
            } catch {
                lastError = error.localizedDescription
                if attempt < 4 {
                    try await Task.sleep(nanoseconds: 700_000_000)
                }
            }
        }
        throw ADBError.wirelessConnectFailed(lastError)
    }

    public func connectWiFi(address: String) async throws {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.contains(":") ? trimmed : "\(trimmed):5555"
        let res = try await run(["connect", target], timeout: 10)
        let combined = (res.stdout + "\n" + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = combined.lowercased()
        if lower.contains("connected to") || lower.contains("already connected") {
            return
        }
        throw ADBError.wirelessConnectFailed(combined.isEmpty ? "Unable to reach \(target)" : combined)
    }

    public func pairWiFi(address: String, pairingCode: String) async throws {
        let cleanAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCode = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let res = try await run(["pair", cleanAddress, cleanCode], timeout: 15)
        let combined = (res.stdout + "\n" + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = combined.lowercased()
        if lower.contains("successfully paired") {
            return
        }
        throw ADBError.wirelessPairFailed(combined.isEmpty ? "Check the pairing IP, port, and 6-digit code." : combined)
    }

    public func disconnectWiFi(address: String) async {
        _ = try? await run(["disconnect", address], timeout: 5)
    }

    // MARK: - Scrcpy Deployment & Tunneling

    public static let remoteServerPath = "/data/local/tmp/scrcpy-server.jar"

    public func pushScrcpyServer(serial: String) async throws {
        let res = try await run(["-s", serial, "push", tools.scrcpyServerURL.path, Self.remoteServerPath], timeout: 15)
        guard res.succeeded else {
            let msg = (res.stderr + " " + res.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.commandFailed(command: "push scrcpy-server", message: msg)
        }
    }

    public func pushIndicatorJar(serial: String, localURL: URL, remotePath: String) async -> Bool {
        guard let res = try? await run(["-s", serial, "push", localURL.path, remotePath], timeout: 8) else {
            return false
        }
        return res.succeeded
    }

    public func forwardPort(serial: String, localPort: UInt16, abstractSocketName: String) async throws {
        let res = try await run(["-s", serial, "forward", "tcp:\(localPort)", "localabstract:\(abstractSocketName)"], timeout: 8)
        guard res.succeeded else {
            let msg = (res.stderr + " " + res.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.commandFailed(command: "forward", message: msg)
        }
    }

    public func removeForward(serial: String, localPort: UInt16) async {
        _ = try? await run(["-s", serial, "forward", "--remove", "tcp:\(localPort)"], timeout: 4)
    }

    // MARK: - High Refresh Rate Lock, Dark Mode, Show Touches & App Discovery

    public func readSystemMinRefreshRate(serial: String) async -> String? {
        guard let res = try? await run(["-s", serial, "shell", "settings", "get", "system", "min_refresh_rate"], timeout: 3),
              res.succeeded else {
            return nil
        }
        return res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func setSystemMinRefreshRate(serial: String, value: String?) async {
        if let value, !value.isEmpty, value.lowercased() != "null" {
            _ = try? await run(["-s", serial, "shell", "settings", "put", "system", "min_refresh_rate", value], timeout: 3)
        } else {
            _ = try? await run(["-s", serial, "shell", "settings", "delete", "system", "min_refresh_rate"], timeout: 3)
        }
    }

    public func readDarkMode(serial: String) async -> Bool? {
        guard let res = try? await run(["-s", serial, "shell", "cmd", "uimode", "night"], timeout: 3),
              res.succeeded else {
            return nil
        }
        let lower = res.stdout.lowercased()
        if lower.contains("yes") { return true }
        if lower.contains("no") { return false }
        return nil
    }

    public func setDarkMode(serial: String, enabled: Bool) async {
        let mode = enabled ? "yes" : "no"
        _ = try? await run(["-s", serial, "shell", "cmd", "uimode", "night", mode], timeout: 4)
    }

    public func readShowTouches(serial: String) async -> Bool {
        guard let res = try? await run(["-s", serial, "shell", "settings", "get", "system", "show_touches"], timeout: 3),
              res.succeeded else {
            return false
        }
        return res.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }

    public func setShowTouches(serial: String, enabled: Bool) async {
        _ = try? await run(["-s", serial, "shell", "settings", "put", "system", "show_touches", enabled ? "1" : "0"], timeout: 3)
    }

    /// Discovers physical touchscreen (and stylus) `/dev/input/event*` nodes so Glance can automatically
    /// wake the phone's physical display the instant the user touches the phone while mirrored with screen off.
    public func discoverTouchInputDevicePaths(serial: String) async -> [String] {
        guard let res = try? await run(["-s", serial, "shell", "getevent -lp 2>/dev/null"], timeout: 6),
              !res.stdout.isEmpty else {
            return []
        }
        return PhysicalTouchWakeMonitor.parseTouchInputDevicePaths(from: res.stdout)
    }

    /// Queries launchable apps on any Android device using `scrcpy-server v5.1` (`list_apps=true`)
    /// so users get accurate human-readable app names (WhatsApp, Instagram, YouTube, Camera, etc.).
    public func listInstalledApps(serial: String) async throws -> [AndroidInstalledApp] {
        let probePath = "/data/local/tmp/scrcpy-apps-probe.jar"
        let pushRes = try await run(["-s", serial, "push", tools.scrcpyServerURL.path, probePath], timeout: 12)
        guard pushRes.succeeded else {
            throw ADBError.commandFailed(command: "push app probe", message: pushRes.stderr)
        }
        defer {
            Task.detached { [weak self] in
                _ = try? await self?.run(["-s", serial, "shell", "rm", "-f", probePath], timeout: 4)
            }
        }

        let cmd = "CLASSPATH=\(probePath) app_process / com.genymobile.scrcpy.Server \(ScrcpyProtocol.serverVersion) log_level=info cleanup=false list_apps=true"
        let res = try await run(["-s", serial, "shell", cmd], timeout: 20)
        guard res.succeeded else {
            throw ADBError.commandFailed(command: "list apps", message: res.stderr)
        }
        return Self.parseListAppsOutput(res.stdout)
    }

    public static func parseListAppsOutput(_ output: String) -> [AndroidInstalledApp] {
        var apps: [AndroidInstalledApp] = []
        var pendingName: String?
        var pendingIsSystem = false

        let lines = output.components(separatedBy: .newlines)
        for rawLine in lines {
            if rawLine.hasPrefix(" * ") || rawLine.hasPrefix(" - ") {
                let isSystem = rawLine.hasPrefix(" * ")
                let body = String(rawLine.dropFirst(3))
                // Format: "<App Name>   <com.package.name>" (or wrapped onto next line if name is long)
                if let range = body.range(of: #"\s{2,}([a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)+)\s*$"#, options: .regularExpression) {
                    let pkg = String(body[range]).trimmingCharacters(in: .whitespaces)
                    let name = String(body[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty && !pkg.isEmpty {
                        apps.append(AndroidInstalledApp(name: name, packageName: pkg, isSystem: isSystem))
                    }
                    pendingName = nil
                } else {
                    pendingName = body.trimmingCharacters(in: .whitespaces)
                    pendingIsSystem = isSystem
                }
            } else if let name = pendingName {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.contains(".") && !trimmed.contains(" ") {
                    apps.append(AndroidInstalledApp(name: name, packageName: trimmed, isSystem: pendingIsSystem))
                }
                pendingName = nil
            }
        }

        // Deduplicate by package and sort: user-installed apps first (A–Z), then system apps (A–Z)
        var seen = Set<String>()
        let unique = apps.filter { seen.insert($0.packageName).inserted }
        return unique.sorted { a, b in
            if a.isSystem != b.isSystem { return !a.isSystem }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: - File Transfer, APK Install, Quick Media Pull, URL Launch & Battery

    public static let remoteTransferDirectory = "/sdcard/Download/Glance"

    public func pushFileToDevice(serial: String, localURL: URL) async throws -> String {
        _ = try? await run(["-s", serial, "shell", "mkdir", "-p", "\"\(Self.remoteTransferDirectory)\""], timeout: 5)
        let filename = localURL.lastPathComponent
        let remotePath = "\(Self.remoteTransferDirectory)/\(filename)"
        let res = try await run(["-s", serial, "push", localURL.path, remotePath], timeout: 180)
        guard res.succeeded else {
            let msg = (res.stderr + " " + res.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.commandFailed(command: "push \(filename)", message: msg)
        }
        return remotePath
    }

    public func installAPK(serial: String, apkURL: URL) async throws {
        let res = try await run(["-s", serial, "install", "-r", apkURL.path], timeout: 120)
        let combined = (res.stdout + " " + res.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        guard res.succeeded && combined.lowercased().contains("success") else {
            throw ADBError.commandFailed(command: "install \(apkURL.lastPathComponent)", message: combined)
        }
    }

    public enum PhoneMediaSource: String, Sendable {
        case latestCameraPhoto = "Camera"
        case latestScreenshot = "Screenshots"
        case latestDownload = "Downloads"

        public var remoteDirectories: [String] {
            switch self {
            case .latestCameraPhoto: return ["/sdcard/DCIM/Camera"]
            case .latestScreenshot: return ["/sdcard/DCIM/Screenshots", "/sdcard/Pictures/Screenshots"]
            case .latestDownload: return ["/sdcard/Download"]
            }
        }
    }

    public func pullLatestMedia(serial: String, source: PhoneMediaSource, destinationDir: URL) async throws -> URL {
        var foundRemotePath: String?
        for dir in source.remoteDirectories {
            // Find newest regular non-hidden file inside the directory
            let cmd = "ls -1tp \"\(dir)\" 2>/dev/null | grep -v '/$' | grep -v '^\\.' | head -n 1"
            if let res = try? await run(["-s", serial, "shell", cmd], timeout: 5), res.succeeded {
                let name = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    foundRemotePath = "\(dir)/\(name)"
                    break
                }
            }
        }

        guard let remotePath = foundRemotePath else {
            throw ADBError.commandFailed(command: "pull", message: "No files found in \(source.rawValue) on your Android device.")
        }

        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let filename = URL(fileURLWithPath: remotePath).lastPathComponent
        let localTarget = destinationDir.appendingPathComponent(filename)
        let res = try await run(["-s", serial, "pull", remotePath, localTarget.path], timeout: 120)
        guard res.succeeded else {
            let msg = (res.stderr + " " + res.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.commandFailed(command: "pull \(filename)", message: msg)
        }
        return localTarget
    }

    public func openURLOnDevice(serial: String, urlString: String) async throws {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw ADBError.commandFailed(command: "open URL", message: "Clipboard does not contain a valid http/https link.")
        }
        // Single-quote escape for safe shell passing
        let escaped = trimmed.replacingOccurrences(of: "'", with: "'\\''")
        let res = try await run(["-s", serial, "shell", "am start -a android.intent.action.VIEW -d '\(escaped)'"], timeout: 6)
        guard res.succeeded else {
            throw ADBError.commandFailed(command: "open URL", message: res.stderr)
        }
    }

    public func fetchBatteryStatus(serial: String) async -> BatteryStatus? {
        guard let res = try? await run(["-s", serial, "shell", "dumpsys", "battery"], timeout: 4),
              res.succeeded else {
            return nil
        }
        return Self.parseBatteryOutput(res.stdout)
    }

    public static func parseBatteryOutput(_ output: String) -> BatteryStatus? {
        var level: Int?
        var isCharging = false
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("level:") {
                let val = line.dropFirst("level:".count).trimmingCharacters(in: .whitespaces)
                level = Int(val)
            } else if line.hasPrefix("AC powered: true") || line.hasPrefix("USB powered: true") || line.hasPrefix("Wireless powered: true") {
                isCharging = true
            } else if line.hasPrefix("status:") {
                let val = line.dropFirst("status:".count).trimmingCharacters(in: .whitespaces)
                if val == "2" || val == "5" { // BATTERY_STATUS_CHARGING (2) or FULL (5) when plugged
                    // Keep charging flag if powered
                }
            }
        }
        guard let level else { return nil }
        return BatteryStatus(level: level, isCharging: isCharging)
    }

    public func captureScreenshot(serial: String) async throws -> Data {
        let res = try await run(["-s", serial, "exec-out", "screencap", "-p"], timeout: 10)
        // Verify PNG magic signature: 89 50 4E 47 0D 0A 1A 0A
        let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard res.succeeded, res.rawStdout.count > 8, Array(res.rawStdout.prefix(8)) == pngMagic else {
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ADBError.screenshotFailed(msg.isEmpty ? "Invalid PNG response from device" : msg)
        }
        return res.rawStdout
    }

    public static func allocateFreeLocalPort() throws -> UInt16 {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ADBError.noFreeLocalPort }
        defer { Darwin.close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw ADBError.noFreeLocalPort }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.getsockname(fd, saPtr, &len)
            }
        }
        guard nameResult == 0 else { throw ADBError.noFreeLocalPort }

        return UInt16(bigEndian: boundAddr.sin_port)
    }

    // MARK: - Pure Parsers (Unit-Tested)

    public static func parseDevicesOutput(_ output: String) -> [AndroidDevice] {
        var devices: [AndroidDevice] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") {
                continue
            }

            let tokens = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard tokens.count >= 2 else { continue }

            let serial = tokens[0]
            let rawState = tokens[1].lowercased()
            let state: ADBDeviceState
            switch rawState {
            case "device": state = .device
            case "unauthorized": state = .unauthorized
            case "offline": state = .offline
            case "connecting": state = .connecting
            default: state = .unknown
            }

            var model: String?
            var product: String?
            var device: String?
            var transportId: String?

            for token in tokens.dropFirst(2) {
                if let idx = token.firstIndex(of: ":") {
                    let key = String(token[..<idx])
                    let val = String(token[token.index(after: idx)...])
                    switch key {
                    case "model": model = val
                    case "product": product = val
                    case "device": device = val
                    case "transport_id": transportId = val
                    default: break
                    }
                }
            }

            let isWiFi = serial.contains(":") || serial.contains("_adb-tls-connect") || serial.hasSuffix("._tcp")
            let transport: ConnectionTransport = isWiFi ? .wifi : .usb

            devices.append(AndroidDevice(
                serial: serial,
                state: state,
                transport: transport,
                modelCode: model,
                productCode: product,
                deviceCode: device,
                transportId: transportId
            ))
        }
        return devices
    }

    public static func parseMDNSOutput(_ output: String) -> [MDNSADBService] {
        var services: [MDNSADBService] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("List of discovered") {
                continue
            }

            // Typical line: adb-RFCX123456-AbCdEf    _adb-tls-connect._tcp    192.168.1.42:41327
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard parts.count >= 3 else { continue }
            let name = parts[0]
            let type = parts[1]
            let endpoint = parts[2]

            guard let colonIdx = endpoint.lastIndex(of: ":") else { continue }
            let host = String(endpoint[..<colonIdx]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let portStr = String(endpoint[endpoint.index(after: colonIdx)...])
            guard let port = Int(portStr), !host.isEmpty else { continue }

            services.append(MDNSADBService(name: name, serviceType: type, host: host, port: port))
        }
        return services
    }

    public static func parseWiFiIPFromRoute(_ output: String) -> String? {
        // Prefer wlan0 route containing `src <ip>`
        let lines = output.components(separatedBy: .newlines)
        let prioritized = lines.sorted { a, b in
            let aWlan = a.contains("wlan")
            let bWlan = b.contains("wlan")
            if aWlan != bWlan { return aWlan }
            return false
        }

        for line in prioritized {
            let tokens = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            if let srcIndex = tokens.firstIndex(of: "src"), srcIndex + 1 < tokens.count {
                let candidate = tokens[srcIndex + 1]
                if isValidPrivateOrLANIPv4(candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    public static func parseWiFiIPFromAddr(_ output: String) -> String? {
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("inet ") else { continue }
            let parts = line.split(separator: " ")
            if parts.count >= 2 {
                let ip = parts[1].split(separator: "/").first.map(String.init) ?? ""
                if isValidPrivateOrLANIPv4(ip) {
                    return ip
                }
            }
        }
        return nil
    }

    private static func isValidPrivateOrLANIPv4(_ candidate: String) -> Bool {
        let parts = candidate.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 >= 0 && $0 <= 255 }) else { return false }
        if parts[0] == 127 { return false }
        return true
    }
}
