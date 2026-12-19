import SwiftUI

/// Modern minimal vector brand emblem for **Glance** — two offset luminous floating glass panes
/// symbolizing an Android screen projected weightlessly onto macOS.
struct GlanceLogoMark: View {
    var size: CGFloat = 68
    var showSquircleBackdrop: Bool = true
    var accentPulse: Bool = false

    var body: some View {
        ZStack {
            if showSquircleBackdrop {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.10, green: 0.13, blue: 0.21),
                                Color(red: 0.045, green: 0.06, blue: 0.10)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RadialGradient(
                            colors: [
                                Color(red: 0.26, green: 0.68, blue: 1.0).opacity(accentPulse ? 0.34 : 0.24),
                                .clear
                            ],
                            center: UnitPoint(x: 0.62, y: 0.38),
                            startRadius: 2,
                            endRadius: size * 0.56
                        )
                        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.white.opacity(0.05)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: max(0.8, size * 0.014)
                            )
                    )
                    .shadow(color: Color(red: 0.18, green: 0.52, blue: 0.98).opacity(0.26), radius: size * 0.22, y: size * 0.08)
            }

            let paneW = size * (showSquircleBackdrop ? 0.325 : 0.40)
            let paneH = size * (showSquircleBackdrop ? 0.555 : 0.68)
            let paneRadius = paneW * 0.215
            let shiftX = size * (showSquircleBackdrop ? 0.080 : 0.098)
            let shiftY = size * (showSquircleBackdrop ? 0.052 : 0.064)

            // Back Pane (Origin Android device)
            RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.21, green: 0.29, blue: 0.45).opacity(0.92),
                            Color(red: 0.08, green: 0.11, blue: 0.20).opacity(0.96)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: paneW, height: paneH)
                .overlay(
                    RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                        .strokeBorder(Color(red: 0.56, green: 0.78, blue: 1.0).opacity(0.30), lineWidth: max(0.75, size * 0.011))
                )
                .offset(x: -shiftX, y: shiftY)

            // Subtle luminous optical bridge glow
            Circle()
                .fill(Color(red: 0.38, green: 0.84, blue: 1.0).opacity(0.28))
                .frame(width: size * 0.40, height: size * 0.40)
                .blur(radius: size * 0.12)

            // Front Pane (Elevated Mirrored Glass)
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.48, green: 0.87, blue: 1.0),
                                Color(red: 0.17, green: 0.50, blue: 0.98),
                                Color(red: 0.12, green: 0.24, blue: 0.68),
                                Color(red: 0.07, green: 0.11, blue: 0.30)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Minimal bottom gesture indicator bar
                Capsule()
                    .fill(Color.white.opacity(0.80))
                    .frame(width: paneW * 0.34, height: max(1.2, size * 0.022))
                    .padding(.bottom, paneH * 0.085)
            }
            .frame(width: paneW, height: paneH)
            .overlay(
                RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.85),
                                Color(red: 0.62, green: 0.90, blue: 1.0).opacity(0.45),
                                Color(red: 0.30, green: 0.56, blue: 1.0).opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: max(0.8, size * 0.012)
                    )
            )
            .shadow(color: Color.black.opacity(0.55), radius: size * 0.08, x: -size * 0.03, y: size * 0.04)
            .offset(x: shiftX, y: -shiftY)
        }
        .frame(width: size, height: size)
    }
}
