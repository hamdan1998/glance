import SwiftUI
import GlanceCore

struct TransferPopoverView: View {
    @Bindable var store: MirrorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(store.tr("Quick Transfer"), systemImage: "arrow.up.arrow.down.circle.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                if store.isTransferringFiles {
                    ProgressView()
                        .controlSize(.mini)
                }
            }

            if let progress = store.transferStatusText {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini)
                    Text(progress)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 0.18, green: 0.45, blue: 0.90).opacity(0.22), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Divider().overlay(Color.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 6) {
                Text(store.tr("SEND TO {0}", (store.activeDevice?.displayName ?? store.tr("Android Device")).uppercased()))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                TransferActionButton(
                    title: store.tr("Send Files or Install APK…"),
                    subtitle: store.tr("Or drag & drop directly onto the phone"),
                    symbol: "square.and.arrow.up",
                    accent: Color(red: 0.42, green: 0.76, blue: 1.0)
                ) {
                    store.isShowingTransferPopover = false
                    store.presentFilePickerAndSend()
                }

                TransferActionButton(
                    title: store.tr("Open Clipboard Link on Phone"),
                    subtitle: store.tr("Launches copied URL directly on your phone"),
                    symbol: "link",
                    accent: Color(red: 0.62, green: 0.84, blue: 1.0)
                ) {
                    store.isShowingTransferPopover = false
                    Task { await store.openMacClipboardURLOnPhone() }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 6) {
                Text(store.tr("PULL FROM {0}", (store.activeDevice?.displayName ?? store.tr("Android Device")).uppercased()))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                TransferActionButton(
                    title: store.tr("Grab Latest Camera Photo / Video"),
                    subtitle: store.tr("Copies photo to clipboard & saves to Downloads"),
                    symbol: "photo.on.rectangle.angled",
                    accent: Color(red: 0.45, green: 0.88, blue: 0.68)
                ) {
                    store.isShowingTransferPopover = false
                    Task { await store.pullLatestFromPhone(.latestCameraPhoto) }
                }

                TransferActionButton(
                    title: store.tr("Grab Latest Phone Screenshot"),
                    subtitle: store.tr("Pulls newest phone screenshot to Mac"),
                    symbol: "camera.viewfinder",
                    accent: Color(red: 0.45, green: 0.88, blue: 0.68)
                ) {
                    store.isShowingTransferPopover = false
                    Task { await store.pullLatestFromPhone(.latestScreenshot) }
                }

                TransferActionButton(
                    title: store.tr("Grab Latest Download"),
                    subtitle: store.tr("Pulls newest file from phone's Download folder"),
                    symbol: "arrow.down.doc",
                    accent: Color(red: 0.45, green: 0.88, blue: 0.68)
                ) {
                    store.isShowingTransferPopover = false
                    Task { await store.pullLatestFromPhone(.latestDownload) }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            HStack(spacing: 8) {
                Button {
                    store.isShowingTransferPopover = false
                    store.openTransfersFolder()
                } label: {
                    Label(store.tr("Transfers"), systemImage: "folder")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    store.isShowingTransferPopover = false
                    store.openRecordingsFolder()
                } label: {
                    Label(store.tr("Recordings"), systemImage: "film")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 288)
        .environment(\.layoutDirection, store.layoutDirection)
        .preferredColorScheme(.dark)
    }
}

private struct TransferActionButton: View {
    let title: String
    let subtitle: String
    let symbol: String
    let accent: Color
    let action: () -> Void

    @ViewState private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 28, height: 28)
                    .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.52))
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
