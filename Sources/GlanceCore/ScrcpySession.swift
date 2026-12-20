import Foundation

public enum ScrcpySessionError: LocalizedError, Sendable {
    case handshakeTimeout(serverLog: String)
    case unsupportedCodec(UInt32)
    case streamDisabledByDevice
    case serverExitedEarly(String)

    public var errorDescription: String? {
        switch self {
        case .handshakeTimeout(let log):
            if log.isEmpty {
                return "Timed out waiting for scrcpy-server on your Android device. Make sure the screen is unlocked and USB/Wireless debugging is active."
            }
            return "Timed out connecting to scrcpy-server: \(log)"
        case .unsupportedCodec(let id):
            return String(format: "Unsupported video codec 0x%08X reported by device.", id)
        case .streamDisabledByDevice:
            return "The device could not start screen capture. Make sure the phone screen is unlocked."
        case .serverExitedEarly(let log):
            return log.isEmpty ? "Mirroring server stopped unexpectedly." : log
        }
    }
}

public protocol ScrcpySessionDelegate: AnyObject, Sendable {
    func scrcpySession(_ session: ScrcpySession, didUpdateStatusStep step: String)
    func scrcpySession(_ session: ScrcpySession, didStartWithDeviceName name: String, width: Int, height: Int)
    func scrcpySession(_ session: ScrcpySession, didResizeTo width: Int, height: Int)
    func scrcpySession(_ session: ScrcpySession, didUpdateMetrics metrics: StreamMetrics)
    func scrcpySession(_ session: ScrcpySession, didReceiveClipboard text: String)
    func scrcpySession(_ session: ScrcpySession, didDisconnectWithError error: Error?)
}

/// Manages a single live `scrcpy-server v5.1` mirroring & control session over an ADB TCP tunnel.
public final class ScrcpySession: @unchecked Sendable {
    public let device: AndroidDevice
    public let settings: MirrorSettings
    private let adb: ADBService
    private let renderer: MetalVideoRenderer
    public weak var delegate: ScrcpySessionDelegate?

    private let stateLock = NSLock()
    private var isStopped = false
    private var localPort: UInt16 = 0
    private var serverProcess: Process?
    private var videoSocket: TCPSocket?
    private var audioSocket: TCPSocket?
    private var controlSocket: TCPSocket?
    private var decoder: VideoStreamDecoder?
    private var audioPlayer: AudioStreamPlayer?
    private var recorder: StreamRecorder?
    private var isAudioStreamLive = false
    private var clipboardSequence: UInt64 = 1
    private var serverLogBuffer = ""
    private var savedMinRefreshRate: String?
    private var didOverrideRefreshRate = false

    private var currentWidth: Int = 1080
    private var currentHeight: Int = 2340

    // Lock-protected latest-move coalescing slot (zero artificial timer delay, zero stale backlog!)
    private var pendingMovePackets: [Int64: Data] = [:]
    private var moveFlushScheduled = false

    private let controlSendQueue = DispatchQueue(label: "com.glance.control.send", qos: .userInteractive)

    public init(
        device: AndroidDevice,
        settings: MirrorSettings,
        adb: ADBService,
        renderer: MetalVideoRenderer
    ) {
        self.device = device
        self.settings = settings
        self.adb = adb
        self.renderer = renderer
    }

    public var videoSize: (width: Int, height: Int) {
        stateLock.withLock { (currentWidth, currentHeight) }
    }

    // MARK: - Lifecycle

    public func start() async throws {
        renderer.configurePacing(
            isWireless: device.transport == .wifi,
            mode: settings.videoPacingMode
        )
        notifyStep(L10n.fmt("Preparing {0}…", settings.language, [device.displayName]))
        try await adb.pushScrcpyServer(serial: device.serial)

        // Optionally lock Samsung One UI LTPO panel at 120 Hz so the phone stops dipping
        // to 60/30/10 Hz while mirroring (automatically restored on disconnect).
        if settings.lockPhone120Hz && settings.frameRate == .fps120 {
            let previous = await adb.readSystemMinRefreshRate(serial: device.serial)
            stateLock.withLock {
                self.savedMinRefreshRate = previous
                self.didOverrideRefreshRate = true
            }
            await adb.setSystemMinRefreshRate(serial: device.serial, value: "120.0")
        }

        let scid = Int32.random(in: 1...0x7FFF_FFFE)
        let scidHex = String(format: "%08x", scid)
        let socketName = "scrcpy_\(scidHex)"
        let port = try ADBService.allocateFreeLocalPort()

        stateLock.withLock {
            self.localPort = port
        }

        notifyStep(L10n.t("Opening low-latency tunnel…", settings.language))
        try await adb.forwardPort(serial: device.serial, localPort: port, abstractSocketName: socketName)

        notifyStep(L10n.t("Launching 120Hz hardware encoder…", settings.language))
        let proc = try spawnServerProcess(scidHex: scidHex)
        stateLock.withLock {
            self.serverProcess = proc
        }

        notifyStep(L10n.t("Establishing video & audio stream…", settings.language))
        let audioRequested = settings.audioMode.forwardsToMac
        let (vSock, aSock, cSock) = try await connectSocketsWithRetry(port: port, process: proc, expectAudio: audioRequested)

        let stoppedDuringConnect = stateLock.withLock { () -> Bool in
            if isStopped { return true }
            self.videoSocket = vSock
            self.audioSocket = aSock
            self.controlSocket = cSock
            return false
        }
        if stoppedDuringConnect {
            vSock.close()
            aSock?.close()
            cSock.close()
            return
        }

        // Read 64-byte device name + 4-byte codec ID on video socket
        let deviceMetaData = try vSock.readExact(count: ScrcpyProtocol.deviceNameFieldLength)
        let reportedName = ScrcpyProtocol.parseDeviceName(from64ByteMeta: deviceMetaData)
        let codecData = try vSock.readExact(count: 4)
        let codecID = codecData.readUInt32BE(at: 0)

        let decoderCodec: VideoStreamDecoder.Codec
        switch codecID {
        case ScrcpyProtocol.codecH264:
            decoderCodec = .h264
        case ScrcpyProtocol.codecH265:
            decoderCodec = .h265
        case 0, 1:
            throw ScrcpySessionError.streamDisabledByDevice
        default:
            throw ScrcpySessionError.unsupportedCodec(codecID)
        }

        let videoDecoder = VideoStreamDecoder(codec: decoderCodec, renderer: renderer)
        videoDecoder.onDimensionsChanged = { [weak self] w, h in
            guard let self else { return }
            let changed = self.stateLock.withLock { () -> Bool in
                let c = (w != self.currentWidth || h != self.currentHeight)
                if c {
                    self.currentWidth = w
                    self.currentHeight = h
                }
                return c
            }
            if changed {
                self.delegate?.scrcpySession(self, didResizeTo: w, height: h)
            }
        }
        videoDecoder.onMetricsUpdated = { [weak self] metrics in
            guard let self else { return }
            self.delegate?.scrcpySession(self, didUpdateMetrics: metrics)
        }
        videoDecoder.onRequestVideoReset = { [weak self] in
            self?.sendControlPacket(ControlMessageBuilder.resetVideo())
        }

        stateLock.withLock {
            self.decoder = videoDecoder
        }

        // Read the initial 12-byte session meta packet (v5.1) for immediate exact aspect ratio
        let firstHeaderData = try vSock.readExact(count: 12)
        guard let firstHeader = VideoPacketHeader.parse(firstHeaderData) else {
            throw ScrcpySessionError.streamDisabledByDevice
        }

        var initialW = 1080
        var initialH = 2340
        var deferredFrame: (pts: UInt64, isConfig: Bool, isKey: Bool, payload: Data)?

        switch firstHeader {
        case .sessionMeta(let w, let h, _):
            initialW = w
            initialH = h
        case .frame(let pts, let isConfig, let isKey, let size):
            let payload = try vSock.readExact(count: size)
            deferredFrame = (pts, isConfig, isKey, payload)
        }

        stateLock.withLock {
            currentWidth = initialW
            currentHeight = initialH
        }

        let finalName = (device.marketName?.isEmpty == false) ? device.displayName : (!reportedName.isEmpty ? AndroidDevice.friendlyModelName(for: reportedName) : device.displayName)
        delegate?.scrcpySession(self, didStartWithDeviceName: finalName, width: initialW, height: initialH)

        if let deferred = deferredFrame {
            videoDecoder.decodePacket(
                data: deferred.payload,
                ptsUs: deferred.pts,
                isConfig: deferred.isConfig,
                isKeyFrame: deferred.isKey
            )
        }

        if settings.turnScreenOffOnStart {
            setDisplayPower(on: false)
        }

        startVideoReadLoop(socket: vSock, decoder: videoDecoder)
        if let aSock {
            startAudioReadLoop(socket: aSock)
        }
        startControlReadLoop(socket: cSock)
    }

    public func stop() {
        let cleanup: (TCPSocket?, TCPSocket?, TCPSocket?, Process?, VideoStreamDecoder?, AudioStreamPlayer?, UInt16, Bool, String?)? = stateLock.withLock {
            if isStopped { return nil }
            isStopped = true
            let result = (videoSocket, audioSocket, controlSocket, serverProcess, decoder, audioPlayer, localPort, didOverrideRefreshRate, savedMinRefreshRate)
            videoSocket = nil
            audioSocket = nil
            controlSocket = nil
            serverProcess = nil
            decoder = nil
            audioPlayer = nil
            isAudioStreamLive = false
            didOverrideRefreshRate = false
            return result
        }

        guard let (vSock, aSock, cSock, proc, dec, player, port, shouldRestoreRefresh, originalRefresh) = cleanup else { return }

        vSock?.close()
        aSock?.close()
        cSock?.close()
        dec?.reset()
        player?.stop()

        if let proc, proc.isRunning {
            proc.terminate()
        }

        let serial = device.serial
        let adbService = adb
        if port != 0 || shouldRestoreRefresh {
            Task.detached {
                if port != 0 {
                    await adbService.removeForward(serial: serial, localPort: port)
                }
                if shouldRestoreRefresh {
                    await adbService.setSystemMinRefreshRate(serial: serial, value: originalRefresh)
                }
            }
        }
    }

    // MARK: - Server Spawn & Handshake

    private func spawnServerProcess(scidHex: String) throws -> Process {
        let proc = Process()
        proc.executableURL = adb.tools.adbURL

        // Smart transport-aware bitrate ceiling so high-motion video (e.g., Instagram Reels)
        // never overflows the Wi-Fi ADB tunnel and stalls the encoder thread.
        // - USB-C: full configured bitrate
        // - Wi-Fi Direct TCP (~27 Mbps ceiling): cap at 10 Mbps to leave 2.5× headroom for motion spikes
        // - Wi-Fi TLS-mDNS (~4.5 Mbps ceiling): cap at 2.5 Mbps so it stays responsive
        let requestedBps = settings.bitRate.bitsPerSecond
        let effectiveBps: Int
        if device.transport == .usb {
            effectiveBps = requestedBps
        } else if device.isMDNSWireless {
            effectiveBps = min(requestedBps, 2_500_000)
        } else {
            effectiveBps = min(requestedBps, 10_000_000)
        }

        // Zero-lookahead hardware encoding: `latency=1` (MediaFormat.KEY_LATENCY = 1 frame pipeline depth),
        // `max-bframes=0`, `low-latency=1`, and `complexity=0` minimize Qualcomm/Samsung/Google/MediaTek
        // hardware encoder buffering (~30-45 ms lower input lag!).
        // On Wi-Fi, CBR (`bitrate-mode=2`) prevents 20+ Mbps VBR scroll storms after static screens.
        let targetFPS = settings.frameRate.rawValue
        let codecOptions = (device.transport == .wifi)
            ? "frame-rate=\(targetFPS),operating-rate=\(targetFPS),priority=0,latency=1,max-bframes=0,low-latency=1,complexity=0,bitrate-mode=2"
            : "frame-rate=\(targetFPS),operating-rate=\(targetFPS),priority=0,latency=1,max-bframes=0,low-latency=1,complexity=0"
        let enableAudio = settings.audioMode.forwardsToMac

        var serverArgs = [
            "CLASSPATH=\(ADBService.remoteServerPath)",
            "app_process",
            "/",
            "com.genymobile.scrcpy.Server",
            ScrcpyProtocol.serverVersion,
            "scid=\(scidHex)",
            "log_level=info",
            "tunnel_forward=true",
            "video=true",
            "audio=\(enableAudio ? "true" : "false")",
            "control=true",
            "video_codec=\(settings.codec.rawValue)",
            "video_codec_options=\(codecOptions)",
            "video_bit_rate=\(effectiveBps)",
            "max_fps=\(targetFPS)",
            "stay_awake=\(settings.stayAwake ? "true" : "false")",
            "power_off_on_close=\(settings.powerOffOnClose ? "true" : "false")",
            "clipboard_autosync=\(settings.clipboardAutosync ? "true" : "false")",
            "cleanup=true",
            "power_on=true",
            "send_dummy_byte=true",
            "send_device_meta=true",
            "send_stream_meta=true",
            "send_frame_meta=true"
        ]

        if enableAudio {
            serverArgs.append("audio_codec=\(settings.audioCodec.rawValue)")
            if settings.audioCodec != .raw {
                serverArgs.append("audio_bit_rate=128000")
            }
            if settings.audioMode.keepOnPhone {
                // In scrcpy v5.1 Server.java, audio_dup=true is only honored by AudioPlaybackCapture
                // (audio_source=playback); AudioDirectCapture (audio_source=output) always mutes the phone.
                serverArgs.append("audio_source=playback")
                serverArgs.append("audio_dup=true")
            } else {
                serverArgs.append("audio_source=output")
            }
        }

        if settings.resolution.rawValue > 0 {
            serverArgs.append("max_size=\(settings.resolution.rawValue)")
        }

        let shellCommand = serverArgs.joined(separator: " ")
        proc.arguments = ["-s", device.serial, "shell", shellCommand]
        var env = ProcessInfo.processInfo.environment
        env["ADB_BURST_MODE"] = "1"
        proc.environment = env

        let outputPipe = Pipe()
        proc.standardOutput = outputPipe
        proc.standardError = outputPipe

        outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            self?.appendServerLog(line)
        }

        try proc.run()
        return proc
    }

    private func connectSocketsWithRetry(port: UInt16, process: Process, expectAudio: Bool) async throws -> (TCPSocket, TCPSocket?, TCPSocket) {
        let deadline = Date().addingTimeInterval(10.0)

        while Date() < deadline {
            if isSessionStopped() {
                throw TCPSocketError.closed
            }
            if !process.isRunning {
                try? await Task.sleep(nanoseconds: 150_000_000)
                throw ScrcpySessionError.serverExitedEarly(currentServerLog())
            }

            let videoCandidate = TCPSocket()
            var audioCandidate: TCPSocket?
            do {
                try videoCandidate.connect(host: "127.0.0.1", port: port, timeoutMs: 500)
                let dummy = try videoCandidate.readExact(count: 1)
                if dummy.count == 1 {
                    if expectAudio {
                        let aSock = TCPSocket()
                        try aSock.connect(host: "127.0.0.1", port: port, timeoutMs: 2000)
                        audioCandidate = aSock
                    }
                    let controlCandidate = TCPSocket()
                    try controlCandidate.connect(host: "127.0.0.1", port: port, timeoutMs: 2000)
                    return (videoCandidate, audioCandidate, controlCandidate)
                }
            } catch {
                videoCandidate.close()
                audioCandidate?.close()
            }

            try await Task.sleep(nanoseconds: 50_000_000)
        }

        throw ScrcpySessionError.handshakeTimeout(serverLog: currentServerLog())
    }

    // MARK: - Background Loops

    private func startVideoReadLoop(socket: TCPSocket, decoder: VideoStreamDecoder) {
        // Dedicated high-priority POSIX thread for predictable zero-jitter packet reads + hardware decode
        let thread = Thread { [weak self] in
            guard let self else { return }
            var disconnectError: Error?

            while !self.isSessionStopped() {
                do {
                    let headerData = try socket.readExact(count: 12)
                    guard let header = VideoPacketHeader.parse(headerData) else {
                        break
                    }
                    switch header {
                    case .sessionMeta(let w, let h, _):
                        self.stateLock.withLock {
                            self.currentWidth = w
                            self.currentHeight = h
                        }
                        self.delegate?.scrcpySession(self, didResizeTo: w, height: h)

                    case .frame(let ptsUs, let isConfig, let isKeyFrame, let payloadSize):
                        guard payloadSize > 0, payloadSize < 64 * 1024 * 1024 else { continue }
                        let payload = try socket.readExact(count: payloadSize)
                        decoder.decodePacket(
                            data: payload,
                            ptsUs: ptsUs,
                            isConfig: isConfig,
                            isKeyFrame: isKeyFrame
                        )
                    }
                } catch {
                    if !self.isSessionStopped() {
                        disconnectError = error
                    }
                    break
                }
            }

            let wasStopped = self.isSessionStopped()
            self.stop()
            if !wasStopped {
                self.delegate?.scrcpySession(self, didDisconnectWithError: disconnectError)
            }
        }
        thread.name = "com.glance.video.decode"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func startAudioReadLoop(socket: TCPSocket) {
        let thread = Thread { [weak self] in
            guard let self else { return }
            do {
                // First 4 bytes on audio socket: codec ID ("opus", "\0aac", "\0raw", or 0 = disabled)
                let codecData = try socket.readExact(count: 4)
                let codecID = codecData.readUInt32BE(at: 0)

                let decoderCodec: ScrcpyAudioDecoder.Codec
                switch codecID {
                case ScrcpyProtocol.codecAudioOpus:
                    decoderCodec = .opus
                case ScrcpyProtocol.codecAudioAAC:
                    decoderCodec = .aac
                case ScrcpyProtocol.codecAudioRaw:
                    decoderCodec = .raw
                default:
                    // Device disabled audio capture; gracefully continue video-only mirroring
                    socket.close()
                    return
                }

                // Transport-aware adaptive latency: USB-C stays razor-tight (~26 ms);
                // Wi-Fi adapts smoothly to real-time network jitter without dropouts.
                let isUSB = self.device.transport == .usb
                let baseTargetMs = isUSB
                    ? min(self.settings.audioLatency.baseTargetMs, 26)
                    : self.settings.audioLatency.baseTargetMs
                let maxAdaptiveMs = isUSB
                    ? 48
                    : self.settings.audioLatency.maxAdaptiveTargetMs

                let player = AudioStreamPlayer(
                    codec: decoderCodec,
                    baseTargetMs: baseTargetMs,
                    maxAdaptiveTargetMs: maxAdaptiveMs
                )
                player.volume = Float(self.settings.audioVolume)
                try player.start()

                self.stateLock.withLock {
                    self.audioPlayer = player
                    self.isAudioStreamLive = true
                    if let activeRecorder = self.recorder {
                        player.onAudioPacketForRecording = { pcm, _ in
                            activeRecorder.appendAudioPCM(pcm)
                        }
                    }
                }

                while !self.isSessionStopped() {
                    let headerData = try socket.readExact(count: 12)
                    guard let header = VideoPacketHeader.parse(headerData) else { break }
                    switch header {
                    case .sessionMeta:
                        continue
                    case .frame(let ptsUs, let isConfig, _, let payloadSize):
                        guard payloadSize > 0, payloadSize < 1_048_576 else { continue }
                        let payload = try socket.readExact(count: payloadSize)
                        if isConfig {
                            player.configureDecoder(configPacket: payload)
                        } else {
                            player.enqueueEncodedPacket(payload, ptsUs: ptsUs)
                        }
                    }
                }
            } catch {
                // Socket closed or audio ended cleanly
            }
            self.stateLock.withLock {
                self.isAudioStreamLive = false
                self.audioPlayer?.stop()
                self.audioPlayer = nil
            }
            socket.close()
        }
        thread.name = "com.glance.audio.playback"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func startControlReadLoop(socket: TCPSocket) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            while !self.isSessionStopped() {
                do {
                    let typeByte = try socket.readExact(count: 1)[0]
                    guard let msgType = ScrcpyProtocol.DeviceMessageType(rawValue: typeByte) else {
                        break
                    }
                    switch msgType {
                    case .clipboard:
                        let lenData = try socket.readExact(count: 4)
                        let len = Int(lenData.readUInt32BE(at: 0))
                        guard len >= 0, len <= ScrcpyProtocol.clipboardMaxBytes else { break }
                        let textData = len > 0 ? try socket.readExact(count: len) : Data()
                        if let text = String(data: textData, encoding: .utf8), !text.isEmpty {
                            self.delegate?.scrcpySession(self, didReceiveClipboard: text)
                        }
                    case .ackClipboard:
                        _ = try socket.readExact(count: 8)
                    case .uhidOutput:
                        _ = try socket.readExact(count: 2)
                        let lenData = try socket.readExact(count: 2)
                        let len = Int(lenData.readUInt16BE(at: 0))
                        if len > 0 {
                            _ = try socket.readExact(count: len)
                        }
                    }
                } catch {
                    break
                }
            }
        }
    }

    // MARK: - Interactive Input & Device Control

    public func sendTouch(
        action: ScrcpyProtocol.TouchAction,
        normalizedX: CGFloat,
        normalizedY: CGFloat,
        pointerID: Int64 = ScrcpyProtocol.pointerIDGenericFinger
    ) {
        let size = videoSize
        guard size.width > 0, size.height > 0 else { return }

        let clampedX = max(0, min(1, normalizedX))
        let clampedY = max(0, min(1, normalizedY))
        let px = Int32(round(clampedX * CGFloat(size.width)))
        let py = Int32(round(clampedY * CGFloat(size.height)))
        let pressure: Float = (action == .up || action == .cancel) ? 0.0 : 1.0

        let packet = ControlMessageBuilder.injectTouch(
            action: action,
            pointerID: pointerID,
            x: px,
            y: py,
            screenWidth: UInt16(min(size.width, Int(UInt16.max))),
            screenHeight: UInt16(min(size.height, Int(UInt16.max))),
            pressure: pressure,
            actionButton: 0,
            buttons: 0
        )

        if action == .move {
            // Dispatch immediately with ZERO artificial `asyncAfter` throttle so macOS's native 60/120 Hz
            // finger/mouse tracking feeds Android at full rate; only coalesce if a previous send is actively in flight!
            let shouldScheduleFlush: Bool = stateLock.withLock {
                pendingMovePackets[pointerID] = packet
                if moveFlushScheduled {
                    return false
                }
                moveFlushScheduled = true
                return true
            }
            if shouldScheduleFlush {
                controlSendQueue.async { [weak self] in
                    self?.flushPendingMovePackets()
                }
            }
            return
        }

        // For DOWN / UP / CANCEL: clear/flush any pending move for this pointer and dispatch immediately!
        let prePacket: Data? = stateLock.withLock {
            if action == .up {
                return pendingMovePackets.removeValue(forKey: pointerID)
            } else {
                pendingMovePackets.removeValue(forKey: pointerID)
                return nil
            }
        }
        if let prePacket {
            sendControlPacket(prePacket + packet)
        } else {
            sendControlPacket(packet)
        }
    }

    private func flushPendingMovePackets() {
        let (sock, batch): (TCPSocket?, Data) = stateLock.withLock {
            moveFlushScheduled = false
            guard !pendingMovePackets.isEmpty else { return (nil, Data()) }
            var combined = Data()
            combined.reserveCapacity(pendingMovePackets.count * 32)
            for (_, pkt) in pendingMovePackets {
                combined.append(pkt)
            }
            pendingMovePackets.removeAll(keepingCapacity: true)
            return (controlSocket, combined)
        }
        if !batch.isEmpty {
            try? sock?.writeAll(batch)
        }
    }

    public func sendScroll(normalizedX: CGFloat, normalizedY: CGFloat, hScroll: Float, vScroll: Float) {
        let size = videoSize
        guard size.width > 0, size.height > 0 else { return }

        let px = Int32(round(max(0, min(1, normalizedX)) * CGFloat(size.width)))
        let py = Int32(round(max(0, min(1, normalizedY)) * CGFloat(size.height)))
        let packet = ControlMessageBuilder.injectScroll(
            x: px,
            y: py,
            screenWidth: UInt16(min(size.width, Int(UInt16.max))),
            screenHeight: UInt16(min(size.height, Int(UInt16.max))),
            hScroll: hScroll,
            vScroll: vScroll,
            buttons: 0
        )
        sendControlPacket(packet)
    }

    public func sendKeyTap(_ keycode: Int32, metaState: Int32 = 0, repeatCount: Int32 = 0) {
        let down = ControlMessageBuilder.injectKeycode(action: .down, keycode: keycode, repeatCount: repeatCount, metaState: metaState)
        let up = ControlMessageBuilder.injectKeycode(action: .up, keycode: keycode, repeatCount: 0, metaState: metaState)
        sendControlPacket(down + up)
    }

    public func sendText(_ text: String) {
        let packets = ControlMessageBuilder.injectText(text)
        for packet in packets {
            sendControlPacket(packet)
        }
    }

    public func sendBackOrWake() {
        let down = ControlMessageBuilder.backOrScreenOn(action: .down)
        let up = ControlMessageBuilder.backOrScreenOn(action: .up)
        sendControlPacket(down + up)
    }

    public func sendHome() { sendKeyTap(AndroidKeycode.home) }
    public func sendRecents() { sendKeyTap(AndroidKeycode.appSwitch) }
    public func sendPower() { sendKeyTap(AndroidKeycode.power) }
    public func sendWakeUp() { sendKeyTap(AndroidKeycode.wakeup) }
    public func sendVolumeUp() { sendKeyTap(AndroidKeycode.volumeUp) }
    public func sendVolumeDown() { sendKeyTap(AndroidKeycode.volumeDown) }
    public func sendVolumeMute() { sendKeyTap(AndroidKeycode.volumeMute) }
    public func sendMediaPlayPause() { sendKeyTap(AndroidKeycode.mediaPlayPause) }
    public func sendMediaNext() { sendKeyTap(AndroidKeycode.mediaNext) }
    public func sendMediaPrevious() { sendKeyTap(AndroidKeycode.mediaPrevious) }
    public func sendRotate() { sendControlPacket(ControlMessageBuilder.rotateDevice()) }
    public func expandNotifications() { sendControlPacket(ControlMessageBuilder.expandNotificationPanel()) }
    public func expandQuickSettings() { sendControlPacket(ControlMessageBuilder.expandSettingsPanel()) }
    public func collapsePanels() { sendControlPacket(ControlMessageBuilder.collapsePanels()) }
    public func startApp(_ nameOrPackage: String) { sendControlPacket(ControlMessageBuilder.startApp(nameOrPackage)) }

    public func setDisplayPower(on: Bool) {
        sendControlPacket(ControlMessageBuilder.setDisplayPower(on: on))
    }

    public func setClipboard(_ text: String, paste: Bool) {
        let seq = stateLock.withLock { () -> UInt64 in
            clipboardSequence &+= 1
            return clipboardSequence
        }
        sendControlPacket(ControlMessageBuilder.setClipboard(sequence: seq, text: text, paste: paste))
    }

    public func requestDeviceClipboard(copyKey: ScrcpyProtocol.CopyKey) {
        sendControlPacket(ControlMessageBuilder.getClipboard(copyKey: copyKey))
    }

    public func scanRemoteFile(_ remotePath: String) {
        sendControlPacket(ControlMessageBuilder.scanFile(remotePath))
    }

    public func setAudioMuted(_ muted: Bool) {
        stateLock.withLock { audioPlayer?.isMuted = muted }
    }

    public func setAudioVolume(_ volume: Float) {
        stateLock.withLock { audioPlayer?.volume = volume }
    }

    public var isAudioActive: Bool {
        stateLock.withLock { isAudioStreamLive }
    }

    public var audioMetrics: AudioStreamMetrics? {
        stateLock.withLock { audioPlayer?.metrics }
    }

    public func startRecording(to outputURL: URL) throws {
        let rec = StreamRecorder()
        let hasAudio = settings.audioMode.forwardsToMac
        try rec.start(outputURL: outputURL, includeAudio: hasAudio)

        stateLock.withLock {
            self.recorder = rec
            self.decoder?.onEncodedFrameForRecording = { avcc, fmt, isKey in
                rec.appendVideoSample(avccData: avcc, formatDescription: fmt, isKeyFrame: isKey)
            }
            self.audioPlayer?.onAudioPacketForRecording = { pcm, _ in
                rec.appendAudioPCM(pcm)
            }
        }
        // Request immediate IDR keyframe from scrcpy-server so recording begins cleanly on frame 0
        sendControlPacket(ControlMessageBuilder.resetVideo())
    }

    public func stopRecording() async -> URL? {
        let activeRec: StreamRecorder? = stateLock.withLock {
            let r = self.recorder
            self.recorder = nil
            self.decoder?.onEncodedFrameForRecording = nil
            self.audioPlayer?.onAudioPacketForRecording = nil
            return r
        }
        guard let activeRec else { return nil }
        return await activeRec.stop()
    }

    private func sendControlPacket(_ data: Data) {
        controlSendQueue.async { [weak self] in
            guard let self else { return }
            let sock = self.stateLock.withLock { self.controlSocket }
            try? sock?.writeAll(data)
        }
    }

    // MARK: - Helpers

    private func isSessionStopped() -> Bool {
        stateLock.withLock { isStopped }
    }

    private func appendServerLog(_ text: String) {
        stateLock.withLock {
            serverLogBuffer.append(text)
            if serverLogBuffer.count > 2000 {
                serverLogBuffer = String(serverLogBuffer.suffix(2000))
            }
        }
    }

    private func currentServerLog() -> String {
        stateLock.withLock {
            serverLogBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func notifyStep(_ step: String) {
        delegate?.scrcpySession(self, didUpdateStatusStep: step)
    }
}
