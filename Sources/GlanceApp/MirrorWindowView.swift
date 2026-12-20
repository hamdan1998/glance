import SwiftUI
import AppKit
import GlanceCore

struct MirrorWindowView: View {
    @Bindable var store: MirrorStore
    @ViewState private var showTopHUD = false
    @ViewState private var showBottomHUD = false
    @ViewState private var showSetupGuide = false
    @ViewState private var isShowingTopOverflowPopover = false
    @ViewState private var hostWindow: NSWindow?

    // Tight margins so the phone display maximizes screen real estate
    static let floatingShadowMargin: CGFloat = 14
    static let topDragZoneHeight: CGFloat = 24
    static let topChromeStripHeight: CGFloat = 36
    static let bottomChromeStripHeight: CGFloat = 34

    var body: some View {
        ZStack {
            Group {
                switch store.connectionState {
                case .idle:
                    floatingHubShell { idleDeviceHub }
                case .connecting(let deviceName, let step):
                    floatingHubShell { connectingStage(deviceName: deviceName, step: step) }
                case .mirroring(let device, _, _):
                    floatingMirrorStage(device: device)
                case .error(let message):
                    floatingHubShell { errorStage(message: message) }
                }
            }

            // Floating toast capsule
            if let toast = store.toastMessage {
                VStack {
                    Spacer()
                    HStack(spacing: 7) {
                        Image(systemName: store.toastSymbol)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.45, green: 0.80, blue: 1.0))
                        Text(toast)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
                    .padding(.bottom, 74)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, store.layoutDirection)
        .sheet(isPresented: $store.isShowingWirelessSheet) {
            WirelessSetupSheet(store: store)
                .environment(\.layoutDirection, store.layoutDirection)
        }
        .sheet(isPresented: $store.isShowingAboutSheet) {
            AboutGlanceView(store: store)
                .environment(\.layoutDirection, store.layoutDirection)
        }
        .background(
            WindowBridgeView(store: store) { win in
                if hostWindow !== win {
                    hostWindow = win
                }
            }
        )
    }

    // MARK: - Live Mirroring Stage (Pure Floating Display + Non-Overlapping Hover HUD)

    private func floatingMirrorStage(device: AndroidDevice) -> some View {
        GeometryReader { geo in
            let isEdgeToEdge = store.settings.windowScale.isEdgeToEdge
            let isTopPinned = store.settings.pinTopBar
            let isTopVisible = isTopPinned
                || showTopHUD
                || store.isShowingSettingsPopover
                || store.isShowingTransferPopover
                || store.isShowingToolsPopover
                || isShowingTopOverflowPopover
                || store.isRecording
            let isBottomVisible = showBottomHUD || store.isShowingAppLauncherPopover

            if isEdgeToEdge {
                // 2XL & 3XL Cinema Layout:
                // - Dedicated empty draggable header strip right above the FPS & battery bar so you can
                //   press-and-hold there to move the window smoothly left, right, up, and down.
                // - Top HUD strip ALWAYS lives strictly ABOVE the phone frame (pinned or auto-hide) so it never
                //   overlaps Android's status bar, battery, or notification pull-down zone.
                let edgeMargin: CGFloat = 10
                let topBarWidth = max(210, geo.size.width - edgeMargin * 2)
                let bottomBarWidth = max(210, geo.size.width - edgeMargin * 2)
                let phoneMaxW = max(200, geo.size.width - edgeMargin * 2)
                let phoneMaxH = max(260, geo.size.height - Self.topDragZoneHeight - Self.topChromeStripHeight - 6)

                VStack(spacing: 0) {
                    // Empty top area above FPS & battery — solid drag handle in all 4 directions
                    WindowDragHandle()
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.topDragZoneHeight)
                        .help(store.tr("Press and hold to move window"))

                    VStack(spacing: 3) {
                        ZStack {
                            WindowDragHandle()
                            if isTopVisible {
                                floatingTopBar(device: device, availableWidth: topBarWidth)
                                    .padding(.horizontal, edgeMargin)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                            } else {
                                Capsule()
                                    .fill(Color.white.opacity(0.22))
                                    .frame(width: 44, height: 3.5)
                                    .padding(.top, 10)
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(width: geo.size.width, height: Self.topChromeStripHeight)
                        .animation(.spring(response: 0.22, dampingFraction: 0.88), value: isTopVisible)

                        ZStack {
                            DeviceFrameView(store: store)
                                .environment(\.layoutDirection, .leftToRight)
                                .frame(maxWidth: phoneMaxW, maxHeight: phoneMaxH)

                            VStack {
                                Spacer()

                                if isBottomVisible {
                                    floatingBottomNavPill(availableWidth: bottomBarWidth)
                                        .padding(.bottom, 10)
                                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                                }
                            }
                            .animation(.spring(response: 0.22, dampingFraction: 0.88), value: isBottomVisible)
                        }
                    }
                }
                .padding(.bottom, 3)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        // Strictly above the phone display so grabbing Android notifications never activates the top bar
                        let topZone = isTopPinned || pt.y <= (Self.topDragZoneHeight + Self.topChromeStripHeight)
                        let bottomZone = pt.y >= geo.size.height - (isBottomVisible ? 54 : 24)
                        if showTopHUD != topZone { showTopHUD = topZone }
                        if showBottomHUD != bottomZone { showBottomHUD = bottomZone }
                    case .ended:
                        if showTopHUD { showTopHUD = false }
                        if showBottomHUD { showBottomHUD = false }
                    }
                }
            } else {
                // S / M / L / XL: Dedicated draggable top header + transparent hover strips above & below the phone.
                // Strict width clamping prevents hover bars from ever widening or shifting narrow portrait windows!
                let horizontalPad: CGFloat = geo.size.width < 320 ? 6 : Self.floatingShadowMargin
                let barAvailableWidth = max(210, geo.size.width - horizontalPad * 2)
                let phoneMaxW = max(180, geo.size.width - Self.floatingShadowMargin * 2)
                let phoneMaxH = max(240, geo.size.height - Self.topDragZoneHeight - Self.topChromeStripHeight - Self.bottomChromeStripHeight - 6)

                VStack(spacing: 0) {
                    WindowDragHandle()
                        .frame(maxWidth: .infinity)
                        .frame(height: Self.topDragZoneHeight)
                        .help(store.tr("Press and hold to move window"))

                    VStack(spacing: 3) {
                        ZStack {
                            WindowDragHandle()
                            if isTopVisible {
                                floatingTopBar(device: device, availableWidth: barAvailableWidth)
                                    .padding(.horizontal, horizontalPad)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                            } else {
                                Capsule()
                                    .fill(Color.white.opacity(0.22))
                                    .frame(width: 44, height: 3.5)
                                    .padding(.top, 10)
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(width: geo.size.width, height: Self.topChromeStripHeight)
                        .animation(.spring(response: 0.22, dampingFraction: 0.88), value: isTopVisible)

                        DeviceFrameView(store: store)
                            .environment(\.layoutDirection, .leftToRight)
                            .frame(maxWidth: phoneMaxW, maxHeight: phoneMaxH)

                        ZStack {
                            if isBottomVisible {
                                floatingBottomNavPill(availableWidth: barAvailableWidth)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                            }
                        }
                        .frame(width: geo.size.width, height: Self.bottomChromeStripHeight)
                        .contentShape(Rectangle())
                        .animation(.spring(response: 0.22, dampingFraction: 0.88), value: isBottomVisible)
                    }
                }
                .padding(.bottom, 2)
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let pt):
                        // Strictly above the phone display so grabbing Android notifications never activates the top bar
                        let topZone = isTopPinned || pt.y <= (Self.topDragZoneHeight + Self.topChromeStripHeight)
                        let bottomZone = pt.y >= geo.size.height - (Self.bottomChromeStripHeight + 12)
                        if showTopHUD != topZone { showTopHUD = topZone }
                        if showBottomHUD != bottomZone { showBottomHUD = bottomZone }
                    case .ended:
                        if showTopHUD { showTopHUD = false }
                        if showBottomHUD { showBottomHUD = false }
                    }
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private func floatingTopBar(device: AndroidDevice, availableWidth: CGFloat) -> some View {
        let tier = MirrorTopBarLayoutTier.forAvailableWidth(availableWidth)
        let isCompact = (tier == .compact)
        let isMedium = (tier == .medium)
        let isFull = (tier == .full)

        return HStack(spacing: isCompact ? 5 : 8) {
            // Native-style macOS Traffic Lights (Close = Disconnect, Yellow = Minimize, Green = Cycle Size)
            TrafficLightCluster(
                onClose: { store.disconnect() },
                onMinimize: { hostWindow?.miniaturize(nil) },
                onZoom: { store.cycleWindowSize() },
                closeHelp: store.tr("Disconnect Mirroring"),
                minimizeHelp: store.tr("Minimize"),
                zoomHelp: store.tr("Cycle Phone Size (S / M / L / XL / 2XL / 3XL)")
            )

            // Center draggable status pill (adapts cleanly on S/M without ever pushing Settings off-screen)
            ZStack {
                WindowDragHandle()
                HStack(spacing: isCompact ? 3.5 : 5) {
                    if store.isRecording {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 6.5, height: 6.5)
                            .shadow(color: .red.opacity(0.85), radius: 4)
                        Text(isFull
                            ? "\(Self.formatDuration(store.recordingElapsedSeconds)) · \(Int(round(store.metrics.fps))) fps"
                            : Self.formatCompactDuration(store.recordingElapsedSeconds))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(.red)
                    } else {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                            .shadow(color: .green.opacity(0.8), radius: 3)
                        if isFull {
                            Image(systemName: device.transport.symbolName)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.82))
                        }
                        Text(isFull ? "\(Int(round(store.metrics.fps))) fps" : "\(Int(round(store.metrics.fps)))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundStyle(.white.opacity(0.94))
                    }
                    if isFull, let battery = store.batteryStatus {
                        HStack(spacing: 2.5) {
                            Image(systemName: battery.symbolName)
                                .font(.system(size: 9.5))
                                .foregroundStyle(battery.isCharging ? .green : (battery.level <= 20 ? .orange : .white.opacity(0.65)))
                            Text("\(battery.level)%")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                    }
                }
                .padding(.horizontal, isCompact ? 2 : 4)
                .allowsHitTesting(false)
            }
            .frame(minWidth: 28, maxWidth: .infinity)
            .frame(height: 24)
            .help(topStatusTooltip(device: device))

            // Responsive quick actions — Settings, Pin, and essential controls ALWAYS stay 100% visible!
            HStack(spacing: isCompact ? 2 : 2.5) {
                if (isFull || isMedium) && store.settings.audioMode.forwardsToMac {
                    ToolbarIconButton(
                        symbol: store.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        help: store.isAudioMuted ? store.tr("Unmute MacBook Audio (⇧⌘M)") : store.tr("Mute MacBook Audio (⇧⌘M)"),
                        isActive: !store.isAudioMuted
                    ) {
                        store.toggleAudioMute()
                    }
                }

                if isFull || (isCompact && store.isRecording) {
                    ToolbarIconButton(
                        symbol: store.isRecording ? "stop.circle.fill" : "record.circle",
                        help: store.isRecording ? store.tr("Stop Recording MP4 (⇧⌘E)") : store.tr("Record Screen + Audio to MP4 (⇧⌘E)"),
                        isDestructive: store.isRecording
                    ) {
                        Task { await store.toggleRecording() }
                    }
                }

                if isFull || isMedium {
                    ToolbarIconButton(
                        symbol: "arrow.up.arrow.down.circle",
                        help: store.tr("Send / Pull Files & Links (⇧⌘U)"),
                        isActive: store.isShowingTransferPopover,
                        isSpinning: store.isTransferringFiles
                    ) {
                        store.isShowingTransferPopover.toggle()
                    }
                    .popover(isPresented: $store.isShowingTransferPopover, arrowEdge: .bottom) {
                        TransferPopoverView(store: store)
                            .environment(\.layoutDirection, store.layoutDirection)
                    }

                    ToolbarIconButton(
                        symbol: "wand.and.stars",
                        help: store.tr("Device Tools — Live OCR, Dark Mode, Media & Controls"),
                        isActive: store.isShowingToolsPopover,
                        isSpinning: store.isRunningOCR
                    ) {
                        store.isShowingToolsPopover.toggle()
                    }
                    .popover(isPresented: $store.isShowingToolsPopover, arrowEdge: .bottom) {
                        DeviceToolsPopoverView(store: store)
                            .environment(\.layoutDirection, store.layoutDirection)
                    }
                }

                if isFull {
                    if device.transport == .usb {
                        ToolbarIconButton(
                            symbol: "wifi",
                            help: store.tr("Switch to Wireless Wi-Fi Mode"),
                            isSpinning: store.isSwitchingToWiFi
                        ) {
                            Task {
                                do {
                                    _ = try await store.switchUSBToWiFi(sourceDevice: device, autoMirrorAfter: true)
                                } catch {
                                    store.showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                                }
                            }
                        }
                    } else if device.isMDNSWireless {
                        ToolbarIconButton(
                            symbol: "bolt.fill",
                            help: store.tr("Boost to High-Speed Direct Wi-Fi (6× faster than TLS)"),
                            isActive: true,
                            isSpinning: store.isSwitchingToWiFi
                        ) {
                            Task { await store.boostSlowWiFiToDirectTCP(device: device) }
                        }
                    }
                }

                if !(isCompact && store.isRecording) {
                    ToolbarIconButton(
                        symbol: store.isPhoneScreenOff ? "moon.fill" : "sun.max",
                        help: store.isPhoneScreenOff ? store.tr("Turn Phone Screen On (⌥⌘O)") : store.tr("Turn Phone Screen Off (⌥⌘O)"),
                        isActive: store.isPhoneScreenOff
                    ) {
                        store.togglePhoneScreenPower()
                    }
                }

                if isFull {
                    ToolbarIconButton(
                        symbol: store.settings.pinTopBar ? "menubar.dock.rectangle.badge.record" : "menubar.rectangle",
                        help: store.settings.pinTopBar ? store.tr("Unpin Top Bar (Auto-Hide) (⌥⌘P)") : store.tr("Pin Top Bar & FPS Always Visible (⌥⌘P)"),
                        isActive: store.settings.pinTopBar
                    ) {
                        store.settings.pinTopBar.toggle()
                        store.showToast(
                            store.settings.pinTopBar ? store.tr("Top bar & FPS pinned visible") : store.tr("Top bar set to auto-hide"),
                            symbol: store.settings.pinTopBar ? "menubar.rectangle" : "eye.slash"
                        )
                    }
                }

                ToolbarIconButton(
                    symbol: store.settings.alwaysOnTop ? "pin.fill" : "pin",
                    help: store.tr("Float Window Above Other Apps"),
                    isActive: store.settings.alwaysOnTop
                ) {
                    store.settings.alwaysOnTop.toggle()
                }

                if !isFull {
                    ToolbarIconButton(
                        symbol: "ellipsis",
                        help: store.tr("More Actions"),
                        isActive: isShowingTopOverflowPopover || (isCompact && (store.isShowingTransferPopover || store.isShowingToolsPopover)),
                        isSpinning: isCompact && (store.isTransferringFiles || store.isRunningOCR || store.isSwitchingToWiFi)
                    ) {
                        isShowingTopOverflowPopover.toggle()
                    }
                    .popover(isPresented: $isShowingTopOverflowPopover, arrowEdge: .bottom) {
                        topBarOverflowPopover(device: device, tier: tier)
                            .environment(\.layoutDirection, store.layoutDirection)
                    }
                    .background {
                        Color.clear
                            .popover(isPresented: Binding(
                                get: { isCompact && store.isShowingTransferPopover },
                                set: { if !$0 { store.isShowingTransferPopover = false } }
                            ), arrowEdge: .bottom) {
                                TransferPopoverView(store: store)
                                    .environment(\.layoutDirection, store.layoutDirection)
                            }
                    }
                    .overlay {
                        Color.clear
                            .allowsHitTesting(false)
                            .popover(isPresented: Binding(
                                get: { isCompact && store.isShowingToolsPopover },
                                set: { if !$0 { store.isShowingToolsPopover = false } }
                            ), arrowEdge: .bottom) {
                                DeviceToolsPopoverView(store: store)
                                    .environment(\.layoutDirection, store.layoutDirection)
                            }
                    }
                }

                ToolbarIconButton(
                    symbol: "slider.horizontal.3",
                    help: store.tr("Stream, Audio & Frame Settings")
                ) {
                    store.isShowingSettingsPopover.toggle()
                }
                .popover(isPresented: $store.isShowingSettingsPopover, arrowEdge: .bottom) {
                    SettingsPopoverView(store: store)
                        .environment(\.layoutDirection, store.layoutDirection)
                }
            }
            .layoutPriority(2)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, isCompact ? 7 : 10)
        .padding(.vertical, 6)
        .frame(width: availableWidth)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color.black.opacity(0.45))
                WindowDragHandle().clipShape(Capsule())
            }
        }
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
    }

    private func topBarOverflowPopover(device: AndroidDevice, tier: MirrorTopBarLayoutTier) -> some View {
        let isCompact = (tier == .compact)
        return VStack(alignment: .leading, spacing: 4) {
            if isCompact && store.settings.audioMode.forwardsToMac {
                overflowActionRow(
                    title: store.isAudioMuted ? store.tr("Unmute MacBook Audio") : store.tr("Mute MacBook Audio"),
                    symbol: store.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                ) {
                    isShowingTopOverflowPopover = false
                    store.toggleAudioMute()
                }
            }

            if !isCompact || !store.isRecording {
                overflowActionRow(
                    title: store.isRecording ? store.tr("Stop Recording MP4") : store.tr("Record Screen to MP4"),
                    symbol: store.isRecording ? "stop.circle.fill" : "record.circle",
                    isDestructive: store.isRecording
                ) {
                    isShowingTopOverflowPopover = false
                    Task { await store.toggleRecording() }
                }
            }

            if isCompact && store.isRecording {
                overflowActionRow(
                    title: store.isPhoneScreenOff ? store.tr("Turn Phone Screen On") : store.tr("Turn Phone Screen Off"),
                    symbol: store.isPhoneScreenOff ? "sun.max" : "moon.fill"
                ) {
                    isShowingTopOverflowPopover = false
                    store.togglePhoneScreenPower()
                }
            }

            if isCompact {
                overflowActionRow(
                    title: store.tr("Quick Transfer"),
                    symbol: "arrow.up.arrow.down.circle"
                ) {
                    isShowingTopOverflowPopover = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        store.isShowingTransferPopover = true
                    }
                }

                overflowActionRow(
                    title: store.tr("Device Tools"),
                    symbol: "wand.and.stars"
                ) {
                    isShowingTopOverflowPopover = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        store.isShowingToolsPopover = true
                    }
                }
            }

            if device.transport == .usb {
                overflowActionRow(
                    title: store.tr("Switch to Wireless Wi-Fi"),
                    symbol: "wifi"
                ) {
                    isShowingTopOverflowPopover = false
                    Task {
                        do {
                            _ = try await store.switchUSBToWiFi(sourceDevice: device, autoMirrorAfter: true)
                        } catch {
                            store.showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                        }
                    }
                }
            } else if device.isMDNSWireless {
                overflowActionRow(
                    title: store.tr("Boost to High-Speed Direct Wi-Fi (6× faster than TLS)"),
                    symbol: "bolt.fill"
                ) {
                    isShowingTopOverflowPopover = false
                    Task { await store.boostSlowWiFiToDirectTCP(device: device) }
                }
            }

            overflowActionRow(
                title: store.settings.pinTopBar ? store.tr("Unpin Top Bar (Auto-Hide)") : store.tr("Pin Top Bar & FPS Visible"),
                symbol: "menubar.rectangle"
            ) {
                isShowingTopOverflowPopover = false
                store.settings.pinTopBar.toggle()
                store.showToast(
                    store.settings.pinTopBar ? store.tr("Top bar & FPS pinned visible") : store.tr("Top bar set to auto-hide"),
                    symbol: store.settings.pinTopBar ? "menubar.rectangle" : "eye.slash"
                )
            }
        }
        .padding(8)
        .frame(width: 232)
        .preferredColorScheme(.dark)
    }

    private func overflowActionRow(
        title: String,
        symbol: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(isDestructive ? .red : .white.opacity(0.86))
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(isDestructive ? .red : .white.opacity(0.92))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func floatingBottomNavPill(availableWidth: CGFloat) -> some View {
        let isTight = availableWidth < 336
        let buttonWidth: CGFloat = isTight ? max(22, min(30, floor((availableWidth - 26) / 8.0))) : 34
        let spacing: CGFloat = isTight ? 1 : 3
        let hPad: CGFloat = isTight ? 6 : 10

        return HStack(spacing: spacing) {
            NavPillButton(symbol: "chevron.backward", help: store.tr("Back (Right-Click / Esc)"), buttonWidth: buttonWidth) {
                store.activeSession?.sendBackOrWake()
            }
            NavPillButton(symbol: "circle", help: store.tr("Home"), buttonWidth: buttonWidth) {
                store.activeSession?.sendHome()
            }
            NavPillButton(symbol: "square.on.square", help: store.tr("Recents"), buttonWidth: buttonWidth) {
                store.activeSession?.sendRecents()
            }

            Divider()
                .frame(height: 14)
                .overlay(Color.white.opacity(0.18))
                .padding(.horizontal, isTight ? 1.5 : 3)

            NavPillButton(symbol: "square.grid.2x2", help: store.tr("Quick App Launcher (⌘K)"), buttonWidth: buttonWidth) {
                store.isShowingAppLauncherPopover.toggle()
            }
            .popover(isPresented: $store.isShowingAppLauncherPopover, arrowEdge: .top) {
                AppLauncherPopoverView(store: store)
                    .environment(\.layoutDirection, store.layoutDirection)
            }

            NavPillButton(symbol: "text.viewfinder", help: store.tr("Copy Text / 2FA Code from Screen (⇧⌘T)"), buttonWidth: buttonWidth) {
                Task { await store.copyTextFromScreenOCR() }
            }

            NavPillButton(symbol: "camera", help: store.tr("Capture Lossless Screenshot (⇧⌘S)"), buttonWidth: buttonWidth) {
                Task { await store.takeScreenshot() }
            }

            NavPillButton(symbol: "rotate.right", help: store.tr("Rotate Display (⌘R)"), buttonWidth: buttonWidth) {
                store.activeSession?.sendRotate()
            }

            NavPillButton(symbol: "bell.badge", help: store.tr("Notifications (⌘N)"), buttonWidth: buttonWidth) {
                store.activeSession?.expandNotifications()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, hPad)
        .padding(.vertical, 5)
        .frame(maxWidth: availableWidth)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.48), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
    }

    // MARK: - Floating Obsidian Glass Card Shell (Idle / Connecting / Error)

    private func floatingHubShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.065, green: 0.072, blue: 0.092),
                            Color(red: 0.038, green: 0.042, blue: 0.056)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RadialGradient(
                        colors: [Color(red: 0.22, green: 0.42, blue: 0.75).opacity(0.22), .clear],
                        center: .top,
                        startRadius: 10,
                        endRadius: 320
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.52), radius: 20, y: 12)

            content()
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .padding(Self.floatingShadowMargin)
    }

    // MARK: - State 1: Idle Device Hub

    private var idleDeviceHub: some View {
        VStack(spacing: 0) {
            // Top bar with native traffic lights + drag area + quick tools
            HStack(spacing: 8) {
                TrafficLightCluster(
                    onClose: { hostWindow?.close() },
                    onMinimize: { hostWindow?.miniaturize(nil) },
                    onZoom: nil,
                    closeHelp: store.tr("Close Window (Menu Bar stays active)"),
                    minimizeHelp: store.tr("Minimize"),
                    zoomHelp: ""
                )

                WindowDragHandle()
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)

                HStack(spacing: 5) {
                    ToolbarIconButton(symbol: "wifi", help: store.tr("Wireless Wi-Fi Setup (⇧⌘W)")) {
                        store.isShowingWirelessSheet = true
                    }
                    ToolbarIconButton(symbol: "arrow.clockwise", help: store.tr("Refresh Devices (⇧⌘R)"), isSpinning: store.isScanning) {
                        Task { await store.refreshDevices(silent: false) }
                    }
                    ToolbarIconButton(symbol: "slider.horizontal.3", help: store.tr("Settings")) {
                        store.isShowingSettingsPopover.toggle()
                    }
                    .popover(isPresented: $store.isShowingSettingsPopover, arrowEdge: .bottom) {
                        SettingsPopoverView(store: store)
                            .environment(\.layoutDirection, store.layoutDirection)
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 18) {
                    // Glance Brand Hero Emblem
                    VStack(spacing: 11) {
                        GlanceLogoMark(size: 74, showSquircleBackdrop: true)

                        VStack(spacing: 3) {
                            Text("Glance")
                                .font(.system(size: 22, weight: .semibold, design: .rounded))
                                .tracking(-0.3)
                                .foregroundStyle(.white)
                            Text(store.tr("Your Android, natively on Mac"))
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.56))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(.top, 4)

                    if let toolError = store.toolError {
                        warningCard(title: store.tr("Missing Bundled Tools"), message: toolError)
                    }

                    // Detected Devices
                    if !store.devices.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            sectionHeader(store.tr("DETECTED DEVICES"), trailing: store.tr("{0} online", "\(store.devices.count)"))
                            ForEach(store.devices) { device in
                                detectedDeviceCard(device)
                            }
                        }
                    } else {
                        VStack(spacing: 9) {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small).scaleEffect(0.8)
                                Text(store.tr("Waiting for Android device…"))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.88))
                            }
                            Text(store.tr("Plug in any Android phone via USB-C or connect over Wi-Fi below."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.52))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .padding(.horizontal, 14)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                    }

                    // Saved Wireless Devices
                    if !store.savedWiFiDevices.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionHeader(store.tr("SAVED WI-FI DEVICES"))
                            ForEach(store.savedWiFiDevices) { saved in
                                savedWiFiCard(saved)
                            }
                        }
                    }

                    // Nearby mDNS Wireless Debugging (hide if same LAN IP is already connected directly)
                    let activeHosts = Set(store.devices.map { $0.serial.split(separator: ":").first.map(String.init) ?? "" })
                    let connectMDNS = store.mdnsServices.filter { $0.kind == .connect && !activeHosts.contains($0.host) }
                    if !connectMDNS.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionHeader(store.tr("NEARBY WIRELESS DEBUGGING"))
                            ForEach(connectMDNS) { svc in
                                mdnsConnectCard(svc)
                            }
                        }
                    }

                    // Wireless Setup CTA
                    Button {
                        store.isShowingWirelessSheet = true
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "wifi")
                                .font(.system(size: 13, weight: .semibold))
                            Text(store.tr("Connect or Pair Over Wi-Fi"))
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .opacity(0.6)
                                .flipsForRightToLeftLayoutDirection(true)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.14, green: 0.34, blue: 0.68).opacity(0.55), Color(red: 0.10, green: 0.24, blue: 0.50).opacity(0.45)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(Color(red: 0.45, green: 0.72, blue: 1.0).opacity(0.32), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    // Collapsible First-Time Setup Guide
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                showSetupGuide.toggle()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white.opacity(0.62))
                                Text(store.tr("First time? Enable debugging on your Android phone"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.75))
                                Spacer()
                                Image(systemName: showSetupGuide ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.45))
                            }
                            .padding(11)
                        }
                        .buttonStyle(.plain)

                        if showSetupGuide {
                            VStack(alignment: .leading, spacing: 9) {
                                Divider().overlay(Color.white.opacity(0.08))
                                setupStep(number: "1", title: store.tr("Unlock Developer Options"), detail: store.tr("Settings → About phone → tap Build number (or OS version) 7 times."))
                                setupStep(number: "2", title: store.tr("Enable USB / Wireless Debugging"), detail: store.tr("Settings → Developer options → turn on USB debugging or Wireless debugging."))
                                setupStep(number: "3", title: store.tr("Trust this Mac"), detail: store.tr("Tap 'Allow' and check 'Always allow from this computer' on your phone."))
                            }
                            .padding(.horizontal, 11)
                            .padding(.bottom, 11)
                        }
                    }
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        }
    }

    private func detectedDeviceCard(_ device: AndroidDevice) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(device.state.isReady ? Color(red: 0.16, green: 0.45, blue: 0.92).opacity(0.24) : Color.orange.opacity(0.18))
                        .frame(width: 36, height: 36)
                    Image(systemName: device.transport == .usb ? "iphone.gen3" : "iphone.gen3.radiowaves.left.and.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(device.state.isReady ? Color(red: 0.45, green: 0.78, blue: 1.0) : .orange)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(device.displayName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        transportPill(device)
                    }
                    Text(device.state.isReady ? device.serial : store.tr(device.state.statusText))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(device.state.isReady ? .white.opacity(0.48) : .orange.opacity(0.92))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }

            if device.state.isReady {
                HStack(spacing: 8) {
                    Button {
                        Task { await store.connect(to: device) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill").font(.system(size: 10))
                            Text(store.tr("Mirror Now")).font(.system(size: 12.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(.white)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.22, green: 0.54, blue: 1.0), Color(red: 0.13, green: 0.40, blue: 0.90)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)

                    if device.transport == .usb {
                        Button {
                            Task {
                                do {
                                    _ = try await store.switchUSBToWiFi(sourceDevice: device, autoMirrorAfter: true)
                                } catch {
                                    store.showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if store.isSwitchingToWiFi {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "wifi").font(.system(size: 11, weight: .semibold))
                                }
                                Text(store.tr("Go Wi-Fi")).font(.system(size: 12, weight: .medium))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .foregroundStyle(.white.opacity(0.92))
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isSwitchingToWiFi)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func savedWiFiCard(_ saved: SavedWiFiDevice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.45, green: 0.78, blue: 1.0))
                .frame(width: 26, height: 26)
                .background(Color(red: 0.18, green: 0.44, blue: 0.85).opacity(0.22), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(saved.displayName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(saved.address)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()

            Button(store.tr("Connect")) {
                Task { await store.connectSavedWiFi(saved) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.white.opacity(0.12), in: Capsule())

            Button {
                store.removeSavedWiFi(saved)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func mdnsConnectCard(_ svc: MDNSADBService) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 12.5))
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 1) {
                Text(store.tr("Android Wireless Debugging"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                Text(svc.address)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            Button(store.tr("Mirror")) {
                Task {
                    do {
                        try await store.connectWirelessAddress(svc.address, displayName: store.tr("Android Device"), startMirroring: true)
                    } catch {
                        store.showToast(error.localizedDescription, symbol: "exclamationmark.triangle.fill")
                    }
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.green.opacity(0.28), in: Capsule())
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.green.opacity(0.22), lineWidth: 1))
    }

    // MARK: - State 2: Connecting Stage

    private func connectingStage(deviceName: String, step: String) -> some View {
        VStack(spacing: 20) {
            HStack {
                TrafficLightCluster(
                    onClose: { store.disconnect() },
                    onMinimize: { hostWindow?.miniaturize(nil) },
                    onZoom: nil,
                    closeHelp: store.tr("Cancel Connection"),
                    minimizeHelp: store.tr("Minimize"),
                    zoomHelp: ""
                )
                WindowDragHandle().frame(maxWidth: .infinity).frame(height: 24)
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 16)
            .padding(.top, 14)

            Spacer()

            ZStack {
                GlanceLogoMark(size: 92, showSquircleBackdrop: true, accentPulse: true)
                    .opacity(0.35)
                ProgressView().controlSize(.regular).tint(.white)
            }

            VStack(spacing: 6) {
                Text(deviceName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Text(step)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.62))
            }

            Button(store.tr("Cancel")) { store.disconnect() }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.10), in: Capsule())

            Spacer()
        }
    }

    // MARK: - State 4: Error Recovery Stage

    private func errorStage(message: String) -> some View {
        VStack(spacing: 18) {
            HStack {
                TrafficLightCluster(
                    onClose: { store.dismissError() },
                    onMinimize: { hostWindow?.miniaturize(nil) },
                    onZoom: nil,
                    closeHelp: store.tr("Back to Devices"),
                    minimizeHelp: store.tr("Minimize"),
                    zoomHelp: ""
                )
                WindowDragHandle().frame(maxWidth: .infinity).frame(height: 24)
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 16)
            .padding(.top, 14)

            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 32))
                .foregroundStyle(.orange)
            VStack(spacing: 6) {
                Text(store.tr("Connection Interrupted"))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.66))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 22)
            }
            HStack(spacing: 10) {
                Button(store.tr("Back to Devices")) {
                    store.dismissError()
                    Task { await store.refreshDevices(silent: false) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(red: 0.20, green: 0.50, blue: 0.96), in: Capsule())

                Button(store.tr("Wi-Fi Setup")) {
                    store.dismissError()
                    store.isShowingWirelessSheet = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.10), in: Capsule())
            }
            Spacer()
        }
    }

    // MARK: - Small UI Helpers

    private func sectionHeader(_ title: String, trailing: String? = nil) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(store.settings.language.isRTL ? 0 : 0.9)
                .foregroundStyle(.white.opacity(0.44))
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.green.opacity(0.82))
            }
        }
        .padding(.horizontal, 2)
    }

    private func transportPill(_ device: AndroidDevice) -> some View {
        HStack(spacing: 3) {
            Image(systemName: device.transport.symbolName)
                .font(.system(size: 8.5, weight: .semibold))
            Text(store.localizedTransportDetail(for: device))
                .font(.system(size: 9.5, weight: .semibold))
        }
        .foregroundStyle(device.transport == .wifi ? Color(red: 0.50, green: 0.88, blue: 0.68) : Color(red: 0.58, green: 0.80, blue: 1.0))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background((device.transport == .wifi ? Color.green : Color.blue).opacity(0.16), in: Capsule())
    }

    private func setupStep(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(number)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.55, green: 0.82, blue: 1.0))
                .frame(width: 19, height: 19)
                .background(Color(red: 0.20, green: 0.46, blue: 0.90).opacity(0.25), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                Text(detail).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func warningCard(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
            Text(message).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.32), lineWidth: 1))
    }

    private func topStatusTooltip(device: AndroidDevice) -> String {
        let m = store.metrics
        let res = m.width > 0 ? "\(m.width)×\(m.height)" : "\(store.videoWidth)×\(store.videoHeight)"
        let mbps = String(format: "%.1f Mbps", m.bitrateMbps)
        let dec = String(format: "%.1f ms", m.decodeMs)
        return "\(device.displayName) · \(store.localizedTransportDetail(for: device)) · \(res) · \(mbps) · \(store.tr("Decode {0} · Drag to move", dec))"
    }

    private static func formatDuration(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "REC %d:%02d", mins, secs)
    }

    private static func formatCompactDuration(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Native-Style Floating Traffic Light Dots

struct TrafficLightCluster: View {
    let onClose: () -> Void
    let onMinimize: () -> Void
    let onZoom: (() -> Void)?
    let closeHelp: String
    var minimizeHelp: String = "Minimize"
    let zoomHelp: String

    @ViewState private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            dot(color: Color(red: 1.0, green: 0.37, blue: 0.34), symbol: "xmark", help: closeHelp, action: onClose)
            dot(color: Color(red: 1.0, green: 0.74, blue: 0.18), symbol: "minus", help: minimizeHelp, action: onMinimize)
            if let onZoom {
                dot(color: Color(red: 0.16, green: 0.78, blue: 0.25), symbol: "plus", help: zoomHelp, action: onZoom)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onHover { isHovering = $0 }
    }

    private func dot(color: Color, symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 11.5, height: 11.5)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.22), lineWidth: 0.5))
                if isHovering {
                    Image(systemName: symbol)
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.65))
                }
            }
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Draggable Window Region Helper

struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DraggableRegionNSView { DraggableRegionNSView() }
    func updateNSView(_ nsView: DraggableRegionNSView, context: Context) {}
}

final class DraggableRegionNSView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        // Subtle 0.8% alpha guarantees macOS WindowServer hit-tests clicks inside transparent
        // frameless windows instead of clicking through to apps behind the floating phone!
        layer?.backgroundColor = NSColor(white: 0.5, alpha: 0.008).cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var mouseDownCanMoveWindow: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

// MARK: - Reusable Glass Controls

struct ToolbarIconButton: View {
    let symbol: String
    let help: String
    var isActive: Bool = false
    var isDestructive: Bool = false
    var isSpinning: Bool = false
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if isSpinning {
                    ProgressView().controlSize(.mini).scaleEffect(0.72)
                } else {
                    Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
                }
            }
            .foregroundStyle(foreground)
            .frame(width: 22, height: 22)
            .background(background, in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(isHovered ? 0.24 : 0.08), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }

    private var foreground: Color {
        if isDestructive && isHovered { return .red }
        if isActive { return Color(red: 0.45, green: 0.80, blue: 1.0) }
        return .white.opacity(isHovered ? 1.0 : 0.80)
    }

    private var background: Color {
        if isDestructive && isHovered { return Color.red.opacity(0.22) }
        if isActive { return Color(red: 0.20, green: 0.50, blue: 0.96).opacity(0.32) }
        return Color.white.opacity(isHovered ? 0.16 : 0.07)
    }
}

struct NavPillButton: View {
    let symbol: String
    let help: String
    var buttonWidth: CGFloat = 34
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: buttonWidth < 28 ? 11 : 12, weight: .medium))
                .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.78))
                .frame(width: buttonWidth, height: 26)
                .background(isHovered ? Color.white.opacity(0.16) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Borderless Floating NSWindow Configurator (True Transparent Phone Silhouette + Large Scale)

struct WindowBridgeView: NSViewRepresentable {
    let store: MirrorStore
    let onWindowResolved: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                configure(window: window)
                onWindowResolved(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                Self.applyAlwaysOnTop(store.shouldFloatWindow, to: window)
                onWindowResolved(window)
            }
        }
    }

    private func configure(window: NSWindow) {
        // Pure transparent borderless-appearance floating window — NO dark studio box!
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = true
        window.isMovableByWindowBackground = true
        Self.applyAlwaysOnTop(store.shouldFloatWindow, to: window)

        // Hide system titlebar buttons so our hover-reveal floating pill owns all window controls cleanly
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        store.onAlwaysOnTopChanged = { [weak window] floating in
            guard let window else { return }
            Self.applyAlwaysOnTop(floating, to: window)
        }

        store.onWindowLayoutChanged = { [weak window, weak store] in
            guard let window, let store else { return }
            Self.applyOptimalFrame(to: window, store: store, animated: true)
        }

        Self.applyOptimalFrame(to: window, store: store, animated: false)
    }

    @MainActor
    private static func applyAlwaysOnTop(_ floating: Bool, to window: NSWindow) {
        let targetLevel: NSWindow.Level = floating ? .floating : .normal
        if window.level != targetLevel {
            window.level = targetLevel
        }
        let targetBehavior: NSWindow.CollectionBehavior = floating
            ? [.fullScreenNone, .fullScreenAuxiliary, .canJoinAllSpaces]
            : [.fullScreenNone]
        if window.collectionBehavior != targetBehavior {
            window.collectionBehavior = targetBehavior
        }
    }

    @MainActor
    private static func applyOptimalFrame(to window: NSWindow, store: MirrorStore, animated: Bool) {
        let screen = window.screen ?? NSScreen.main
        let fullFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = screen?.visibleFrame ?? fullFrame
        let preset = store.settings.windowScale

        // Compute top menu bar height so 3XL never collides with the macOS Menu Bar
        let menuBarHeight = max(24, fullFrame.maxY - visible.maxY)
        let fullUsableFrame = NSRect(
            x: fullFrame.minX,
            y: fullFrame.minY + 4,
            width: fullFrame.width,
            height: fullFrame.height - menuBarHeight - 8
        )
        let boundsFrame = (store.connectionState.isMirroring && preset.usesFullDisplayHeight) ? fullUsableFrame : visible

        let padW: CGFloat = preset.isEdgeToEdge ? 20 : (MirrorWindowView.floatingShadowMargin * 2)
        let padH: CGFloat
        if preset.isEdgeToEdge {
            padH = MirrorWindowView.topDragZoneHeight + MirrorWindowView.topChromeStripHeight + 6
        } else {
            padH = MirrorWindowView.topDragZoneHeight + MirrorWindowView.topChromeStripHeight + MirrorWindowView.bottomChromeStripHeight + 8
        }

        let targetSize: NSSize
        if store.connectionState.isMirroring {
            let aspect = max(0.35, min(2.8, store.videoAspectRatio))

            if store.isLandscape {
                let widthFactor: CGFloat = preset.usesFullDisplayHeight ? 0.98 : (preset.isEdgeToEdge ? 0.94 : min(0.88, CGFloat(preset.rawValue)))
                let heightFactor: CGFloat = preset.usesFullDisplayHeight ? 0.98 : (preset.isEdgeToEdge ? 0.96 : min(0.88, CGFloat(preset.rawValue)))
                let maxW = boundsFrame.width * widthFactor
                let maxH = boundsFrame.height * heightFactor
                let phoneW = min(maxW - padW, (maxH - padH) * aspect)
                let phoneH = phoneW / aspect
                targetSize = NSSize(width: round(phoneW + padW), height: round(phoneH + padH))
            } else {
                // Noticeable progression across S (60%) -> M (72%) -> L (82%) -> XL (91%)
                // -> 2XL (99% visible height, 0 wasted strips!) -> 3XL (99% full physical display height!)
                let targetPhoneH: CGFloat
                if preset.usesFullDisplayHeight {
                    targetPhoneH = max(560, boundsFrame.height - padH)
                } else if preset.isEdgeToEdge {
                    targetPhoneH = max(560, (visible.height * 0.99) - padH)
                } else {
                    targetPhoneH = max(460, min(visible.height - padH - 8, visible.height * CGFloat(preset.rawValue) - padH))
                }
                let phoneW = min(boundsFrame.width - padW - 12, targetPhoneH * aspect)
                let finalPhoneH = phoneW / aspect
                targetSize = NSSize(width: round(phoneW + padW), height: round(finalPhoneH + padH))
            }

            window.minSize = NSSize(width: min(230, targetSize.width), height: min(380, targetSize.height))
            window.contentAspectRatio = targetSize
        } else {
            window.resizeIncrements = NSSize(width: 1, height: 1)
            let h = min(740, visible.height * 0.82)
            targetSize = NSSize(width: 420, height: round(h))
            window.minSize = NSSize(width: 380, height: 560)
        }

        Self.applyAlwaysOnTop(store.shouldFloatWindow, to: window)

        // Preserve horizontal center and clamp smoothly inside the target bounds frame
        let old = window.frame
        var newX = old.midX - targetSize.width / 2
        var newY = old.midY - targetSize.height / 2
        newX = max(boundsFrame.minX + 4, min(boundsFrame.maxX - targetSize.width - 4, newX))
        newY = max(boundsFrame.minY, min(boundsFrame.maxY - targetSize.height, newY))

        let newFrame = NSRect(origin: NSPoint(x: round(newX), y: round(newY)), size: targetSize)
        window.setFrame(newFrame, display: true, animate: animated)
    }
}
