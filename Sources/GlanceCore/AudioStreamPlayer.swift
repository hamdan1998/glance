import Foundation
import AVFoundation
import AudioToolbox
import CoreAudio
import os

// MARK: - Live Audio Telemetry

public struct AudioStreamMetrics: Equatable, Sendable {
    public var codecName: String = "opus"
    public var bufferedMs: Double = 0
    public var targetMs: Double = 45
    public var playbackRate: Double = 1.0
    public var underflows: UInt64 = 0
    public var hardTrims: UInt64 = 0
    public var packetsReceived: UInt64 = 0

    public init(
        codecName: String = "opus",
        bufferedMs: Double = 0,
        targetMs: Double = 45,
        playbackRate: Double = 1.0,
        underflows: UInt64 = 0,
        hardTrims: UInt64 = 0,
        packetsReceived: UInt64 = 0
    ) {
        self.codecName = codecName
        self.bufferedMs = bufferedMs
        self.targetMs = targetMs
        self.playbackRate = playbackRate
        self.underflows = underflows
        self.hardTrims = hardTrims
        self.packetsReceived = packetsReceived
    }
}

// MARK: - Native CoreAudio Opus / AAC / Raw PCM Decoder

/// Decodes incoming `scrcpy-server v5.1` audio packets (`opus`, `aac`, or `raw`) into
/// interleaved 48 kHz stereo `Float32` samples using Apple's built-in `AudioToolbox`
/// (`AudioConverter`), with zero external dependencies and <0.1 ms decode time.
public final class ScrcpyAudioDecoder: @unchecked Sendable {
    public enum Codec: Sendable {
        case opus
        case aac
        case raw

        public var label: String {
            switch self {
            case .opus: return "opus"
            case .aac: return "aac"
            case .raw: return "raw"
            }
        }
    }

    public static let sampleRate: Double = 48_000.0
    public static let channels: UInt32 = 2
    private static let kNoMoreDataStatus: OSStatus = 0x6E6F_6461 // 'noda' (yield without EOF)

    public let codec: Codec
    private var converter: AudioConverterRef?
    private var currentFramesPerPacket: UInt32 = 0
    private var opusPreSkipRemaining: Int = 0
    private var scratchFloatOut: [Float] = [Float](repeating: 0, count: 4096 * 2)

    private final class InputContext {
        let bufferPtr: UnsafeMutableRawPointer
        let byteCount: UInt32
        let pktDescPtr: UnsafeMutablePointer<AudioStreamPacketDescription>
        var consumed: Bool = false

        init(packet: Data, variableFrames: UInt32 = 0) {
            let count = max(1, packet.count)
            let buf = UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 8)
            packet.withUnsafeBytes { raw in
                if let src = raw.baseAddress, packet.count > 0 {
                    buf.copyMemory(from: src, byteCount: packet.count)
                }
            }
            let desc = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: 1)
            desc.initialize(to: AudioStreamPacketDescription(
                mStartOffset: 0,
                mVariableFramesInPacket: variableFrames,
                mDataByteSize: UInt32(packet.count)
            ))
            self.bufferPtr = buf
            self.byteCount = UInt32(packet.count)
            self.pktDescPtr = desc
        }

        deinit {
            pktDescPtr.deinitialize(count: 1)
            pktDescPtr.deallocate()
            bufferPtr.deallocate()
        }
    }

    public init(codec: Codec) {
        self.codec = codec
    }

    deinit {
        if let converter {
            AudioConverterDispose(converter)
        }
    }

    /// Parses the optional codec config packet (`OpusHead` for Opus, `AudioSpecificConfig` for AAC).
    public func configure(withConfigPacket configData: Data) {
        switch codec {
        case .opus:
            // RFC 7845 OpusHead: bytes 0..7 = "OpusHead", byte 9 = channels, bytes 10..11 = pre-skip (LE UInt16)
            if configData.count >= 12,
               configData.prefix(8) == Data("OpusHead".utf8) {
                let preSkip = UInt16(configData[10]) | (UInt16(configData[11]) << 8)
                // CoreAudio Opus decoder already handles standard 2.5ms priming; cap extra pre-skip safely
                opusPreSkipRemaining = min(Int(preSkip), 960)
            }
            ensureConverter(framesPerPacket: 960, magicCookie: nil)

        case .aac:
            ensureConverter(framesPerPacket: 1024, magicCookie: configData.isEmpty ? nil : configData)

        case .raw:
            break
        }
    }

    /// Decodes a single media audio packet into interleaved stereo `Float32` samples (48 kHz).
    /// Returns the number of stereo frames written to `outInterleaved`.
    public func decodePacket(_ data: Data) -> [Float] {
        guard !data.isEmpty else { return [] }

        switch codec {
        case .raw:
            let frameCount = data.count / 4
            guard frameCount > 0 else { return [] }
            var out = [Float](repeating: 0, count: frameCount * 2)
            let scale: Float = 1.0 / 32768.0
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                let src = base.assumingMemoryBound(to: Int16.self)
                for i in 0..<(frameCount * 2) {
                    out[i] = Float(Int16(littleEndian: src[i])) * scale
                }
            }
            return out

        case .opus:
            let framesInPacket = Self.parseOpusPacketFrameCount(data)
            ensureConverter(framesPerPacket: UInt32(framesInPacket), magicCookie: nil)
            var decoded = runConverter(packet: data, maxOutFrames: UInt32(max(framesInPacket, 960)))
            if opusPreSkipRemaining > 0 && !decoded.isEmpty {
                let decodedFrames = decoded.count / 2
                let trim = min(opusPreSkipRemaining, decodedFrames)
                opusPreSkipRemaining -= trim
                if trim > 0 {
                    decoded.removeFirst(trim * 2)
                }
            }
            return decoded

        case .aac:
            ensureConverter(framesPerPacket: 1024, magicCookie: nil)
            return runConverter(packet: data, maxOutFrames: 2048)
        }
    }

    /// Computes exact 48 kHz sample count encoded in an RFC 6716 Opus packet from its TOC byte.
    public static func parseOpusPacketFrameCount(_ packet: Data) -> Int {
        guard let toc = packet.first else { return 960 }
        let config = Int((toc >> 3) & 0x1F)
        let frameSamples: Int
        switch config {
        case 0, 4, 8, 12, 14: frameSamples = 480    // 10 ms
        case 1, 5, 9, 13, 15: frameSamples = 960    // 20 ms
        case 2, 6, 10:        frameSamples = 1920   // 40 ms
        case 3, 7, 11:        frameSamples = 2880   // 60 ms
        case 16, 20, 24, 28:  frameSamples = 120    // 2.5 ms
        case 17, 21, 25, 29:  frameSamples = 240    // 5 ms
        case 18, 22, 26, 30:  frameSamples = 480    // 10 ms
        case 19, 23, 27, 31:  frameSamples = 960    // 20 ms
        default:              frameSamples = 960
        }

        let code = toc & 0x03
        switch code {
        case 0:
            return frameSamples
        case 1, 2:
            return frameSamples * 2
        case 3:
            guard packet.count >= 2 else { return frameSamples }
            let count = max(1, Int(packet[1] & 0x3F))
            return min(5760, frameSamples * count)
        default:
            return frameSamples
        }
    }

    private func ensureConverter(framesPerPacket: UInt32, magicCookie: Data?) {
        if converter != nil && currentFramesPerPacket == framesPerPacket && magicCookie == nil {
            return
        }
        if let existing = converter {
            AudioConverterDispose(existing)
            converter = nil
        }

        let formatID: AudioFormatID = (codec == .opus) ? kAudioFormatOpus : kAudioFormatMPEG4AAC
        var inDesc = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate,
            mFormatID: formatID,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: framesPerPacket,
            mBytesPerFrame: 0,
            mChannelsPerFrame: Self.channels,
            mBitsPerChannel: 0,
            mReserved: 0
        )
        var outDesc = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsFloat | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: Self.channels,
            mBitsPerChannel: 32,
            mReserved: 0
        )

        var created: AudioConverterRef?
        let status = AudioConverterNew(&inDesc, &outDesc, &created)
        guard status == noErr, let created else { return }

        if let cookie = magicCookie, !cookie.isEmpty {
            cookie.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                AudioConverterSetProperty(
                    created,
                    kAudioConverterDecompressionMagicCookie,
                    UInt32(cookie.count),
                    base
                )
            }
        }

        self.converter = created
        self.currentFramesPerPacket = framesPerPacket
    }

    private func runConverter(packet: Data, maxOutFrames: UInt32) -> [Float] {
        guard let converter else { return [] }
        let neededSamples = Int(maxOutFrames) * 2
        if scratchFloatOut.count < neededSamples {
            scratchFloatOut = [Float](repeating: 0, count: neededSamples)
        }

        let ctx = InputContext(packet: packet)
        var ioPackets: UInt32 = maxOutFrames

        let status = scratchFloatOut.withUnsafeMutableBytes { outRaw -> OSStatus in
            var abl = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: Self.channels,
                    mDataByteSize: UInt32(neededSamples * MemoryLayout<Float>.size),
                    mData: outRaw.baseAddress
                )
            )
            let userData = Unmanaged.passUnretained(ctx).toOpaque()
            return AudioConverterFillComplexBuffer(
                converter,
                { _, ioNumberDataPackets, ioData, outDataPacketDescription, inUserData in
                    guard let inUserData else {
                        ioNumberDataPackets.pointee = 0
                        return ScrcpyAudioDecoder.kNoMoreDataStatus
                    }
                    let c = Unmanaged<InputContext>.fromOpaque(inUserData).takeUnretainedValue()
                    if c.consumed {
                        ioNumberDataPackets.pointee = 0
                        return ScrcpyAudioDecoder.kNoMoreDataStatus
                    }
                    c.consumed = true
                    ioNumberDataPackets.pointee = 1
                    ioData.pointee.mNumberBuffers = 1
                    ioData.pointee.mBuffers.mNumberChannels = ScrcpyAudioDecoder.channels
                    ioData.pointee.mBuffers.mDataByteSize = c.byteCount
                    ioData.pointee.mBuffers.mData = c.bufferPtr
                    if let outDescPtr = outDataPacketDescription {
                        outDescPtr.pointee = c.pktDescPtr
                    }
                    return noErr
                },
                userData,
                &ioPackets,
                &abl,
                nil
            )
        }

        guard status == noErr || status == Self.kNoMoreDataStatus, ioPackets > 0 else {
            return []
        }

        return Array(scratchFloatOut[0..<(Int(ioPackets) * 2)])
    }
}

// MARK: - Adaptive Smooth-Resampling Audio Regulator (sc_audio_regulator + NetEQ Design)

/// Real-time lock-safe stereo 48 kHz Float32 circular audio buffer with:
/// 1. Smooth PI-controlled fractional resampling (`0.985x … 1.018x`, pitch-imperceptible)
///    to absorb clock skew and Wi-Fi jitter with ZERO hard chops or skips.
/// 2. Adaptive Wi-Fi jitter cushion that raises headroom smoothly on Wi-Fi spikes and
///    relaxes back to tight lip-sync latency when the network steadies.
/// 3. Zero dead-silence re-priming traps: micro-ramps to/from zero in 0.5 ms on rare underruns
///    and resumes immediately on the next arriving packet.
/// 4. Hann equal-power crossfade only if an extreme >220 ms network freeze dumps a huge backlog.
public final class PCMAudioRingBuffer: @unchecked Sendable {
    public static let sampleRate: Double = 48_000.0
    public static let channels: Int = 2
    public static let bytesPerFrame: Int = 4 // 2 ch × 2 bytes (Int16)

    public let capacityFrames: Int
    public let baseTargetFrames: Double
    public let maxAdaptiveTargetFrames: Double
    public let initialPrefillFrames: Int
    public let hardCeilingFrames: Int

    private var lockPtr: UnsafeMutablePointer<os_unfair_lock>
    private var leftRing: [Float]
    private var rightRing: [Float]

    private var readPos: Double = 0.0     // fractional stereo frame index in [0, capacityFrames)
    private var writeIndex: Int = 0       // integer stereo frame index in [0, capacityFrames)
    private var countFrames: Double = 0.0 // available stereo frames ahead of readPos

    private var hasStartedPlayback: Bool = false
    private var adaptiveTargetFrames: Double
    private var avgBufferedFrames: Double
    private var playbackRate: Double = 1.0
    private var peakJitterMs: Double = 0.0
    private var lastWriteTime: CFAbsoluteTime = 0
    private var underrunDebtFrames: Double = 0.0

    // Click-free state on CoreAudio render side
    private var desiredGain: Float = 1.0
    private var currentGain: Float = 1.0
    private var lastOutLeft: Float = 0.0
    private var lastOutRight: Float = 0.0
    private var needsFadeIn: Bool = true
    private var fadeInRemaining: Int = 0

    private var underflowCount: UInt64 = 0
    private var hardTrimCount: UInt64 = 0
    private var packetsCount: UInt64 = 0

    public init(
        capacityMs: Int = 520,
        baseTargetMs: Int = 42,
        maxAdaptiveTargetMs: Int = 95,
        hardCeilingMs: Int = 220
    ) {
        let framesPerMs = Self.sampleRate / 1000.0
        self.capacityFrames = max(4096, Int(Double(capacityMs) * framesPerMs))
        self.baseTargetFrames = max(480.0, Double(baseTargetMs) * framesPerMs)
        self.maxAdaptiveTargetFrames = max(self.baseTargetFrames, Double(maxAdaptiveTargetMs) * framesPerMs)
        self.initialPrefillFrames = min(Int(self.baseTargetFrames), Int(36.0 * framesPerMs))
        self.hardCeilingFrames = min(self.capacityFrames - 1024, max(Int(self.maxAdaptiveTargetFrames) + Int(90.0 * framesPerMs), Int(Double(hardCeilingMs) * framesPerMs)))

        self.adaptiveTargetFrames = self.baseTargetFrames
        self.avgBufferedFrames = self.baseTargetFrames

        self.leftRing = [Float](repeating: 0, count: self.capacityFrames)
        self.rightRing = [Float](repeating: 0, count: self.capacityFrames)

        self.lockPtr = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock())
    }

    /// Compatibility initializer matching earlier test signature.
    public convenience init(
        capacityMs: Int = 520,
        prefillMs: Int,
        maxLatencyMs: Int,
        trimTargetMs: Int
    ) {
        self.init(
            capacityMs: max(capacityMs, maxLatencyMs + 120),
            baseTargetMs: min(prefillMs, trimTargetMs),
            maxAdaptiveTargetMs: trimTargetMs,
            hardCeilingMs: maxLatencyMs
        )
    }

    deinit {
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    public var bufferedFrames: Int {
        os_unfair_lock_lock(lockPtr)
        let v = Int(countFrames)
        os_unfair_lock_unlock(lockPtr)
        return v
    }

    public var bufferedMs: Double {
        Double(bufferedFrames) / (Self.sampleRate / 1000.0)
    }

    public var currentTargetMs: Double {
        os_unfair_lock_lock(lockPtr)
        let v = adaptiveTargetFrames / (Self.sampleRate / 1000.0)
        os_unfair_lock_unlock(lockPtr)
        return v
    }

    public var currentPlaybackRate: Double {
        os_unfair_lock_lock(lockPtr)
        let v = playbackRate
        os_unfair_lock_unlock(lockPtr)
        return v
    }

    public func snapshotMetrics(codecName: String) -> AudioStreamMetrics {
        os_unfair_lock_lock(lockPtr)
        let m = AudioStreamMetrics(
            codecName: codecName,
            bufferedMs: countFrames / (Self.sampleRate / 1000.0),
            targetMs: adaptiveTargetFrames / (Self.sampleRate / 1000.0),
            playbackRate: playbackRate,
            underflows: underflowCount,
            hardTrims: hardTrimCount,
            packetsReceived: packetsCount
        )
        os_unfair_lock_unlock(lockPtr)
        return m
    }

    public func reset() {
        os_unfair_lock_lock(lockPtr)
        readPos = 0.0
        writeIndex = 0
        countFrames = 0.0
        hasStartedPlayback = false
        adaptiveTargetFrames = baseTargetFrames
        avgBufferedFrames = baseTargetFrames
        playbackRate = 1.0
        peakJitterMs = 0.0
        lastWriteTime = 0
        underrunDebtFrames = 0.0
        lastOutLeft = 0
        lastOutRight = 0
        needsFadeIn = true
        fadeInRemaining = 0
        underflowCount = 0
        hardTrimCount = 0
        packetsCount = 0
        os_unfair_lock_unlock(lockPtr)
    }

    /// Appends raw interleaved 16-bit signed little-endian stereo PCM bytes.
    public func writePCMBytes(_ data: Data) {
        let incomingFrames = data.count / Self.bytesPerFrame
        guard incomingFrames > 0 else { return }

        var interleaved = [Float](repeating: 0, count: incomingFrames * 2)
        let scale: Float = 1.0 / 32768.0
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            let src = base.assumingMemoryBound(to: Int16.self)
            for i in 0..<(incomingFrames * 2) {
                interleaved[i] = Float(Int16(littleEndian: src[i])) * scale
            }
        }
        writeInterleavedFloat(interleaved)
    }

    /// Appends decoded interleaved stereo Float32 samples (48 kHz) from Opus/AAC/raw decoder.
    public func writeInterleavedFloat(_ samples: [Float]) {
        let incomingFrames = samples.count / 2
        guard incomingFrames > 0 else { return }

        let now = CFAbsoluteTimeGetCurrent()
        let packetDurationMs = (Double(incomingFrames) / Self.sampleRate) * 1000.0

        os_unfair_lock_lock(lockPtr)
        packetsCount &+= 1

        // 1. Fast-attack, slow-decay live arrival jitter estimator (WebRTC NetEQ style)
        // Expands headroom immediately on Wi-Fi DTIM/beacon spikes so underruns stop,
        // and gently relaxes back toward tight lip-sync latency once Wi-Fi steadies.
        if lastWriteTime > 0 {
            let wallDeltaMs = (now - lastWriteTime) * 1000.0
            let excessGapMs = max(0.0, wallDeltaMs - packetDurationMs)
            if excessGapMs > 10.0 && excessGapMs < 350.0 {
                peakJitterMs = max(peakJitterMs, min(excessGapMs * 1.05, 165.0))
            } else {
                // Smooth relaxation (~4 ms/sec when packets arrive steadily)
                peakJitterMs = max(0.0, peakJitterMs - 0.08)
            }
            let desiredTarget = min(
                maxAdaptiveTargetFrames,
                baseTargetFrames + (peakJitterMs * (Self.sampleRate / 1000.0))
            )
            let alpha = desiredTarget > adaptiveTargetFrames ? 0.55 : 0.012
            adaptiveTargetFrames = adaptiveTargetFrames * (1.0 - alpha) + desiredTarget * alpha
        }
        lastWriteTime = now

        // 2. Write interleaved Float32 samples into planar circular buffers
        let framesToWrite = min(incomingFrames, capacityFrames - 64)
        let skipFrames = incomingFrames - framesToWrite
        let cap = capacityFrames

        samples.withUnsafeBufferPointer { srcBuf in
            guard let srcPtr = srcBuf.baseAddress else { return }
            var wIdx = writeIndex
            var srcIdx = skipFrames * 2
            for _ in 0..<framesToWrite {
                leftRing[wIdx] = srcPtr[srcIdx]
                rightRing[wIdx] = srcPtr[srcIdx + 1]
                wIdx += 1
                if wIdx == cap { wIdx = 0 }
                srcIdx += 2
            }
            writeIndex = wIdx
        }

        countFrames += Double(framesToWrite)

        // 3. Overflow protection
        let maxUsable = Double(cap - 64)
        if countFrames > maxUsable {
            let overflow = countFrames - maxUsable
            readPos = (readPos + overflow).truncatingRemainder(dividingBy: Double(cap))
            countFrames = maxUsable
        }

        // 4. Clean underrun-debt absorption + extreme stall recovery (128-sample Hann crossfade)
        // If a transient Wi-Fi stall caused silence during an underrun and then dumped a delayed burst,
        // smoothly crossfade past the stale debt so latency NEVER stays permanently bloated!
        let excessOverTarget = countFrames - adaptiveTargetFrames
        let shouldAbsorbDebt = underrunDebtFrames > 256.0 && excessOverTarget > 960.0
        let shouldHardTrim = countFrames > Double(hardCeilingFrames)

        if shouldAbsorbDebt || shouldHardTrim {
            let dropFrames: Double
            if shouldHardTrim {
                dropFrames = max(0.0, countFrames - adaptiveTargetFrames)
                underrunDebtFrames = 0.0
                hardTrimCount &+= 1
            } else {
                dropFrames = min(underrunDebtFrames, excessOverTarget)
                underrunDebtFrames = max(0.0, underrunDebtFrames - dropFrames)
            }

            if dropFrames > 256.0 {
                let xfadeLen = 128
                let oldStart = Int(readPos) % cap
                let newReadPos = (readPos + dropFrames).truncatingRemainder(dividingBy: Double(cap))
                let newStart = Int(newReadPos) % cap

                for i in 0..<xfadeLen {
                    let t = Float(i) / Float(xfadeLen)
                    let fadeOut = 0.5 * (1.0 + cos(Float.pi * t))
                    let fadeIn = 1.0 - fadeOut
                    let oIdx = (oldStart + i) % cap
                    let nIdx = (newStart + i) % cap
                    leftRing[nIdx] = leftRing[oIdx] * fadeOut + leftRing[nIdx] * fadeIn
                    rightRing[nIdx] = rightRing[oIdx] * fadeOut + rightRing[nIdx] * fadeIn
                }
                readPos = newReadPos
                countFrames -= dropFrames
                avgBufferedFrames = countFrames
            }
        }

        // 5. Initial one-time startup prime (wait until adaptive target is ready)
        if !hasStartedPlayback && Int(countFrames) >= initialPrefillFrames {
            hasStartedPlayback = true
            avgBufferedFrames = countFrames
            needsFadeIn = true
        }

        // 6. Smooth PI drift regulator (modeled on scrcpy's sc_audio_regulator.c)
        if hasStartedPlayback {
            avgBufferedFrames = avgBufferedFrames * 0.90 + countFrames * 0.10
            let errorFrames = avgBufferedFrames - adaptiveTargetFrames
            let deadbandFrames: Double = (playbackRate == 1.0) ? 192.0 : 48.0 // 4 ms engage, 1 ms release

            if abs(errorFrames) <= deadbandFrames {
                playbackRate = 1.0
            } else {
                // Smoothly converge clock drift / jitter excess at max ±1.8% (pitch-imperceptible)
                var rateDelta = errorFrames / (Self.sampleRate * 2.0)
                rateDelta = max(-0.015, min(0.018, rateDelta))
                // Never accelerate playback when instantaneous buffer is at or below target
                if rateDelta > 0 && countFrames <= adaptiveTargetFrames {
                    rateDelta = 0
                }
                playbackRate = 1.0 + rateDelta
            }
        }

        os_unfair_lock_unlock(lockPtr)
    }

    public func setTargetGain(_ gain: Float) {
        os_unfair_lock_lock(lockPtr)
        desiredGain = max(0.0, min(1.5, gain))
        os_unfair_lock_unlock(lockPtr)
    }

    /// Real-time CoreAudio pull: fills `frameCount` deinterleaved stereo Float32 samples
    /// using smooth fractional interpolation and click-free gain/underrun ramping.
    @discardableResult
    public func readDeinterleavedFloat(
        intoLeft leftDst: UnsafeMutablePointer<Float>,
        right rightDst: UnsafeMutablePointer<Float>,
        frameCount: Int,
        gain overrideGain: Float? = nil
    ) -> Int {
        guard frameCount > 0 else { return 0 }

        os_unfair_lock_lock(lockPtr)
        let targetGain = overrideGain ?? desiredGain

        guard hasStartedPlayback else {
            os_unfair_lock_unlock(lockPtr)
            for i in 0..<frameCount {
                leftDst[i] = 0
                rightDst[i] = 0
            }
            return 0
        }

        // Consumer-side safety guard: NEVER accelerate into an impending underrun between Wi-Fi bursts!
        var rate = playbackRate
        if countFrames < adaptiveTargetFrames * 0.65 {
            rate = min(rate, 0.988)
        } else if countFrames <= adaptiveTargetFrames {
            rate = min(rate, 1.0)
        }
        let cap = capacityFrames
        let capDouble = Double(cap)
        var pos = readPos
        var avail = countFrames
        var g = currentGain
        let gainStep: Float = 0.015 // smooth ~1.4 ms gain ramp on mute/volume changes

        if needsFadeIn && avail >= 4 {
            fadeInRemaining = 32
            needsFadeIn = false
        }

        var written = 0

        // Need at least 2 frames ahead for linear interpolation
        while written < frameCount && avail > (rate + 1.0) {
            let idx0 = Int(pos)
            let idx1 = (idx0 + 1 == cap) ? 0 : (idx0 + 1)
            let frac = Float(pos - Double(idx0))

            let rawL = leftRing[idx0] + (leftRing[idx1] - leftRing[idx0]) * frac
            let rawR = rightRing[idx0] + (rightRing[idx1] - rightRing[idx0]) * frac

            // Smooth gain interpolation (zero clicks on mute toggle or slider drag)
            g += (targetGain - g) * gainStep

            var env: Float = 1.0
            if fadeInRemaining > 0 {
                env = Float(33 - fadeInRemaining) / 32.0
                fadeInRemaining -= 1
            }

            let outL = rawL * g * env
            let outR = rawR * g * env
            leftDst[written] = outL
            rightDst[written] = outR
            lastOutLeft = outL
            lastOutRight = outR

            pos += rate
            if pos >= capDouble { pos -= capDouble }
            avail -= rate
            written += 1
        }

        readPos = pos
        countFrames = max(0.0, avail)
        currentGain = g

        if written < frameCount {
            let now = CFAbsoluteTimeGetCurrent()
            let isIdleSilencePause = (written == 0 && lastWriteTime > 0 && (now - lastWriteTime) > 0.35)

            if !isIdleSilencePause {
                // Brief network underrun: micro-fade last sample to zero in 24 samples (0.5 ms) — NEVER pause to re-prime!
                let missingFrames = frameCount - written
                underflowCount &+= 1
                underrunDebtFrames = min(Double(capacityFrames / 2), underrunDebtFrames + Double(missingFrames))
                needsFadeIn = true
                // Immediately expand jitter headroom so the next burst doesn't underrun again
                peakJitterMs = min(165.0, peakJitterMs + 24.0)
                let desiredTarget = min(
                    maxAdaptiveTargetFrames,
                    baseTargetFrames + (peakJitterMs * (Self.sampleRate / 1000.0))
                )
                adaptiveTargetFrames = max(adaptiveTargetFrames, desiredTarget)
            } else {
                // True phone audio pause/silence: output clean silence without polluting jitter/debt counters
                underrunDebtFrames = 0
                needsFadeIn = true
            }

            let tailStart = written
            let fadeLen = min(24, frameCount - tailStart)
            let startL = lastOutLeft
            let startR = lastOutRight
            for i in 0..<fadeLen {
                let factor = Float(fadeLen - 1 - i) / Float(max(1, fadeLen))
                leftDst[tailStart + i] = startL * factor
                rightDst[tailStart + i] = startR * factor
            }
            for i in (tailStart + fadeLen)..<frameCount {
                leftDst[i] = 0
                rightDst[i] = 0
            }
            lastOutLeft = 0
            lastOutRight = 0
        }

        os_unfair_lock_unlock(lockPtr)
        return written
    }
}

// MARK: - Low-Latency CoreAudio AVAudioEngine Output Player

/// Plays live forwarded 48 kHz stereo audio from any Android device directly through
/// the Mac's active output device (speakers, AirPods, headphones) via `AVAudioEngine`
/// with 128-frame (2.67 ms) low-latency CoreAudio HAL buffer tuning.
public final class AudioStreamPlayer: @unchecked Sendable {
    public let ringBuffer: PCMAudioRingBuffer
    public let decoder: ScrcpyAudioDecoder

    private let stateLock = NSLock()
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var isRunning = false
    private var _isMuted = false
    private var _volume: Float = 1.0
    private var configObserver: NSObjectProtocol?

    // Saved macOS CoreAudio HAL buffer size so we restore politely on stop()
    private var tunedDeviceID: AudioDeviceID = 0
    private var savedIOBufferFrames: UInt32 = 0

    /// Optional callback receiving decoded raw 16-bit LE stereo PCM bytes + PTS for MP4 recording.
    public var onAudioPacketForRecording: ((Data, UInt64) -> Void)?

    public init(
        codec: ScrcpyAudioDecoder.Codec = .opus,
        baseTargetMs: Int = 42,
        maxAdaptiveTargetMs: Int = 95
    ) {
        self.decoder = ScrcpyAudioDecoder(codec: codec)
        self.ringBuffer = PCMAudioRingBuffer(
            capacityMs: 520,
            baseTargetMs: baseTargetMs,
            maxAdaptiveTargetMs: maxAdaptiveTargetMs,
            hardCeilingMs: max(200, maxAdaptiveTargetMs + 110)
        )
    }

    deinit {
        stop()
    }

    public var isMuted: Bool {
        get { stateLock.withLock { _isMuted } }
        set {
            let effective: Float = stateLock.withLock {
                _isMuted = newValue
                return _isMuted ? 0.0 : _volume
            }
            ringBuffer.setTargetGain(effective)
        }
    }

    public var volume: Float {
        get { stateLock.withLock { _volume } }
        set {
            let effective: Float = stateLock.withLock {
                _volume = max(0.0, min(1.5, newValue))
                return _isMuted ? 0.0 : _volume
            }
            ringBuffer.setTargetGain(effective)
        }
    }

    public var metrics: AudioStreamMetrics {
        ringBuffer.snapshotMetrics(codecName: decoder.codec.label)
    }

    public func configureDecoder(configPacket: Data) {
        decoder.configure(withConfigPacket: configPacket)
    }

    public func start() throws {
        stateLock.lock()
        if isRunning {
            stateLock.unlock()
            return
        }

        // Request 128-frame (2.67 ms) low-latency HAL IO buffer on built-in speakers / wired audio
        tuneOutputDeviceLowLatencyLocked()

        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: PCMAudioRingBuffer.sampleRate,
            channels: AVAudioChannelCount(PCMAudioRingBuffer.channels)
        ) else {
            stateLock.unlock()
            return
        }

        let audioEngine = AVAudioEngine()
        let ring = self.ringBuffer
        ring.setTargetGain(_isMuted ? 0.0 : _volume)

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let leftPtr = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let rightPtr = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }

            ring.readDeinterleavedFloat(
                intoLeft: leftPtr,
                right: rightPtr,
                frameCount: Int(frameCount)
            )
            return noErr
        }

        audioEngine.attach(node)
        audioEngine.connect(node, to: audioEngine.mainMixerNode, format: format)
        audioEngine.prepare()
        try audioEngine.start()

        self.engine = audioEngine
        self.sourceNode = node
        self.isRunning = true

        // Automatically recover if the user connects/disconnects AirPods or switches Mac audio output
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: nil
        ) { [weak self] _ in
            self?.handleOutputDeviceChanged()
        }
        stateLock.unlock()
    }

    public func setMuteAndVolume(muted: Bool? = nil, volume: Float? = nil) {
        let effective: Float = stateLock.withLock {
            if let muted { _isMuted = muted }
            if let volume { _volume = max(0.0, min(1.5, volume)) }
            return _isMuted ? 0.0 : _volume
        }
        ringBuffer.setTargetGain(effective)
    }

    /// Decodes an incoming compressed (`opus`/`aac`) or raw PCM packet and queues it smoothly.
    public func enqueueEncodedPacket(_ packetData: Data, ptsUs: UInt64) {
        let decodedFloat = decoder.decodePacket(packetData)
        guard !decodedFloat.isEmpty else { return }

        ringBuffer.writeInterleavedFloat(decodedFloat)

        if let recorderHook = stateLock.withLock({ onAudioPacketForRecording }) {
            // Convert Float32 back to Int16 LE only while actively recording MP4
            let sampleCount = decodedFloat.count
            var pcmBytes = Data(count: sampleCount * 2)
            pcmBytes.withUnsafeMutableBytes { outRaw in
                guard let dst = outRaw.baseAddress?.assumingMemoryBound(to: Int16.self) else { return }
                for i in 0..<sampleCount {
                    let clamped = max(-1.0, min(1.0, decodedFloat[i]))
                    let s16 = Int16(clamped * 32767.0)
                    dst[i] = s16.littleEndian
                }
            }
            recorderHook(pcmBytes, ptsUs)
        }
    }

    /// Legacy helper for direct raw 16-bit LE stereo PCM packet enqueueing.
    public func enqueuePacket(_ pcmData: Data, ptsUs: UInt64) {
        ringBuffer.writePCMBytes(pcmData)
        let recorderHook = stateLock.withLock { onAudioPacketForRecording }
        recorderHook?(pcmData, ptsUs)
    }

    public func stop() {
        let (eng, obs, devID, origFrames): (AVAudioEngine?, NSObjectProtocol?, AudioDeviceID, UInt32) = stateLock.withLock {
            isRunning = false
            let e = engine
            let o = configObserver
            let d = tunedDeviceID
            let f = savedIOBufferFrames
            engine = nil
            sourceNode = nil
            configObserver = nil
            tunedDeviceID = 0
            savedIOBufferFrames = 0
            onAudioPacketForRecording = nil
            return (e, o, d, f)
        }
        if let obs {
            NotificationCenter.default.removeObserver(obs)
        }
        eng?.stop()
        if devID != 0 && origFrames > 0 {
            var restore = origFrames
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyBufferFrameSize,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectSetPropertyData(devID, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &restore)
        }
        ringBuffer.reset()
    }

    private func handleOutputDeviceChanged() {
        let eng: AVAudioEngine? = stateLock.withLock { isRunning ? engine : nil }
        guard let eng else { return }
        ringBuffer.reset()
        try? eng.start()
    }

    private func tuneOutputDeviceLowLatencyLocked() {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var defaultAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultAddr, 0, nil, &size, &deviceID
        ) == noErr, deviceID != 0 else { return }

        var currentFrames: UInt32 = 0
        var bufSize = UInt32(MemoryLayout<UInt32>.size)
        var bufAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(deviceID, &bufAddr, 0, nil, &bufSize, &currentFrames) == noErr else { return }

        // Only lower buffer if currently > 128 frames (2.67 ms @ 48 kHz)
        let targetFrames: UInt32 = 128
        if currentFrames > targetFrames {
            var desired = targetFrames
            if AudioObjectSetPropertyData(deviceID, &bufAddr, 0, nil, bufSize, &desired) == noErr {
                tunedDeviceID = deviceID
                savedIOBufferFrames = currentFrames
            }
        }
    }
}
