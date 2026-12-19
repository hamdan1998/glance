import Foundation
import QuartzCore

/// Monitors the connected Android device's real hardware touchscreen kernel node (`/dev/input/event*`)
/// ONLY while Glance has powered off the physical display (`isPhoneScreenOff == true`).
///
/// Why this works cleanly with zero false positives:
/// - Glance's Mac mouse/trackpad clicks are injected in software via `InputManager` and NEVER emit
///   Linux kernel `/dev/input/event*` events.
/// - Physical finger or stylus touches on the phone's actual glass immediately emit hardware
///   `BTN_TOUCH DOWN` / `ABS_MT_POSITION_X` / `KEY_WAKEUP DOWN` events (< 5 ms), while sleeping
///   at 0% CPU and 0 bytes/sec of network traffic when idle.
/// - Uses `adb shell -tt exec getevent -q -l <eventPath>` for guaranteed instant PTY line-buffering
///   and zero orphan process teardown on `stop()`.
public final class PhysicalTouchWakeMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcesses: [Process] = []
    private var discoveryTask: Task<Void, Never>?
    private var cachedTouchPathsBySerial: [String: [String]] = [:]
    private var sessionToken: UInt64 = 0
    private var hasTriggeredForCurrentArm = false
    private var armedAfterMediaTime: Double = 0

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
    /// or low-power tap-to-wake event (ignoring finger lift `UP`, palm/grip metadata, and `SYN_REPORT`).
    public static func isPhysicalTouchTriggerLine(_ rawLine: String) -> Bool {
        let line = rawLine
            .replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return false }

        // 1. Explicit touch down (`EV_KEY BTN_TOUCH DOWN` or hex `0001 014a 00000001`)
        if line.contains("BTN_TOUCH") {
            return line.contains("DOWN") || line.hasSuffix(" 00000001")
        }

        // 2. Low-power touch-IC tap-to-wake (`EV_KEY KEY_WAKEUP DOWN` or hex `0001 008f 00000001`)
        if line.contains("KEY_WAKEUP") {
            return line.contains("DOWN") || line.hasSuffix(" 00000001")
        }

        // 3. Active multi-touch coordinate report (covers Type-A/B touchscreens that omit BTN_TOUCH)
        if line.contains("ABS_MT_POSITION_X") || line.contains("ABS_MT_POSITION_Y") {
            return true
        }

        // 4. Raw hex fallback if labels aren't printed
        if line.hasPrefix("0001 014a 00000001") || line.hasPrefix("0001 008f 00000001") {
            return true
        }

        return false
    }

    // MARK: - Live Lifecycle

    /// Begins listening for a physical touch on `serial`. Calls `onPhysicalTouch` at most once
    /// and automatically tears down the kernel listener immediately afterward.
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
            armedAfterMediaTime = CACurrentMediaTime() + max(0.0, armDelaySec)
            return sessionToken
        }

        let cachedPaths: [String]? = lock.withLock { cachedTouchPathsBySerial[serial] }
        let adbURL = adb.tools.adbURL

        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let paths: [String]
            if let cachedPaths, !cachedPaths.isEmpty {
                paths = cachedPaths
            } else {
                let discovered = await adb.discoverTouchInputDevicePaths(serial: serial)
                if !discovered.isEmpty {
                    self.lock.withLock {
                        self.cachedTouchPathsBySerial[serial] = discovered
                    }
                }
                paths = discovered
            }

            guard !Task.isCancelled, !paths.isEmpty else { return }
            self.spawnMonitors(
                token: token,
                serial: serial,
                adbURL: adbURL,
                eventPaths: paths,
                onPhysicalTouch: onPhysicalTouch
            )
        }

        lock.withLock {
            if sessionToken == token {
                discoveryTask = task
            } else {
                task.cancel()
            }
        }
    }

    /// Immediately stops all active `getevent` monitors with zero orphan processes left on Android.
    public func stop() {
        lock.withLock {
            stopLocked()
        }
    }

    private func spawnMonitors(
        token: UInt64,
        serial: String,
        adbURL: URL,
        eventPaths: [String],
        onPhysicalTouch: @escaping @Sendable () -> Void
    ) {
        for path in eventPaths {
            guard Self.isSafeEventDevicePath(path) else { continue }

            let proc = Process()
            proc.executableURL = adbURL
            // `-tt` allocates a PTY on Android so `getevent` flushes every line immediately (< 1 ms)
            // and `exec` ensures `adbd` sends SIGHUP directly to `getevent` on close (zero orphans!).
            proc.arguments = ["-s", serial, "shell", "-tt", "exec getevent -q -l \(path)"]
            proc.standardInput = FileHandle.nullDevice

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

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
                for line in chunk.components(separatedBy: .newlines) {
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

            do {
                try proc.run()
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
            }
        }
    }

    private func stopLocked() {
        discoveryTask?.cancel()
        discoveryTask = nil
        let procs = activeProcesses
        activeProcesses.removeAll()
        for proc in procs {
            if let pipe = proc.standardOutput as? Pipe {
                pipe.fileHandleForReading.readabilityHandler = nil
            }
            if proc.isRunning {
                proc.terminate()
            }
        }
    }
}
