import Foundation
import QuartzCore

/// Accumulates arbitrary UTF-8 stream chunks from `adb shell getevent` and emits complete
/// newline-delimited lines so events split across TCP packets are never dropped.
public struct PhysicalTouchLineSplitter: Sendable {
    private var remainder: String = ""
    private let maxRemainderBytes: Int

    public init(maxRemainderBytes: Int = 8192) {
        self.maxRemainderBytes = max(256, maxRemainderBytes)
    }

    public mutating func push(_ chunk: String) -> [String] {
        guard !chunk.isEmpty else { return [] }
        let normalized = chunk
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        remainder.append(normalized)

        var lines: [String] = []
        while let nl = remainder.firstIndex(of: "\n") {
            let line = String(remainder[..<nl])
            remainder.removeSubrange(...nl)
            if !line.isEmpty {
                lines.append(line)
            }
        }

        if remainder.utf8.count > maxRemainderBytes {
            remainder.removeAll(keepingCapacity: true)
        }
        return lines
    }
}

private final class LockedLineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var splitter = PhysicalTouchLineSplitter()

    func push(_ chunk: String) -> [String] {
        lock.withLock { splitter.push(chunk) }
    }
}

/// Monitors the connected Android device's real hardware touchscreen kernel node (`/dev/input/event*`)
/// ONLY while Glance has powered off the physical display (`isPhoneScreenOff == true`).
///
/// Why this works cleanly with zero false positives:
/// - Glance's Mac mouse/trackpad clicks are injected in software via `InputManager` and NEVER emit
///   Linux kernel `/dev/input/event*` events.
/// - Physical finger or stylus touches on the phone's actual glass immediately emit hardware
///   `BTN_TOUCH DOWN` / `BTN_TOOL_FINGER DOWN` / `ABS_MT_POSITION_X` / `KEY_WAKEUP DOWN` /
///   Samsung screen-off gesture `02be DOWN` events (< 5 ms), while sleeping at 0% CPU and
///   0 bytes/sec of network traffic when idle.
/// - Uses `adb shell -tt exec getevent -q -l <eventPath>` for guaranteed instant PTY line-buffering
///   and zero orphan process teardown on `stop()`.
/// - Includes a bounded auto-restart supervisor and discovery retries so transient Wi-Fi or ADB
///   hiccups never leave physical touch wake silently dead.
public final class PhysicalTouchWakeMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcesses: [Process] = []
    private var supervisorTask: Task<Void, Never>?
    private var cachedTouchPathsBySerial: [String: [String]] = [:]
    private var sessionToken: UInt64 = 0
    private var hasTriggeredForCurrentArm = false
    private var armedAfterMediaTime: Double = 0
    private var restartAttempts: Int = 0

    private static let maxRestartAttempts = 12
    private static let maxDiscoveryAttempts = 4

    public init() {}

    deinit {
        stop()
    }

    // MARK: - Pure, Unit-Tested Parsers

    /// Parses `adb shell getevent -lp` output to discover the device's physical touchscreen (and stylus)
    /// input nodes universally across Samsung, Pixel, OnePlus, Xiaomi, Nothing, Motorola, Sony, and foldables.
    public static func parseTouchInputDevicePaths(from output: String) -> [String] {
        struct InputNode {
            let path: String
            var name: String = ""
            var hasMultiTouchX: Bool = false
            var hasBtnTouch: Bool = false
            var hasBtnStylus: Bool = false
        }

        var nodes: [InputNode] = []
        var current: InputNode?

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("add device "), let colonRange = line.range(of: ": ") {
                if let prev = current {
                    nodes.append(prev)
                }
                let path = String(line[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                current = InputNode(path: path)
            } else if current != nil {
                if line.hasPrefix("name:") {
                    var nameVal = String(line.dropFirst("name:".count)).trimmingCharacters(in: .whitespaces)
                    if nameVal.hasPrefix("\"") && nameVal.hasSuffix("\"") && nameVal.count >= 2 {
                        nameVal = String(nameVal.dropFirst().dropLast())
                    }
                    current?.name = nameVal
                } else {
                    if line.contains("ABS_MT_POSITION_X") || line.contains("0035  ") {
                        current?.hasMultiTouchX = true
                    }
                    if line.contains("BTN_TOUCH") || line.contains("014a") {
                        current?.hasBtnTouch = true
                    }
                    if line.contains("BTN_STYLUS") || line.contains("014b") {
                        current?.hasBtnStylus = true
                    }
                }
            }
        }
        if let last = current {
            nodes.append(last)
        }

        // Strict path validation (only allow canonical `/dev/input/event<digits>`)
        let validNodes = nodes.filter { isSafeEventDevicePath($0.path) }

        let excludedNameSubstrings = ["touchpad", "trackpad", "mouse", "uinput", "scrcpy", "virtual", "fingerprint"]

        var primaryTouchscreens: [String] = []
        var stylusNodes: [String] = []
        var fallbackTouchNodes: [String] = []

        for node in validNodes {
            let lower = node.name.lowercased()
            let isExcluded = excludedNameSubstrings.contains(where: { lower.contains($0) })

            if node.hasMultiTouchX && !isExcluded {
                primaryTouchscreens.append(node.path)
            } else if node.hasBtnTouch && node.hasBtnStylus && !isExcluded {
                stylusNodes.append(node.path)
            } else if (node.hasMultiTouchX || node.hasBtnTouch) && !isExcluded {
                fallbackTouchNodes.append(node.path)
            }
        }

        // Prioritize primary touchscreens (handles foldables with 2 screens cleanly), then stylus, then fallback.
        // Cap at 2 concurrent nodes to keep resource usage minimal.
        var selected: [String] = []
        for path in primaryTouchscreens + stylusNodes {
            if !selected.contains(path) {
                selected.append(path)
            }
            if selected.count >= 2 { break }
        }
        if selected.isEmpty {
            for path in fallbackTouchNodes {
                if !selected.contains(path) {
                    selected.append(path)
                }
                if selected.count >= 2 { break }
            }
        }
        return selected
    }

    public static func isSafeEventDevicePath(_ path: String) -> Bool {
        guard path.hasPrefix("/dev/input/event") else { return false }
        let suffix = path.dropFirst("/dev/input/event".count)
        return !suffix.isEmpty && suffix.allSatisfy(\.isNumber)
    }

    /// Returns `true` when a `getevent -q -l` line represents a genuine physical finger/stylus touch
    /// or low-power tap-to-wake / Samsung screen-off gesture event (ignoring finger lift `UP`,
    /// `ABS_MT_TRACKING_ID ffffffff`, palm/grip metadata, and `SYN_REPORT`).
    public static func isPhysicalTouchTriggerLine(_ rawLine: String) -> Bool {
        let line = rawLine
            .replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return false }

        // 1. Explicit touch down (`EV_KEY BTN_TOUCH DOWN` or hex `0001 014a 00000001`)
        if line.contains("BTN_TOUCH") {
            return isKeyDownValue(line)
        }

        // 2. Finger contact down (`EV_KEY BTN_TOOL_FINGER DOWN` or hex `0001 0145 00000001`)
        if line.contains("BTN_TOOL_FINGER") {
            return isKeyDownValue(line)
        }

        // 3. Low-power touch-IC tap-to-wake (`EV_KEY KEY_WAKEUP DOWN` or hex `0001 008f 00000001`)
        if line.contains("KEY_WAKEUP") {
            return isKeyDownValue(line)
        }

        // 4. Samsung One UI screen-off / LPM touch gesture (`EV_KEY 02be DOWN` = KEY_BLACK_UI_GESTURE)
        if line.contains(" 02be ") || line.contains("\t02be") {
            return isKeyDownValue(line)
        }

        // 5. Active multi-touch coordinate report (covers Type-A/B touchscreens that omit BTN_TOUCH)
        if line.contains("ABS_MT_POSITION_X") || line.contains("ABS_MT_POSITION_Y") {
            return true
        }

        // 6. Active multi-touch slot tracking start (`ABS_MT_TRACKING_ID` with non-release value;
        //    `ffffffff` / `-1` signals finger lift and MUST be ignored)
        if line.contains("ABS_MT_TRACKING_ID") {
            if let lastToken = line.split(whereSeparator: \.isWhitespace).last {
                let val = lastToken.lowercased()
                return val != "ffffffff" && val != "-1"
            }
            return false
        }

        // 7. Raw hex fallbacks if symbolic labels aren't printed
        if line.hasPrefix("0001 014a 00000001")
            || line.hasPrefix("0001 0145 00000001")
            || line.hasPrefix("0001 008f 00000001")
            || line.hasPrefix("0001 02be 00000001") {
            return true
        }

        return false
    }

    private static func isKeyDownValue(_ line: String) -> Bool {
        if let lastToken = line.split(whereSeparator: \.isWhitespace).last {
            let val = lastToken.uppercased()
            return val == "DOWN" || val == "00000001" || val == "1"
        }
        return false
    }

    // MARK: - Live Lifecycle

    /// Begins listening for a physical touch on `serial`. Calls `onPhysicalTouch` at most once
    /// and automatically tears down all kernel listeners immediately afterward.
    public func start(
        serial: String,
        adb: ADBService,
        armDelaySec: Double = 0.45,
        onPhysicalTouch: @escaping @Sendable () -> Void
    ) {
        let token: UInt64 = lock.withLock {
            stopLocked()
            sessionToken &+= 1
            hasTriggeredForCurrentArm = false
            restartAttempts = 0
            armedAfterMediaTime = CACurrentMediaTime() + max(0.0, armDelaySec)
            return sessionToken
        }

        scheduleDiscoverAndSpawn(
            token: token,
            serial: serial,
            adb: adb,
            initialDelaySec: 0,
            onPhysicalTouch: onPhysicalTouch
        )
    }

    /// Immediately stops all active `getevent` monitors and pending retries with zero orphan processes left on Android.
    public func stop() {
        lock.withLock {
            stopLocked()
        }
    }

    private func scheduleDiscoverAndSpawn(
        token: UInt64,
        serial: String,
        adb: ADBService,
        initialDelaySec: Double,
        onPhysicalTouch: @escaping @Sendable () -> Void
    ) {
        let adbURL = adb.tools.adbURL
        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            if initialDelaySec > 0 {
                try? await Task.sleep(nanoseconds: UInt64(initialDelaySec * 1_000_000_000))
            }
            guard !Task.isCancelled, self.isTokenArmed(token) else { return }

            let paths = await self.resolveTouchPathsWithRetry(token: token, serial: serial, adb: adb)
            guard !Task.isCancelled, !paths.isEmpty, self.isTokenArmed(token) else { return }

            self.spawnMonitors(
                token: token,
                serial: serial,
                adb: adb,
                adbURL: adbURL,
                eventPaths: paths,
                onPhysicalTouch: onPhysicalTouch
            )
        }

        lock.withLock {
            if sessionToken == token && !hasTriggeredForCurrentArm {
                supervisorTask?.cancel()
                supervisorTask = task
            } else {
                task.cancel()
            }
        }
    }

    private func resolveTouchPathsWithRetry(
        token: UInt64,
        serial: String,
        adb: ADBService
    ) async -> [String] {
        if let cached: [String] = lock.withLock({ cachedTouchPathsBySerial[serial] }), !cached.isEmpty {
            return cached
        }

        let backoffSec: [Double] = [0.6, 1.2, 2.0]
        for attempt in 0..<Self.maxDiscoveryAttempts {
            guard !Task.isCancelled, isTokenArmed(token) else { return [] }
            let discovered = await adb.discoverTouchInputDevicePaths(serial: serial)
            if !discovered.isEmpty {
                lock.withLock {
                    cachedTouchPathsBySerial[serial] = discovered
                }
                return discovered
            }
            if attempt < backoffSec.count {
                try? await Task.sleep(nanoseconds: UInt64(backoffSec[attempt] * 1_000_000_000))
            }
        }
        return []
    }

    private func isTokenArmed(_ token: UInt64) -> Bool {
        lock.withLock { sessionToken == token && !hasTriggeredForCurrentArm }
    }

    private func spawnMonitors(
        token: UInt64,
        serial: String,
        adb: ADBService,
        adbURL: URL,
        eventPaths: [String],
        onPhysicalTouch: @escaping @Sendable () -> Void
    ) {
        // Ensure no stale processes remain from an earlier attempt under this same token
        lock.withLock {
            guard sessionToken == token && !hasTriggeredForCurrentArm else { return }
            terminateActiveProcessesLocked()
        }

        let spawnTime = CACurrentMediaTime()

        for path in eventPaths {
            guard Self.isSafeEventDevicePath(path) else { continue }

            let proc = Process()
            proc.executableURL = adbURL
            // `-tt` allocates a PTY on Android so `getevent` flushes every line immediately (< 1 ms)
            // and `exec` ensures `adbd` sends SIGHUP directly to `getevent` on close (zero orphans!).
            proc.arguments = ["-s", serial, "shell", "-tt", "exec getevent -q -l \(path)"]
            proc.standardInput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice

            let outPipe = Pipe()
            proc.standardOutput = outPipe
            let lineSplitter = LockedLineSplitter()

            let shouldRun: Bool = lock.withLock {
                guard sessionToken == token, !hasTriggeredForCurrentArm else { return false }
                activeProcesses.append(proc)
                return true
            }
            guard shouldRun else { return }

            outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                guard !data.isEmpty else {
                    handle.readabilityHandler = nil
                    return
                }
                guard let self, let chunk = String(data: data, encoding: .utf8) else { return }
                let now = CACurrentMediaTime()

                var matched = false
                for line in lineSplitter.push(chunk) {
                    if Self.isPhysicalTouchTriggerLine(line) {
                        matched = true
                        break
                    }
                }
                guard matched else { return }

                let shouldFire: Bool = self.lock.withLock {
                    guard self.sessionToken == token,
                          !self.hasTriggeredForCurrentArm,
                          now >= self.armedAfterMediaTime else {
                        return false
                    }
                    self.hasTriggeredForCurrentArm = true
                    self.stopLocked()
                    return true
                }
                if shouldFire {
                    onPhysicalTouch()
                }
            }

            proc.terminationHandler = { [weak self] exitedProc in
                guard let self else { return }
                let uptime = CACurrentMediaTime() - spawnTime
                let restartDelay: Double? = self.lock.withLock {
                    self.activeProcesses.removeAll { $0 === exitedProc }
                    guard self.sessionToken == token, !self.hasTriggeredForCurrentArm else {
                        return nil
                    }
                    if uptime < 2.0 {
                        // Invalidate cached /dev/input/event* paths in case Android rebooted & renumbered nodes
                        self.cachedTouchPathsBySerial.removeValue(forKey: serial)
                    } else if uptime >= 15.0 {
                        // Long-lived process hit a transient Wi-Fi/ADB drop — reset backoff budget
                        self.restartAttempts = 0
                    }
                    guard self.restartAttempts < Self.maxRestartAttempts else {
                        return nil
                    }
                    let attempt = self.restartAttempts
                    self.restartAttempts += 1
                    // Terminate sibling processes cleanly so the supervisor respawns a fresh consistent set
                    self.terminateActiveProcessesLocked()
                    return min(4.0, 0.8 * Double(1 << min(attempt, 3)))
                }

                if let delay = restartDelay {
                    self.scheduleDiscoverAndSpawn(
                        token: token,
                        serial: serial,
                        adb: adb,
                        initialDelaySec: delay,
                        onPhysicalTouch: onPhysicalTouch
                    )
                }
            }

            do {
                try proc.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                proc.terminationHandler = nil
                lock.withLock {
                    activeProcesses.removeAll { $0 === proc }
                }
            }
        }
    }

    private func terminateActiveProcessesLocked() {
        let procs = activeProcesses
        activeProcesses.removeAll()
        for proc in procs {
            proc.terminationHandler = nil
            if let pipe = proc.standardOutput as? Pipe {
                pipe.fileHandleForReading.readabilityHandler = nil
            }
            if proc.isRunning {
                proc.terminate()
            }
        }
    }

    private func stopLocked() {
        sessionToken &+= 1
        supervisorTask?.cancel()
        supervisorTask = nil
        terminateActiveProcessesLocked()
    }
}
