import Foundation
import Testing
import CoreMedia
import SwiftUI
@testable import GlanceCore

@Suite("GlanceCore Protocol, Decoder, Pacer & ADB Tests")
struct GlanceCoreTests {

    @Test("Parse scrcpy v5.1 session meta headers")
    func parseSessionMetaHeader() {
        var data = Data()
        data.appendUInt32BE(0x8000_0000) // PACKET_FLAG_SESSION >> 32
        data.appendUInt32BE(1440)
        data.appendUInt32BE(3120)

        let parsed = VideoPacketHeader.parse(data)
        #expect(parsed == .sessionMeta(width: 1440, height: 3120, isClientResize: false))

        var resizeData = Data()
        resizeData.appendUInt32BE(0x8000_0001) // client resize flag
        resizeData.appendUInt32BE(3120)
        resizeData.appendUInt32BE(1440)
        #expect(VideoPacketHeader.parse(resizeData) == .sessionMeta(width: 3120, height: 1440, isClientResize: true))
    }

    @Test("Parse scrcpy v5.1 config, keyframe, and delta frame headers")
    func parseConfigAndKeyFrameHeaders() {
        var configHeader = Data()
        configHeader.appendUInt64BE(ScrcpyProtocol.packetFlagConfig)
        configHeader.appendUInt32BE(42)
        #expect(
            VideoPacketHeader.parse(configHeader) ==
                .frame(ptsUs: 0, isConfig: true, isKeyFrame: false, payloadSize: 42)
        )

        let pts: UInt64 = 123_456_789
        var keyHeader = Data()
        keyHeader.appendUInt64BE(ScrcpyProtocol.packetFlagKeyFrame | pts)
        keyHeader.appendUInt32BE(8192)
        #expect(
            VideoPacketHeader.parse(keyHeader) ==
                .frame(ptsUs: pts, isConfig: false, isKeyFrame: true, payloadSize: 8192)
        )

        var deltaHeader = Data()
        deltaHeader.appendUInt64BE(pts + 8333)
        deltaHeader.appendUInt32BE(2048)
        #expect(
            VideoPacketHeader.parse(deltaHeader) ==
                .frame(ptsUs: pts + 8333, isConfig: false, isKeyFrame: false, payloadSize: 2048)
        )
    }

    @Test("Serialize scrcpy v5.1 touch event packet (32 bytes)")
    func injectTouchBinaryFormat() {
        let packet = ControlMessageBuilder.injectTouch(
            action: .down,
            pointerID: ScrcpyProtocol.pointerIDGenericFinger,
            x: 720,
            y: 1560,
            screenWidth: 1440,
            screenHeight: 3120,
            pressure: 1.0,
            actionButton: 0,
            buttons: 0
        )

        #expect(packet.count == 32)
        #expect(packet[0] == 2) // TYPE_INJECT_TOUCH_EVENT
        #expect(packet[1] == 0) // ACTION_DOWN
        #expect(packet.readUInt64BE(at: 2) == UInt64(bitPattern: -2))
        #expect(packet.readUInt32BE(at: 10) == 720)
        #expect(packet.readUInt32BE(at: 14) == 1560)
        #expect(packet.readUInt16BE(at: 18) == 1440)
        #expect(packet.readUInt16BE(at: 20) == 3120)
        #expect(packet.readUInt16BE(at: 22) == 0xFFFF)
        #expect(packet.readUInt32BE(at: 24) == 0)
        #expect(packet.readUInt32BE(at: 28) == 0)
    }

    @Test("Serialize scrcpy v5.1 scroll event packet (21 bytes)")
    func injectScrollBinaryFormat() {
        let packet = ControlMessageBuilder.injectScroll(
            x: 500,
            y: 1000,
            screenWidth: 1440,
            screenHeight: 3120,
            hScroll: 0.0,
            vScroll: 8.0,
            buttons: 0
        )

        #expect(packet.count == 21)
        #expect(packet[0] == 3)
        #expect(packet.readUInt32BE(at: 1) == 500)
        #expect(packet.readUInt32BE(at: 5) == 1000)
        #expect(packet.readUInt16BE(at: 9) == 1440)
        #expect(packet.readUInt16BE(at: 11) == 3120)
        #expect(Int16(bitPattern: packet.readUInt16BE(at: 13)) == 0)
        #expect(Int16(bitPattern: packet.readUInt16BE(at: 15)) == 16384)
        #expect(packet.readUInt32BE(at: 17) == 0)
    }

    @Test("Chunk multi-byte UTF-8 text safely under 300 bytes")
    func injectTextMultiByteUTF8Chunking() {
        let emojiRun = String(repeating: "📱", count: 100)
        let packets = ControlMessageBuilder.injectText(emojiRun)
        #expect(packets.count == 2)

        var reconstructed = ""
        for packet in packets {
            #expect(packet[0] == 1)
            let len = Int(packet.readUInt32BE(at: 1))
            #expect(len <= ScrcpyProtocol.injectTextMaxBytes)
            let textData = packet.subdata(in: 5..<(5 + len))
            let chunk = String(data: textData, encoding: .utf8)
            #expect(chunk != nil)
            reconstructed += chunk ?? ""
        }
        #expect(reconstructed == emojiRun)
    }

    @Test("Serialize clipboard & display power messages")
    func setClipboardAndDisplayPower() {
        let clip = ControlMessageBuilder.setClipboard(sequence: 42, text: "Hello Glance", paste: true)
        #expect(clip[0] == 9)
        #expect(clip.readUInt64BE(at: 1) == 42)
        #expect(clip[9] == 1)
        #expect(clip.readUInt32BE(at: 10) == 12)
        #expect(String(data: clip.subdata(in: 14..<26), encoding: .utf8) == "Hello Glance")

        #expect(ControlMessageBuilder.setDisplayPower(on: false) == Data([10, 0]))
        #expect(ControlMessageBuilder.setDisplayPower(on: true) == Data([10, 1]))
    }

    @Test("Split Annex-B NAL units with mixed 3- and 4-byte start codes and pack AVCC")
    func annexBSplitAndAVCC() {
        let stream = Data([
            0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0xC0, 0x1E,
            0x00, 0x00, 0x01, 0x68, 0xCE, 0x3C, 0x80,
            0x00, 0x00, 0x00, 0x01, 0x65, 0x88, 0x84
        ])

        let units = AnnexBParser.splitNALUnits(from: stream)
        #expect(units.count == 3)
        #expect(AnnexBParser.h264NALType(units[0]) == 7)
        #expect(AnnexBParser.h264NALType(units[1]) == 8)
        #expect(AnnexBParser.h264NALType(units[2]) == 5)

        let avcc = AnnexBParser.packLengthPrefixed([units[2]])
        #expect(avcc.readUInt32BE(at: 0) == 3)
        #expect(avcc.subdata(in: 4..<7) == units[2])
    }

    @Test("Build CoreMedia H.264 format description and CMSampleBuffer")
    func coreMediaH264FormatDescription() throws {
        // Real H.264 Baseline 640x480 SPS + PPS
        let sps = Data([0x67, 0x42, 0x00, 0x1E, 0x95, 0xA8, 0x28, 0x0F, 0x64])
        let pps = Data([0x68, 0xCE, 0x3C, 0x80])

        let desc = try #require(VideoStreamDecoder.makeH264FormatDescription(sps: sps, pps: pps))
        let dims = CMVideoFormatDescriptionGetDimensions(desc)
        #expect(dims.width == 640)
        #expect(dims.height == 480)

        let dummyIDR = AnnexBParser.packLengthPrefixed([Data([0x65, 0x88, 0x84, 0x21, 0xA0])])
        let sample = VideoStreamDecoder.makeSampleBuffer(
            avccData: dummyIDR,
            formatDescription: desc,
            frameIndex: 1,
            isKeyFrame: true
        )
        #expect(sample != nil)
    }

    @Test("Parse ADB devices output and recognize Galaxy S25 Ultra SKUs")
    func parseADBDevicesOutput() {
        let sample = """
        List of devices attached
        RFCX109ABCD            device usb:1-1 product:pa3qxxx model:SM_S938B device:pa3q transport_id:1
        192.168.1.42:5555      device product:pa3qxxx model:SM_S938U device:pa3q transport_id:2
        R5CT9000001            unauthorized usb:1-2 transport_id:3
        """

        let devices = ADBService.parseDevicesOutput(sample)
        #expect(devices.count == 3)

        #expect(devices[0].serial == "RFCX109ABCD")
        #expect(devices[0].transport == .usb)
        #expect(devices[0].state == .device)
        #expect(devices[0].displayName == "Galaxy S25 Ultra")
        #expect(devices[0].isS25Ultra)

        #expect(devices[1].serial == "192.168.1.42:5555")
        #expect(devices[1].transport == .wifi)
        #expect(devices[1].displayName == "Galaxy S25 Ultra")
        #expect(devices[1].isS25Ultra)

        #expect(devices[2].state == .unauthorized)
        #expect(!devices[2].state.isReady)
    }

    @Test("Parse mDNS wireless debugging services and device Wi-Fi IP")
    func parseMDNSAndWiFiIP() {
        let mdns = """
        List of discovered mdns services
        adb-RFCX109ABCD-XyZ123\t_adb-tls-connect._tcp\t192.168.1.42:41327
        studio-998877\t_adb-tls-pairing._tcp\t192.168.1.42:37119
        """
        let services = ADBService.parseMDNSOutput(mdns)
        #expect(services.count == 2)
        #expect(services[0].kind == .connect)
        #expect(services[0].address == "192.168.1.42:41327")
        #expect(services[1].kind == .pairing)
        #expect(services[1].port == 37119)

        let ipRoute = """
        192.168.1.0/24 dev wlan0 proto kernel scope link src 192.168.1.42
        10.0.0.0/8 dev rmnet0 proto kernel scope link src 10.42.0.5
        """
        #expect(ADBService.parseWiFiIPFromRoute(ipRoute) == "192.168.1.42")

        let ipAddr = """
        28: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP>
            inet 192.168.68.105/22 brd 192.168.71.255 scope global wlan0
        """
        #expect(ADBService.parseWiFiIPFromAddr(ipAddr) == "192.168.68.105")
    }

    @Test("Allocate ephemeral local TCP port")
    func allocateFreeLocalPort() throws {
        let port = try ADBService.allocateFreeLocalPort()
        #expect(port > 1024)
    }

    @Test("Locate bundled adb and scrcpy-server v5.1 binaries")
    func locateBundledTools() throws {
        let paths = try ToolLocator.locate()
        #expect(FileManager.default.isExecutableFile(atPath: paths.adbURL.path))
        #expect(FileManager.default.fileExists(atPath: paths.scrcpyServerURL.path))
    }

    @Test("TCPSocket loopback round-trip readExact and writeAll")
    func tcpSocketLoopbackRoundTrip() throws {
        let listenFD = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        #expect(listenFD >= 0)
        defer { Darwin.close(listenFD) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        #expect(bindRes == 0)
        #expect(Darwin.listen(listenFD, 1) == 0)

        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(listenFD, $0, &len)
            }
        }
        let port = UInt16(bigEndian: bound.sin_port)

        let payload = Data([0x00, 0x68, 0x32, 0x36, 0x34, 0xAA, 0xBB, 0xCC])
        let sem = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            let clientFD = Darwin.accept(listenFD, nil, nil)
            if clientFD >= 0 {
                payload.withUnsafeBytes { buf in
                    _ = Darwin.send(clientFD, buf.baseAddress, buf.count, 0)
                }
                Darwin.close(clientFD)
            }
            sem.signal()
        }

        let sock = TCPSocket()
        try sock.connect(host: "127.0.0.1", port: port, timeoutMs: 2000)
        let received = try sock.readExact(count: payload.count)
        sock.close()
        sem.wait()

        #expect(received == payload)
    }

    @Test("Compile zero-copy Metal NV12 shader pipeline")
    func metalNV12PipelineCompiles() {
        let renderer = MetalVideoRenderer()
        #expect(renderer.isMetalReady)
    }

    @Test("Trackpad vertical scroll locks strictly vertical and prevents Instagram sideways drift")
    func trackpadVerticalAxisLockBlocksHorizontalDrift() {
        let engine = TrackpadGestureEngine()
        var t: TimeInterval = 100.0

        let down = engine.handleScroll(
            hasPreciseDeltas: true, phase: .began, momentumPhase: .none,
            deltaX: 0, deltaY: 0, cursorNormX: 0.5, cursorNormY: 0.6,
            viewWidth: 420, viewHeight: 900, timestamp: t
        )
        // Must not emit premature ACTION_DOWN before real movement (prevents accidental tap/pause)
        #expect(down.isEmpty)

        // Simulate two-finger upward swipe with messy leftward wobble (what broke Instagram Reels)
        var emittedMoves: [(CGFloat, CGFloat)] = []
        for _ in 0..<8 {
            t += 0.016
            let acts = engine.handleScroll(
                hasPreciseDeltas: true, phase: .changed, momentumPhase: .none,
                deltaX: -4.5, deltaY: -18.0, cursorNormX: 0.5, cursorNormY: 0.6,
                viewWidth: 420, viewHeight: 900, timestamp: t
            )
            for a in acts {
                if case .touch(.move, _, let x, let y) = a {
                    emittedMoves.append((x, y))
                }
            }
        }

        #expect(engine.lockedAxis == .vertical)
        #expect(!emittedMoves.isEmpty)
        // X coordinate must NEVER drift sideways while scrolling vertically!
        for (x, _) in emittedMoves {
            #expect(abs(x - 0.5) < 0.0001)
        }
        // Y coordinate must smoothly decrease (virtual finger sliding UP -> next reel)
        #expect(emittedMoves.last!.1 < 0.55)
    }

    @Test("Trackpad momentum phase is ignored so TikTok advances by exactly 1 reel per flick")
    func trackpadMomentumIgnoredForTikTokSingleReelSnap() {
        let engine = TrackpadGestureEngine()
        var t: TimeInterval = 200.0

        _ = engine.handleScroll(
            hasPreciseDeltas: true, phase: .began, momentumPhase: .none,
            deltaX: 0, deltaY: 0, cursorNormX: 0.5, cursorNormY: 0.6,
            viewWidth: 420, viewHeight: 900, timestamp: t
        )
        for _ in 0..<5 {
            t += 0.016
            _ = engine.handleScroll(
                hasPreciseDeltas: true, phase: .changed, momentumPhase: .none,
                deltaX: 0, deltaY: -20, cursorNormX: 0.5, cursorNormY: 0.6,
                viewWidth: 420, viewHeight: 900, timestamp: t
            )
        }
        t += 0.016
        let endActs = engine.handleScroll(
            hasPreciseDeltas: true, phase: .ended, momentumPhase: .none,
            deltaX: 0, deltaY: 0, cursorNormX: 0.5, cursorNormY: 0.6,
            viewWidth: 420, viewHeight: 900, timestamp: t
        )
        #expect(endActs.contains { if case .touch(.up, _, _, _) = $0 { return true }; return false })
        #expect(!engine.isSwipeActive)

        // Now flood 40 macOS inertial momentum events — ZERO Android events may be emitted!
        for _ in 0..<40 {
            t += 0.016
            let momentumActs = engine.handleScroll(
                hasPreciseDeltas: true, phase: .none, momentumPhase: .changed,
                deltaX: 0, deltaY: -12, cursorNormX: 0.5, cursorNormY: 0.6,
                viewWidth: 420, viewHeight: 900, timestamp: t
            )
            #expect(momentumActs.isEmpty)
        }
    }

    @Test("Trackpad deliberate horizontal swipe locks horizontal and moves in natural direction")
    func trackpadHorizontalSwipe() {
        let engine = TrackpadGestureEngine()
        var t: TimeInterval = 300.0

        _ = engine.handleScroll(
            hasPreciseDeltas: true, phase: .began, momentumPhase: .none,
            deltaX: 0, deltaY: 0, cursorNormX: 0.5, cursorNormY: 0.5,
            viewWidth: 420, viewHeight: 900, timestamp: t
        )
        var lastX: CGFloat = 0.5
        var lastY: CGFloat = 0.5
        for _ in 0..<6 {
            t += 0.016
            let acts = engine.handleScroll(
                hasPreciseDeltas: true, phase: .changed, momentumPhase: .none,
                deltaX: -16, deltaY: 1.0, cursorNormX: 0.5, cursorNormY: 0.5,
                viewWidth: 420, viewHeight: 900, timestamp: t
            )
            for a in acts {
                if case .touch(.move, _, let x, let y) = a {
                    lastX = x; lastY = y
                }
            }
        }
        #expect(engine.lockedAxis == .horizontal)
        #expect(lastX < 0.45)
        #expect(abs(lastY - 0.5) < 0.0001)
    }

    @Test("Trackpad pinch-to-zoom emits symmetric dual-finger multi-touch events")
    func trackpadPinchToZoom() {
        let engine = TrackpadGestureEngine()
        let begin = engine.handleMagnify(phase: .began, magnification: 0, cursorNormX: 0.5, cursorNormY: 0.5)
        #expect(begin.count == 2)
        #expect(engine.isPinchActive)

        let zoomIn = engine.handleMagnify(phase: .changed, magnification: 0.3, cursorNormX: 0.5, cursorNormY: 0.5)
        #expect(zoomIn.count == 2)

        let end = engine.handleMagnify(phase: .ended, magnification: 0, cursorNormX: 0.5, cursorNormY: 0.5)
        #expect(end.count == 2)
        #expect(!engine.isPinchActive)
    }

    @Test("PCMAudioRingBuffer primes, smooth-resamples drift, crossfades bursts, and recovers without dead-silence traps")
    func pcmAudioRingBufferBehavior() {
        let ring = PCMAudioRingBuffer(capacityMs: 420, baseTargetMs: 30, maxAdaptiveTargetMs: 60, hardCeilingMs: 140)

        // Generate 30 ms of known 48kHz stereo Int16 LE frames (+16384 left, -16384 right)
        let frames30ms = 48 * 30
        var pcm = Data(capacity: frames30ms * 4)
        for _ in 0..<frames30ms {
            var l = Int16(16384).littleEndian
            var r = Int16(-16384).littleEndian
            withUnsafeBytes(of: &l) { pcm.append(contentsOf: $0) }
            withUnsafeBytes(of: &r) { pcm.append(contentsOf: $0) }
        }

        ring.writePCMBytes(pcm)
        ring.writePCMBytes(pcm)
        #expect(ring.bufferedFrames == frames30ms * 2)

        var left = [Float](repeating: 0, count: 256)
        var right = [Float](repeating: 0, count: 256)
        let readCount = ring.readDeinterleavedFloat(intoLeft: &left, right: &right, frameCount: 256, gain: 1.0)
        #expect(readCount == 256)
        // Smooth 32-sample fade-in avoids clicks on start; steady-state at index 64 matches +0.5 / -0.5
        #expect(abs(left[0]) < abs(left[64]))
        #expect(abs(left[64] - 0.5) < 0.01)
        #expect(abs(right[64] + 0.5) < 0.01)

        // Writing slightly above target should engage gentle PI speed-up (> 1.0x) instead of hard-chopping
        for _ in 0..<2 {
            ring.writePCMBytes(pcm)
        }
        #expect(ring.currentPlaybackRate >= 1.0 && ring.currentPlaybackRate <= 1.02)

        // Extreme burst (> 140 ms) triggers click-free crossfade trim cleanly below hardCeilingFrames
        for _ in 0..<6 {
            ring.writePCMBytes(pcm)
        }
        #expect(ring.bufferedFrames <= ring.hardCeilingFrames)
    }

    @Test("ScrcpyAudioDecoder parses Opus TOC durations and decodes native CoreAudio Opus packets")
    func opusAudioDecoderRoundTrip() {
        // RFC 6716 TOC byte 0xFC = config 31 (Fullband CELT 20ms = 960), stereo, 1 frame
        #expect(ScrcpyAudioDecoder.parseOpusPacketFrameCount(Data([0xFC, 0x00, 0x00])) == 960)
        // Config 30 (Fullband CELT 10ms = 480), stereo, 1 frame -> (30<<3)|4 = 0xF4
        #expect(ScrcpyAudioDecoder.parseOpusPacketFrameCount(Data([0xF4, 0x00])) == 480)
        // Config 31, stereo, 2 equal frames (code 1) -> 0xFD = 1920 samples
        #expect(ScrcpyAudioDecoder.parseOpusPacketFrameCount(Data([0xFD, 0x00])) == 1920)

        // Verify OpusHead config packet + raw decoder path
        let opusHead = Data([
            0x4F, 0x70, 0x75, 0x73, 0x48, 0x65, 0x61, 0x64, // "OpusHead"
            0x01, 0x02, 0x38, 0x01, 0x80, 0xBB, 0x00, 0x00, 0x00, 0x00, 0x00
        ])
        let dec = ScrcpyAudioDecoder(codec: .opus)
        dec.configure(withConfigPacket: opusHead)
        // Minimal valid 20ms stereo Opus DTX silence frame (0xFC 0xFF 0xFE)
        let samples1 = dec.decodePacket(Data([0xFC, 0xFF, 0xFE]))
        let samples2 = dec.decodePacket(Data([0xFC, 0xFF, 0xFE]))
        // Packet 2 should yield a full 960 stereo frames (1920 Float32 samples)
        #expect(samples1.count + samples2.count >= 1920)
    }

    @Test("Serialize scrcpy v5.1 startApp & scanFile control messages and parse battery + app list")
    func startAppScanFileBatteryAndAppList() {
        let startMsg = ControlMessageBuilder.startApp("com.instagram.android")
        #expect(startMsg[0] == 16) // TYPE_START_APP
        #expect(Int(startMsg[1]) == "com.instagram.android".utf8.count)
        #expect(String(data: startMsg.dropFirst(2), encoding: .utf8) == "com.instagram.android")

        let path = "/sdcard/Download/Glance/photo.jpg"
        let msg = ControlMessageBuilder.scanFile(path)
        #expect(msg[0] == 22) // TYPE_SCAN_FILE
        let len = Int(msg.readUInt32BE(at: 1))
        #expect(len == path.utf8.count)
        #expect(String(data: msg.subdata(in: 5..<(5 + len)), encoding: .utf8) == path)

        let dumpsys = """
        Current Battery Service state:
          AC powered: false
          USB powered: true
          Wireless powered: false
          status: 2
          level: 84
          scale: 100
        """
        let battery = ADBService.parseBatteryOutput(dumpsys)
        #expect(battery == BatteryStatus(level: 84, isCharging: true))

        let appsOutput = """
        [server] List of apps:
         * Camera                         com.sec.android.app.camera
         * Live Transcribe & Sound Notifications
                                          com.google.audio.hearing.visualization.accessibility.scribe
         - WhatsApp                       com.whatsapp
         - Instagram                      com.instagram.android
        """
        let parsedApps = ADBService.parseListAppsOutput(appsOutput)
        #expect(parsedApps.count == 4)
        // User apps sorted first (Instagram, WhatsApp), then system apps (Camera, Live Transcribe)
        #expect(parsedApps[0].name == "Instagram")
        #expect(parsedApps[0].isSystem == false)
        #expect(parsedApps[1].name == "WhatsApp")
        #expect(parsedApps[3].packageName == "com.google.audio.hearing.visualization.accessibility.scribe")
    }

    @Test("ScreenOCRService extracts 6-digit 2FA/OTP codes accurately without false positives")
    func screenOCROTPExtraction() {
        #expect(ScreenOCRService.extractLikelyOTP(from: ["Google Authenticator", "482 917", "user@example.com"]) == "482917")
        #expect(ScreenOCRService.extractLikelyOTP(from: ["Your verification code is 739-104 for login"]) == "739104")
        #expect(ScreenOCRService.extractLikelyOTP(from: ["Order total $124.50", "Item 202612"]) == nil)
    }

    @Test("Default MirrorSettings uses Frameless, 2XL Edge-to-Edge, H.265 1920p, Responsive Pacing, and Opus audio")
    func defaultSettingsVerification() {
        let defaults = MirrorSettings()
        #expect(defaults.titaniumFinish == .frameless)
        #expect(defaults.windowScale == .doubleXL)
        #expect(defaults.windowScale.isEdgeToEdge == true)
        #expect(WindowScalePreset.tripleXL.usesFullDisplayHeight == true)
        #expect(WindowScalePreset.allCases.map(\.label) == ["S", "M", "L", "XL", "2XL", "3XL"])
        #expect(defaults.codec == .h265)
        #expect(defaults.resolution == .crisp)
        #expect(defaults.bitRate == .mbps8)
        #expect(defaults.videoPacingMode == .balanced)
        #expect(defaults.pinTopBar == false)
        #expect(defaults.wakeScreenOnPhysicalTouch == true)
        #expect(defaults.audioMode == .macOnly)
        #expect(defaults.audioCodec == .opus)
        #expect(defaults.audioLatency == .balanced)
    }

    @Test("VideoFramePacer absorbs Wi-Fi bursts without dropping frames even during active press-hold scrolling")
    func videoFramePacerAbsorbsWiFiBursts() {
        let pacer = VideoFramePacer<Int>(isWireless: true, pacingMode: .silky)
        let vsync = 1.0 / 120.0
        let frameStep = 1.0 / 30.0 // 33.33 ms

        var presented: [(id: Int, time: Double)] = []
        var simTime = 10.0
        for i in 0..<6 {
            let ptsUs = UInt64(Double(i) * frameStep * 1_000_000.0)
            pacer.enqueue(frame: i, ptsUs: ptsUs, arrivalTime: 10.0 + Double(i) * frameStep)
        }

        // User is actively pressing & scrolling during an 85 ms Wi-Fi burst!
        pacer.notifyUserInteraction(at: 10.22)
        let burstArrival = 10.0 + 8.0 * frameStep + 0.025
        for i in 6..<9 {
            let ptsUs = UInt64(Double(i) * frameStep * 1_000_000.0)
            pacer.enqueue(frame: i, ptsUs: ptsUs, arrivalTime: burstArrival + Double(i - 6) * 0.0005)
        }
        for i in 9..<11 {
            let ptsUs = UInt64(Double(i) * frameStep * 1_000_000.0)
            pacer.enqueue(frame: i, ptsUs: ptsUs, arrivalTime: 10.0 + Double(i) * frameStep + 0.005)
        }

        while simTime <= 10.65 {
            if let f = pacer.dequeueForVSync(targetPresentationTime: simTime, vsyncIntervalSec: vsync) {
                presented.append((f, simTime))
            }
            simTime += vsync
        }

        // Silky mode preserves ALL burst frames (6, 7, 8) with 0 drops even while scrolling!
        let ids = presented.map(\.id)
        #expect(ids.contains(6))
        #expect(ids.contains(7))
        #expect(ids.contains(8))
        #expect(pacer.droppedCount == 0)
    }

    @Test("VideoFramePacer Direct mode jumps immediately to newest frame with 0 ms buffer")
    func videoFramePacerDirectModeZeroBuffer() {
        let pacer = VideoFramePacer<Int>(isWireless: true, pacingMode: .direct)
        let now = 50.0
        pacer.enqueue(frame: 10, ptsUs: 1_000_000, arrivalTime: now)
        pacer.enqueue(frame: 11, ptsUs: 1_016_666, arrivalTime: now + 0.001)
        pacer.enqueue(frame: 12, ptsUs: 1_033_333, arrivalTime: now + 0.002)

        let picked = pacer.dequeueForVSync(targetPresentationTime: now + 0.008, vsyncIntervalSec: 1.0 / 120.0)
        #expect(picked == 12)
        #expect(pacer.droppedCount == 2)
    }

    @Test("VideoFramePacer Soft Catch-Up holds 20-frame 120Hz Wi-Fi burst with zero overflow drops")
    func videoFramePacerHighFPSBurstZeroOverflow() {
        let pacer = VideoFramePacer<Int>(isWireless: true, pacingMode: .silky)
        let vsync = 1.0 / 120.0
        // Seed anchor
        pacer.enqueue(frame: 0, ptsUs: 0, arrivalTime: 20.0)
        _ = pacer.dequeueForVSync(targetPresentationTime: 20.008, vsyncIntervalSec: vsync)

        // Deliver a sudden 18-frame 120 Hz scroll burst (~150 ms) all at once
        for i in 1...18 {
            let ptsUs = UInt64(Double(i) * vsync * 1_000_000.0)
            pacer.enqueue(frame: i, ptsUs: ptsUs, arrivalTime: 20.155 + Double(i) * 0.0002)
        }
        // Capacity is 30 frames, so ZERO overflow drops occur!
        #expect(pacer.droppedCount == 0)
        #expect(pacer.metrics(at: 20.16).queuedFrames == 18)
    }

    @Test("VideoFramePacer Responsive mode wakes instantly on taps/typing and tightens interactive buffer <= 20ms")
    func videoFramePacerResponsiveInstantWakeAndLowLatency() {
        let pacer = VideoFramePacer<Int>(isWireless: true, pacingMode: .balanced)
        let vsync = 1.0 / 120.0

        // Seed stream and let a single 1% Wi-Fi beacon spike occur during passive viewing
        let firstWake = pacer.enqueue(frame: 0, ptsUs: 0, arrivalTime: 100.0)
        #expect(firstWake == true)
        #expect(pacer.dequeueForVSync(targetPresentationTime: 100.0, vsyncIntervalSec: vsync) == 0)

        // Simulate 1% 120 ms AWDL Wi-Fi outlier — should NOT trap Responsive mode at 145 ms!
        _ = pacer.enqueue(frame: 1, ptsUs: 33_333, arrivalTime: 100.153)
        #expect(pacer.dequeueForVSync(targetPresentationTime: 100.22, vsyncIntervalSec: vsync) == 1)
        #expect(pacer.metrics(at: 100.22).playoutDelayMs < 95.0)

        // Now user taps/clicks after 60 ms static pause -> must drop playout buffer to 0 ms and present with 0 ms hold!
        pacer.notifyUserInteraction(at: 100.28)
        let wakeOnTap = pacer.enqueue(frame: 2, ptsUs: 280_000, arrivalTime: 100.29)
        #expect(wakeOnTap == true)
        #expect(pacer.metrics(at: 100.29).playoutDelayMs == 0.0)
        // Must dequeue immediately at exact arrivalTime with 0 ms wait!
        #expect(pacer.dequeueForVSync(targetPresentationTime: 100.29, vsyncIntervalSec: vsync) == 2)

        // Follow-up interactive drag frame 8.33 ms later also wakes GPU immediately with 0 ms hold!
        let wakeOnDrag = pacer.enqueue(frame: 3, ptsUs: 288_333, arrivalTime: 100.298)
        #expect(wakeOnDrag == true)
        #expect(pacer.dequeueForVSync(targetPresentationTime: 100.298, vsyncIntervalSec: vsync) == 3)
    }

    @Test("Keyboard Up/Down arrows generate smooth centered capacitive scroll swipes for all apps")
    func keyboardArrowScrollSwipeGeneration() {
        let downSteps = TrackpadGestureEngine.keyboardScrollSwipeSteps(direction: .down, largePage: false)
        #expect(downSteps.count == 11) // 1 DOWN + 9 MOVE + 1 UP
        #expect(downSteps.first?.action == .down)
        #expect(downSteps.last?.action == .up)
        // Down arrow scrolls down / next Reel -> finger swipes UP (y decreases from 0.67 to 0.33)
        #expect(downSteps.first!.y > 0.60)
        #expect(downSteps.last!.y < 0.40)
        for i in 0..<downSteps.count {
            #expect(downSteps[i].pointerID == TrackpadGestureEngine.keyboardSwipePointerID)
            #expect(abs(downSteps[i].x - 0.50) < 0.0001)
            if i > 0 {
                #expect(downSteps[i].delaySec > downSteps[i - 1].delaySec)
                #expect(downSteps[i].y <= downSteps[i - 1].y)
            }
        }

        let upSteps = TrackpadGestureEngine.keyboardScrollSwipeSteps(direction: .up, largePage: false)
        #expect(upSteps.first?.action == .down)
        #expect(upSteps.last?.action == .up)
        // Up arrow scrolls up / previous Reel -> finger swipes DOWN (y increases from 0.33 to 0.67)
        #expect(upSteps.first!.y < 0.40)
        #expect(upSteps.last!.y > 0.60)
        for i in 1..<upSteps.count {
            #expect(upSteps[i].y >= upSteps[i - 1].y)
        }
    }

    @Test("PhysicalTouchWakeMonitor discovers touchscreens/stylus cleanly and ignores touchpads and grip noise")
    func physicalTouchWakeMonitorParsingAndTriggers() {
        let sampleGeteventLP = """
        add device 1: /dev/input/event12
          name:     "sec_e-pen"
          events:
            KEY (0001): BTN_TOUCH             BTN_STYLUS
        add device 2: /dev/input/event9
          name:     "sec_touchpad"
          events:
            KEY (0001): BTN_TOUCH
            ABS (0003): ABS_MT_POSITION_X     : value 0, min 0, max 4095
        add device 3: /dev/input/event8
          name:     "sec_touchscreen"
          events:
            KEY (0001): KEY_WAKEUP            BTN_TOUCH             BTN_GRIPL2
            ABS (0003): ABS_MT_POSITION_X     : value 0, min 0, max 4095
        add device 4: /dev/input/event2
          name:     "pmic_pwrkey"
          events:
            KEY (0001): KEY_POWER
        """

        let paths = PhysicalTouchWakeMonitor.parseTouchInputDevicePaths(from: sampleGeteventLP)
        // Selects real touchscreen first, then stylus; skips sec_touchpad & pmic_pwrkey!
        #expect(paths == ["/dev/input/event8", "/dev/input/event12"])
        #expect(PhysicalTouchWakeMonitor.isSafeEventDevicePath("/dev/input/event8") == true)
        #expect(PhysicalTouchWakeMonitor.isSafeEventDevicePath("/dev/input/event8; rm -rf /") == false)

        // Genuine finger/stylus touch down, wakeup, Samsung screen-off gesture (02be), and MT coordinates trigger wake
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       BTN_TOUCH            DOWN\r") == true)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       BTN_TOOL_FINGER      DOWN") == true)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       KEY_WAKEUP           DOWN") == true)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       02be                 DOWN") == true)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_ABS       ABS_MT_POSITION_X    00000842") == true)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_ABS       ABS_MT_TRACKING_ID   00000007") == true)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("0001 02be 00000001") == true)

        // Finger lift, tracking release (ffffffff/-1), palm/grip noise, and SYN_REPORT must NOT trigger false wakes
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       BTN_TOUCH            UP") == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       BTN_TOOL_FINGER      UP") == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       02be                 UP") == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_ABS       ABS_MT_TRACKING_ID   ffffffff") == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_ABS       ABS_MT_TRACKING_ID   -1") == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_KEY       BTN_GRIPL2           DOWN") == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine("EV_SYN       SYN_REPORT           00000000") == false)
    }

    @Test("PhysicalTouchLineSplitter reassembles split Wi-Fi TCP chunks cleanly")
    func physicalTouchLineSplitterReassemblesChunks() {
        var splitter = PhysicalTouchLineSplitter()
        // First TCP packet splits mid-line before DOWN\r\n
        let lines1 = splitter.push("EV_KEY       BTN_TOUCH")
        #expect(lines1.isEmpty)

        let lines2 = splitter.push("            DOWN\r\nEV_SYN       SYN_REPORT")
        #expect(lines2 == ["EV_KEY       BTN_TOUCH            DOWN"])
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine(lines2[0]) == true)

        let lines3 = splitter.push("           00000000\r\nEV_KEY       02be                 DOWN\n")
        #expect(lines3 == [
            "EV_SYN       SYN_REPORT           00000000",
            "EV_KEY       02be                 DOWN"
        ])
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine(lines3[0]) == false)
        #expect(PhysicalTouchWakeMonitor.isPhysicalTouchTriggerLine(lines3[1]) == true)
    }

    @Test("Default language is English, persists through JSON, and decodes legacy settings cleanly")
    func defaultLanguageIsEnglishAndPersists() throws {
        var settings = MirrorSettings()
        #expect(settings.language == .english)

        settings.language = .arabic
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(MirrorSettings.self, from: encoded)
        #expect(decoded.language == .arabic)

        // Legacy v1.0.x JSON without a "language" key must default cleanly to .english
        let legacyJSON = Data("""
        {
            "codec": "h264",
            "pinTopBar": true
        }
        """.utf8)
        let legacyDecoded = try JSONDecoder().decode(MirrorSettings.self, from: legacyJSON)
        #expect(legacyDecoded.language == .english)
        #expect(legacyDecoded.codec == .h264)
        #expect(legacyDecoded.pinTopBar == true)
    }

    @Test("All 8 supported languages have zero missing or empty localization keys")
    func allEightLanguagesHaveZeroMissingKeys() {
        #expect(AppLanguage.allCases.count == 8)
        #expect(!L10n.allKeys.isEmpty)
        for lang in AppLanguage.allCases {
            let missing = L10n.missingKeys(for: lang)
            #expect(missing.isEmpty, "Missing keys for \(lang.rawValue): \(missing)")
        }
    }

    @Test("All non-English translations preserve exact positional placeholders")
    func allTranslationsPreserveExactPlaceholders() throws {
        let regex = try NSRegularExpression(pattern: #"\{\d+\}"#)
        func extractPlaceholders(_ text: String) -> [String] {
            let nsText = text as NSString
            let range = NSRange(location: 0, length: nsText.length)
            return regex.matches(in: text, range: range).map { nsText.substring(with: $0.range) }
        }

        for lang in AppLanguage.allCases where lang != .english {
            for key in L10n.allKeys {
                let translated = L10n.t(key, lang)
                let keyPlaceholders = extractPlaceholders(key)
                let valPlaceholders = extractPlaceholders(translated)
                #expect(
                    Set(keyPlaceholders) == Set(valPlaceholders),
                    "Placeholder set mismatch for [\(lang.rawValue)] key \"\(key)\" -> \"\(translated)\""
                )
                #expect(
                    keyPlaceholders.count == valPlaceholders.count,
                    "Placeholder count mismatch for [\(lang.rawValue)] key \"\(key)\" -> \"\(translated)\""
                )
            }
        }
    }

    @Test("Arabic uses RTL layout direction while other 7 languages are LTR, and L10n.fmt substitutes args")
    func arabicIsRTLAndFormattingSubstitutesArgs() {
        #expect(AppLanguage.arabic.isRTL == true)
        #expect(AppLanguage.arabic.layoutDirection == .rightToLeft)

        let ltrLanguages = AppLanguage.allCases.filter { $0 != .arabic }
        #expect(ltrLanguages.count == 7)
        for lang in ltrLanguages {
            #expect(lang.isRTL == false)
            #expect(lang.layoutDirection == .leftToRight)
        }

        #expect(
            L10n.fmt("Sending ({0}/{1}) {2}…", .english, ["1", "3", "photo.jpg"]) ==
                "Sending (1/3) photo.jpg…"
        )
    }

    @Test("Window floating strictly requires active mirroring AND alwaysOnTop across all sizes (S–3XL)")
    func windowFloatStrictlyRespectsAlwaysOnTopAcrossAllSizes() {
        var settings = MirrorSettings()
        #expect(settings.alwaysOnTop == false)

        for scale in WindowScalePreset.allCases {
            settings.windowScale = scale
            settings.alwaysOnTop = false
            #expect(settings.shouldFloatWindow(isMirroring: true) == false, "Unpinned \(scale.label) must not float while mirroring")
            #expect(settings.shouldFloatWindow(isMirroring: false) == false, "Unpinned \(scale.label) must not float while idle")

            settings.alwaysOnTop = true
            #expect(settings.shouldFloatWindow(isMirroring: true) == true, "Pinned \(scale.label) must float while mirroring")
            #expect(settings.shouldFloatWindow(isMirroring: false) == false, "Disconnected/idle Device Hub must NEVER stay floating even if alwaysOnTop was enabled")
        }
    }

    @Test("PhoneMirroringIndicator defaults to Wi-Fi Only, persists cleanly, and builds shell-safe Base64 commands")
    func phoneMirroringIndicatorModesAndShellSafety() throws {
        // Default mode is Wi-Fi Only
        let defaults = MirrorSettings()
        #expect(defaults.phoneIndicatorMode == .wifiOnly)
        #expect(PhoneMirroringIndicatorMode.wifiOnly.shouldShow(for: .wifi) == true)
        #expect(PhoneMirroringIndicatorMode.wifiOnly.shouldShow(for: .usb) == false)
        #expect(PhoneMirroringIndicatorMode.always.shouldShow(for: .wifi) == true)
        #expect(PhoneMirroringIndicatorMode.always.shouldShow(for: .usb) == true)
        #expect(PhoneMirroringIndicatorMode.off.shouldShow(for: .wifi) == false)
        #expect(PhoneMirroringIndicatorMode.off.shouldShow(for: .usb) == false)

        // Legacy settings JSON without phoneIndicatorMode decodes cleanly to .wifiOnly
        let legacyJSON = Data(#"{"codec":"h265"}"#.utf8)
        let decoded = try JSONDecoder().decode(MirrorSettings.self, from: legacyJSON)
        #expect(decoded.phoneIndicatorMode == .wifiOnly)

        // Command builder encodes Arabic/quoted/shell-metacharacter titles safely via Base64 and installs trap '' HUP
        let trickyTitle = "البث عبر Wi-Fi $(rm -rf /)"
        let trickySubtitle = "Alex's \"MacBook\" & `echo`"
        let cmd = PhoneMirroringIndicator.buildShellCommand(
            title: trickyTitle,
            subtitle: trickySubtitle,
            appName: "Glance"
        )
        #expect(cmd.hasPrefix("trap '' HUP; CLASSPATH=/data/local/tmp/glance-indicator.jar exec app_process / com.glance.indicator.Main hold-b64 "))
        #expect(!cmd.contains("$(rm"))
        #expect(!cmd.contains("`echo`"))
        #expect(cmd.contains(PhoneMirroringIndicator.encodeBase64UTF8(trickyTitle)))
        #expect(cmd.contains(PhoneMirroringIndicator.encodeBase64UTF8(trickySubtitle)))

        // Remote stop signal marker parser
        #expect(PhoneMirroringIndicator.isRemoteStopSignalLine("GLANCE_INDICATOR_STOP_REQUESTED\r") == true)
        #expect(PhoneMirroringIndicator.isRemoteStopSignalLine("  GLANCE_INDICATOR_STOP_REQUESTED  ") == true)
        #expect(PhoneMirroringIndicator.isRemoteStopSignalLine("GLANCE_INDICATOR_READY") == false)
        #expect(PhoneMirroringIndicator.isRemoteStopSignalLine("") == false)

        // Bundled glance-indicator.jar is located alongside adb & scrcpy-server
        let tools = try ToolLocator.locate()
        #expect(tools.indicatorJarURL != nil)
        #expect(FileManager.default.fileExists(atPath: tools.indicatorJarURL!.path))
    }

    @Test("ADBTrackDevicesFrameDecoder decodes split length-prefixed frames and empty snapshots cleanly")
    func adbTrackDevicesFrameDecoderHandlesSplitChunks() {
        var decoder = ADBTrackDevicesFrameDecoder()
        let payload = "RFCX1234567            device usb:17825792X product:pa3qxxx model:SM_S938B device:pa3q transport_id:25\n"
        let header = String(format: "%04x", payload.utf8.count)
        let full = Data((header + payload + "0000").utf8)

        // Split right through the 4-byte hex header and payload
        let part1 = full.prefix(2)
        let part2 = full.dropFirst(2).prefix(20)
        let part3 = full.dropFirst(22)

        #expect(decoder.push(Data(part1)).isEmpty)
        #expect(decoder.push(Data(part2)).isEmpty)
        let snapshots = decoder.push(Data(part3))
        #expect(snapshots.count == 2)
        #expect(snapshots[0].count == 1)
        #expect(snapshots[0][0].serial == "RFCX1234567")
        #expect(snapshots[0][0].transport == .usb)
        #expect(snapshots[1].isEmpty)
    }

    @Test("USBHandoffStateMachine switches only on newly plugged matching USB-C device and avoids Go Wi-Fi bounce loops")
    func usbHandoffStateMachineMatchingAndBaselineSafety() throws {
        // Default setting is enabled & backwards compatible
        #expect(MirrorSettings().autoSwitchWiFiToUSB == true)
        let legacyDecoded = try JSONDecoder().decode(MirrorSettings.self, from: Data(#"{"codec":"h265"}"#.utf8))
        #expect(legacyDecoded.autoSwitchWiFiToUSB == true)

        let wifiPhone = AndroidDevice(serial: "192.168.1.42:5555", state: .device, transport: .wifi, modelCode: "SM_S938B", deviceCode: "pa3q")
        let samePhoneUSB = AndroidDevice(serial: "RFCX1234567", state: .device, transport: .usb, modelCode: "SM_S938B", deviceCode: "pa3q")
        let otherPhoneUSB = AndroidDevice(serial: "OTHER123456", state: .device, transport: .usb, modelCode: "SM_S938B", deviceCode: "pa3q")

        // Scenario 1: Mirroring over Wi-Fi (no USB attached), another phone plugs in (ignored), then our phone plugs in -> triggers!
        var sm1 = USBHandoffStateMachine(targetHardwareSerial: "RFCX1234567", targetModelCode: "SM_S938B", targetDeviceCode: "pa3q")
        #expect(sm1.processSnapshot([wifiPhone]) == nil) // baseline
        #expect(sm1.processSnapshot([wifiPhone, otherPhoneUSB]) == nil) // different hardware serial -> ignored!
        let matched1 = sm1.processSnapshot([wifiPhone, otherPhoneUSB, samePhoneUSB])
        #expect(matched1?.serial == "RFCX1234567")
        #expect(sm1.processSnapshot([wifiPhone, samePhoneUSB]) == nil) // fires at most once

        // Scenario 2: 1-Click "Go Wi-Fi" while cable is STILL attached -> must NOT immediately bounce back to USB!
        var sm2 = USBHandoffStateMachine(targetHardwareSerial: "RFCX1234567", targetModelCode: "SM_S938B", targetDeviceCode: "pa3q")
        #expect(sm2.processSnapshot([wifiPhone, samePhoneUSB]) == nil) // baseline includes already-attached cable
        #expect(sm2.processSnapshot([wifiPhone, samePhoneUSB]) == nil) // still attached -> stays on Wi-Fi!
        #expect(sm2.processSnapshot([wifiPhone]) == nil)               // user unplugs cable -> baseline cleared
        let matched2 = sm2.processSnapshot([wifiPhone, samePhoneUSB])  // later plugs cable back in -> auto-switches to USB-C!
        #expect(matched2?.serial == "RFCX1234567")
    }

    @Test("MirrorTopBarLayoutTier adapts cleanly to Small/Medium/Large widths without horizontal overflow")
    func mirrorTopBarLayoutTierPreventsOverflowOnSmallSizes() {
        // S (~220–285 pt) and narrow M (< 330 pt) use compact tier whose controls fit well inside 220 pt
        for width in [CGFloat(220), 250, 290, 329] {
            let tier = MirrorTopBarLayoutTier.forAvailableWidth(width)
            #expect(tier == .compact)
            #expect(tier.minimumControlWidth <= width)
        }
        // Medium / L (330..<430 pt) use medium tier
        for width in [CGFloat(330), 360, 429] {
            let tier = MirrorTopBarLayoutTier.forAvailableWidth(width)
            #expect(tier == .medium)
            #expect(tier.minimumControlWidth <= width)
        }
        // XL / 2XL / 3XL / Landscape (>= 430 pt) use full tier
        for width in [CGFloat(430), 480, 900] {
            let tier = MirrorTopBarLayoutTier.forAvailableWidth(width)
            #expect(tier == .full)
            #expect(tier.minimumControlWidth <= width)
        }
    }
}
