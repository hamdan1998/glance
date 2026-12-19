import Foundation
import SwiftUI
import AppKit
import QuartzCore
import GlanceCore

@MainActor
@Observable
public final class MirrorStore {
    // Tools & discovery
    public private(set) var adb: ADBService?
    public private(set) var toolError: String?
    public private(set) var devices: [AndroidDevice] = []
    public private(set) var mdnsServices: [MDNSADBService] = []
    public private(set) var isScanning: Bool = false

    // Saved Wi-Fi devices
    public private(set) var savedWiFiDevices: [SavedWiFiDevice] = []

    // Settings (auto-persisted; stream-affecting changes auto-apply smoothly!)
    public var settings: MirrorSettings {
        didSet {
            saveSettings()
            if oldValue.alwaysOnTop != settings.alwaysOnTop {
                onAlwaysOnTopChanged?(settings.alwaysOnTop || settings.windowScale.usesFullDisplayHeight)
            }
            if oldValue.windowScale != settings.windowScale {
                onAlwaysOnTopChanged?(settings.alwaysOnTop || settings.windowScale.usesFullDisplayHeight)
                onWindowLayoutChanged?()
            }
            if oldValue.pinTopBar != settings.pinTopBar {
                onWindowLayoutChanged?()
            }
            if oldValue.wakeScreenOnPhysicalTouch != settings.wakeScreenOnPhysicalTouch {
                updatePhysicalTouchWakeMonitor()
            }
            if oldValue.audioVolume != settings.audioVolume {
                activeSession?.setAudioVolume(Float(settings.audioVolume))
            }
            if oldValue.videoPacingMode != settings.videoPacingMode {
                let isWireless = activeDevice?.transport != .usb
                metalRenderer.configurePacing(isWireless: isWireless, mode: settings.videoPacingMode)
            }
            if oldValue.streamSignature != settings.streamSignature,
               let active = activeDevice {
                scheduleLiveStreamReconnect(for: active)
            }
        }
    }

    // Active session state
    public private(set) var connectionState: MirrorConnectionState = .idle
    public private(set) var metrics: StreamMetrics = StreamMetrics()
    public private(set) var videoWidth: Int = 1440
    public private(set) var videoHeight: Int = 3120
    public private(set) var isPhoneScreenOff: Bool = false
    public private(set) var isSwitchingToWiFi: Bool = false
    public private(set) var isAudioMuted: Bool = false
    public private(set) var isRecording: Bool = false
    public private(set) var recordingElapsedSeconds: Int = 0
    public private(set) var isTransferringFiles: Bool = false
    public private(set) var transferStatusText: String?
    public private(set) var batteryStatus: BatteryStatus?

    // UI sheets & transient feedback
    public var isShowingWirelessSheet: Bool = false
    public var isShowingAboutSheet: Bool = false
    public var isShowingSettingsPopover: Bool = false
    public var isShowingTransferPopover: Bool = false
    public var isShowingToolsPopover: Bool = false
    public var isShowingAppLauncherPopover: Bool = false
    public private(set) var isRunningOCR: Bool = false
    public private(set) var isPhoneDarkMode: Bool = false
    public private(set) var isPhoneShowTouches: Bool = false
    public private(set) var installedApps: [AndroidInstalledApp] = []
    public private(set) var isLoadingApps: Bool = false
    public private(set) var toastMessage: String?
    public private(set) var toastSymbol: String = "checkmark.circle.fill"

    // Zero-copy 120 Hz Metal NV12 GPU renderer (completely off the main thread!)
    public let metalRenderer = MetalVideoRenderer()
    private let physicalTouchWakeMonitor = PhysicalTouchWakeMonitor()

    // Window callbacks
    public var onAlwaysOnTopChanged: ((Bool) -> Void)?
    public var onWindowLayoutChanged: (() -> Void)?

    public private(set) var activeSession: ScrcpySession?
    private var pollingTask: Task<Void, Never>?
    private var batteryTask: Task<Void, Never>?
    private var recordingTimerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var autoReconnectTask: Task<Void, Never>?
    private var lastManuallyDisconnectedSerial: String?
    private var lastSyncedClipboardText: String = ""
    private var lastTelemetryLogTime: CFAbsoluteTime = 0
    private var cachedAppsSerial: String?
    private var didEnablePhoneShowTouches = false

    private static let settingsKey = "com.androidmirror.settings.v10"
    private static let savedWiFiKey = "com.s25mirror.savedWiFi.v1"

    public var isLandscape: Bool {
        videoWidth > videoHeight
    }

    public var videoAspectRatio: CGFloat {
        guard videoWidth > 0, videoHeight > 0 else { return 1440.0 / 3120.0 }
        return CGFloat(videoWidth) / CGFloat(videoHeight)
    }

    public var activeDevice: AndroidDevice? {
        if case .mirroring(let device, _, _) = connectionState {
            return device
        }
        return nil
    }

    public var readyUSBDevice: AndroidDevice? {
        devices.first(where: { $0.transport == .usb && $0.state.isReady })
    }

    public init() {
        self.settings = Self.loadSettings()
        self.savedWiFiDevices = Self.loadSavedWiFi()

        do {
            let tools = try ToolLocator.locate()
            self.adb = ADBService(tools: tools)
            startDevicePolling()
        } catch {
            self.toolError = error.localizedDescription
        }
    }

    // MARK: - Polling & Discovery (Automatically Paused While Mirroring!)

    public func startDevicePolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                // CRITICAL: Never poll ADB or mDNS while actively connecting or mirroring.
                // Polling over Wi-Fi ADB creates head-of-line TCP stalls every cycle.
                if self.connectionState == .idle {
                    await self.refreshDevices(silent: true)
                }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
    }

    public func refreshDevices(silent: Bool = false) async {
        guard let adb else { return }
        if !silent { isScanning = true }
        defer { if !silent { isScanning = false } }

        async let fetchedDevices = (try? adb.listDevices()) ?? []
        async let fetchedMDNS = adb.listMDNSServices()

        let (newDevices, newMDNS) = await (fetchedDevices, fetchedMDNS)
        self.devices = newDevices
        self.mdnsServices = newMDNS

        if let lastSerial = lastManuallyDisconnectedSerial,
           !newDevices.contains(where: { $0.serial == lastSerial }) {
            lastManuallyDisconnectedSerial = nil
        }

        if settings.autoConnectUSB,
           connectionState == .idle,
           let usb = newDevices.first(where: { $0.transport == .usb && $0.state.isReady }),
           usb.serial != lastManuallyDisconnectedSerial {
            await connect(to: usb)
        }
    }

    // MARK: - Mirroring Lifecycle

    public func connect(to device: AndroidDevice) async {
        guard let adb else {
            connectionState = .error(toolError ?? "ADB tools unavailable.")
            return
        }
        guard device.state.isReady else {
            connectionState = .error(device.state.statusText)
            return
        }

        stopSessionInternal(markManual: false)
        metalRenderer.clear()

        isPhoneScreenOff = settings.turnScreenOffOnStart
        metrics = StreamMetrics()

        // Automatically upgrade slow Wireless Debugging TLS (~4.5 Mbps) to High-Speed Direct Wi-Fi TCP (~27 Mbps)
        // cable-free before starting the stream so Wi-Fi mirroring gets 6× bandwidth with zero extra clicks!
        var targetDevice = device
        if device.transport == .wifi && device.isMDNSWireless {
            connectionState = .connecting(deviceName: device.displayName, step: "Boosting Wi-Fi to High-Speed Direct mode…")
            if let upgraded = try? await adb.switchUSBDeviceToWiFi(serial: device.serial, port: 5555) {
                let saved = SavedWiFiDevice(host: upgraded.host, port: upgraded.port, displayName: device.displayName)
                rememberWiFiDevice(saved)
                targetDevice = AndroidDevice(
                    serial: upgraded.address,
                    state: .device,
                    transport: .wifi,
                    modelCode: device.modelCode,
                    productCode: device.productCode,
                    deviceCode: device.deviceCode,
                    marketName: device.displayName
                )
            }
        }

        connectionState = .connecting(deviceName: targetDevice.displayName, step: "Initializing…")

        let session = ScrcpySession(
            device: targetDevice,
            settings: settings,
            adb: adb,
            renderer: metalRenderer
        )
        session.delegate = self
        self.activeSession = session

        do {
            try await session.start()
            if targetDevice.transport == .wifi {
                rememberWiFiAddress(targetDevice.serial, displayName: targetDevice.displayName)
            }
        } catch {
            if self.activeSession === session {
                session.stop()
                self.activeSession = nil
                self.connectionState = .error(error.localizedDescription)
                self.onWindowLayoutChanged?()
            }
        }
    }

    public func connectSavedWiFi(_ saved: SavedWiFiDevice) async {
        guard let adb else { return }
        connectionState = .connecting(deviceName: saved.displayName, step: "Connecting over Wi-Fi (\(saved.address))…")
        do {
            try await adb.connectWiFi(address: saved.address)
            let direct = AndroidDevice(
                serial: saved.address,
                state: .device,
                transport: .wifi,
                marketName: saved.displayName
            )
            await connect(to: direct)
        } catch {
            connectionState = .error(error.localizedDescription)
        }
    }

    public func disconnect() {
        autoReconnectTask?.cancel()
        batteryTask?.cancel()
        recordingTimerTask?.cancel()
        if didEnablePhoneShowTouches, let adb, let dev = activeDevice {
            didEnablePhoneShowTouches = false
            isPhoneShowTouches = false
            let serial = dev.serial
            Task { await adb.setShowTouches(serial: serial, enabled: false) }
        }
        if isRecording, let session = activeSession {
            isRecording = false
            recordingElapsedSeconds = 0
            Task { _ = await session.stopRecording() }
        }
        stopSessionInternal(markManual: true)
        physicalTouchWakeMonitor.stop()
        connectionState = .idle
        metrics = StreamMetrics()
        isPhoneScreenOff = false
        isAudioMuted = false
        batteryStatus = nil
        metalRenderer.clear()
        onWindowLayoutChanged?()
        Task { await refreshDevices(silent: true) }
    }

    private func scheduleLiveStreamReconnect(for device: AndroidDevice) {
        autoReconnectTask?.cancel()
        autoReconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self, self.activeDevice?.serial == device.serial else { return }
            self.showToast("Applying stream settings…", symbol: "bolt.fill")
            await self.connect(to: device)
        }
    }

    /// Cable-free 6× speed boost: upgrades a slow TLS-mDNS connection (~4.5 Mbps) to Direct TCP/IP 5555 (~27 Mbps).
    public func boostSlowWiFiToDirectTCP(device: AndroidDevice) async {
        do {
            _ = try await switchUSBToWiFi(sourceDevice: device, autoMirrorAfter: true)
            showToast("Boosted to High-Speed Direct Wi-Fi (6×)", symbol: "bolt.fill")
        } catch {
            showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
        }
    }

    public func dismissError() {
        if case .error = connectionState {
            connectionState = .idle
            onWindowLayoutChanged?()
        }
    }

    public func zoomIn() {
        settings.windowScale = settings.windowScale.nextLarger()
        showToast("Size: \(settings.windowScale.label)", symbol: "arrow.up.left.and.arrow.down.right")
    }

    public func zoomOut() {
        settings.windowScale = settings.windowScale.nextSmaller()
        showToast("Size: \(settings.windowScale.label)", symbol: "arrow.down.right.and.arrow.up.left")
    }

    public func cycleWindowSize() {
        settings.windowScale = settings.windowScale.cycled()
        showToast("Size: \(settings.windowScale.label)", symbol: "rectangle.expand.vertical")
    }

    public func resetWindowSize() {
        settings.windowScale = .doubleXL
        onWindowLayoutChanged?()
    }

    private func stopSessionInternal(markManual: Bool) {
        if markManual, let dev = activeDevice {
            lastManuallyDisconnectedSerial = dev.serial
        }
        physicalTouchWakeMonitor.stop()
        activeSession?.delegate = nil
        activeSession?.stop()
        activeSession = nil
    }

    // MARK: - One-Click USB → Wi-Fi Handoff

    public func switchUSBToWiFi(sourceDevice: AndroidDevice? = nil, autoMirrorAfter: Bool = true) async throws -> SavedWiFiDevice {
        guard let adb else {
            throw ADBError.wirelessConnectFailed("ADB tools unavailable")
        }
        guard let target = sourceDevice ?? activeDevice ?? readyUSBDevice else {
            throw ADBError.wirelessConnectFailed("Connect your Android device with a USB-C cable first.")
        }

        isSwitchingToWiFi = true
        defer { isSwitchingToWiFi = false }

        let wasMirroring = connectionState.isMirroring
        if wasMirroring {
            stopSessionInternal(markManual: false)
            connectionState = .connecting(deviceName: target.displayName, step: "Switching \(target.displayName) to Wi-Fi mode…")
        }

        let result = try await adb.switchUSBDeviceToWiFi(serial: target.serial, port: 5555)
        let saved = SavedWiFiDevice(host: result.host, port: result.port, displayName: target.displayName)
        rememberWiFiDevice(saved)

        if autoMirrorAfter {
            let wifiDevice = AndroidDevice(
                serial: result.address,
                state: .device,
                transport: .wifi,
                modelCode: target.modelCode,
                marketName: target.displayName
            )
            await connect(to: wifiDevice)
            showToast("Connected over Wi-Fi — you can unplug USB-C", symbol: "wifi")
        } else {
            await refreshDevices(silent: true)
            showToast("Wireless ready at \(result.address)", symbol: "wifi")
        }

        return saved
    }

    // MARK: - Cable-Free Android 15/17 Wireless Pairing & Direct Connect

    public func pairWirelessDevice(pairingAddress: String, pairingCode: String) async throws {
        guard let adb else { throw ADBError.wirelessPairFailed("ADB unavailable") }
        try await adb.pairWiFi(address: pairingAddress, pairingCode: pairingCode)
        await refreshDevices(silent: true)
        showToast("Paired with Android device!", symbol: "checkmark.seal.fill")
    }

    public func connectWirelessAddress(_ address: String, displayName: String = "Android Device", startMirroring: Bool = true) async throws {
        guard let adb else { throw ADBError.wirelessConnectFailed("ADB unavailable") }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.contains(":") ? trimmed : "\(trimmed):5555"
        try await adb.connectWiFi(address: normalized)
        rememberWiFiAddress(normalized, displayName: displayName)

        if startMirroring {
            let direct = AndroidDevice(serial: normalized, state: .device, transport: .wifi, marketName: displayName)
            await connect(to: direct)
        } else {
            await refreshDevices(silent: true)
        }
    }

    public func removeSavedWiFi(_ saved: SavedWiFiDevice) {
        savedWiFiDevices.removeAll(where: { $0.id == saved.id })
        persistSavedWiFi()
        if let adb {
            Task { await adb.disconnectWiFi(address: saved.address) }
        }
    }

    // MARK: - Live Device Controls

    public func togglePhoneScreenPower() {
        guard let session = activeSession else { return }
        isPhoneScreenOff.toggle()
        session.setDisplayPower(on: !isPhoneScreenOff)
        updatePhysicalTouchWakeMonitor()
        showToast(
            isPhoneScreenOff
                ? (settings.wakeScreenOnPhysicalTouch ? "Phone display off · touch phone to wake" : "Phone display turned off")
                : "Phone display turned on",
            symbol: isPhoneScreenOff ? "moon.fill" : "sun.max.fill"
        )
    }

    private func updatePhysicalTouchWakeMonitor() {
        guard isPhoneScreenOff,
              settings.wakeScreenOnPhysicalTouch,
              connectionState.isMirroring,
              let adb,
              let device = activeDevice else {
            physicalTouchWakeMonitor.stop()
            return
        }
        physicalTouchWakeMonitor.start(serial: device.serial, adb: adb) { [weak self] in
            Task { @MainActor [weak self] in
                self?.wakePhoneDisplayFromPhysicalTouch()
            }
        }
    }

    private func wakePhoneDisplayFromPhysicalTouch() {
        guard isPhoneScreenOff, let session = activeSession else { return }
        isPhoneScreenOff = false
        physicalTouchWakeMonitor.stop()
        session.setDisplayPower(on: true)
        showToast("Phone display woke on touch", symbol: "hand.tap.fill")
    }

    public func toggleAudioMute() {
        guard let session = activeSession else { return }
        isAudioMuted.toggle()
        session.setAudioMuted(isAudioMuted)
        showToast(
            isAudioMuted ? "Mac audio muted" : "Mac audio unmuted",
            symbol: isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
        )
    }

    // MARK: - Smart Device Tools (Live Screen OCR, Type Clipboard, Dark Mode, Show Touches, App Launcher)

    public func copyTextFromScreenOCR() async {
        guard connectionState.isMirroring else { return }
        guard let cgImage = metalRenderer.snapshotCGImage() else {
            showToast("No video frame ready yet", symbol: "exclamationmark.triangle")
            return
        }
        isRunningOCR = true
        defer { isRunningOCR = false }

        do {
            let result = try await ScreenOCRService.recognizeText(in: cgImage)
            if let otp = result.detectedOTP {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(otp, forType: .string)
                showToast("Copied 2FA code: \(otp)", symbol: "key.fill")
            } else if !result.fullText.isEmpty {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(result.fullText, forType: .string)
                showToast("Copied \(result.lineCount) line\(result.lineCount == 1 ? "" : "s") from screen", symbol: "text.viewfinder")
            } else {
                showToast("No readable text found on screen", symbol: "text.viewfinder")
            }
        } catch {
            showToast("OCR failed: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
        }
    }

    public func typeMacClipboardToPhone() {
        guard let session = activeSession else { return }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            showToast("Mac clipboard is empty", symbol: "keyboard")
            return
        }
        session.sendText(text)
        showToast("Typed clipboard onto device", symbol: "keyboard.fill")
    }

    public func refreshPhoneQuickStates() async {
        guard let adb, let dev = activeDevice else { return }
        async let dark = adb.readDarkMode(serial: dev.serial)
        async let touches = adb.readShowTouches(serial: dev.serial)
        let (isDark, touchesOn) = await (dark, touches)
        if let isDark { self.isPhoneDarkMode = isDark }
        self.isPhoneShowTouches = touchesOn
    }

    public func setPhoneDarkMode(_ enabled: Bool) async {
        guard let adb, let dev = activeDevice else { return }
        isPhoneDarkMode = enabled
        await adb.setDarkMode(serial: dev.serial, enabled: enabled)
        showToast(enabled ? "Android Dark Mode enabled" : "Android Light Mode enabled", symbol: enabled ? "moon.stars.fill" : "sun.max.fill")
    }

    public func setPhoneShowTouches(_ enabled: Bool) async {
        guard let adb, let dev = activeDevice else { return }
        isPhoneShowTouches = enabled
        didEnablePhoneShowTouches = enabled
        await adb.setShowTouches(serial: dev.serial, enabled: enabled)
        showToast(enabled ? "Touch taps visible on phone" : "Touch taps hidden", symbol: "hand.tap.fill")
    }

    public func loadInstalledApps(forceRefresh: Bool = false) async {
        guard let adb, let dev = activeDevice else { return }
        if !forceRefresh && cachedAppsSerial == dev.serial && !installedApps.isEmpty {
            return
        }
        isLoadingApps = true
        defer { isLoadingApps = false }
        do {
            let apps = try await adb.listInstalledApps(serial: dev.serial)
            self.installedApps = apps
            self.cachedAppsSerial = dev.serial
        } catch {
            showToast("Could not load apps: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
        }
    }

    public func launchApp(_ app: AndroidInstalledApp) {
        guard let session = activeSession else { return }
        session.startApp(app.packageName)
        showToast("Opening \(app.name)…", symbol: "app.badge.checkmark")
    }

    // MARK: - Zero-Reencode MP4 Screen Recording

    public func toggleRecording() async {
        guard let session = activeSession else { return }
        if isRecording {
            recordingTimerTask?.cancel()
            isRecording = false
            recordingElapsedSeconds = 0
            if let savedURL = await session.stopRecording() {
                showToast("Saved \(savedURL.lastPathComponent)", symbol: "film.fill")
                NSWorkspace.shared.activateFileViewerSelecting([savedURL])
            } else {
                showToast("Recording stopped", symbol: "stop.circle")
            }
            return
        }

        do {
            let moviesDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Movies/Glance", isDirectory: true)
            try FileManager.default.createDirectory(at: moviesDir, withIntermediateDirectories: true)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let devicePrefix = (activeDevice?.displayName ?? "Android").replacingOccurrences(of: " ", with: "")
            let url = moviesDir.appendingPathComponent("\(devicePrefix)_\(formatter.string(from: Date())).mp4")

            try session.startRecording(to: url)
            isRecording = true
            recordingElapsedSeconds = 0
            showToast("Recording MP4\(settings.audioMode.forwardsToMac ? " + Audio" : "")…", symbol: "record.circle.fill")

            recordingTimerTask?.cancel()
            recordingTimerTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, let self, self.isRecording else { break }
                    self.recordingElapsedSeconds += 1
                }
            }
        } catch {
            showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
        }
    }

    // MARK: - Drag-and-Drop File & APK Transfer + Quick Media Pull

    public func presentFilePickerAndSend() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "Send to Device"
        panel.message = "Select photos, videos, documents, or APK files to send to your Android device."
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            Task { await sendFiles(panel.urls) }
        }
    }

    public func sendFiles(_ urls: [URL]) async {
        guard let adb, let device = activeDevice ?? readyUSBDevice ?? devices.first(where: { $0.state.isReady }) else {
            showToast("Connect an Android device first", symbol: "exclamationmark.triangle.fill")
            return
        }
        guard !urls.isEmpty else { return }

        isTransferringFiles = true
        defer {
            isTransferringFiles = false
            transferStatusText = nil
        }

        var sentCount = 0
        var installedAPKs = 0
        var lastError: String?

        for (index, url) in urls.enumerated() {
            let name = url.lastPathComponent
            let ext = url.pathExtension.lowercased()
            if ext == "apk" {
                transferStatusText = "Installing \(name)…"
                do {
                    try await adb.installAPK(serial: device.serial, apkURL: url)
                    installedAPKs += 1
                } catch {
                    lastError = error.localizedDescription
                }
            } else {
                transferStatusText = urls.count > 1 ? "Sending (\(index + 1)/\(urls.count)) \(name)…" : "Sending \(name)…"
                do {
                    let remotePath = try await adb.pushFileToDevice(serial: device.serial, localURL: url)
                    activeSession?.scanRemoteFile(remotePath)
                    sentCount += 1
                } catch {
                    lastError = error.localizedDescription
                }
            }
        }

        if let lastError, sentCount == 0 && installedAPKs == 0 {
            showToast(lastError, symbol: "exclamationmark.triangle.fill")
        } else if installedAPKs > 0 && sentCount == 0 {
            showToast(installedAPKs == 1 ? "Installed APK on \(device.displayName)" : "Installed \(installedAPKs) APKs", symbol: "checkmark.seal.fill")
        } else if sentCount > 0 {
            let label = sentCount == 1 ? "Sent \(urls.first?.lastPathComponent ?? "file") to \(device.displayName)" : "Sent \(sentCount) files to \(device.displayName)"
            showToast(label, symbol: "arrow.up.circle.fill")
        }
    }

    public func pullLatestFromPhone(_ source: ADBService.PhoneMediaSource) async {
        guard let adb, let device = activeDevice ?? devices.first(where: { $0.state.isReady }) else {
            showToast("Connect an Android device first", symbol: "exclamationmark.triangle.fill")
            return
        }
        isTransferringFiles = true
        transferStatusText = "Pulling latest from \(source.rawValue)…"
        defer {
            isTransferringFiles = false
            transferStatusText = nil
        }

        do {
            let destDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Downloads/Glance", isDirectory: true)
            let localURL = try await adb.pullLatestMedia(serial: device.serial, source: source, destinationDir: destDir)

            let imageExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic"]
            if imageExts.contains(localURL.pathExtension.lowercased()),
               let img = NSImage(contentsOf: localURL) {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([img])
                showToast("Pulled & copied \(localURL.lastPathComponent)", symbol: "photo.fill")
            } else {
                showToast("Saved \(localURL.lastPathComponent)", symbol: "arrow.down.circle.fill")
            }
            NSWorkspace.shared.activateFileViewerSelecting([localURL])
        } catch {
            showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
        }
    }

    public func openMacClipboardURLOnPhone() async {
        guard let adb, let device = activeDevice ?? devices.first(where: { $0.state.isReady }) else { return }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            showToast("Copy an http/https link on Mac first", symbol: "link")
            return
        }
        do {
            try await adb.openURLOnDevice(serial: device.serial, urlString: text)
            showToast("Opened link on \(device.displayName)", symbol: "link.circle.fill")
        } catch {
            showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
        }
    }

    public func openTransfersFolder() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads/Glance", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    public func openRecordingsFolder() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies/Glance", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    private func startBatteryMonitor(for serial: String) {
        batteryTask?.cancel()
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let adb = self.adb, self.connectionState.isMirroring else { break }
                if let status = await adb.fetchBatteryStatus(serial: serial) {
                    self.batteryStatus = status
                }
                // Gentle 60-second cadence so Wi-Fi streaming is never interrupted
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    public func takeScreenshot() async {
        guard let adb, let device = activeDevice else { return }
        do {
            let pngData = try await adb.captureScreenshot(serial: device.serial)
            let picturesDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Pictures/Glance", isDirectory: true)
            try FileManager.default.createDirectory(at: picturesDir, withIntermediateDirectories: true)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let devicePrefix = device.displayName.replacingOccurrences(of: " ", with: "")
            let fileURL = picturesDir.appendingPathComponent("\(devicePrefix)_\(formatter.string(from: Date())).png")
            try pngData.write(to: fileURL)

            if let image = NSImage(data: pngData) {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([image])
            }
            showToast("Screenshot saved & copied", symbol: "camera.fill")
        } catch {
            showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
        }
    }

    public func pasteMacClipboardToPhone() {
        guard let session = activeSession else { return }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            showToast("Mac clipboard is empty", symbol: "doc.on.clipboard")
            return
        }
        lastSyncedClipboardText = text
        session.setClipboard(text, paste: true)
        showToast("Pasted to \(activeDevice?.displayName ?? "device")", symbol: "doc.on.clipboard.fill")
    }

    public func showToast(_ message: String, symbol: String = "checkmark.circle.fill") {
        toastTask?.cancel()
        toastSymbol = symbol
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                self?.toastMessage = nil
            }
        }
    }

    // MARK: - Persistence

    private func rememberWiFiAddress(_ address: String, displayName: String) {
        let parts = address.split(separator: ":")
        guard parts.count == 2, let port = Int(parts[1]) else { return }
        let host = String(parts[0])
        guard !host.hasPrefix("adb-") else { return }
        rememberWiFiDevice(SavedWiFiDevice(host: host, port: port, displayName: displayName))
    }

    private func rememberWiFiDevice(_ device: SavedWiFiDevice) {
        savedWiFiDevices.removeAll(where: { $0.host == device.host })
        savedWiFiDevices.insert(device, at: 0)
        if savedWiFiDevices.count > 6 {
            savedWiFiDevices = Array(savedWiFiDevices.prefix(6))
        }
        persistSavedWiFi()
    }

    private func persistSavedWiFi() {
        if let encoded = try? JSONEncoder().encode(savedWiFiDevices) {
            UserDefaults.standard.set(encoded, forKey: Self.savedWiFiKey)
        }
    }

    private static func loadSavedWiFi() -> [SavedWiFiDevice] {
        let legacyDomains = ["com.hamdan.glance", "com.hamdan.androidmirror"]
        var rawData = UserDefaults.standard.data(forKey: savedWiFiKey)
        if rawData == nil {
            for domain in legacyDomains {
                if let d = UserDefaults(suiteName: domain)?.data(forKey: savedWiFiKey) {
                    rawData = d
                    break
                }
            }
        }
        guard let data = rawData,
              let decoded = try? JSONDecoder().decode([SavedWiFiDevice].self, from: data) else {
            return []
        }
        if UserDefaults.standard.data(forKey: savedWiFiKey) == nil {
            UserDefaults.standard.set(data, forKey: savedWiFiKey)
        }
        return decoded
    }

    private func saveSettings() {
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: Self.settingsKey)
        }
    }

    private static func loadSettings() -> MirrorSettings {
        let legacyDomains = ["com.hamdan.glance", "com.hamdan.androidmirror"]
        var rawData = UserDefaults.standard.data(forKey: settingsKey)
        if rawData == nil {
            for domain in legacyDomains {
                if let d = UserDefaults(suiteName: domain)?.data(forKey: settingsKey) {
                    rawData = d
                    break
                }
            }
        }
        guard let data = rawData,
              let decoded = try? JSONDecoder().decode(MirrorSettings.self, from: data) else {
            return MirrorSettings()
        }
        if UserDefaults.standard.data(forKey: settingsKey) == nil {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
        return decoded
    }
}

// MARK: - ScrcpySessionDelegate

extension MirrorStore: ScrcpySessionDelegate {
    nonisolated public func scrcpySession(_ session: ScrcpySession, didUpdateStatusStep step: String) {
        Task { @MainActor [weak self] in
            guard let self, self.activeSession === session else { return }
            if case .connecting(let name, _) = self.connectionState {
                self.connectionState = .connecting(deviceName: name, step: step)
            }
        }
    }

    nonisolated public func scrcpySession(_ session: ScrcpySession, didStartWithDeviceName name: String, width: Int, height: Int) {
        Task { @MainActor [weak self] in
            guard let self, self.activeSession === session else { return }
            self.videoWidth = width
            self.videoHeight = height
            let updatedDevice = AndroidDevice(
                serial: session.device.serial,
                state: .device,
                transport: session.device.transport,
                modelCode: session.device.modelCode,
                productCode: session.device.productCode,
                deviceCode: session.device.deviceCode,
                transportId: session.device.transportId,
                marketName: name
            )
            self.connectionState = .mirroring(device: updatedDevice, width: width, height: height)
            self.isAudioMuted = false
            self.onWindowLayoutChanged?()
            self.startBatteryMonitor(for: updatedDevice.serial)
            self.updatePhysicalTouchWakeMonitor()
        }
    }

    nonisolated public func scrcpySession(_ session: ScrcpySession, didResizeTo width: Int, height: Int) {
        Task { @MainActor [weak self] in
            guard let self, self.activeSession === session else { return }
            let aspectChanged = (self.videoWidth != width || self.videoHeight != height)
            self.videoWidth = width
            self.videoHeight = height
            if case .mirroring(let device, _, _) = self.connectionState {
                self.connectionState = .mirroring(device: device, width: width, height: height)
            }
            if aspectChanged {
                self.onWindowLayoutChanged?()
            }
        }
    }

    nonisolated public func scrcpySession(_ session: ScrcpySession, didUpdateMetrics metrics: StreamMetrics) {
        Task { @MainActor [weak self] in
            guard let self, self.activeSession === session else { return }
            self.metrics = metrics
            self.appendSessionTelemetryIfDue(device: session.device, metrics: metrics)
        }
    }

    private func appendSessionTelemetryIfDue(device: AndroidDevice, metrics: StreamMetrics) {
        // Opt-in diagnostic logging only (`GLANCE_DIAGNOSTICS=1`), never logging raw serials or LAN IPs.
        guard ProcessInfo.processInfo.environment["GLANCE_DIAGNOSTICS"] == "1" else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastTelemetryLogTime >= 2.0 else { return }
        lastTelemetryLogTime = now
        let vp = metalRenderer.pacerMetrics
        let videoPacerSuffix = String(
            format: " vbuf=%.0fms vjit=%.0fms vq=%d vdrops=%llu",
            vp.playoutDelayMs, vp.jitterMs, vp.queuedFrames, vp.droppedFrames
        )
        let audioSuffix: String
        if let am = activeSession?.audioMetrics {
            audioSuffix = String(
                format: " audio=%@ buf=%.0fms tgt=%.0fms rate=%.3fx ufl=%llu trims=%llu",
                am.codecName, am.bufferedMs, am.targetMs, am.playbackRate, am.underflows, am.hardTrims
            )
        } else {
            audioSuffix = ""
        }
        let line = String(
            format: "[%@] transport=%@ %dx%d fps=%.1f mbps=%.2f decode=%.2fms errs=%llu%@%@\n",
            ISO8601DateFormatter().string(from: Date()),
            device.transportDetailLabel,
            metrics.width,
            metrics.height,
            metrics.fps,
            metrics.bitrateMbps,
            metrics.decodeMs,
            metrics.decodeErrors,
            videoPacerSuffix,
            audioSuffix
        )
        DispatchQueue.global(qos: .background).async {
            let logDir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/Glance", isDirectory: true)
            try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
            let logURL = logDir.appendingPathComponent("session.log")
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: logURL.path) {
                    if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
                       let size = attrs[.size] as? Int, size > 256_000 {
                        try? data.write(to: logURL)
                    } else if let fh = try? FileHandle(forWritingTo: logURL) {
                        _ = try? fh.seekToEnd()
                        try? fh.write(contentsOf: data)
                        try? fh.close()
                    }
                } else {
                    try? data.write(to: logURL)
                }
            }
        }
    }

    nonisolated public func scrcpySession(_ session: ScrcpySession, didReceiveClipboard text: String) {
        Task { @MainActor [weak self] in
            guard let self, self.activeSession === session, self.settings.clipboardAutosync else { return }
            guard text != self.lastSyncedClipboardText else { return }
            self.lastSyncedClipboardText = text
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            self.showToast("Copied from \(self.activeDevice?.displayName ?? "device")", symbol: "doc.on.clipboard")
        }
    }

    nonisolated public func scrcpySession(_ session: ScrcpySession, didDisconnectWithError error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, self.activeSession === session else { return }
            self.activeSession = nil
            self.physicalTouchWakeMonitor.stop()
            self.isPhoneScreenOff = false
            self.isAudioMuted = false
            self.batteryTask?.cancel()
            self.recordingTimerTask?.cancel()
            self.isRecording = false
            self.recordingElapsedSeconds = 0
            self.batteryStatus = nil
            self.metalRenderer.clear()
            if let error {
                self.connectionState = .error("Mirroring ended: \(error.localizedDescription)")
            } else {
                self.connectionState = .idle
            }
            self.onWindowLayoutChanged?()
            await self.refreshDevices(silent: true)
        }
    }
}
