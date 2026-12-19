import SwiftUI
import GlanceCore

struct WirelessSetupSheet: View {
    @Bindable var store: MirrorStore
    @Environment(\.dismiss) private var dismiss

    enum SetupTab: String, CaseIterable, Identifiable {
        case usbHandoff = "USB → Wi-Fi"
        case cableFree = "Cable-Free Pairing"
        var id: String { rawValue }
    }

    @ViewState private var selectedTab: SetupTab = .usbHandoff
    @ViewState private var pairingAddress: String = ""
    @ViewState private var pairingCode: String = ""
    @ViewState private var connectAddress: String = ""
    @ViewState private var isWorking: Bool = false
    @ViewState private var statusMessage: String?
    @ViewState private var isError: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "wifi")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.45, green: 0.78, blue: 1.0))
                    Text(store.tr("Wireless Wi-Fi Mirroring"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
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
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Picker("", selection: $selectedTab) {
                ForEach(SetupTab.allCases) { tab in
                    Text(store.tr(tab.rawValue)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 18)
            .padding(.bottom, 14)

            Divider().overlay(Color.white.opacity(0.08))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if selectedTab == .usbHandoff {
                        usbHandoffContent
                    } else {
                        cableFreeContent
                    }

                    if let statusMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(isError ? .orange : .green)
                                .font(.system(size: 12))
                            Text(statusMessage)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.88))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((isError ? Color.orange : Color.green).opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(18)
            }
        }
        .frame(width: 430, height: 470)
        .background(Color(red: 0.06, green: 0.065, blue: 0.08))
        .environment(\.layoutDirection, store.layoutDirection)
        .preferredColorScheme(.dark)
        .onAppear {
            if store.readyUSBDevice == nil {
                selectedTab = .cableFree
            }
            prefillFromMDNS()
            Task { await store.refreshDevices(silent: true) }
        }
    }

    // MARK: - Tab 1: 1-Click USB → Wi-Fi Handoff

    private var usbHandoffContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.tr("The fastest way to go wireless. Plug in your Android device once via USB-C on the same Wi-Fi network — Glance enables wireless mode, saves your device's IP, and lets you unplug the cable."))
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)

            if let usb = store.readyUSBDevice {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "cable.connector")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.green)
                            .frame(width: 34, height: 34)
                            .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(usb.displayName)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(store.tr("USB-C connected ({0})", usb.serial))
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        Spacer()
                    }

                    Button {
                        activateWiFiFromUSB(usb)
                    } label: {
                        HStack(spacing: 7) {
                            if isWorking {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "wifi")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(isWorking ? store.tr("Enabling Wireless Mode…") : store.tr("Enable Wireless & Mirror Now"))
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(.white)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.22, green: 0.54, blue: 1.0), Color(red: 0.13, green: 0.40, blue: 0.90)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                }
                .padding(14)
                .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                )
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "cable.connector.horizontal")
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.4))
                    Text(store.tr("No USB-C device detected"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(store.tr("Plug in your Android phone with a USB-C cable, or switch to the Cable-Free Pairing tab to pair directly over Wi-Fi."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.52))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
            }
        }
    }

    // MARK: - Tab 2: Cable-Free Android 15 Wireless Debugging

    private var cableFreeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.tr("On your Android device (Android 11+), open Settings → Developer options → Wireless debugging (make sure both devices are on the same Wi-Fi)."))
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)

            // Auto-detected mDNS endpoints if available
            if !store.mdnsServices.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.tr("AUTO-DETECTED ON WI-FI"))
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(store.settings.language.isRTL ? 0 : 0.8)
                        .foregroundStyle(.white.opacity(0.45))

                    ForEach(store.mdnsServices) { svc in
                        Button {
                            if svc.kind == .pairing {
                                pairingAddress = svc.address
                            } else {
                                connectAddress = svc.address
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(svc.kind == .pairing ? Color.orange : Color.green)
                                    .frame(width: 7, height: 7)
                                Text(svc.kind == .pairing ? store.tr("Pairing Port") : store.tr("Connect Port"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(svc.address)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .environment(\.layoutDirection, .leftToRight)
                                Spacer()
                                Text(store.tr("Use"))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Color(red: 0.48, green: 0.78, blue: 1.0))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Step A: Pair with 6-digit code (first time only)
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("STEP 1 — PAIR ONCE (TAP 'PAIR DEVICE WITH PAIRING CODE')"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.7)
                    .foregroundStyle(.white.opacity(0.45))

                HStack(spacing: 8) {
                    TextField(store.tr("Pairing IP:Port (e.g. 192.168.1.42:37123)"), text: $pairingAddress)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .environment(\.layoutDirection, .leftToRight)
                    TextField(store.tr("6-digit code"), text: $pairingCode)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(width: 112)
                }

                Button {
                    runPairing()
                } label: {
                    Text(isWorking ? store.tr("Pairing…") : store.tr("Pair Device"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isWorking || pairingAddress.isEmpty || pairingCode.isEmpty)
            }
            .padding(12)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Step B: Connect using Wireless Debugging IP:Port
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("STEP 2 — CONNECT & MIRROR (IP ADDRESS & PORT ON MAIN SCREEN)"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.7)
                    .foregroundStyle(.white.opacity(0.45))

                HStack(spacing: 8) {
                    TextField(store.tr("Connect IP:Port (e.g. 192.168.1.42:41327)"), text: $connectAddress)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .environment(\.layoutDirection, .leftToRight)

                    Button {
                        runDirectConnect()
                    } label: {
                        Text(store.tr("Mirror"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.20, green: 0.50, blue: 0.96), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking || connectAddress.isEmpty)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: - Actions

    private func prefillFromMDNS() {
        if pairingAddress.isEmpty, let pairSvc = store.mdnsServices.first(where: { $0.kind == .pairing }) {
            pairingAddress = pairSvc.address
        }
        if connectAddress.isEmpty, let connSvc = store.mdnsServices.first(where: { $0.kind == .connect }) {
            connectAddress = connSvc.address
        }
    }

    private func activateWiFiFromUSB(_ device: AndroidDevice) {
        isWorking = true
        statusMessage = nil
        isError = false
        Task {
            defer { isWorking = false }
            do {
                _ = try await store.switchUSBToWiFi(sourceDevice: device, autoMirrorAfter: true)
                dismiss()
            } catch {
                isError = true
                statusMessage = error.localizedDescription
            }
        }
    }

    private func runPairing() {
        isWorking = true
        statusMessage = nil
        isError = false
        Task {
            defer { isWorking = false }
            do {
                try await store.pairWirelessDevice(pairingAddress: pairingAddress, pairingCode: pairingCode)
                isError = false
                statusMessage = store.tr("Paired successfully! Now enter the main IP & Port in Step 2 (or click an auto-detected Connect Port above) to mirror.")
                prefillFromMDNS()
            } catch {
                isError = true
                statusMessage = error.localizedDescription
            }
        }
    }

    private func runDirectConnect() {
        isWorking = true
        statusMessage = nil
        isError = false
        Task {
            defer { isWorking = false }
            do {
                try await store.connectWirelessAddress(connectAddress, displayName: store.tr("Android Device"), startMirroring: true)
                dismiss()
            } catch {
                isError = true
                statusMessage = error.localizedDescription
            }
        }
    }
}
