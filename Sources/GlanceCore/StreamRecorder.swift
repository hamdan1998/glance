import Foundation
import AVFoundation
import CoreMedia
import AudioToolbox

public enum StreamRecorderError: LocalizedError, Sendable {
    case alreadyRecording
    case writerCreationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "A screen recording is already in progress."
        case .writerCreationFailed(let reason):
            return "Could not start recording: \(reason)"
        }
    }
}

/// Zero-reencode MP4 passthrough recorder using `AVAssetWriter`.
///
/// Writes the live H.264/H.265 `CMSampleBuffer` stream directly to disk (0% video re-encoding CPU)
/// alongside synchronized 48 kHz AAC stereo audio when audio forwarding is active.
public final class StreamRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.glance.recorder", qos: .utility)
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var outputURL: URL?
    private var includeAudio: Bool = false
    private var hasStartedSession: Bool = false
    private var waitingForKeyFrame: Bool = true
    private var startHostTime: CFAbsoluteTime = 0
    private var lastVideoPTS: CMTime = .invalid
    private var audioFormatDescription: CMAudioFormatDescription?
    private var isActive: Bool = false

    public init() {
        // Build CMAudioFormatDescription for 48 kHz 16-bit signed LE interleaved stereo PCM
        var asbd = AudioStreamBasicDescription(
            mSampleRate: PCMAudioRingBuffer.sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 16,
            mReserved: 0
        )
        var desc: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &desc
        )
        self.audioFormatDescription = desc
    }

    public func start(outputURL: URL, includeAudio: Bool) throws {
        var startError: Error?
        queue.sync {
            if isActive {
                startError = StreamRecorderError.alreadyRecording
                return
            }
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try? FileManager.default.removeItem(at: outputURL)
            }
            self.outputURL = outputURL
            self.includeAudio = includeAudio
            self.writer = nil
            self.videoInput = nil
            self.audioInput = nil
            self.hasStartedSession = false
            self.waitingForKeyFrame = true
            self.lastVideoPTS = .invalid
            self.isActive = true
        }
        if let startError { throw startError }
    }

    public func appendVideoSample(
        avccData: Data,
        formatDescription: CMVideoFormatDescription,
        isKeyFrame: Bool
    ) {
        let nowHost = CFAbsoluteTimeGetCurrent()
        queue.async { [weak self] in
            guard let self, self.isActive, let url = self.outputURL else { return }

            if self.waitingForKeyFrame {
                guard isKeyFrame else { return }
                self.waitingForKeyFrame = false
                if !self.configureWriterLocked(url: url, videoFormat: formatDescription) {
                    self.isActive = false
                    return
                }
                self.startHostTime = nowHost
                self.writer?.startSession(atSourceTime: .zero)
                self.hasStartedSession = true
            }

            guard self.hasStartedSession,
                  let writer = self.writer,
                  writer.status == .writing,
                  let vInput = self.videoInput,
                  vInput.isReadyForMoreMediaData else {
                return
            }

            let elapsed = max(0.0, nowHost - self.startHostTime)
            var pts = CMTime(seconds: elapsed, preferredTimescale: 60_000)
            if self.lastVideoPTS.isValid && pts <= self.lastVideoPTS {
                pts = CMTimeAdd(self.lastVideoPTS, CMTime(value: 1, timescale: 60_000))
            }
            self.lastVideoPTS = pts

            if let sb = Self.makeTimedVideoSampleBuffer(
                avccData: avccData,
                formatDescription: formatDescription,
                pts: pts,
                isKeyFrame: isKeyFrame
            ) {
                vInput.append(sb)
            }
        }
    }

    public func appendAudioPCM(_ pcmData: Data) {
        let nowHost = CFAbsoluteTimeGetCurrent()
        queue.async { [weak self] in
            guard let self,
                  self.isActive,
                  self.includeAudio,
                  self.hasStartedSession,
                  let writer = self.writer,
                  writer.status == .writing,
                  let aInput = self.audioInput,
                  aInput.isReadyForMoreMediaData,
                  let audioDesc = self.audioFormatDescription else {
                return
            }

            let elapsed = max(0.0, nowHost - self.startHostTime)
            let pts = CMTime(seconds: elapsed, preferredTimescale: 48_000)
            if let sb = Self.makeAudioSampleBuffer(pcmData: pcmData, formatDescription: audioDesc, pts: pts) {
                aInput.append(sb)
            }
        }
    }

    public func stop() async -> URL? {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                self.isActive = false
                guard let writer = self.writer, self.hasStartedSession, let url = self.outputURL else {
                    self.writer = nil
                    self.videoInput = nil
                    self.audioInput = nil
                    continuation.resume(returning: nil)
                    return
                }

                self.videoInput?.markAsFinished()
                self.audioInput?.markAsFinished()

                writer.finishWriting {
                    let succeeded = (writer.status == .completed)
                    self.writer = nil
                    self.videoInput = nil
                    self.audioInput = nil
                    self.hasStartedSession = false
                    continuation.resume(returning: succeeded ? url : nil)
                }
            }
        }
    }

    // MARK: - Private Setup

    private func configureWriterLocked(url: URL, videoFormat: CMVideoFormatDescription) -> Bool {
        do {
            let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
            assetWriter.shouldOptimizeForNetworkUse = true

            // Passthrough compressed H.264/H.265 directly to MP4 (zero CPU re-encode!)
            let vInput = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: nil,
                sourceFormatHint: videoFormat
            )
            vInput.expectsMediaDataInRealTime = true
            guard assetWriter.canAdd(vInput) else { return false }
            assetWriter.add(vInput)

            var aInput: AVAssetWriterInput?
            if includeAudio {
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: PCMAudioRingBuffer.sampleRate,
                    AVNumberOfChannelsKey: PCMAudioRingBuffer.channels,
                    AVEncoderBitRateKey: 192_000
                ]
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                input.expectsMediaDataInRealTime = true
                if assetWriter.canAdd(input) {
                    assetWriter.add(input)
                    aInput = input
                }
            }

            guard assetWriter.startWriting() else { return false }
            self.writer = assetWriter
            self.videoInput = vInput
            self.audioInput = aInput
            return true
        } catch {
            return false
        }
    }

    private static func makeTimedVideoSampleBuffer(
        avccData: Data,
        formatDescription: CMVideoFormatDescription,
        pts: CMTime,
        isKeyFrame: Bool
    ) -> CMSampleBuffer? {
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
            return CMBlockBufferReplaceDataBytes(with: ptr, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: avccData.count)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
        var size = avccData.count
        var sb: CMSampleBuffer?
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &size,
            sampleBufferOut: &sb
        ) == noErr, let sb else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                Unmanaged.passUnretained(isKeyFrame ? kCFBooleanFalse : kCFBooleanTrue).toOpaque()
            )
        }
        return sb
    }

    private static func makeAudioSampleBuffer(
        pcmData: Data,
        formatDescription: CMAudioFormatDescription,
        pts: CMTime
    ) -> CMSampleBuffer? {
        let numFrames = pcmData.count / PCMAudioRingBuffer.bytesPerFrame
        guard numFrames > 0 else { return nil }

        var blockBuffer: CMBlockBuffer?
        let allocStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: pcmData.count,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: pcmData.count,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard allocStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }
        let copyStatus = pcmData.withUnsafeBytes { rawBuf -> OSStatus in
            guard let ptr = rawBuf.baseAddress else { return kCMBlockBufferBadPointerParameterErr }
            return CMBlockBufferReplaceDataBytes(with: ptr, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: pcmData.count)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var sb: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: numFrames,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sb
        )
        return status == noErr ? sb : nil
    }
}
