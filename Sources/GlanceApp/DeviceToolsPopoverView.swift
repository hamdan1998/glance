import SwiftUI
import GlanceCore

struct DeviceToolsPopoverView: View {
    @Bindable var store: MirrorStore

    private var deviceName: String {
        store.activeDevice?.displayName ?? store.tr("Android Device")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(store.tr("Device Tools"), systemImage: "wand.and.stars")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(deviceName)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Smart Text & Screen Intelligence
            VStack(alignment: .leading, spacing: 6) {
                Text(store.tr("SCREEN & CLIPBOARD INTELLIGENCE"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                ToolActionRow(
                    title: store.tr("Copy Text from Screen (Live OCR)"),
                    subtitle: store.tr("Extracts visible text & 2FA codes offline (⇧⌘T)"),
                    symbol: "text.viewfinder",
                    accent: Color(red: 0.45, green: 0.82, blue: 1.0),
                    isBusy: store.isRunningOCR
                ) {
                    store.isShowingToolsPopover = false
                    Task { await store.copyTextFromScreenOCR() }
                }

                ToolActionRow(
                    title: store.tr("Type Mac Clipboard on Phone"),
                    subtitle: store.tr("Works in apps that block Paste (⌥⌘V)"),
                    symbol: "keyboard",
                    accent: Color(red: 0.65, green: 0.78, blue: 1.0)
                ) {
                    store.isShowingToolsPopover = false
                    store.typeMacClipboardToPhone()
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Quick Panels & Display Controls
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("QUICK CONTROLS"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack(spacing: 6) {
                    CompactToolChip(title: store.tr("Notifications"), symbol: "bell.badge") {
                        store.activeSession?.expandNotifications()
                    }
                    CompactToolChip(title: store.tr("Quick Settings"), symbol: "switch.2") {
                        store.activeSession?.expandQuickSettings()
                    }
                    CompactToolChip(title: store.tr("Collapse"), symbol: "chevron.up") {
                        store.activeSession?.collapsePanels()
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    Toggle(isOn: Binding(
                        get: { store.isPhoneDarkMode },
                        set: { enabled in Task { await store.setPhoneDarkMode(enabled) } }
                    )) {
                        Label(store.tr("Android Dark Mode"), systemImage: store.isPhoneDarkMode ? "moon.stars.fill" : "sun.max")
                            .font(.system(size: 11.5))
                    }

                    Toggle(isOn: Binding(
                        get: { store.isPhoneShowTouches },
                        set: { enabled in Task { await store.setPhoneShowTouches(enabled) } }
                    )) {
                        Label(store.tr("Show Touch Taps (Demos / Recording)"), systemImage: "hand.tap")
                            .font(.system(size: 11.5))
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Media & Hardware Keys (works even when the phone display is off!)
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("MEDIA & HARDWARE KEYS"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack(spacing: 6) {
                    CompactToolChip(title: store.tr("Prev"), symbol: "backward.fill") {
                        store.activeSession?.sendMediaPrevious()
                    }
                    CompactToolChip(title: store.tr("Play/Pause"), symbol: "playpause.fill") {
                        store.activeSession?.sendMediaPlayPause()
                    }
                    CompactToolChip(title: store.tr("Next"), symbol: "forward.fill") {
                        store.activeSession?.sendMediaNext()
                    }
                }

                HStack(spacing: 6) {
                    CompactToolChip(title: store.tr("Vol −"), symbol: "speaker.wave.1") {
                        store.activeSession?.sendVolumeDown()
                    }
                    CompactToolChip(title: store.tr("Vol +"), symbol: "speaker.wave.3") {
                        store.activeSession?.sendVolumeUp()
                    }
                    CompactToolChip(title: store.tr("Mute"), symbol: "speaker.slash") {
                        store.activeSession?.sendVolumeMute()
                    }
                    CompactToolChip(title: store.tr("Power"), symbol: "power") {
                        store.activeSession?.sendPower()
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 296)
        .environment(\.layoutDirection, store.layoutDirection)
        .preferredColorScheme(.dark)
        .onAppear {
            Task { await store.refreshPhoneQuickStates() }
        }
    }
}

private struct ToolActionRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let accent: Color
    var isBusy: Bool = false
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if isBusy {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }
                .frame(width: 28, height: 28)
                .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.54))
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isHovered ? Color.white.opacity(0.10) : Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct CompactToolChip: View {
    let title: String
    let symbol: String
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.82))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(isHovered ? Color.white.opacity(0.14) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.7))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
