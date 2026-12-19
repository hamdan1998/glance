import Foundation
import QuartzCore
import CoreMedia
import CoreVideo
import VideoToolbox

// MARK: - Annex-B NALU Parser (H.264 & H.265)

public enum AnnexBParser {
    /// Splits an Annex-B byte stream (3-byte `00 00 01` or 4-byte `00 00 00 01` start codes)
    /// into individual raw NAL units with start codes stripped.
    public static func splitNALUnits(from data: Data) -> [Data] {
        guard !data.isEmpty else { return [] }
        return data.withUnsafeBytes { rawBuffer -> [Data] in
            guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return []
            }
            let count = rawBuffer.count
            var units: [Data] = []
            units.reserveCapacity(4)
            var nalStart: Int?
            var i = 0

            while i < count {
                if i + 2 < count && base[i] == 0 && base[i + 1] == 0 {
                    var startCodeLen = 0
                    if base[i + 2] == 1 {
                        startCodeLen = 3
                    } else if i + 3 < count && base[i + 2] == 0 && base[i + 3] == 1 {
                        startCodeLen = 4
                    }

                    if startCodeLen > 0 {
                        if let start = nalStart, i > start {
                            units.append(Data(bytes: base + start, count: i - start))
                        }
                        nalStart = i + startCodeLen
                        i += startCodeLen
                        continue
                    }
                }
                i += 1
            }

            if let start = nalStart, count > start {
                units.append(Data(bytes: base + start, count: count - start))
            } else if nalStart == nil {
                units.append(data)
            }

            return units
        }
    }

    public static func h264NALType(_ nalu: Data) -> UInt8 {
        guard let first = nalu.first else { return 0 }
        return first & 0x1F
    }

    public static func h265NALType(_ nalu: Data) -> UInt8 {
        guard let first = nalu.first else { return 0 }
        return (first >> 1) & 0x3F
    }

    /// Converts an array of NAL units into AVCC/HVCC 4-byte big-endian length-prefixed bytes.
    public static func packLengthPrefixed(_ nalUnits: [Data]) -> Data {
        let totalBytes = nalUnits.reduce(0) { $0 + 4 + $1.count }
        var output = Data(capacity: totalBytes)
        for nalu in nalUnits {
            output.appendUInt32BE(UInt32(nalu.count))
            output.append(nalu)
        }
        return output
    }
}

// MARK: - Zero-Queue Latest-Frame IOSurface Presenter (Properly Retains CVPixelBuffer Pool Lifetime)

/// Presents hardware-decoded `IOSurface`-backed `CVPixelBuffer` frames directly onto a `CALayer`
/// with zero compositor queue, latest-frame coalescing, and clean `CVPixelBuffer` lifetime retention
/// so VideoToolbox's `CVPixelBufferPool` never contends or overwrites an actively displayed frame.
public final class VideoFramePresenter: @unchecked Sendable {
    private let lock = NSLock()
    private weak var targetLayer: CALayer?
    private var pendingPixelBuffer: CVPixelBuffer?
    private var presentedPixelBuffer: CVPixelBuffer?
    private var presentationScheduled = false

    public init(layer: CALayer? = nil) {
        self.targetLayer = layer
    }

    public func attach(layer: CALayer?) {
        let surfaceToApply: AnyObject? = lock.withLock {
            self.targetLayer = layer
            guard let pb = self.pendingPixelBuffer ?? self.presentedPixelBuffer else { return nil }
            return CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue()
        }
        if let layer, let surfaceToApply {
            DispatchQueue.main.async {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.contents = surfaceToApply
                CATransaction.commit()
            }
        }
    }

    public func clear() {
        let layer: CALayer? = lock.withLock {
            pendingPixelBuffer = nil
            presentedPixelBuffer = nil
            presentationScheduled = false
            return targetLayer
        }
        if let layer {
            DispatchQueue.main.async {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.contents = nil
                CATransaction.commit()
            }
        }
    }

    /// Called on the hardware decode thread immediately after `VTDecompressionSession` outputs a frame.
    public func submit(pixelBuffer: CVPixelBuffer) {
        let shouldSchedule: Bool = lock.withLock {
            // Overwrite any unpresented older frame so latency stays locked to the freshest frame
            pendingPixelBuffer = pixelBuffer
            if presentationScheduled {
                return false
            }
            presentationScheduled = true
            return true
        }

        if shouldSchedule {
            DispatchQueue.main.async { [weak self] in
                self?.flushToLayerOnMain()
            }
        }
    }

    private func flushToLayerOnMain() {
        let (layer, nextBuffer): (CALayer?, CVPixelBuffer?) = lock.withLock {
            presentationScheduled = false
            guard let pb = pendingPixelBuffer else { return (targetLayer, nil) }
            pendingPixelBuffer = nil
            // Keep the currently onscreen CVPixelBuffer retained until the next frame replaces it!
            presentedPixelBuffer = pb
            return (targetLayer, pb)
        }
        guard let layer, let nextBuffer,
              let surface = CVPixelBufferGetIOSurface(nextBuffer)?.takeUnretainedValue() else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = surface
        CATransaction.commit()
    }
}

// MARK: - Direct Zero-Queue VideoToolbox Hardware Decoder

public final class VideoStreamDecoder: @unchecked Sendable {
    public enum Codec: Sendable {
        case h264
        case h265
    }

    private let codec: Codec
    private let renderer: MetalVideoRenderer
    private let lock = NSLock()

    // Parameter sets & active VideoToolbox hardware session
    private var vps: Data?
    private var sps: Data?
    private var pps: Data?
    private var formatDescription: CMVideoFormatDescription?
    private var decompressionSession: VTDecompressionSession?
    private var waitingForKeyFrame = true
    private var sequentialFrameIndex: Int64 = 0
    private var consecutiveDecodeErrors = 0

    // Live telemetry
    private var frameCount: UInt64 = 0
    private var errorCount: UInt64 = 0
    private var fpsWindowStart = CFAbsoluteTimeGetCurrent()
    private var fpsWindowFrames: Int = 0
    private var fpsWindowBytes: Int = 0
    private var decodeTimeAccumMs: Double = 0
    private var currentWidth: Int = 0
    private var currentHeight: Int = 0

    public var onDimensionsChanged: ((Int, Int) -> Void)?
    public var onMetricsUpdated: ((StreamMetrics) -> Void)?
    public var onRequestVideoReset: (() -> Void)?
    public var onEncodedFrameForRecording: ((Data, CMVideoFormatDescription, Bool) -> Void)?

    public init(codec: Codec = .h264, renderer: MetalVideoRenderer) {
        self.codec = codec
        self.renderer = renderer
    }

    deinit {
        invalidateSessionLocked()
    }

    public func reset() {
        lock.withLock {
            invalidateSessionLocked()
            vps = nil
            sps = nil
            pps = nil
            formatDescription = nil
            waitingForKeyFrame = true
            consecutiveDecodeErrors = 0
        }
    }

    public func decodePacket(data: Data, ptsUs: UInt64, isConfig: Bool, isKeyFrame: Bool) {
        let packetByteCount = data.count
        let nalUnits = AnnexBParser.splitNALUnits(from: data)
        guard !nalUnits.isEmpty else { return }

        var sliceNALUs: [Data] = []
        sliceNALUs.reserveCapacity(nalUnits.count)
        var parameterSetsUpdated = false
        var detectedKeyFrame = isKeyFrame
        var dimensionChangeToNotify: (Int, Int)?

        lock.lock()

        switch codec {
        case .h264:
            for nalu in nalUnits {
                let type = AnnexBParser.h264NALType(nalu)
                switch type {
                case 7: // SPS
                    if sps != nalu {
                        sps = nalu
                        parameterSetsUpdated = true
                    }
                case 8: // PPS
                    if pps != nalu {
                        pps = nalu
                        parameterSetsUpdated = true
                    }
                case 5: // IDR
                    detectedKeyFrame = true
                    sliceNALUs.append(nalu)
                case 1, 2, 3, 4: // Coded slice
                    sliceNALUs.append(nalu)
                default:
                    break
                }
            }

            if parameterSetsUpdated, let spsData = sps, let ppsData = pps {
                if let newDesc = Self.makeH264FormatDescription(sps: spsData, pps: ppsData) {
                    dimensionChangeToNotify = applyNewFormatDescriptionLocked(newDesc)
                }
            }

        case .h265:
            for nalu in nalUnits {
                let type = AnnexBParser.h265NALType(nalu)
                switch type {
                case 32: // VPS
                    if vps != nalu { vps = nalu; parameterSetsUpdated = true }
                case 33: // SPS
                    if sps != nalu { sps = nalu; parameterSetsUpdated = true }
                case 34: // PPS
                    if pps != nalu { pps = nalu; parameterSetsUpdated = true }
                case 19, 20, 21: // IDR / CRA
                    detectedKeyFrame = true
                    sliceNALUs.append(nalu)
                case 0...9, 16...18: // Coded slice
                    sliceNALUs.append(nalu)
                default:
                    break
                }
            }

            if parameterSetsUpdated, let vpsData = vps, let spsData = sps, let ppsData = pps {
                if let newDesc = Self.makeH265FormatDescription(vps: vpsData, sps: spsData, pps: ppsData) {
                    dimensionChangeToNotify = applyNewFormatDescriptionLocked(newDesc)
                }
            }
        }

        if let dims = dimensionChangeToNotify, let cb = onDimensionsChanged {
            DispatchQueue.main.async {
                cb(dims.0, dims.1)
            }
        }

        if isConfig || sliceNALUs.isEmpty {
            lock.unlock()
            return
        }

        guard let formatDesc = formatDescription, let session = decompressionSession else {
            lock.unlock()
            return
        }

        if waitingForKeyFrame {
            if !detectedKeyFrame {
                lock.unlock()
                return
            }
            waitingForKeyFrame = false
        }

        sequentialFrameIndex += 1
        let frameIndex = sequentialFrameIndex
        lock.unlock()

        let avccPayload = AnnexBParser.packLengthPrefixed(sliceNALUs)
        if let recordHook = lock.withLock({ onEncodedFrameForRecording }) {
            recordHook(avccPayload, formatDesc, detectedKeyFrame)
        }
        guard let sampleBuffer = Self.makeSampleBuffer(
            avccData: avccPayload,
            formatDescription: formatDesc,
            frameIndex: frameIndex,
            isKeyFrame: detectedKeyFrame
        ) else {
            return
        }

        let decodeStart = CFAbsoluteTimeGetCurrent()
        var infoFlags = VTDecodeInfoFlags()
        var callbackSucceeded = false
        var callbackStatus: OSStatus = noErr

        let status = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [], // Synchronous hardware decode on dedicated video thread: zero reorder queue
            infoFlagsOut: &infoFlags
        ) { [weak self] decodeStatus, _, imageBuffer, _, _ in
            callbackStatus = decodeStatus
            guard decodeStatus == noErr, let pixelBuffer = imageBuffer else { return }
            callbackSucceeded = true
            self?.renderer.submit(pixelBuffer: pixelBuffer, ptsUs: ptsUs)
        }
        let decodeElapsedMs = (CFAbsoluteTimeGetCurrent() - decodeStart) * 1000.0

        if status == noErr && callbackSucceeded {
            recordFrameMetrics(decodeMs: decodeElapsedMs, bytes: packetByteCount, hadError: false)
        } else {
            let needsRecovery: Bool = lock.withLock {
                consecutiveDecodeErrors += 1
                if status == kVTInvalidSessionErr || status == kVTVideoDecoderMalfunctionErr || callbackStatus == kVTInvalidSessionErr || consecutiveDecodeErrors >= 3 {
                    consecutiveDecodeErrors = 0
                    if let desc = self.formatDescription {
                        _ = self.rebuildSessionLocked(for: desc)
                        self.waitingForKeyFrame = true
                    }
                    return true
                }
                return false
            }
            recordFrameMetrics(decodeMs: decodeElapsedMs, bytes: packetByteCount, hadError: true)
            if needsRecovery {
                onRequestVideoReset?()
            }
        }
    }

    // MARK: - VideoToolbox Session Management

    private func applyNewFormatDescriptionLocked(_ newDesc: CMVideoFormatDescription) -> (Int, Int)? {
        let shouldRebuild: Bool
        if let existing = decompressionSession,
           VTDecompressionSessionCanAcceptFormatDescription(existing, formatDescription: newDesc) {
            shouldRebuild = false
        } else {
            shouldRebuild = true
        }

        formatDescription = newDesc
        if shouldRebuild {
            _ = rebuildSessionLocked(for: newDesc)
            waitingForKeyFrame = true
        }

        let dims = CMVideoFormatDescriptionGetDimensions(newDesc)
        if dims.width > 0 && dims.height > 0 {
            let w = Int(dims.width)
            let h = Int(dims.height)
            if w != currentWidth || h != currentHeight {
                currentWidth = w
                currentHeight = h
                return (w, h)
            }
        }
        return nil
    }

    private func rebuildSessionLocked(for formatDesc: CMVideoFormatDescription) -> Bool {
        invalidateSessionLocked()

        let decoderSpec: [CFString: Any] = [
            kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: kCFBooleanTrue!
        ]

        // Native NV12 (420v) avoids BGRA conversion in VideoToolbox (2.6× faster: ~0.48 ms/frame)
        // and feeds zero-copy directly into MetalVideoRenderer's GPU shader.
        let destAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [CFString: Any],
            kCVPixelBufferMetalCompatibilityKey: kCFBooleanTrue!
        ]

        var newSession: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: formatDesc,
            decoderSpecification: decoderSpec as CFDictionary,
            imageBufferAttributes: destAttrs as CFDictionary,
            outputCallback: nil,
            decompressionSessionOut: &newSession
        )

        guard status == noErr, let session = newSession else {
            return false
        }

        VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_MaximizePowerEfficiency, value: kCFBooleanFalse)
        self.decompressionSession = session
        return true
    }

    private func invalidateSessionLocked() {
        if let session = decompressionSession {
            VTDecompressionSessionInvalidate(session)
            decompressionSession = nil
        }
    }

    private func recordFrameMetrics(decodeMs: Double, bytes: Int, hadError: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        let update: (StreamMetrics, ((StreamMetrics) -> Void)?)? = lock.withLock {
            if hadError {
                errorCount += 1
            } else {
                consecutiveDecodeErrors = 0
                frameCount += 1
                fpsWindowFrames += 1
                decodeTimeAccumMs += decodeMs
            }
            fpsWindowBytes += bytes

            let elapsed = now - fpsWindowStart
            if elapsed >= 0.50 {
                let fps = Double(fpsWindowFrames) / elapsed
                let avgDecode = decodeTimeAccumMs / Double(max(1, fpsWindowFrames))
                let mbps = (Double(fpsWindowBytes) * 8.0 / 1_000_000.0) / elapsed
                fpsWindowStart = now
                fpsWindowFrames = 0
                fpsWindowBytes = 0
                decodeTimeAccumMs = 0
                let metrics = StreamMetrics(
                    fps: fps,
                    decodeMs: avgDecode,
                    bitrateMbps: mbps,
                    width: currentWidth,
                    height: currentHeight,
                    framesDecoded: frameCount,
                    decodeErrors: errorCount
                )
                return (metrics, onMetricsUpdated)
            }
            return nil
        }

        if let (metrics, callback) = update, let callback {
            DispatchQueue.main.async {
                callback(metrics)
            }
        }
    }

    // MARK: - CoreMedia Builders

    public static func makeH264FormatDescription(sps: Data, pps: Data) -> CMVideoFormatDescription? {
        var formatDesc: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsBuf in
            pps.withUnsafeBytes { ppsBuf in
                guard let spsPtr = spsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let ppsPtr = ppsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                    return kCMFormatDescriptionError_InvalidParameter
                }
                let pointers: [UnsafePointer<UInt8>] = [spsPtr, ppsPtr]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: pointers,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &formatDesc
                )
            }
        }
        return status == noErr ? formatDesc : nil
    }

    public static func makeH265FormatDescription(vps: Data, sps: Data, pps: Data) -> CMVideoFormatDescription? {
        var formatDesc: CMVideoFormatDescription?
        let status: OSStatus = vps.withUnsafeBytes { vpsBuf in
            sps.withUnsafeBytes { spsBuf in
                pps.withUnsafeBytes { ppsBuf in
                    guard let vpsPtr = vpsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let spsPtr = spsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let ppsPtr = ppsBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                        return kCMFormatDescriptionError_InvalidParameter
                    }
                    let pointers: [UnsafePointer<UInt8>] = [vpsPtr, spsPtr, ppsPtr]
                    let sizes: [Int] = [vps.count, sps.count, pps.count]
                    return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                        allocator: kCFAllocatorDefault,
                        parameterSetCount: 3,
                        parameterSetPointers: pointers,
                        parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4,
                        extensions: nil,
                        formatDescriptionOut: &formatDesc
                    )
                }
            }
        }
        return status == noErr ? formatDesc : nil
    }

    public static func makeSampleBuffer(
        avccData: Data,
        formatDescription: CMVideoFormatDescription,
        frameIndex: Int64,
        isKeyFrame: Bool
    ) -> CMSampleBuffer? {
        guard !avccData.isEmpty else { return nil }

        var blockBuffer: CMBlockBuffer?
        let allocStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: avccData.count,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: avccData.count,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard allocStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        let copyStatus = avccData.withUnsafeBytes { rawBuf -> OSStatus in
            guard let ptr = rawBuf.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
            return CMBlockBufferReplaceDataBytes(
                with: ptr,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: avccData.count
            )
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: frameIndex, timescale: 120),
            decodeTimeStamp: .invalid
        )
        var sampleSize = avccData.count
        var sampleBuffer: CMSampleBuffer?

        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                Unmanaged.passUnretained(isKeyFrame ? kCFBooleanFalse : kCFBooleanTrue).toOpaque()
            )
        }

        return sampleBuffer
    }
}
