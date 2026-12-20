import Foundation
import QuartzCore

/// Incrementally decodes length-prefixed frames from `adb track-devices -l`
/// (`<4-hex-byte-length><utf8-device-list>`), emitting parsed `[AndroidDevice]` snapshots
/// cleanly even when chunks split across packet boundaries.
public struct ADBTrackDevicesFrameDecoder: Sendable {
    private var buffer = Data()

    public init() {}

    public mutating func push(_ chunk: Data) -> [[AndroidDevice]] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        var snapshots: [[AndroidDevice]] = []
        while buffer.count >= 4 {
            let headerData = buffer.prefix(4)
            guard let headerStr = String(data: headerData, encoding: .ascii),
                  let payloadLen = Int(headerStr, radix: 16),
                  payloadLen >= 0,
                  payloadLen <= 1_048_576 else {
                // Resync cleanly if an unexpected header ever arrives
                buffer.removeAll(keepingCapacity: true)
                break
            }

            let totalNeeded = 4 + payloadLen
            guard buffer.count >= totalNeeded else { break }

            let payloadData = buffer.subdata(in: 4..<totalNeeded)
            buffer.removeSubrange(0..<totalNeeded)

            if payloadLen == 0 {
                snapshots.append([])
            } else if let text = String(data: payloadData, encoding: .utf8) {
                snapshots.append(ADBService.parseDevicesOutput(text))
            }
        }
        return snapshots
    }
}

/// Pure, unit-tested state machine that decides when a newly plugged-in USB-C Android device
/// should trigger an automatic handoff from an active Wi-Fi mirroring session.
///
/// Key guarantees:
/// - Captures a baseline of already-plugged USB cables when Wi-Fi mirroring begins so using
///   1-Click "Go Wi-Fi" while the cable is still attached NEVER bounces immediately back to USB.
/// - If that baseline cable is later unplugged and re-plugged, it becomes eligible to trigger.
/// - Matches by exact hardware `ro.serialno` when available (safe even with two identical phones!),
///   falling back to `modelCode`/`deviceCode` when `ro.serialno` is unavailable.
public struct USBHandoffStateMachine: Sendable {
    public let targetHardwareSerial: String?
    public let targetModelCode: String?
    public let targetDeviceCode: String?

    private var hasCapturedBaseline = false
    private var ignoredInitialUSBSerials: Set<String> = []
    private var hasTriggered = false

    public init(
        targetHardwareSerial: String?,
        targetModelCode: String? = nil,
        targetDeviceCode: String? = nil
    ) {
        let trimmedSerial = targetHardwareSerial?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.targetHardwareSerial = (trimmedSerial?.isEmpty == false) ? trimmedSerial : nil
        self.targetModelCode = targetModelCode
        self.targetDeviceCode = targetDeviceCode
    }

    public mutating func processSnapshot(_ devices: [AndroidDevice]) -> AndroidDevice? {
        guard !hasTriggered else { return nil }

        let readyUSB = devices.filter { $0.transport == .usb && $0.state.isReady }
        let readyUSBSerials = Set(readyUSB.map(\.serial))

        if !hasCapturedBaseline {
            hasCapturedBaseline = true
            ignoredInitialUSBSerials = readyUSBSerials
            return nil
        }

        // Once a cable that was attached at baseline is unplugged, stop ignoring it so re-plugging triggers handoff
        ignoredInitialUSBSerials.formIntersection(readyUSBSerials)

        for candidate in readyUSB {
            if ignoredInitialUSBSerials.contains(candidate.serial) {
                continue
            }
            if matchesTarget(candidate) {
                hasTriggered = true
                return candidate
            }
        }
        return nil
    }

    private func matchesTarget(_ usb: AndroidDevice) -> Bool {
        if let targetHardwareSerial {
            return usb.serial.caseInsensitiveCompare(targetHardwareSerial) == .orderedSame
        }
        if let targetModelCode, let usbModel = usb.modelCode {
            if usbModel.caseInsensitiveCompare(targetModelCode) != .orderedSame {
                return false
            }
            if let targetDeviceCode, let usbDevice = usb.deviceCode {
                return usbDevice.caseInsensitiveCompare(targetDeviceCode) == .orderedSame
            }
            return true
        }
        return true
    }
}

private final class LockedUSBHandoffProcessor: @unchecked Sendable {
    private let lock = NSLock()
    private var decoder = ADBTrackDevicesFrameDecoder()
    private var stateMachine: USBHandoffStateMachine

    init(stateMachine: USBHandoffStateMachine) {
        self.stateMachine = stateMachine
    }

    func process(_ chunk: Data) -> AndroidDevice? {
        lock.withLock {
            for snapshot in decoder.push(chunk) {
                if let matched = stateMachine.processSnapshot(snapshot) {
                    return matched
                }
            }
            return nil
        }
    }
}

/// Event-driven USB-C hot-plug monitor backed by `adb track-devices -l` (local `127.0.0.1:5037` only).
///
/// Runs ONLY while mirroring over Wi-Fi:
/// - Zero Wi-Fi traffic and zero polling (blocks at 0% CPU until the local ADB server pushes a change).
/// - Automatically switches the active Wi-Fi session to USB-C the instant the same phone is plugged in.
/// - Stops immediately once switched to USB-C, so unplugging USB-C later disconnects cleanly as usual.
public final class USBHandoffMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcess: Process?
    private var activeStdoutPipe: Pipe?
    private var supervisorTask: Task<Void, Never>?
    private var sessionToken: UInt64 = 0
    private var hasTriggeredForToken = false
    private var restartAttempts = 0

    private static let maxRestartAttempts = 6

    public init() {}

    deinit {
        stop()
    }

    public func start(
        wifiDevice: AndroidDevice,
        adb: ADBService,
        onUSBDevicePluggedIn: @escaping @Sendable (AndroidDevice) -> Void
    ) {
        let token: UInt64 = lock.withLock {
            stopLocked()
            sessionToken &+= 1
            hasTriggeredForToken = false
            restartAttempts = 0
            return sessionToken
        }

        scheduleStart(
            token: token,
            wifiDevice: wifiDevice,
            adb: adb,
            initialDelaySec: 0,
            onUSBDevicePluggedIn: onUSBDevicePluggedIn
        )
    }

    public func stop() {
        lock.withLock {
            stopLocked()
        }
    }

    private func scheduleStart(
        token: UInt64,
        wifiDevice: AndroidDevice,
        adb: ADBService,
        initialDelaySec: Double,
        onUSBDevicePluggedIn: @escaping @Sendable (AndroidDevice) -> Void
    ) {
        let adbURL = adb.tools.adbURL
        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            if initialDelaySec > 0 {
                try? await Task.sleep(nanoseconds: UInt64(initialDelaySec * 1_000_000_000))
            }
            guard !Task.isCancelled, self.isTokenArmed(token) else { return }

            // Fetch real hardware serial (`ro.serialno`) once (cached per serial in ADBService)
            let hwSerial = await adb.fetchHardwareSerial(serial: wifiDevice.serial)
            guard !Task.isCancelled, self.isTokenArmed(token) else { return }

            let machine = USBHandoffStateMachine(
                targetHardwareSerial: hwSerial,
                targetModelCode: wifiDevice.modelCode,
                targetDeviceCode: wifiDevice.deviceCode
            )
            self.spawnTracker(
                token: token,
                wifiDevice: wifiDevice,
                adb: adb,
                adbURL: adbURL,
                stateMachine: machine,
                onUSBDevicePluggedIn: onUSBDevicePluggedIn
            )
        }

        lock.withLock {
            if sessionToken == token && !hasTriggeredForToken {
                supervisorTask?.cancel()
                supervisorTask = task
            } else {
                task.cancel()
            }
        }
    }

    private func isTokenArmed(_ token: UInt64) -> Bool {
        lock.withLock { sessionToken == token && !hasTriggeredForToken }
    }

    private func spawnTracker(
        token: UInt64,
        wifiDevice: AndroidDevice,
        adb: ADBService,
        adbURL: URL,
        stateMachine: USBHandoffStateMachine,
        onUSBDevicePluggedIn: @escaping @Sendable (AndroidDevice) -> Void
    ) {
        let proc = Process()
        proc.executableURL = adbURL
        proc.arguments = ["track-devices", "-l"]
        proc.standardInput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        let outPipe = Pipe()
        proc.standardOutput = outPipe
        let processor = LockedUSBHandoffProcessor(stateMachine: stateMachine)

        let shouldRun: Bool = lock.withLock {
            guard sessionToken == token && !hasTriggeredForToken else { return false }
            terminateActiveProcessLocked()
            activeProcess = proc
            activeStdoutPipe = outPipe
            return true
        }
        guard shouldRun else { return }

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            guard let self, let matchedUSB = processor.process(data) else { return }

            let shouldFire: Bool = self.lock.withLock {
                guard self.sessionToken == token, !self.hasTriggeredForToken else { return false }
                self.hasTriggeredForToken = true
                self.stopLocked()
                return true
            }
            if shouldFire {
                onUSBDevicePluggedIn(matchedUSB)
            }
        }

        let spawnTime = CACurrentMediaTime()
        proc.terminationHandler = { [weak self] exitedProc in
            guard let self else { return }
            let uptime = CACurrentMediaTime() - spawnTime
            let delay: Double? = self.lock.withLock {
                if self.activeProcess === exitedProc {
                    self.activeStdoutPipe?.fileHandleForReading.readabilityHandler = nil
                    self.activeProcess = nil
                    self.activeStdoutPipe = nil
                }
                guard self.sessionToken == token, !self.hasTriggeredForToken else { return nil }
                if uptime >= 15.0 {
                    self.restartAttempts = 0
                }
                guard self.restartAttempts < Self.maxRestartAttempts else { return nil }
                let attempt = self.restartAttempts
                self.restartAttempts += 1
                return min(4.0, 0.8 * Double(1 << min(attempt, 2)))
            }
            if let delay {
                self.scheduleStart(
                    token: token,
                    wifiDevice: wifiDevice,
                    adb: adb,
                    initialDelaySec: delay,
                    onUSBDevicePluggedIn: onUSBDevicePluggedIn
                )
            }
        }

        do {
            try proc.run()
        } catch {
            proc.terminationHandler = nil
            outPipe.fileHandleForReading.readabilityHandler = nil
            lock.withLock {
                if activeProcess === proc {
                    activeProcess = nil
                    activeStdoutPipe = nil
                }
            }
        }
    }

    private func terminateActiveProcessLocked() {
        let proc = activeProcess
        let outPipe = activeStdoutPipe
        activeProcess = nil
        activeStdoutPipe = nil

        proc?.terminationHandler = nil
        outPipe?.fileHandleForReading.readabilityHandler = nil
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    private func stopLocked() {
        sessionToken &+= 1
        supervisorTask?.cancel()
        supervisorTask = nil
        terminateActiveProcessLocked()
    }
}
