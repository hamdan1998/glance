import SwiftUI
import AppKit
import QuartzCore
import Metal
import GlanceCore

/// Hosts a dedicated zero-copy `CAMetalLayer` fed off the main thread by `MetalVideoRenderer`
/// and translates macOS pointer, precision trackpad swipes & pinch-to-zoom, mouse wheels,
/// and keyboard input into accurate Android `scrcpy v5.1` control events.
struct PhoneDisplayRepresentable: NSViewRepresentable {
    let store: MirrorStore

    func makeNSView(context: Context) -> InteractivePhoneSurfaceView {
        let view = InteractivePhoneSurfaceView(renderer: store.metalRenderer)
        view.store = store
        return view
    }

    func updateNSView(_ nsView: InteractivePhoneSurfaceView, context: Context) {
        nsView.store = store
        nsView.videoSize = CGSize(width: store.videoWidth, height: store.videoHeight)
        nsView.showTouchIndicator = store.settings.showTouchIndicator
    }
}

final class InteractivePhoneSurfaceView: NSView {
    weak var store: MirrorStore?
    var videoSize: CGSize = CGSize(width: 1440, height: 3120)
    var showTouchIndicator: Bool = false

    private let renderer: MetalVideoRenderer
    private let metalLayer = CAMetalLayer()
    private let touchDotLayer = CAShapeLayer()
    private let gestureEngine = TrackpadGestureEngine()

    private var isPointerDown = false
    private var swipeWatchdog: DispatchWorkItem?
    private var keyboardSwipeWorkItems: [DispatchWorkItem] = []
    private var isKeyboardSwipeFingerDown = false
    private var lastKeyboardSwipeX: CGFloat = 0.50
    private var lastKeyboardSwipeY: CGFloat = 0.50
    private var keyboardSwipeCooldownUntil: Double = 0
    private var windowKeyObserver: NSObjectProtocol?

    init(renderer: MetalVideoRenderer) {
        self.renderer = renderer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        layer?.isOpaque = true

        metalLayer.backgroundColor = NSColor.black.cgColor
        metalLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        layer?.addSublayer(metalLayer)

        touchDotLayer.fillColor = NSColor.white.withAlphaComponent(0.28).cgColor
        touchDotLayer.strokeColor = NSColor.white.withAlphaComponent(0.70).cgColor
        touchDotLayer.lineWidth = 1.4
        touchDotLayer.opacity = 0
        touchDotLayer.bounds = CGRect(x: 0, y: 0, width: 26, height: 26)
        touchDotLayer.path = CGPath(ellipseIn: touchDotLayer.bounds, transform: nil)
        layer?.addSublayer(touchDotLayer)

        renderer.attach(metalLayer: metalLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        swipeWatchdog?.cancel()
        for item in keyboardSwipeWorkItems { item.cancel() }
        keyboardSwipeWorkItems.removeAll()
        if isPointerDown {
            NSEvent.isMouseCoalescingEnabled = true
        }
        if let obs = windowKeyObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let obs = windowKeyObserver {
            NotificationCenter.default.removeObserver(obs)
            windowKeyObserver = nil
        }
        guard let win = window else { return }

        // Automatically claim keyboard focus when mirroring starts or window becomes active
        DispatchQueue.main.async { [weak self, weak win] in
            guard let self, let win else { return }
            if win.firstResponder !== self {
                win.makeFirstResponder(self)
            }
        }
        windowKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: win,
            queue: .main
        ) { [weak self, weak win] _ in
            guard let self, let win else { return }
            if win.firstResponder !== self {
                win.makeFirstResponder(self)
            }
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        CATransaction.commit()
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let targetW = max(2, round(bounds.width * scale))
        let targetH = max(2, round(bounds.height * scale))
        let newSize = CGSize(width: targetW, height: targetH)
        if metalLayer.contentsScale != scale {
            metalLayer.contentsScale = scale
        }
        if metalLayer.drawableSize != newSize {
            metalLayer.drawableSize = newSize
            renderer.requestRedraw()
        }
    }

    // MARK: - Coordinate Mapping (Exact aspect-fit video rect -> top-left Android pixels)

    private func renderedVideoRect() -> CGRect {
        guard bounds.width > 0, bounds.height > 0,
              videoSize.width > 0, videoSize.height > 0 else {
            return bounds
        }
        let viewAspect = bounds.width / bounds.height
        let streamAspect = videoSize.width / videoSize.height
        if abs(viewAspect - streamAspect) < 0.005 {
            return bounds
        }
        if viewAspect > streamAspect {
            let w = bounds.height * streamAspect
            return CGRect(x: (bounds.width - w) / 2, y: 0, width: w, height: bounds.height)
        } else {
            let h = bounds.width / streamAspect
            return CGRect(x: 0, y: (bounds.height - h) / 2, width: bounds.width, height: h)
        }
    }

    private func normalizedPoint(for event: NSEvent) -> (CGFloat, CGFloat, CGPoint)? {
        let localPoint = convert(event.locationInWindow, from: nil)
        let videoRect = renderedVideoRect()
        guard videoRect.width > 0, videoRect.height > 0 else { return nil }

        let nx = (localPoint.x - videoRect.minX) / videoRect.width
        // Flip Y: AppKit origin is bottom-left, Android origin is top-left
        let ny = 1.0 - ((localPoint.y - videoRect.minY) / videoRect.height)
        return (max(0, min(1, nx)), max(0, min(1, ny)), localPoint)
    }

    // MARK: - Touch Indicator

    private func updateTouchDot(at point: CGPoint, visible: Bool) {
        guard showTouchIndicator else {
            touchDotLayer.opacity = 0
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        touchDotLayer.position = point
        CATransaction.commit()
        touchDotLayer.opacity = visible ? 1.0 : 0.0
    }

    // MARK: - Gesture Execution Helper

    private func dispatch(_ actions: [TrackpadGestureEngine.EmittedAction]) {
        guard let session = store?.activeSession, !actions.isEmpty else { return }
        renderer.notifyUserInteraction()
        for item in actions {
            switch item {
            case .touch(let action, let pointerID, let x, let y):
                session.sendTouch(action: action, normalizedX: x, normalizedY: y, pointerID: pointerID)
            case .scroll(let x, let y, let h, let v):
                session.sendScroll(normalizedX: x, normalizedY: y, hScroll: h, vScroll: v)
            }
        }
    }

    private func resetSwipeWatchdog() {
        swipeWatchdog?.cancel()
        guard gestureEngine.isSwipeActive else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.dispatch(self.gestureEngine.endSwipeIfActive())
        }
        swipeWatchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private static func mapPhase(_ phase: NSEvent.Phase) -> TrackpadGestureEngine.ScrollPhase {
        if phase.contains(.began) { return .began }
        if phase.contains(.changed) { return .changed }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.cancelled) { return .cancelled }
        return .none
    }

    private func cancelKeyboardSwipeIfNeeded() {
        for item in keyboardSwipeWorkItems {
            item.cancel()
        }
        keyboardSwipeWorkItems.removeAll()
        if isKeyboardSwipeFingerDown {
            isKeyboardSwipeFingerDown = false
            store?.activeSession?.sendTouch(
                action: .up,
                normalizedX: lastKeyboardSwipeX,
                normalizedY: lastKeyboardSwipeY,
                pointerID: TrackpadGestureEngine.keyboardSwipePointerID
            )
        }
        keyboardSwipeCooldownUntil = 0
    }

    private func performKeyboardScroll(direction: TrackpadGestureEngine.KeyboardScrollDirection, largePage: Bool) {
        guard let session = store?.activeSession else { return }
        let now = CACurrentMediaTime()
        // Prevent overlapping swipes while holding down an arrow key — each swipe completes smoothly before the next starts
        guard now >= keyboardSwipeCooldownUntil else { return }

        swipeWatchdog?.cancel()
        dispatch(gestureEngine.endSwipeIfActive())
        dispatch(gestureEngine.endPinchIfActive())
        cancelKeyboardSwipeIfNeeded()

        let steps = TrackpadGestureEngine.keyboardScrollSwipeSteps(direction: direction, largePage: largePage)
        guard let lastStep = steps.last else { return }
        keyboardSwipeCooldownUntil = now + lastStep.delaySec + 0.035

        for step in steps {
            if step.delaySec == 0 {
                renderer.notifyUserInteraction()
                isKeyboardSwipeFingerDown = (step.action != .up && step.action != .cancel)
                lastKeyboardSwipeX = step.x
                lastKeyboardSwipeY = step.y
                session.sendTouch(
                    action: step.action,
                    normalizedX: step.x,
                    normalizedY: step.y,
                    pointerID: step.pointerID
                )
            } else {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, let activeSession = self.store?.activeSession else { return }
                    self.renderer.notifyUserInteraction()
                    self.isKeyboardSwipeFingerDown = (step.action != .up && step.action != .cancel)
                    self.lastKeyboardSwipeX = step.x
                    self.lastKeyboardSwipeY = step.y
                    activeSession.sendTouch(
                        action: step.action,
                        normalizedX: step.x,
                        normalizedY: step.y,
                        pointerID: step.pointerID
                    )
                }
                keyboardSwipeWorkItems.append(work)
                DispatchQueue.main.asyncAfter(deadline: .now() + step.delaySec, execute: work)
            }
        }
    }

    // MARK: - Pointer Events (Click, Tap, Long-Press, Drag, Right-Click Back)

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        // Ensure any in-flight virtual swipe or pinch lifts cleanly before clicking
        swipeWatchdog?.cancel()
        cancelKeyboardSwipeIfNeeded()
        dispatch(gestureEngine.endSwipeIfActive())
        dispatch(gestureEngine.endPinchIfActive())

        guard let session = store?.activeSession,
              let (nx, ny, localPoint) = normalizedPoint(for: event) else { return }
        isPointerDown = true
        // Disable macOS 60 Hz AppKit mouse event coalescing during active click-drag so Android
        // receives full native high-rate pointer samples for silky 120 Hz drag scrolling!
        NSEvent.isMouseCoalescingEnabled = false
        renderer.notifyUserInteraction()
        updateTouchDot(at: localPoint, visible: true)
        session.sendTouch(action: .down, normalizedX: nx, normalizedY: ny)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isPointerDown,
              let session = store?.activeSession,
              let (nx, ny, localPoint) = normalizedPoint(for: event) else { return }
        renderer.notifyUserInteraction()
        updateTouchDot(at: localPoint, visible: true)
        session.sendTouch(action: .move, normalizedX: nx, normalizedY: ny)
    }

    override func mouseUp(with event: NSEvent) {
        guard isPointerDown else { return }
        isPointerDown = false
        NSEvent.isMouseCoalescingEnabled = true
        renderer.notifyUserInteraction()
        guard let session = store?.activeSession,
              let (nx, ny, localPoint) = normalizedPoint(for: event) else {
            touchDotLayer.opacity = 0
            return
        }
        updateTouchDot(at: localPoint, visible: false)
        session.sendTouch(action: .up, normalizedX: nx, normalizedY: ny)
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        renderer.notifyUserInteraction()
        store?.activeSession?.sendBackOrWake()
    }

    // MARK: - Trackpad Two-Finger Swipe (Axis-Locked 1:1 Capacitive Touch) & Mouse Wheel

    override func scrollWheel(with event: NSEvent) {
        guard store?.activeSession != nil,
              let (nx, ny, _) = normalizedPoint(for: event) else { return }

        if window?.firstResponder !== self {
            window?.makeFirstResponder(self)
        }

        let videoRect = renderedVideoRect()
        let actions = gestureEngine.handleScroll(
            hasPreciseDeltas: event.hasPreciseScrollingDeltas,
            phase: Self.mapPhase(event.phase),
            momentumPhase: Self.mapPhase(event.momentumPhase),
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            cursorNormX: nx,
            cursorNormY: ny,
            viewWidth: videoRect.width,
            viewHeight: videoRect.height,
            timestamp: event.timestamp
        )
        dispatch(actions)
        resetSwipeWatchdog()
    }

    // MARK: - Trackpad Two-Finger Pinch-to-Zoom

    override func magnify(with event: NSEvent) {
        guard store?.activeSession != nil,
              let (nx, ny, _) = normalizedPoint(for: event) else { return }

        swipeWatchdog?.cancel()
        let actions = gestureEngine.handleMagnify(
            phase: Self.mapPhase(event.phase),
            magnification: event.magnification,
            cursorNormX: nx,
            cursorNormY: ny
        )
        dispatch(actions)
    }

    // MARK: - Keyboard & macOS Shortcut Forwarding

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self,
              let session = store?.activeSession else {
            return super.performKeyEquivalent(with: event)
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let key = event.charactersIgnoringModifiers?.lowercased() {
            if flags == .command {
                switch key {
                case "v":
                    store?.pasteMacClipboardToPhone()
                    return true
                case "c":
                    session.requestDeviceClipboard(copyKey: .copy)
                    return true
                case "x":
                    session.requestDeviceClipboard(copyKey: .cut)
                    return true
                case "a":
                    session.sendKeyTap(AndroidKeycode.keyA, metaState: AndroidKeycode.metaCtrlOn | AndroidKeycode.metaCtrlLeftOn)
                    return true
                case "z":
                    session.sendKeyTap(AndroidKeycode.keyZ, metaState: AndroidKeycode.metaCtrlOn | AndroidKeycode.metaCtrlLeftOn)
                    return true
                case "r":
                    session.sendRotate()
                    return true
                default:
                    break
                }
            } else if flags == [.command, .shift], key == "z" {
                session.sendKeyTap(
                    AndroidKeycode.keyZ,
                    metaState: AndroidKeycode.metaCtrlOn | AndroidKeycode.metaCtrlLeftOn | AndroidKeycode.metaShiftOn
                )
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard let session = store?.activeSession else {
            super.keyDown(with: event)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            super.keyDown(with: event)
            return
        }

        renderer.notifyUserInteraction()

        // Escape maps cleanly to Android Back / Wake (works consistently across One UI & all apps)
        if event.keyCode == 53 {
            session.sendBackOrWake()
            return
        }

        // Keyboard Up / Down Arrow (and Page Up / Page Down) smoothly scroll any Android app, feed, Reel, or TikTok.
        // Holding Option (⌥) or Shift (⇧) sends native Android DPAD_UP / DPAD_DOWN for multi-line text cursor navigation.
        let nonShiftNavigationMods = flags.intersection([.option, .shift, .control])
        if nonShiftNavigationMods.isEmpty {
            switch event.keyCode {
            case 125: // Down Arrow -> scroll down / next Reel
                performKeyboardScroll(direction: .down, largePage: false)
                return
            case 126: // Up Arrow -> scroll up / previous Reel
                performKeyboardScroll(direction: .up, largePage: false)
                return
            case 121: // Page Down -> larger scroll down
                performKeyboardScroll(direction: .down, largePage: true)
                return
            case 116: // Page Up -> larger scroll up
                performKeyboardScroll(direction: .up, largePage: true)
                return
            default:
                break
            }
        }

        if let specialKey = AndroidKeycode.fromMacSpecialKeyCode(event.keyCode) {
            var meta: Int32 = 0
            if flags.contains(.shift) { meta |= AndroidKeycode.metaShiftOn }
            if flags.contains(.control) { meta |= AndroidKeycode.metaCtrlOn | AndroidKeycode.metaCtrlLeftOn }
            session.sendKeyTap(specialKey, metaState: meta, repeatCount: event.isARepeat ? 1 : 0)
            return
        }

        if let chars = event.characters, !chars.isEmpty {
            let printable = chars.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }
            if !printable.isEmpty {
                session.sendText(String(String.UnicodeScalarView(printable)))
                return
            }
        }

        super.keyDown(with: event)
    }
}
