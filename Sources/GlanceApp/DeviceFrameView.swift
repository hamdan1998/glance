import SwiftUI
import UniformTypeIdentifiers
import GlanceCore

/// Renders the live mirrored Android screen — Frameless by default for a clean edge-to-edge
/// look on any phone, foldable, or tablet, with optional metallic frame finishes and direct
/// Finder drag-and-drop file/APK transfer.
// Clean frameless & optional brushed metallic bezel geometry (concentric radii)
struct DeviceFrameView: View {
    let store: MirrorStore
    @ViewState private var isDropTargeted = false

    private var finish: TitaniumFinish { store.settings.titaniumFinish }
    private var isFrameless: Bool { finish == .frameless }
    private var isLandscape: Bool { store.isLandscape }

    private let outerRadius: CGFloat = 28
    private let titaniumRim: CGFloat = 2.5
    private let glassLip: CGFloat = 2.5
    private var totalBezel: CGFloat { isFrameless ? 0 : (titaniumRim + glassLip) }
    private var screenRadius: CGFloat { isFrameless ? 22 : (outerRadius - totalBezel) }

    var body: some View {
        ZStack {
            if isFrameless {
                ZStack {
                    // Static backing silhouette casts the drop shadow so CoreAnimation never blurs live video frames
                    RoundedRectangle(cornerRadius: screenRadius, style: .continuous)
                        .fill(Color.black)
                        .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                        .shadow(color: .black.opacity(0.28), radius: 4, y: 2)

                    screenContent
                        .clipShape(RoundedRectangle(cornerRadius: screenRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: screenRadius, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                        )
                }
            } else {
                ZStack {
                    // Ultra-sleek CNC titanium side buttons (Volume Up / Down + Power)
                    hardwareButtonsOverlay

                    // Brushed Titanium Outer Frame
                    RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: finish.outerColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.48),
                                            Color.white.opacity(0.10),
                                            Color.black.opacity(0.45),
                                            Color.white.opacity(0.26)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.0
                                )
                        )
                        .shadow(color: .black.opacity(0.50), radius: 18, y: 10)
                        .shadow(color: .black.opacity(0.32), radius: 4, y: 2)

                    // Precision Obsidian Glass Lip
                    RoundedRectangle(cornerRadius: outerRadius - titaniumRim, style: .continuous)
                        .fill(Color.black)
                        .padding(titaniumRim)

                    // Edge-to-Edge Hardware-Decoded AMOLED Display
                    screenContent
                        .clipShape(RoundedRectangle(cornerRadius: screenRadius, style: .continuous))
                        .padding(totalBezel)
                }
            }
        }
        .aspectRatio(chassisAspectRatio, contentMode: .fit)
        .overlay(dropTargetOverlay)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: isLandscape)
        .animation(.easeInOut(duration: 0.2), value: finish)
        .animation(.easeOut(duration: 0.16), value: isDropTargeted)
    }

    @ViewBuilder
    private var dropTargetOverlay: some View {
        if isDropTargeted {
            ZStack {
                RoundedRectangle(cornerRadius: isFrameless ? screenRadius : outerRadius, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.22, blue: 0.48).opacity(0.62))
                RoundedRectangle(cornerRadius: isFrameless ? screenRadius : outerRadius, style: .continuous)
                    .strokeBorder(Color(red: 0.45, green: 0.80, blue: 1.0), lineWidth: 2.5)

                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color(red: 0.55, green: 0.86, blue: 1.0))
                    Text(store.tr("Drop to Send to {0}", store.activeDevice?.displayName ?? store.tr("Android Device")))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(store.tr("Photos index in Gallery · APKs install directly"))
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.78))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .environment(\.layoutDirection, store.layoutDirection)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        Task {
            var urls: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider) {
                    urls.append(url)
                }
            }
            if !urls.isEmpty {
                await store.sendFiles(urls)
            }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private var chassisAspectRatio: CGFloat {
        max(0.35, min(2.8, store.videoAspectRatio))
    }

    private var screenContent: some View {
        ZStack {
            PhoneDisplayRepresentable(store: store)

            if store.settings.showCameraCutout && !isFrameless {
                if isLandscape {
                    HStack {
                        cameraDot.padding(.leading, 8)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                } else {
                    VStack {
                        cameraDot.padding(.top, 7)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }

            if store.isPhoneScreenOff {
                VStack {
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "moon.fill")
                            .font(.system(size: 9, weight: .semibold))
                        Text(store.settings.wakeScreenOnPhysicalTouch ? store.tr("Phone Display Off · Touch phone to wake") : store.tr("Phone Display Off"))
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                    .environment(\.layoutDirection, store.layoutDirection)
                    .padding(.bottom, 14)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var cameraDot: some View {
        Circle()
            .fill(Color.black)
            .frame(width: 9, height: 9)
            .overlay(
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(red: 0.16, green: 0.25, blue: 0.42).opacity(0.65), .clear],
                            center: .topLeading,
                            startRadius: 0.5,
                            endRadius: 4
                        )
                    )
                    .frame(width: 4.5, height: 4.5)
            )
    }

    @ViewBuilder
    private var hardwareButtonsOverlay: some View {
        if !isLandscape {
            GeometryReader { geo in
                let h = geo.size.height
                VStack(spacing: 0) {
                    Spacer().frame(height: h * 0.20)

                    VStack(spacing: 1) {
                        HardwareSideButton(
                            color: finish.buttonColor,
                            helpText: store.tr("Volume Up"),
                            orientation: .vertical,
                            length: 36
                        ) {
                            store.activeSession?.sendVolumeUp()
                        }
                        HardwareSideButton(
                            color: finish.buttonColor,
                            helpText: store.tr("Volume Down"),
                            orientation: .vertical,
                            length: 36
                        ) {
                            store.activeSession?.sendVolumeDown()
                        }
                    }

                    Spacer().frame(height: 18)

                    HardwareSideButton(
                        color: finish.buttonColor,
                        helpText: store.tr("Side / Power Button"),
                        orientation: .vertical,
                        length: 42
                    ) {
                        store.activeSession?.sendPower()
                    }

                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .offset(x: 2.5)
            }
        } else {
            GeometryReader { geo in
                let w = geo.size.width
                HStack(spacing: 0) {
                    Spacer().frame(width: w * 0.21)

                    HStack(spacing: 1) {
                        HardwareSideButton(
                            color: finish.buttonColor,
                            helpText: store.tr("Volume Up"),
                            orientation: .horizontal,
                            length: 36
                        ) {
                            store.activeSession?.sendVolumeUp()
                        }
                        HardwareSideButton(
                            color: finish.buttonColor,
                            helpText: store.tr("Volume Down"),
                            orientation: .horizontal,
                            length: 36
                        ) {
                            store.activeSession?.sendVolumeDown()
                        }
                    }

                    Spacer().frame(width: 18)

                    HardwareSideButton(
                        color: finish.buttonColor,
                        helpText: store.tr("Side / Power Button"),
                        orientation: .horizontal,
                        length: 42
                    ) {
                        store.activeSession?.sendPower()
                    }

                    Spacer()
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .offset(y: -2.5)
            }
        }
    }
}

private struct HardwareSideButton: View {
    enum Orientation { case vertical, horizontal }

    let color: Color
    let helpText: String
    let orientation: Orientation
    let length: CGFloat
    let action: () -> Void

    @ViewState private var isHovered = false
    @ViewState private var isPressed = false

    var body: some View {
        Button(action: action) {
            Capsule(style: .continuous)
                .fill(isHovered ? color.opacity(1.0) : color.opacity(0.75))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(isHovered ? 0.50 : 0.14), lineWidth: 0.5)
                )
                .frame(
                    width: orientation == .vertical ? (isPressed ? 2.2 : 3.2) : length,
                    height: orientation == .vertical ? length : (isPressed ? 2.2 : 3.2)
                )
                .animation(.easeOut(duration: 0.10), value: isHovered)
                .animation(.easeOut(duration: 0.07), value: isPressed)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { isHovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }
}
