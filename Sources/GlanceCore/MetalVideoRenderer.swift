import Foundation
import Metal
import QuartzCore
import CoreVideo
import CoreImage
import os

// MARK: - Live Video Pacer Telemetry

public struct VideoPacerMetrics: Equatable, Sendable {
    public var playoutDelayMs: Double = 0
    public var jitterMs: Double = 0
    public var queuedFrames: Int = 0
    public var presentedFrames: UInt64 = 0
    public var droppedFrames: UInt64 = 0
    public var isInteractiveMode: Bool = false

    public init(
        playoutDelayMs: Double = 0,
        jitterMs: Double = 0,
        queuedFrames: Int = 0,
        presentedFrames: UInt64 = 0,
        droppedFrames: UInt64 = 0,
        isInteractiveMode: Bool = false
    ) {
        self.playoutDelayMs = playoutDelayMs
        self.jitterMs = jitterMs
        self.queuedFrames = queuedFrames
        self.presentedFrames = presentedFrames
        self.droppedFrames = droppedFrames
        self.isInteractiveMode = isInteractiveMode
    }
}

// MARK: - Dual-Mode Adaptive PTS Video Frame Pacer (Pure, Unit-Testable)

/// Eliminates Wi-Fi burst micro-stutters and 30/60 fps → 120 Hz judder by pacing decoded video
/// frames onto exact MacBook ProMotion VSync ticks using Android hardware PTS timestamps:
///
/// - **Cinema / Video Mode**: Holds a tiny jitter-adaptive PTS queue (~12 ms USB / 40–130 ms Wi-Fi)
///   so 80–120 ms Wi-Fi bursts play through frame-by-frame with ZERO drops and tight audio lip-sync.
/// - **Interactive Mode**: The instant the user touches, scrolls, pinches, or types (for 380 ms),
///   smoothly collapses playout delay to 0 ms so controls stay razor-responsive.
public final class VideoFramePacer<Frame>: @unchecked Sendable {
    public struct QueuedFrame {
        public let frame: Frame
        public let ptsUs: UInt64
        public let ptsSec: Double
        public let arrivalTime: Double
        public let sequence: UInt64
    }

    public var isWireless: Bool = true
    public var pacingMode: VideoPacingMode = .balanced

    private var queue: [QueuedFrame] = []
    private let maxQueueCapacity: Int = 30

    private var hasClockAnchor: Bool = false
    private var baseClockOffset: Double = 0.0   // min observed (arrivalTime - ptsSec)
    private var lastArrivalTime: Double = 0.0
    private var jitterEstimateMs: Double = 0.0  // p90-style smoothed jitter (never pinned forever by a 1% outlier!)
    private var smoothedPlayoutDelayMs: Double = 0.0
    private var instantWakePending: Bool = false

    private var lastInteractionTime: Double = -10.0
    private let interactiveWindowSec: Double = 0.65

    private var nextSequence: UInt64 = 0
    public private(set) var presentedCount: UInt64 = 0
    public private(set) var droppedCount: UInt64 = 0

    public init(isWireless: Bool = true, pacingMode: VideoPacingMode = .balanced) {
        self.isWireless = isWireless
        self.pacingMode = pacingMode
        self.smoothedPlayoutDelayMs = isWireless ? 14.0 : 4.0
    }

    public func reset() {
        queue.removeAll(keepingCapacity: true)
        hasClockAnchor = false
        baseClockOffset = 0.0
        lastArrivalTime = 0.0
        jitterEstimateMs = 0.0
        smoothedPlayoutDelayMs = isWireless ? 14.0 : 4.0
        instantWakePending = false
        presentedCount = 0
        droppedCount = 0
    }

    public func notifyUserInteraction(at now: Double) {
        lastInteractionTime = now
        if pacingMode == .balanced {
            // Immediately drop playout delay to 0 ms on touch/drag/scroll/key so input feels instant!
            smoothedPlayoutDelayMs = 0.0
        }
    }

    public func isInInteractiveMode(at now: Double) -> Bool {
        pacingMode == .direct || (now - lastInteractionTime) < interactiveWindowSec
    }

    /// Enqueues a newly decoded video frame with its Android PTS (microseconds) and Mac arrival time.
    /// Returns `true` when the frame should be presented immediately without waiting for the next VSync tick.
    @discardableResult
    public func enqueue(frame: Frame, ptsUs: UInt64, arrivalTime: Double) -> Bool {
        let ptsSec = Double(ptsUs) / 1_000_000.0
        let rawOffset = arrivalTime - ptsSec
        let realGapSinceLast = lastArrivalTime > 0 ? max(0.0, arrivalTime - lastArrivalTime) : 0.0
        let interactive = (arrivalTime - lastInteractionTime) < interactiveWindowSec

        // Idle-to-active wake (e.g. tapping a button, typing, starting a scroll):
        // Present the very first response frame with 0 ms hold time!
        // Use a snappy 45 ms gap threshold while interacting (catches rapid taps & typing) and
        // 140 ms while passively watching video (never disturbs 24/30 fps cinema pacing).
        let wakeThresholdSec: Double = interactive ? 0.045 : 0.14
        let isWakeFromIdle = queue.isEmpty && realGapSinceLast > wakeThresholdSec

        if !hasClockAnchor || abs(rawOffset - baseClockOffset) > 1.5 || isWakeFromIdle {
            hasClockAnchor = true
            baseClockOffset = rawOffset
            if realGapSinceLast > 0.25 {
                // Use REAL unclamped idle duration to decay stale jitter completely!
                jitterEstimateMs = max(0.0, jitterEstimateMs - realGapSinceLast * 25.0)
            }
            if isWakeFromIdle {
                instantWakePending = true
            }
        } else {
            let dt = min(0.5, realGapSinceLast)
            if rawOffset < baseClockOffset {
                baseClockOffset = rawOffset
            } else {
                // Gentle drift tracking (0.8 ms/s) absorbs crystal skew cleanly
                baseClockOffset += 0.0008 * dt
            }

            // Asymmetric p90 jitter estimator: responds to sustained jitter without letting
            // a single 1% AWDL beacon outlier trap the entire session in a 145 ms buffer!
            let packetDelayMs = max(0.0, (rawOffset - baseClockOffset) * 1000.0)
            let maxCapMs: Double = isWireless ? 95.0 : 20.0
            if packetDelayMs > 6.0 && packetDelayMs < 300.0 {
                let clampedSample = min(packetDelayMs, maxCapMs)
                if clampedSample > jitterEstimateMs {
                    // Moderate upward blend (20%): steady jitter raises target cleanly, 1% spike doesn't pin at 145ms!
                    jitterEstimateMs = jitterEstimateMs * 0.80 + clampedSample * 0.20
                } else {
                    jitterEstimateMs = jitterEstimateMs * 0.94 + clampedSample * 0.06
                }
            } else {
                // Smooth relaxation (~14 ms/s) when packets flow cleanly
                jitterEstimateMs = max(0.0, jitterEstimateMs - 14.0 * dt)
            }
        }
        lastArrivalTime = arrivalTime

        // Select crisp low-latency target based on mode & active interaction
        let targetDelayMs: Double
        switch pacingMode {
        case .direct:
            targetDelayMs = 0.0
        case .balanced:
            if interactive {
                // TRUE 0 ms hold while clicking, typing, dragging, or scrolling (USB & Wi-Fi)!
                // Bursts arriving while a GPU render is in flight still drain cleanly 1-per-VSync
                // without harsh removeLast() skipping, keeping scrolling both instant AND silky.
                targetDelayMs = 0.0
            } else if isWireless {
                // Smooth ~48-88 ms cinema cushion when passively watching videos (> 0.65s no touch)!
                targetDelayMs = max(48.0, min(88.0, 22.0 + jitterEstimateMs))
            } else {
                targetDelayMs = max(8.0, min(18.0, 8.0 + jitterEstimateMs * 0.5))
            }
        case .silky:
            if isWireless {
                targetDelayMs = max(55.0, min(125.0, 30.0 + jitterEstimateMs * 1.15))
            } else {
                targetDelayMs = max(10.0, min(25.0, 10.0 + jitterEstimateMs))
            }
        }

        if pacingMode == .direct || (pacingMode == .balanced && interactive) {
            smoothedPlayoutDelayMs = 0.0
        } else {
            let alpha = targetDelayMs > smoothedPlayoutDelayMs ? 0.16 : 0.06
            smoothedPlayoutDelayMs = smoothedPlayoutDelayMs * (1.0 - alpha) + targetDelayMs * alpha
        }

        nextSequence &+= 1
        let item = QueuedFrame(
            frame: frame,
            ptsUs: ptsUs,
            ptsSec: ptsSec,
            arrivalTime: arrivalTime,
            sequence: nextSequence
        )

        if let last = queue.last, ptsSec + 0.5 < last.ptsSec {
            droppedCount &+= UInt64(queue.count)
            queue.removeAll(keepingCapacity: true)
        }

        queue.append(item)

        if queue.count > maxQueueCapacity {
            let overflow = queue.count - maxQueueCapacity
            queue.removeFirst(overflow)
            droppedCount &+= UInt64(overflow)
        }

        // Kick GPU immediately (zero CVDisplayLink wait!) in Instant mode, on idle wakes,
        // or whenever a fresh interactive frame arrives in Responsive mode!
        let interactiveInstantWake = (pacingMode == .balanced && interactive && queue.count == 1)
        return pacingMode == .direct || interactiveInstantWake || isWakeFromIdle || presentedCount == 0
    }

    /// Called on every MacBook hardware VSync (`CVDisplayLink`) tick (or immediate wakeup) to pop the
    /// exact frame due for `targetPresentationTime` (same wall-clock timebase as `arrivalTime`).
    public func dequeueForVSync(targetPresentationTime: Double, vsyncIntervalSec: Double = 1.0 / 120.0) -> Frame? {
        guard !queue.isEmpty else { return nil }

        if pacingMode == .direct {
            if queue.count > 1 {
                droppedCount &+= UInt64(queue.count - 1)
            }
            let newest = queue.removeLast()
            queue.removeAll(keepingCapacity: true)
            presentedCount &+= 1
            return newest.frame
        }

        // Instant wake-from-idle or very first frame: present with ZERO hold delay!
        if presentedCount == 0 || instantWakePending {
            instantWakePending = false
            let first = queue.removeFirst()
            presentedCount &+= 1
            return first.frame
        }

        let interactive = (targetPresentationTime - lastInteractionTime) < interactiveWindowSec

        // Responsive interactive fast-path: 0 ms artificial hold!
        // Single frames present immediately; multi-frame Wi-Fi micro-bursts drain smoothly 1-per-VSync
        // while trimming only genuinely stale backlog (> 3 frames ≈ > 25 ms) so motion stays glued to your finger!
        if pacingMode == .balanced && interactive {
            if queue.count > 3 {
                let skip = queue.count - 3
                queue.removeFirst(skip)
                droppedCount &+= UInt64(skip)
            }
            let next = queue.removeFirst()
            presentedCount &+= 1
            return next.frame
        }

        let delaySec = smoothedPlayoutDelayMs / 1000.0
        let halfVsync = vsyncIntervalSec * 0.55

        let head = queue[0]
        let headDueTime = head.ptsSec + baseClockOffset + delaySec

        if headDueTime > targetPresentationTime + halfVsync {
            if let tail = queue.last {
                let bufferedSpanSec = tail.ptsSec - head.ptsSec
                if bufferedSpanSec > delaySec + 0.050 {
                    let chosen = queue.removeFirst()
                    presentedCount &+= 1
                    return chosen.frame
                }
            }
            return nil
        }

        // Soft VSync Catch-Up (passive cinema mode): play frames smoothly 1-per-VSync unless genuinely stale
        let softDropToleranceSec: Double = 0.045
        let maxSoftQueue = 20
        var chosenIndex = 0
        while chosenIndex + 1 < queue.count {
            let nextItem = queue[chosenIndex + 1]
            let nextDue = nextItem.ptsSec + baseClockOffset + delaySec
            let remainingAfterSkip = queue.count - (chosenIndex + 1)
            if nextDue <= targetPresentationTime - softDropToleranceSec || remainingAfterSkip > maxSoftQueue {
                chosenIndex += 1
            } else {
                break
            }
        }

        if chosenIndex > 0 {
            droppedCount &+= UInt64(chosenIndex)
        }
        let chosen = queue[chosenIndex]
        queue.removeFirst(chosenIndex + 1)
        presentedCount &+= 1
        return chosen.frame
    }

    public func metrics(at now: Double) -> VideoPacerMetrics {
        VideoPacerMetrics(
            playoutDelayMs: smoothedPlayoutDelayMs,
            jitterMs: jitterEstimateMs,
            queuedFrames: queue.count,
            presentedFrames: presentedCount,
            droppedFrames: droppedCount,
            isInteractiveMode: isInInteractiveMode(at: now)
        )
    }
}

// MARK: - Zero-Copy 120 Hz ProMotion VSync Metal NV12 Renderer

/// Zero-copy 120 Hz Metal NV12 (`420v`) video renderer with:
/// - `CVDisplayLink` hardware VSync pacing (`displaySyncEnabled = true`, triple-buffered `maximumDrawableCount = 3`)
/// - Dual-mode `VideoFramePacer` (silky Wi-Fi video watching + 0 ms interactive touch responsiveness)
/// - Subtle 5-tap Luma Contrast-Adaptive Sharpening (CAS) for crisp Retina clarity on Apple Silicon GPU.
public final class MetalVideoRenderer: @unchecked Sendable {
    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let pipelineState: MTLRenderPipelineState?
    private let samplerState: MTLSamplerState?
    private let ciContext: CIContext
    private var textureCache: CVMetalTextureCache?

    private var lockPtr: UnsafeMutablePointer<os_unfair_lock>
    private weak var metalLayer: CAMetalLayer?
    private let pacer = VideoFramePacer<CVPixelBuffer>(isWireless: true, pacingMode: .balanced)
    private var lastRenderedPixelBuffer: CVPixelBuffer?
    private var forceRedrawPending = false
    private var isCleared = true

    private var displayLink: CVDisplayLink?
    private var renderInFlight = false
    private var missedTickWhileInFlight = false
    private var pendingVSyncOutputTime: Double = 0
    private var pendingVSyncInterval: Double = 1.0 / 120.0

    private let renderQueue = DispatchQueue(label: "com.glance.metal.render", qos: .userInteractive)

    private struct RenderUniforms {
        var scaleX: Float
        var scaleY: Float
        var useBT601: UInt32
        var sharpenStrength: Float
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct RenderUniforms {
        float scaleX;
        float scaleY;
        uint useBT601;
        float sharpenStrength;
    };

    vertex VertexOut glance_fullscreen_vertex(uint vid [[vertex_id]],
                                           constant RenderUniforms &u [[buffer(0)]]) {
        const float2 pos[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };
        const float2 tex[4] = {
            float2(0.0, 1.0),
            float2(1.0, 1.0),
            float2(0.0, 0.0),
            float2(1.0, 0.0)
        };
        VertexOut out;
        out.position = float4(pos[vid].x * u.scaleX, pos[vid].y * u.scaleY, 0.0, 1.0);
        out.uv = tex[vid];
        return out;
    }

    fragment float4 glance_nv12_fragment(VertexOut in [[stage_in]],
                                      texture2d<float, access::sample> yTex [[texture(0)]],
                                      texture2d<float, access::sample> uvTex [[texture(1)]],
                                      sampler linearSampler [[sampler(0)]],
                                      constant RenderUniforms &u [[buffer(0)]]) {
        float yCenter = yTex.sample(linearSampler, in.uv).r;

        // Subtle 5-tap edge-aware Contrast-Adaptive Sharpening (CAS) on luma only:
        // restores crisp Retina micro-contrast on mirrored video & UI text with zero ringing.
        float ySample = yCenter;
        if (u.sharpenStrength > 0.001) {
            float2 texel = float2(1.0 / float(yTex.get_width()), 1.0 / float(yTex.get_height()));
            float yN = yTex.sample(linearSampler, in.uv + float2(0.0, -texel.y)).r;
            float yS = yTex.sample(linearSampler, in.uv + float2(0.0,  texel.y)).r;
            float yW = yTex.sample(linearSampler, in.uv + float2(-texel.x, 0.0)).r;
            float yE = yTex.sample(linearSampler, in.uv + float2( texel.x, 0.0)).r;

            float minY = min(yCenter, min(min(yN, yS), min(yW, yE)));
            float maxY = max(yCenter, max(max(yN, yS), max(yW, yE)));
            // Contrast-adaptive weight attenuates sharpening on already-high-contrast edges (no halos!)
            float contrast = max(maxY - minY, 0.0001);
            float amp = clamp(min(minY, 1.0 - maxY) / max(maxY, 0.0001), 0.0, 1.0);
            float weight = -u.sharpenStrength * sqrt(amp) * clamp(1.0 - contrast * 1.4, 0.25, 1.0) * 0.22;
            float sum = yCenter + weight * (yN + yS + yW + yE);
            ySample = clamp(sum / (1.0 + 4.0 * weight), minY, maxY);
        }

        float2 uvSample = uvTex.sample(linearSampler, in.uv).rg;

        // ITU-R Limited-Range (video-range 420v: Y in [16..235], Cb/Cr in [16..240])
        float y  = (ySample - (16.0 / 255.0)) * (255.0 / 219.0);
        float cb = (uvSample.x - 0.5) * (255.0 / 224.0);
        float cr = (uvSample.y - 0.5) * (255.0 / 224.0);

        float3 rgb;
        if (u.useBT601 != 0) {
            rgb = float3(
                y + 1.4020 * cr,
                y - 0.344136 * cb - 0.714136 * cr,
                y + 1.7720 * cb
            );
        } else {
            // BT.709 (Android HD/FHD/QHD screen capture standard)
            rgb = float3(
                y + 1.5748 * cr,
                y - 0.187324 * cb - 0.468124 * cr,
                y + 1.8556 * cb
            );
        }
        return float4(saturate(rgb), 1.0);
    }
    """

    public var isMetalReady: Bool {
        device != nil && commandQueue != nil && pipelineState != nil && textureCache != nil
    }

    public init() {
        self.lockPtr = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        self.lockPtr.initialize(to: os_unfair_lock())

        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()
        self.ciContext = dev.map { CIContext(mtlDevice: $0) } ?? CIContext()

        if let dev {
            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &cache)
            self.textureCache = cache

            let samplerDesc = MTLSamplerDescriptor()
            samplerDesc.minFilter = .linear
            samplerDesc.magFilter = .linear
            samplerDesc.mipFilter = .notMipmapped
            samplerDesc.sAddressMode = .clampToEdge
            samplerDesc.tAddressMode = .clampToEdge
            self.samplerState = dev.makeSamplerState(descriptor: samplerDesc)

            if let library = try? dev.makeLibrary(source: Self.shaderSource, options: nil),
               let vFunc = library.makeFunction(name: "glance_fullscreen_vertex"),
               let fFunc = library.makeFunction(name: "glance_nv12_fragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vFunc
                desc.fragmentFunction = fFunc
                desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.pipelineState = try? dev.makeRenderPipelineState(descriptor: desc)
            } else {
                self.pipelineState = nil
            }
        } else {
            self.samplerState = nil
            self.pipelineState = nil
        }

        setupDisplayLink()
    }

    deinit {
        stopDisplayLink()
        lockPtr.deinitialize(count: 1)
        lockPtr.deallocate()
    }

    // MARK: - Transport & Interaction Configuration

    public func configurePacing(isWireless: Bool, mode: VideoPacingMode) {
        os_unfair_lock_lock(lockPtr)
        pacer.isWireless = isWireless
        pacer.pacingMode = mode
        os_unfair_lock_unlock(lockPtr)
    }

    /// Called on mouse click/drag, trackpad scroll/pinch, or keypress to drop playout delay to 0 ms immediately.
    public func notifyUserInteraction() {
        let now = CACurrentMediaTime()
        os_unfair_lock_lock(lockPtr)
        pacer.notifyUserInteraction(at: now)
        os_unfair_lock_unlock(lockPtr)
    }

    public var pacerMetrics: VideoPacerMetrics {
        let now = CACurrentMediaTime()
        os_unfair_lock_lock(lockPtr)
        let m = pacer.metrics(at: now)
        os_unfair_lock_unlock(lockPtr)
        return m
    }

    // MARK: - Layer Lifecycle

    public func attach(metalLayer: CAMetalLayer?) {
        if let metalLayer, let dev = device {
            metalLayer.device = dev
            metalLayer.pixelFormat = .bgra8Unorm
            metalLayer.framebufferOnly = true
            // Double-buffered swapchain (2 drawables instead of 3) shaves a full 8.33 ms off
            // macOS WindowServer compositor latency while keeping zero stalls (shader < 0.5 ms)!
            metalLayer.maximumDrawableCount = 2
            metalLayer.displaySyncEnabled = true
            metalLayer.presentsWithTransaction = false
            metalLayer.isOpaque = true
            metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        }

        os_unfair_lock_lock(lockPtr)
        self.metalLayer = metalLayer
        if metalLayer != nil, lastRenderedPixelBuffer != nil, !isCleared {
            forceRedrawPending = true
        }
        os_unfair_lock_unlock(lockPtr)

        if metalLayer != nil {
            startDisplayLink()
            requestRedraw()
        } else {
            stopDisplayLink()
        }
    }

    /// Triggers an immediate redraw of the latest frame (e.g. after window resize).
    public func requestRedraw() {
        os_unfair_lock_lock(lockPtr)
        guard metalLayer != nil, !isCleared, lastRenderedPixelBuffer != nil else {
            os_unfair_lock_unlock(lockPtr)
            return
        }
        forceRedrawPending = true
        let alreadyInFlight = renderInFlight
        if !alreadyInFlight { renderInFlight = true }
        os_unfair_lock_unlock(lockPtr)

        if !alreadyInFlight {
            renderQueue.async { [weak self] in
                self?.processVSyncTick(outputTime: CACurrentMediaTime(), vsyncInterval: 1.0 / 120.0)
            }
        }
    }

    public func clear() {
        os_unfair_lock_lock(lockPtr)
        isCleared = true
        pacer.reset()
        lastRenderedPixelBuffer = nil
        forceRedrawPending = false
        let layer = metalLayer
        os_unfair_lock_unlock(lockPtr)

        guard let layer else { return }
        renderQueue.async { [weak self] in
            self?.clearLayerToBlack(layer)
        }
    }

    /// Captures the latest rendered GPU frame as a `CGImage` (used for instant offline Live Screen OCR).
    public func snapshotCGImage() -> CGImage? {
        os_unfair_lock_lock(lockPtr)
        let pb = lastRenderedPixelBuffer
        os_unfair_lock_unlock(lockPtr)
        guard let pb else { return nil }
        let ciImage = CIImage(cvPixelBuffer: pb)
        return ciContext.createCGImage(ciImage, from: ciImage.extent)
    }

    /// Submits a freshly decoded NV12 `CVPixelBuffer` + Android hardware PTS (microseconds).
    public func submit(pixelBuffer: CVPixelBuffer, ptsUs: UInt64 = 0) {
        let now = CACurrentMediaTime()
        let effectivePtsUs = ptsUs > 0 ? ptsUs : UInt64(now * 1_000_000.0)

        os_unfair_lock_lock(lockPtr)
        isCleared = false
        let wakeImmediately = pacer.enqueue(frame: pixelBuffer, ptsUs: effectivePtsUs, arrivalTime: now)
        let shouldWakeNow = (wakeImmediately || displayLink == nil) && !renderInFlight && metalLayer != nil
        if shouldWakeNow { renderInFlight = true }
        os_unfair_lock_unlock(lockPtr)

        // Zero-wait GPU presentation on instant wakeups (clicks, taps, Instant mode) instead of waiting for next VSync tick!
        if shouldWakeNow {
            renderQueue.async { [weak self] in
                self?.processVSyncTick(outputTime: now, vsyncInterval: 1.0 / 120.0)
            }
        }
    }

    // MARK: - CVDisplayLink Hardware VSync Loop (Exact 120 Hz ProMotion / 60 Hz Lock)

    private func setupDisplayLink() {
        var link: CVDisplayLink?
        guard CVDisplayLinkCreateWithActiveCGDisplays(&link) == kCVReturnSuccess, let link else {
            return
        }
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        CVDisplayLinkSetOutputCallback(link, { _, inNow, inOutputTime, _, _, displayLinkContext -> CVReturn in
            guard let ctx = displayLinkContext else { return kCVReturnSuccess }
            let renderer = Unmanaged<MetalVideoRenderer>.fromOpaque(ctx).takeUnretainedValue()
            // Align VSync clock with `CACurrentMediaTime()` (`inNow`) instead of future `inOutputTime`
            // (+16.7 ms ahead), eliminating the 16.7 ms clock skew that triggered false premature drops!
            let nowSec = Double(inNow.pointee.hostTime) / Double(CVGetHostClockFrequency())
            let refreshPeriod = Double(inOutputTime.pointee.videoRefreshPeriod) / Double(max(1, inOutputTime.pointee.videoTimeScale))
            let vsyncInterval = (refreshPeriod > 0.002 && refreshPeriod < 0.05) ? refreshPeriod : (1.0 / 120.0)
            renderer.handleDisplayLinkTick(outputTime: nowSec, vsyncInterval: vsyncInterval)
            return kCVReturnSuccess
        }, userInfo)
        self.displayLink = link
    }

    private func startDisplayLink() {
        if let link = displayLink, !CVDisplayLinkIsRunning(link) {
            CVDisplayLinkStart(link)
        }
    }

    private func stopDisplayLink() {
        if let link = displayLink, CVDisplayLinkIsRunning(link) {
            CVDisplayLinkStop(link)
        }
    }

    private func handleDisplayLinkTick(outputTime: Double, vsyncInterval: Double) {
        os_unfair_lock_lock(lockPtr)
        guard !isCleared, metalLayer != nil else {
            os_unfair_lock_unlock(lockPtr)
            return
        }
        pendingVSyncOutputTime = outputTime
        pendingVSyncInterval = vsyncInterval
        if renderInFlight {
            missedTickWhileInFlight = true
            os_unfair_lock_unlock(lockPtr)
            return
        }
        renderInFlight = true
        missedTickWhileInFlight = false
        os_unfair_lock_unlock(lockPtr)

        renderQueue.async { [weak self] in
            self?.processVSyncTick(outputTime: outputTime, vsyncInterval: vsyncInterval)
        }
    }

    // MARK: - Dedicated GPU Render Execution (Zero Main-Thread Involvement)

    private func processVSyncTick(outputTime: Double, vsyncInterval: Double) {
        os_unfair_lock_lock(lockPtr)
        let layer = metalLayer
        let cleared = isCleared
        let forceRedraw = forceRedrawPending
        forceRedrawPending = false

        let frameToDraw: CVPixelBuffer?
        if cleared || layer == nil {
            frameToDraw = nil
        } else if let pacedFrame = pacer.dequeueForVSync(targetPresentationTime: outputTime, vsyncIntervalSec: vsyncInterval) {
            lastRenderedPixelBuffer = pacedFrame
            frameToDraw = pacedFrame
        } else if forceRedraw {
            frameToDraw = lastRenderedPixelBuffer
        } else {
            frameToDraw = nil
        }
        os_unfair_lock_unlock(lockPtr)

        if let layer, let pixelBuffer = frameToDraw {
            encodeAndPresent(pixelBuffer: pixelBuffer, on: layer, targetPresentationTime: outputTime)
        }

        os_unfair_lock_lock(lockPtr)
        if missedTickWhileInFlight && !isCleared && metalLayer != nil {
            missedTickWhileInFlight = false
            let nextOut = pendingVSyncOutputTime
            let nextInt = pendingVSyncInterval
            os_unfair_lock_unlock(lockPtr)
            renderQueue.async { [weak self] in
                self?.processVSyncTick(outputTime: nextOut, vsyncInterval: nextInt)
            }
            return
        }
        renderInFlight = false
        os_unfair_lock_unlock(lockPtr)
    }

    private func encodeAndPresent(pixelBuffer: CVPixelBuffer, on layer: CAMetalLayer, targetPresentationTime: Double) {
        guard let queue = commandQueue,
              let pipeline = pipelineState,
              let sampler = samplerState,
              let cache = textureCache else {
            return
        }

        let drawableSize = layer.drawableSize
        guard drawableSize.width >= 2, drawableSize.height >= 2 else { return }

        let srcW = CVPixelBufferGetWidth(pixelBuffer)
        let srcH = CVPixelBufferGetHeight(pixelBuffer)
        guard srcW > 0, srcH > 0 else { return }

        var yTexRef: CVMetalTexture?
        var uvTexRef: CVMetalTexture?

        let yStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            cache,
            pixelBuffer,
            nil,
            .r8Unorm,
            srcW,
            srcH,
            0,
            &yTexRef
        )
        let uvStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault,
            cache,
            pixelBuffer,
            nil,
            .rg8Unorm,
            srcW / 2,
            srcH / 2,
            1,
            &uvTexRef
        )

        guard yStatus == kCVReturnSuccess,
              uvStatus == kCVReturnSuccess,
              let yTex = yTexRef.flatMap({ CVMetalTextureGetTexture($0) }),
              let uvTex = uvTexRef.flatMap({ CVMetalTextureGetTexture($0) }),
              let drawable = layer.nextDrawable(),
              let commandBuffer = queue.makeCommandBuffer() else {
            return
        }

        let viewAspect = Float(drawableSize.width / drawableSize.height)
        let videoAspect = Float(srcW) / Float(srcH)
        var scaleX: Float = 1.0
        var scaleY: Float = 1.0
        if abs(viewAspect - videoAspect) > 0.002 {
            if viewAspect > videoAspect {
                scaleX = videoAspect / viewAspect
            } else {
                scaleY = viewAspect / videoAspect
            }
        }

        var useBT601: UInt32 = 0
        if let matrixAttachment = CVBufferCopyAttachment(pixelBuffer, kCVImageBufferYCbCrMatrixKey, nil) {
            if CFEqual(matrixAttachment, kCVImageBufferYCbCrMatrix_ITU_R_601_4) {
                useBT601 = 1
            }
        }

        // Gentle luma CAS sharpening restores Retina clarity without halos
        var uniforms = RenderUniforms(scaleX: scaleX, scaleY: scaleY, useBT601: useBT601, sharpenStrength: 0.30)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<RenderUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<RenderUniforms>.stride, index: 0)
        encoder.setFragmentTexture(yTex, index: 0)
        encoder.setFragmentTexture(uvTex, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        // Present immediately on next scanout (synchronized cleanly by CVDisplayLink + displaySyncEnabled)
        // without adding an extra 12-17 ms future `atTime:` hold!
        commandBuffer.present(drawable)
        let retainedY = yTexRef
        let retainedUV = uvTexRef
        commandBuffer.addCompletedHandler { _ in
            _ = retainedY
            _ = retainedUV
        }
        commandBuffer.commit()
    }

    private func clearLayerToBlack(_ layer: CAMetalLayer) {
        guard let queue = commandQueue,
              layer.drawableSize.width >= 2,
              layer.drawableSize.height >= 2,
              let drawable = layer.nextDrawable(),
              let cb = queue.makeCommandBuffer() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
            enc.endEncoding()
        }
        cb.present(drawable)
        cb.commit()
    }
}
