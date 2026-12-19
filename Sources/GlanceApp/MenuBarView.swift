import SwiftUI
import AppKit
import GlanceCore

struct MenuBarView: View {
    @Bindable var store: MirrorStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Status Header
            HStack(spacing: 9) {
                GlanceLogoMark(size: 28, showSquircleBackdrop: true, accentPulse: store.connectionState.isMirroring)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("Glance")
                            .font(.system(size: 13, weight: .semibold))
                        if store.connectionState.isMirroring {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6, height: 6)
                        }
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    bringMirrorWindowToFront()
                } label: {
                    Text("Open")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            if let active = store.activeDevice {
                // Live mirroring quick controls
                VStack(spacing: 4) {
                    if store.settings.audioMode.forwardsToMac {
                        MenuActionRow(
                            title: store.isAudioMuted ? "Unmute MacBook Audio" : "Mute MacBook Audio",
                            symbol: store.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                        ) {
                            store.toggleAudioMute()
                        }
                    }

                    MenuActionRow(
                        title: store.isRecording ? "Stop Recording MP4" : "Record Screen to MP4",
                        symbol: store.isRecording ? "stop.circle.fill" : "record.circle",
                        isDestructive: store.isRecording
                    ) {
                        Task { await store.toggleRecording() }
                    }

                    MenuActionRow(title: "Copy Screen Text / 2FA (Live OCR)", symbol: "text.viewfinder") {
                        Task { await store.copyTextFromScreenOCR() }
                    }

                    MenuActionRow(title: "Send Files / APK to Device…", symbol: "square.and.arrow.up") {
                        bringMirrorWindowToFront()
                        store.presentFilePickerAndSend()
                    }

                    MenuActionRow(title: "Grab Latest Camera Photo", symbol: "photo.on.rectangle.angled") {
                        Task { await store.pullLatestFromPhone(.latestCameraPhoto) }
                    }

                    MenuActionRow(
                        title: store.isPhoneScreenOff ? "Turn Phone Screen On" : "Turn Phone Screen Off",
                        symbol: store.isPhoneScreenOff ? "sun.max" : "moon.fill"
                    ) {
                        store.togglePhoneScreenPower()
                    }

                    if active.transport == .usb {
                        MenuActionRow(title: "Switch to Wireless Wi-Fi", symbol: "wifi") {
                            bringMirrorWindowToFront()
                            Task { _ = try? await store.switchUSBToWiFi(sourceDevice: active, autoMirrorAfter: true) }
                        }
                    }

                    MenuActionRow(title: "Capture Screenshot", symbol: "camera") {
                        Task { await store.takeScreenshot() }
                    }

                    MenuActionRow(
                        title: store.settings.pinTopBar ? "Unpin Top Bar (Auto-Hide)" : "Pin Top Bar & FPS Visible",
                        symbol: "menubar.rectangle"
                    ) {
                        store.settings.pinTopBar.toggle()
                    }

                    MenuActionRow(
                        title: store.settings.alwaysOnTop ? "Unpin from Top" : "Pin Window on Top",
                        symbol: store.settings.alwaysOnTop ? "pin.slash" : "pin"
                    ) {
                        store.settings.alwaysOnTop.toggle()
                    }

                    MenuActionRow(title: "Disconnect", symbol: "xmark.circle", isDestructive: true) {
                        store.disconnect()
                    }
                }
            } else {
                // Quick-connect list for detected & saved devices
                if !store.devices.isEmpty {
                    Text("Detected Devices")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(store.devices) { device in
                        MenuActionRow(
                            title: "\(device.displayName) (\(device.transport.label))",
                            symbol: device.transport.symbolName
                        ) {
                            bringMirrorWindowToFront()
                            Task { await store.connect(to: device) }
                        }
                        .disabled(!device.state.isReady)
                    }
                }

                if !store.savedWiFiDevices.isEmpty {
                    Text("Saved Wi-Fi")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)

                    ForEach(store.savedWiFiDevices) { saved in
                        MenuActionRow(title: "\(saved.displayName) · \(saved.host)", symbol: "wifi") {
                            bringMirrorWindowToFront()
                            Task { await store.connectSavedWiFi(saved) }
                        }
                    }
                }

                if store.devices.isEmpty && store.savedWiFiDevices.isEmpty {
                    Text("Plug in any Android device via USB-C or pair over Wi-Fi.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                }

                Divider()

                MenuActionRow(title: "Wireless Wi-Fi Setup…", symbol: "dot.radiowaves.left.and.right") {
                    bringMirrorWindowToFront()
                    store.isShowingWirelessSheet = true
                }

                MenuActionRow(title: "Refresh Devices", symbol: "arrow.clockwise") {
                    Task { await store.refreshDevices(silent: false) }
                }
            }

            Divider()

            MenuActionRow(title: "About Glance…", symbol: "info.circle") {
                bringMirrorWindowToFront()
                store.isShowingAboutSheet = true
            }

            MenuActionRow(title: "Quit Glance", symbol: "power") {
                store.disconnect()
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(12)
        .frame(width: 264)
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .mirroring: return .green
        case .connecting: return .blue
        case .error: return .orange
        case .idle: return store.devices.isEmpty ? .secondary : .blue
        }
    }

    private var statusSubtitle: String {
        switch store.connectionState {
        case .mirroring(let dev, _, _):
            let fpsText = store.metrics.fps >= 1 ? " · \(Int(round(store.metrics.fps))) fps" : ""
            return "\(dev.displayName) (\(dev.transport.label))\(fpsText)"
        case .connecting(let name, _):
            return "Connecting to \(name)…"
        case .error:
            return "Disconnected"
        case .idle:
            return store.devices.isEmpty ? "No phone connected" : "\(store.devices.count) device ready"
        }
    }

    private func bringMirrorWindowToFront() {
        openWindow(id: GlanceApp.mainWindowID)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}

private struct MenuActionRow: View {
    let title: String
    let symbol: String
    var isDestructive: Bool = false
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(isDestructive ? .red : .primary)
                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isDestructive ? .red : .primary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(isHovered ? Color.primary.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
