import Foundation
import QuartzCore

private final class LockedIndicatorLineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var splitter = PhysicalTouchLineSplitter()

    func push(_ chunk: String) -> [String] {
        lock.withLock { splitter.push(chunk) }
    }
}

/// Displays a single, silent, tappable native Android status-bar icon & notification ("Glance")
/// while mirroring is active, with ZERO Android APK installation required.
///
/// Features & reliability:
/// - Runs our tiny bundled `glance-indicator.jar` via `adb shell -T "trap '' HUP; ... exec app_process ..."`.
/// - The Android helper posts a single silent notification (`IMPORTANCE_DEFAULT` with null sound
///   and vibration disabled so the Glance status-bar icon is always visible without making noise) with
///   `"android.substName" = "Glance"`, a live elapsed chronometer, and 1-tap stop (`FLAG_AUTO_CANCEL` +
///   `NotificationListenerService.registerAsSystemService`).
/// - Tapping the notification on the phone immediately dismisses it (`REASON_CLICK`), emits
///   `GLANCE_INDICATOR_STOP_REQUESTED` back to Glance on Mac, and cleanly disconnects mirroring.
/// - On Mac-side disconnect (`stop()`), Glance sends `"q\n"` and closes stdin; on abrupt Wi-Fi drop or
///   crash, `adbd` closes the stdin pipe (`EOF`) while `trap '' HUP` lets the helper cancel the
///   notification and unregister its listener directly on the phone before exiting with zero orphans.
public final class PhoneMirroringIndicator: @unchecked Sendable {
    public static let remoteJarPath = "/data/local/tmp/glance-indicator.jar"
    public static let stopRequestedMarker = "GLANCE_INDICATOR_STOP_REQUESTED"

    private let lock = NSLock()
    private var activeProcess: Process?
    private var activeStdinPipe: Pipe?
    private var activeStdoutPipe: Pipe?
    private var supervisorTask: Task<Void, Never>?
    private var pushedSerials: Set<String> = []
    private var sessionToken: UInt64 = 0
    private var restartAttempts: Int = 0
    private var hasSignaledStopForToken = false

    private static let maxRestartAttempts = 6

    public init() {}

    deinit {
        stop()
    }

    // MARK: - Pure, Unit-Tested Helpers

    /// Encodes a localized UTF-8 string into standard Base64 (`[A-Za-z0-9+/=]`) so titles and
    /// subtitles in any language (Arabic, Chinese, Cyrillic, Turkish, etc.) pass safely through
    /// Android's `/system/bin/sh` with zero quoting or shell-injection risk.
    public static func encodeBase64UTF8(_ value: String) -> String {
        Data(value.utf8).base64EncodedString()
    }

    /// Builds the exact remote `adb shell -T` command line using Base64-encoded UTF-8 arguments
    /// and `trap '' HUP` so abrupt disconnects deliver clean stdin EOF for guaranteed on-device cancel.
    public static func buildShellCommand(
        remoteJarPath: String = PhoneMirroringIndicator.remoteJarPath,
        title: String,
        subtitle: String,
        appName: String = "Glance"
    ) -> String {
        let titleB64 = encodeBase64UTF8(title)
        let textB64 = encodeBase64UTF8(subtitle)
        let appB64 = encodeBase64UTF8(appName)
        return "trap '' HUP; CLASSPATH=\(remoteJarPath) exec app_process / com.glance.indicator.Main hold-b64 \(titleB64) \(textB64) \(appB64)"
    }

    /// Returns `true` when an output line from `glance-indicator.jar` signals that the user tapped
    /// the Glance notification on their Android phone to stop mirroring.
    public static func isRemoteStopSignalLine(_ rawLine: String) -> Bool {
        rawLine
            .replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines) == stopRequestedMarker
    }

    // MARK: - Live Lifecycle

    public func start(
        serial: String,
        adb: ADBService,
        title: String,
        subtitle: String,
        appName: String = "Glance",
        onRemoteStopRequested: (@Sendable () -> Void)? = nil
    ) {
        guard let jarURL = adb.tools.indicatorJarURL else { return }

        let token: UInt64 = lock.withLock {
            stopLocked()
            sessionToken &+= 1
            restartAttempts = 0
            hasSignaledStopForToken = false
            return sessionToken
        }

        schedulePushAndSpawn(
            token: token,
            serial: serial,
            adb: adb,
            jarURL: jarURL,
            title: title,
            subtitle: subtitle,
            appName: appName,
            initialDelaySec: 0,
            onRemoteStopRequested: onRemoteStopRequested
        )
    }

    /// Cleanly dismisses the phone notification and stops the helper process.
    public func stop() {
        lock.withLock {
            stopLocked()
        }
    }

    private func schedulePushAndSpawn(
        token: UInt64,
        serial: String,
        adb: ADBService,
        jarURL: URL,
        title: String,
        subtitle: String,
        appName: String,
        initialDelaySec: Double,
        onRemoteStopRequested: (@Sendable () -> Void)?
    ) {
        let adbURL = adb.tools.adbURL
        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            if initialDelaySec > 0 {
                try? await Task.sleep(nanoseconds: UInt64(initialDelaySec * 1_000_000_000))
            }
            guard !Task.isCancelled, self.isTokenActive(token) else { return }

            let needsPush: Bool = self.lock.withLock { !self.pushedSerials.contains(serial) }
            if needsPush {
                let ok = await adb.pushIndicatorJar(serial: serial, localURL: jarURL, remotePath: Self.remoteJarPath)
                guard !Task.isCancelled, self.isTokenActive(token) else { return }
                if ok {
                    self.lock.withLock { _ = self.pushedSerials.insert(serial) }
                } else {
                    self.scheduleRetryIfAllowed(
                        token: token,
                        serial: serial,
                        adb: adb,
                        jarURL: jarURL,
                        title: title,
                        subtitle: subtitle,
                        appName: appName,
                        uptime: 0,
                        onRemoteStopRequested: onRemoteStopRequested
                    )
                    return
                }
            }

            self.spawnIndicatorProcess(
                token: token,
                serial: serial,
                adb: adb,
                adbURL: adbURL,
                jarURL: jarURL,
                title: title,
                subtitle: subtitle,
                appName: appName,
                onRemoteStopRequested: onRemoteStopRequested
            )
        }

        lock.withLock {
            if sessionToken == token && !hasSignaledStopForToken {
                supervisorTask?.cancel()
                supervisorTask = task
            } else {
                task.cancel()
            }
        }
    }

    private func isTokenActive(_ token: UInt64) -> Bool {
        lock.withLock { sessionToken == token && !hasSignaledStopForToken }
    }

    private func spawnIndicatorProcess(
        token: UInt64,
        serial: String,
        adb: ADBService,
        adbURL: URL,
        jarURL: URL,
        title: String,
        subtitle: String,
        appName: String,
        onRemoteStopRequested: (@Sendable () -> Void)?
    ) {
        let cmd = Self.buildShellCommand(
            remoteJarPath: Self.remoteJarPath,
            title: title,
            subtitle: subtitle,
            appName: appName
        )

        let proc = Process()
        proc.executableURL = adbURL
        // `-T` disables PTY allocation so closing stdin delivers clean EOF without SIGHUP killing the helper
        proc.arguments = ["-s", serial, "shell", "-T", cmd]

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        let lineSplitter = LockedIndicatorLineSplitter()

        let shouldRun: Bool = lock.withLock {
            guard sessionToken == token && !hasSignaledStopForToken else { return false }
            terminateActiveProcessLocked()
            activeProcess = proc
            activeStdinPipe = inPipe
            activeStdoutPipe = outPipe
            return true
        }
        guard shouldRun else {
            try? inPipe.fileHandleForWriting.close()
            return
        }

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            guard let self, let chunk = String(data: data, encoding: .utf8) else { return }
            for line in lineSplitter.push(chunk) {
                if Self.isRemoteStopSignalLine(line) {
                    let shouldInvoke: Bool = self.lock.withLock {
                        guard self.sessionToken == token, !self.hasSignaledStopForToken else {
                            return false
                        }
                        self.hasSignaledStopForToken = true
                        self.stopLocked()
                        return true
                    }
                    if shouldInvoke {
                        onRemoteStopRequested?()
                    }
                    return
                }
            }
        }

        let spawnTime = CACurrentMediaTime()
        proc.terminationHandler = { [weak self] exitedProc in
            guard let self else { return }
            let uptime = CACurrentMediaTime() - spawnTime
            let shouldRetry: Bool = self.lock.withLock {
                if self.activeProcess === exitedProc {
                    self.activeStdoutPipe?.fileHandleForReading.readabilityHandler = nil
                    self.activeProcess = nil
                    self.activeStdinPipe = nil
                    self.activeStdoutPipe = nil
                }
                guard self.sessionToken == token, !self.hasSignaledStopForToken else { return false }
                if uptime < 2.0 {
                    // Android may have rebooted & cleared /data/local/tmp; force re-push on retry
                    self.pushedSerials.remove(serial)
                }
                return true
            }
            if shouldRetry {
                self.scheduleRetryIfAllowed(
                    token: token,
                    serial: serial,
                    adb: adb,
                    jarURL: jarURL,
                    title: title,
                    subtitle: subtitle,
                    appName: appName,
                    uptime: uptime,
                    onRemoteStopRequested: onRemoteStopRequested
                )
            }
        }

        do {
            try proc.run()
        } catch {
            proc.terminationHandler = nil
            outPipe.fileHandleForReading.readabilityHandler = nil
            try? inPipe.fileHandleForWriting.close()
            lock.withLock {
                if activeProcess === proc {
                    activeProcess = nil
                    activeStdinPipe = nil
                    activeStdoutPipe = nil
                }
            }
        }
    }

    private func scheduleRetryIfAllowed(
        token: UInt64,
        serial: String,
        adb: ADBService,
        jarURL: URL,
        title: String,
        subtitle: String,
        appName: String,
        uptime: Double,
        onRemoteStopRequested: (@Sendable () -> Void)?
    ) {
        let delay: Double? = lock.withLock {
            guard sessionToken == token, !hasSignaledStopForToken else { return nil }
            if uptime >= 15.0 {
                restartAttempts = 0
            }
            guard restartAttempts < Self.maxRestartAttempts else { return nil }
            let attempt = restartAttempts
            restartAttempts += 1
            return min(5.0, 1.0 * Double(1 << min(attempt, 2)))
        }
        if let delay {
            schedulePushAndSpawn(
                token: token,
                serial: serial,
                adb: adb,
                jarURL: jarURL,
                title: title,
                subtitle: subtitle,
                appName: appName,
                initialDelaySec: delay,
                onRemoteStopRequested: onRemoteStopRequested
            )
        }
    }

    private func terminateActiveProcessLocked() {
        let proc = activeProcess
        let inPipe = activeStdinPipe
        let outPipe = activeStdoutPipe
        activeProcess = nil
        activeStdinPipe = nil
        activeStdoutPipe = nil

        proc?.terminationHandler = nil
        outPipe?.fileHandleForReading.readabilityHandler = nil

        // Signal graceful cancel via stdin ("q\n" + EOF) so the Android helper cancels the notification in < 10 ms
        if let writeHandle = inPipe?.fileHandleForWriting {
            try? writeHandle.write(contentsOf: Data("q\n".utf8))
            try? writeHandle.close()
        }

        // Safety fallback in case the pipe was already dead on a broken Wi-Fi socket
        if let proc, proc.isRunning {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) {
                if proc.isRunning {
                    proc.terminate()
                }
            }
        }
    }

    private func stopLocked() {
        sessionToken &+= 1
        supervisorTask?.cancel()
        supervisorTask = nil
        terminateActiveProcessLocked()
    }
}
