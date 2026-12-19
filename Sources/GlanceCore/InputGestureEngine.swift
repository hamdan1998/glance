import Foundation
import CoreGraphics

/// Pure, unit-tested gesture translator that converts macOS precision trackpad gestures
/// (two-finger scroll & pinch-to-zoom) and physical mouse wheels into accurate Android
/// touchscreen events with strict axis locking and zero momentum over-scrolling.
public final class TrackpadGestureEngine {
    public enum LockedAxis: Equatable, Sendable {
        case none
        case vertical
        case horizontal
    }

    public enum EmittedAction: Equatable, Sendable {
        case touch(action: ScrcpyProtocol.TouchAction, pointerID: Int64, x: CGFloat, y: CGFloat)
        case scroll(x: CGFloat, y: CGFloat, hScroll: Float, vScroll: Float)
    }

    public enum ScrollPhase: Equatable, Sendable {
        case began
        case changed
        case ended
        case cancelled
        case none
    }

    public static let swipePointerID: Int64 = -3
    public static let pinchPointerA: Int64 = -4
    public static let pinchPointerB: Int64 = -5
    public static let keyboardSwipePointerID: Int64 = -6

    public enum KeyboardScrollDirection: Equatable, Sendable {
        case up
        case down
    }

    public struct TimedTouchStep: Equatable, Sendable {
        public let delaySec: TimeInterval
        public let action: ScrcpyProtocol.TouchAction
        public let pointerID: Int64
        public let x: CGFloat
        public let y: CGFloat

        public init(
            delaySec: TimeInterval,
            action: ScrcpyProtocol.TouchAction,
            pointerID: Int64,
            x: CGFloat,
            y: CGFloat
        ) {
            self.delaySec = delaySec
            self.action = action
            self.pointerID = pointerID
            self.x = x
            self.y = y
        }
    }

    // Two-finger virtual swipe state
    public private(set) var isSwipeActive = false
    public private(set) var lockedAxis: LockedAxis = .none
    private var isSwipeArmed = false
    private var fingerX: CGFloat = 0.5
    private var fingerY: CGFloat = 0.5
    private var accumX: CGFloat = 0
    private var accumY: CGFloat = 0
    private var accumAbsX: CGFloat = 0
    private var accumAbsY: CGFloat = 0
    private var lastSwipeMoveTime: TimeInterval = 0

    // Physical mouse wheel debounce state (prevents rapid wheel clicks from skipping multiple reels)
    private var lastWheelTime: TimeInterval = 0

    // Two-finger pinch-to-zoom state
    public private(set) var isPinchActive = false
    private var pinchCenterX: CGFloat = 0.5
    private var pinchCenterY: CGFloat = 0.5
    private var pinchHalfSpan: CGFloat = 0.14

    public init() {}

    // MARK: - Trackpad Precision Scroll -> Axis-Locked 1:1 Capacitive Finger Swipe

    /// Processes a macOS `scrollWheel` event and returns the exact Android control events to emit.
    ///
    /// - Precision trackpads (`hasPreciseDeltas == true`) emit 1:1 virtual finger swipes (`DOWN -> MOVE -> UP`)
    ///   strictly locked to a single axis (heavily biased against accidental horizontal drift during vertical
    ///   scrolling on apps like Instagram Reels) and **completely ignore macOS `momentumPhase`** so Android's
    ///   native fling physics handles deceleration—ensuring TikTok and Reels advance by exactly 1 video per flick.
    /// - Physical mouse wheels (`hasPreciseDeltas == false`) emit axis-locked discrete `ACTION_SCROLL` ticks.
    public func handleScroll(
        hasPreciseDeltas: Bool,
        phase: ScrollPhase,
        momentumPhase: ScrollPhase,
        deltaX: CGFloat,
        deltaY: CGFloat,
        cursorNormX: CGFloat,
        cursorNormY: CGFloat,
        viewWidth: CGFloat,
        viewHeight: CGFloat,
        timestamp: TimeInterval
    ) -> [EmittedAction] {
        // 1. Physical external mouse wheel (discrete notches, no trackpad phases)
        if !hasPreciseDeltas {
            return handleDiscreteMouseWheel(
                deltaX: deltaX,
                deltaY: deltaY,
                cursorNormX: cursorNormX,
                cursorNormY: cursorNormY,
                timestamp: timestamp
            )
        }

        // 2. CRITICAL: Ignore macOS inertial momentum phase completely!
        //    Android computes native fling physics from our active swipe velocity on ACTION_UP.
        //    Forwarding macOS momentum events causes TikTok / Reels to jump 5-6 videos per flick.
        if momentumPhase != .none {
            return endSwipeIfActive()
        }

        var actions: [EmittedAction] = []

        switch phase {
        case .began:
            actions.append(contentsOf: endSwipeIfActive())
            // Arm swipe without emitting ACTION_DOWN yet so resting two fingers on the trackpad
            // without moving never triggers an accidental tap/pause on Instagram Reels or TikTok.
            fingerX = Self.clamp(cursorNormX, min: 0.14, max: 0.86)
            fingerY = Self.clamp(cursorNormY, min: 0.20, max: 0.80)
            accumX = 0
            accumY = 0
            accumAbsX = 0
            accumAbsY = 0
            lockedAxis = .none
            isSwipeArmed = true
            isSwipeActive = false
            lastSwipeMoveTime = timestamp

        case .changed:
            if !isSwipeArmed && !isSwipeActive {
                fingerX = Self.clamp(cursorNormX, min: 0.14, max: 0.86)
                fingerY = Self.clamp(cursorNormY, min: 0.20, max: 0.80)
                accumX = 0
                accumY = 0
                accumAbsX = 0
                accumAbsY = 0
                lockedAxis = .none
                isSwipeArmed = true
                lastSwipeMoveTime = timestamp
            }

            accumX += deltaX
            accumY += deltaY
            accumAbsX += abs(deltaX)
            accumAbsY += abs(deltaY)

            let safeW = max(200.0, viewWidth)
            let safeH = max(400.0, viewHeight)
            let gain: CGFloat = 1.25

            // Strict axis lock:
            // - Locks `.vertical` after just 2.2 pt (1 frame faster!) while blocking accidental sideways drift on Reels
            // - Locks `.horizontal` ONLY on deliberate horizontal swipes (horizontal >= 1.8× vertical and >= 10 pt)
            if lockedAxis == .none {
                if accumAbsY >= 2.2 && accumAbsY >= accumAbsX * 0.85 {
                    lockedAxis = .vertical
                } else if accumAbsX >= 10.0 && accumAbsX >= accumAbsY * 1.8 {
                    lockedAxis = .horizontal
                } else {
                    return actions
                }

                // First movement past lock threshold: emit DOWN + initial MOVE together
                isSwipeActive = true
                isSwipeArmed = false
                actions.append(.touch(action: .down, pointerID: Self.swipePointerID, x: fingerX, y: fingerY))

                let initialMoveX: CGFloat = (lockedAxis == .horizontal) ? (accumX * gain) / safeW : 0
                let initialMoveY: CGFloat = (lockedAxis == .vertical) ? (accumY * gain) / safeH : 0
                fingerX = Self.clamp(fingerX + initialMoveX, min: 0.04, max: 0.96)
                fingerY = Self.clamp(fingerY + initialMoveY, min: 0.04, max: 0.96)
                lastSwipeMoveTime = timestamp
                actions.append(.touch(action: .move, pointerID: Self.swipePointerID, x: fingerX, y: fingerY))
                return actions
            }

            let moveX: CGFloat
            let moveY: CGFloat
            switch lockedAxis {
            case .vertical:
                moveX = 0
                moveY = (deltaY * gain) / safeH
            case .horizontal:
                moveX = (deltaX * gain) / safeW
                moveY = 0
            case .none:
                return actions
            }

            let nextX = Self.clamp(fingerX + moveX, min: 0.04, max: 0.96)
            let nextY = Self.clamp(fingerY + moveY, min: 0.04, max: 0.96)
            if abs(nextX - fingerX) > 0.0002 || abs(nextY - fingerY) > 0.0002 {
                fingerX = nextX
                fingerY = nextY
                // Emit immediately at macOS trackpad's native 60/120 Hz cadence (zero artificial timer beat aliasing!)
                lastSwipeMoveTime = timestamp
                actions.append(.touch(action: .move, pointerID: Self.swipePointerID, x: fingerX, y: fingerY))
            }

        case .ended, .cancelled:
            isSwipeArmed = false
            if isSwipeActive {
                // Emit final position before lifting finger so Android's VelocityTracker gets exact fling speed
                actions.append(.touch(action: .move, pointerID: Self.swipePointerID, x: fingerX, y: fingerY))
                actions.append(.touch(action: .up, pointerID: Self.swipePointerID, x: fingerX, y: fingerY))
                isSwipeActive = false
                lockedAxis = .none
            }

        case .none:
            break
        }

        return actions
    }

    /// Force-ends an active virtual swipe (e.g. if the user clicks, starts a pinch, or watchdog fires).
    public func endSwipeIfActive() -> [EmittedAction] {
        isSwipeArmed = false
        guard isSwipeActive else { return [] }
        isSwipeActive = false
        lockedAxis = .none
        return [.touch(action: .up, pointerID: Self.swipePointerID, x: fingerX, y: fingerY)]
    }

    // MARK: - Physical Mouse Scroll Wheel (Axis-Locked Discrete Ticks)

    private func handleDiscreteMouseWheel(
        deltaX: CGFloat,
        deltaY: CGFloat,
        cursorNormX: CGFloat,
        cursorNormY: CGFloat,
        timestamp: TimeInterval
    ) -> [EmittedAction] {
        guard timestamp - lastWheelTime >= 0.09 else { return [] }

        let absX = abs(deltaX)
        let absY = abs(deltaY)
        guard absX > 0.01 || absY > 0.01 else { return [] }

        lastWheelTime = timestamp

        // Strictly single-axis discrete step (±1.0) so one mouse wheel notch = 1 clean scroll/reel step
        if absY >= absX {
            let v: Float = deltaY > 0 ? 1.0 : -1.0
            return [.scroll(x: cursorNormX, y: cursorNormY, hScroll: 0, vScroll: v)]
        } else {
            // Invert X to match Android AXIS_HSCROLL (+right / -left)
            let h: Float = deltaX > 0 ? -1.0 : 1.0
            return [.scroll(x: cursorNormX, y: cursorNormY, hScroll: h, vScroll: 0)]
        }
    }

    // MARK: - Trackpad Pinch-to-Zoom -> Symmetric Dual-Finger Multi-Touch

    public func handleMagnify(
        phase: ScrollPhase,
        magnification: CGFloat,
        cursorNormX: CGFloat,
        cursorNormY: CGFloat
    ) -> [EmittedAction] {
        var actions: [EmittedAction] = []

        switch phase {
        case .began:
            actions.append(contentsOf: endSwipeIfActive())
            pinchCenterX = Self.clamp(cursorNormX, min: 0.20, max: 0.80)
            pinchCenterY = Self.clamp(cursorNormY, min: 0.20, max: 0.80)
            pinchHalfSpan = 0.14
            isPinchActive = true

            let (ax, ay, bx, by) = pinchPoints()
            actions.append(.touch(action: .down, pointerID: Self.pinchPointerA, x: ax, y: ay))
            actions.append(.touch(action: .down, pointerID: Self.pinchPointerB, x: bx, y: by))

        case .changed:
            guard isPinchActive else { return [] }
            pinchHalfSpan = Self.clamp(pinchHalfSpan + magnification * 0.22, min: 0.03, max: 0.44)
            let (ax, ay, bx, by) = pinchPoints()
            actions.append(.touch(action: .move, pointerID: Self.pinchPointerA, x: ax, y: ay))
            actions.append(.touch(action: .move, pointerID: Self.pinchPointerB, x: bx, y: by))

        case .ended, .cancelled:
            actions.append(contentsOf: endPinchIfActive())

        case .none:
            break
        }

        return actions
    }

    public func endPinchIfActive() -> [EmittedAction] {
        guard isPinchActive else { return [] }
        isPinchActive = false
        let (ax, ay, bx, by) = pinchPoints()
        return [
            .touch(action: .up, pointerID: Self.pinchPointerB, x: bx, y: by),
            .touch(action: .up, pointerID: Self.pinchPointerA, x: ax, y: ay)
        ]
    }

    private func pinchPoints() -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        // Diagonal 45-degree dual-finger spread works reliably in both portrait and landscape
        let dx = pinchHalfSpan * 0.70
        let dy = pinchHalfSpan * 0.70
        let ax = Self.clamp(pinchCenterX - dx, min: 0.03, max: 0.97)
        let ay = Self.clamp(pinchCenterY - dy, min: 0.03, max: 0.97)
        let bx = Self.clamp(pinchCenterX + dx, min: 0.03, max: 0.97)
        let by = Self.clamp(pinchCenterY + dy, min: 0.03, max: 0.97)
        return (ax, ay, bx, by)
    }

    // MARK: - Keyboard Arrow Scrolling (Universal Capacitive Swipe for All Apps, Reels & Feeds)

    /// Synthesizes a smooth, centered vertical capacitive touch swipe for keyboard `↑` / `↓` (and Page Up / Page Down)
    /// scrolling so arrow keys scroll reliably in **every** Android app — including Instagram Reels, TikTok, YouTube Shorts,
    /// Chrome, Settings, X, and Reddit (where Android `DPAD_UP`/`DPAD_DOWN` keys do nothing).
    /// - `.down` (Down Arrow): scrolls down / next video (finger swipes UP from lower-middle to upper-middle).
    /// - `.up` (Up Arrow): scrolls up / previous video (finger swipes DOWN from upper-middle to lower-middle).
    public static func keyboardScrollSwipeSteps(
        direction: KeyboardScrollDirection,
        largePage: Bool = false
    ) -> [TimedTouchStep] {
        let centerX: CGFloat = 0.50
        let lowY: CGFloat = largePage ? 0.78 : 0.67
        let highY: CGFloat = largePage ? 0.22 : 0.33
        let startY: CGFloat = (direction == .down) ? lowY : highY
        let endY: CGFloat = (direction == .down) ? highY : lowY

        let moveSteps = largePage ? 11 : 9
        let stepInterval: TimeInterval = 0.012
        var steps: [TimedTouchStep] = []
        steps.reserveCapacity(moveSteps + 2)

        steps.append(TimedTouchStep(
            delaySec: 0.0,
            action: .down,
            pointerID: keyboardSwipePointerID,
            x: centerX,
            y: startY
        ))

        for i in 1...moveSteps {
            let linear = Double(i) / Double(moveSteps)
            // Gentle ease-out: clears ViewPager2 snap threshold cleanly while feeling smooth in normal feeds
            let eased = 1.0 - pow(1.0 - linear, 1.55)
            let y = startY + (endY - startY) * CGFloat(eased)
            steps.append(TimedTouchStep(
                delaySec: Double(i) * stepInterval,
                action: .move,
                pointerID: keyboardSwipePointerID,
                x: centerX,
                y: y
            ))
        }

        steps.append(TimedTouchStep(
            delaySec: Double(moveSteps) * stepInterval + 0.008,
            action: .up,
            pointerID: keyboardSwipePointerID,
            x: centerX,
            y: endY
        ))

        return steps
    }

    private static func clamp(_ v: CGFloat, min lo: CGFloat, max hi: CGFloat) -> CGFloat {
        Swift.max(lo, Swift.min(hi, v))
    }
}
