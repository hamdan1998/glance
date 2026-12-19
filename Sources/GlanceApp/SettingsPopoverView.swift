import SwiftUI
import GlanceCore

struct SettingsPopoverView: View {
    @Bindable var store: MirrorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Mirror Settings")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                if store.activeDevice != nil {
                    Text("Live Auto-Apply")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.green.opacity(0.85))
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Frame Finish + Window Size
            VStack(alignment: .leading, spacing: 8) {
                Text("FRAME STYLE & SIZE")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack(spacing: 10) {
                    ForEach(TitaniumFinish.allCases) { finish in
                        Button {
                            store.settings.titaniumFinish = finish
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(finish.swatchColor)
                                    .frame(width: 23, height: 23)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(
                                                store.settings.titaniumFinish == finish
                                                    ? Color(red: 0.40, green: 0.76, blue: 1.0)
                                                    : Color.white.opacity(0.22),
                                                lineWidth: store.settings.titaniumFinish == finish ? 2.2 : 0.8
                                            )
                                    )
                                if finish == .frameless {
                                    Image(systemName: "rectangle.dashed")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.85))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help(finish.rawValue)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Phone Size")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Text(store.settings.windowScale.usesFullDisplayHeight ? "Full Display Height" : (store.settings.windowScale.isEdgeToEdge ? "Edge-to-Edge" : store.settings.windowScale.label))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(red: 0.48, green: 0.78, blue: 1.0))
                    }
                    Picker("", selection: $store.settings.windowScale) {
                        ForEach(WindowScalePreset.allCases) { scale in
                            Text(scale.label).tag(scale)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Stream Quality & Codec
            VStack(alignment: .leading, spacing: 8) {
                Text("LOW-LATENCY STREAM")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack {
                    Text("Codec")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.codec) {
                        ForEach(VideoCodecChoice.allCases) { c in
                            Text(c.label).tag(c)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 152)
                }

                HStack {
                    Text("Resolution")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.resolution) {
                        ForEach(ResolutionPreset.allCases) { preset in
                            Text(preset.label).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 152)
                }

                HStack {
                    Text("Target FPS")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.frameRate) {
                        ForEach(FrameRatePreset.allCases) { fps in
                            Text(fps.label).tag(fps)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 152)
                }

                HStack {
                    Text("Bitrate")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.bitRate) {
                        ForEach(BitRatePreset.allCases) { rate in
                            Text(rate.label).tag(rate)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 152)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Video Pacing")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Picker("", selection: $store.settings.videoPacingMode) {
                            ForEach(VideoPacingMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 152)
                    }
                    Text(pacingHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.46))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Audio Forwarding (Android -> Mac)
            VStack(alignment: .leading, spacing: 8) {
                Text("MACBOOK AUDIO FORWARDING")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack {
                    Text("Audio Output")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.audioMode) {
                        ForEach(AudioRoutingMode.allCases) { mode in
                            Text(mode.shortLabel).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 168)
                }

                if store.settings.audioMode.forwardsToMac {
                    HStack {
                        Text("Audio Codec")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Picker("", selection: $store.settings.audioCodec) {
                            ForEach(AudioCodecChoice.allCases) { codec in
                                Text(codec.shortLabel).tag(codec)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 168)
                    }

                    HStack {
                        Text("Sync Buffer")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Picker("", selection: $store.settings.audioLatency) {
                            ForEach(AudioLatencyPreset.allCases) { preset in
                                Text(preset.rawValue).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 168)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "speaker.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.55))
                        Slider(value: $store.settings.audioVolume, in: 0.0...1.5)
                            .controlSize(.mini)
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Behavior Toggles
            VStack(alignment: .leading, spacing: 7) {
                Toggle("Pin top bar & FPS always visible", isOn: $store.settings.pinTopBar)
                Toggle("Lock high refresh rate (120 Hz)", isOn: $store.settings.lockPhone120Hz)
                Toggle("Auto-connect on USB-C plug-in", isOn: $store.settings.autoConnectUSB)
                Toggle("Keep phone awake while mirroring", isOn: $store.settings.stayAwake)
                Toggle("Turn phone screen off on connect", isOn: $store.settings.turnScreenOffOnStart)
                Toggle("Wake phone display on physical touch", isOn: $store.settings.wakeScreenOnPhysicalTouch)
                Toggle("Lock & sleep phone on disconnect", isOn: $store.settings.powerOffOnClose)
                Toggle("Two-way clipboard sync", isOn: $store.settings.clipboardAutosync)
                Toggle("Float window above other apps", isOn: $store.settings.alwaysOnTop)
                Toggle("Show touch feedback dot", isOn: $store.settings.showTouchIndicator)
                if store.settings.titaniumFinish != .frameless {
                    Toggle("Show camera cutout", isOn: $store.settings.showCameraCutout)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 11.5))
        }
        .padding(16)
        .frame(width: 312)
        .preferredColorScheme(.dark)
    }

    private var pacingHint: String {
        switch store.settings.videoPacingMode {
        case .direct:
            return "Raw 0 ms buffer at all times (lowest possible latency)"
        case .balanced:
            return "0 ms while interacting · smooth pacing for videos"
        case .silky:
            return "Extra Wi-Fi smoothing buffer for uninterrupted video"
        }
    }
}
