import SwiftUI
import AppKit
import GlanceCore

/// Clean native About sheet for Glance displaying version, architecture, open-source license,
/// and attributions for bundled open-source tools (scrcpy & Android SDK Platform Tools).
struct AboutGlanceView: View {
    let store: MirrorStore
    @Environment(\.dismiss) private var dismiss

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private var buildNumber: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    private var architectureLabel: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        return "Intel (x86_64)"
        #else
        return "macOS"
        #endif
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, -10)

            GlanceLogoMark(size: 76, showSquircleBackdrop: true)

            VStack(spacing: 4) {
                Text("Glance")
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(store.tr("Version {0} ({1}) · {2}", appVersion, buildNumber, architectureLabel))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
                Text(store.tr("Your Android, natively on Mac."))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.76))
                    .padding(.top, 2)
            }

            HStack(spacing: 6) {
                capabilityPill("120 Hz Metal NV12")
                capabilityPill(store.tr("Opus Audio"))
                capabilityPill(store.tr("Offline OCR"))
            }

            Divider().overlay(Color.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 7) {
                Text(store.tr("OPEN SOURCE & CREDITS"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.42))

                creditRow(
                    title: "Glance",
                    detail: store.tr("Released under the MIT License")
                )
                creditRow(
                    title: "scrcpy-server v5.1 (Genymobile)",
                    detail: store.tr("Apache License 2.0 · High-speed Android capture & control protocol")
                )
                creditRow(
                    title: "Android SDK Platform Tools (adb)",
                    detail: store.tr("Apache License 2.0 · Google LLC")
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))

            HStack(spacing: 8) {
                Button(store.tr("Close")) {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.12), in: Capsule())
            }
        }
        .padding(20)
        .frame(width: 370)
        .background(Color(red: 0.055, green: 0.062, blue: 0.082))
        .environment(\.layoutDirection, store.layoutDirection)
        .preferredColorScheme(.dark)
    }

    private func capabilityPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color(red: 0.56, green: 0.84, blue: 1.0))
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color(red: 0.16, green: 0.42, blue: 0.88).opacity(0.22), in: Capsule())
    }

    private func creditRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.90))
            Text(detail)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.54))
        }
    }
}
