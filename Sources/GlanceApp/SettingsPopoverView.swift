import SwiftUI
import GlanceCore

struct SettingsPopoverView: View {
    @Bindable var store: MirrorStore

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(store.tr("Mirror Settings"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                if store.activeDevice != nil {
                    Text(store.tr("Live Auto-Apply"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.green.opacity(0.85))
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            HStack {
                Label(store.tr("Language"), systemImage: "globe")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Picker("", selection: $store.settings.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.nativeName).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 152)
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Frame Finish + Window Size
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("FRAME STYLE & SIZE"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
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
                        .help(store.tr(finish.rawValue))
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(store.tr("Phone Size"))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Text(store.settings.windowScale.usesFullDisplayHeight ? store.tr("Full Display Height") : (store.settings.windowScale.isEdgeToEdge ? store.tr("Edge-to-Edge") : store.settings.windowScale.label))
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
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity)
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Stream Quality & Codec
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("LOW-LATENCY STREAM"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack {
                    Text(store.tr("Codec"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.codec) {
                        ForEach(VideoCodecChoice.allCases) { c in
                            Text(store.tr(c.label)).tag(c)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 152)
                }

                HStack {
                    Text(store.tr("Resolution"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.resolution) {
                        ForEach(ResolutionPreset.allCases) { preset in
                            Text(store.tr(preset.label)).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 152)
                }

                HStack {
                    Text(store.tr("Target FPS"))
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
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(width: 152)
                }

                HStack {
                    Text(store.tr("Bitrate"))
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
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(width: 152)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(store.tr("Video Pacing"))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Picker("", selection: $store.settings.videoPacingMode) {
                            ForEach(VideoPacingMode.allCases) { mode in
                                Text(store.tr(mode.rawValue)).tag(mode)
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
                Text(store.tr("MACBOOK AUDIO FORWARDING"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(store.settings.language.isRTL ? 0 : 0.8)
                    .foregroundStyle(.white.opacity(0.45))

                HStack {
                    Text(store.tr("Audio Output"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Picker("", selection: $store.settings.audioMode) {
                        ForEach(AudioRoutingMode.allCases) { mode in
                            Text(store.tr(mode.shortLabel)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 168)
                }

                if store.settings.audioMode.forwardsToMac {
                    HStack {
                        Text(store.tr("Audio Codec"))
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
                        Text(store.tr("Sync Buffer"))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        Picker("", selection: $store.settings.audioLatency) {
                            ForEach(AudioLatencyPreset.allCases) { preset in
                                Text(store.tr(preset.rawValue)).tag(preset)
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

            // On-Phone Mirroring Indicator (prevents forgetting active Wi-Fi mirroring)
            HStack {
                Text(store.tr("Phone Indicator"))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Picker("", selection: $store.settings.phoneIndicatorMode) {
                    ForEach(PhoneMirroringIndicatorMode.allCases) { mode in
                        Text(store.tr(mode.shortLabel)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 168)
            }

            Divider().overlay(Color.white.opacity(0.08))

            // Behavior Toggles
            VStack(alignment: .leading, spacing: 7) {
                Toggle(store.tr("Pin top bar & FPS always visible"), isOn: $store.settings.pinTopBar)
                Toggle(store.tr("Lock high refresh rate (120 Hz)"), isOn: $store.settings.lockPhone120Hz)
                Toggle(store.tr("Auto-connect on USB-C plug-in"), isOn: $store.settings.autoConnectUSB)
                Toggle(store.tr("Auto-switch Wi-Fi to USB-C on plug-in"), isOn: $store.settings.autoSwitchWiFiToUSB)
                Toggle(store.tr("Keep phone awake while mirroring"), isOn: $store.settings.stayAwake)
                Toggle(store.tr("Turn phone screen off on connect"), isOn: $store.settings.turnScreenOffOnStart)
                Toggle(store.tr("Wake phone display on physical touch"), isOn: $store.settings.wakeScreenOnPhysicalTouch)
                Toggle(store.tr("Lock & sleep phone on disconnect"), isOn: $store.settings.powerOffOnClose)
                Toggle(store.tr("Two-way clipboard sync"), isOn: $store.settings.clipboardAutosync)
                Toggle(store.tr("Float window above other apps"), isOn: $store.settings.alwaysOnTop)
                Toggle(store.tr("Show touch feedback dot"), isOn: $store.settings.showTouchIndicator)
                if store.settings.titaniumFinish != .frameless {
                    Toggle(store.tr("Show camera cutout"), isOn: $store.settings.showCameraCutout)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 11.5))
        }
        .padding(16)
        .frame(width: 312)
        .environment(\.layoutDirection, store.layoutDirection)
        .preferredColorScheme(.dark)
    }

    private var pacingHint: String {
        switch store.settings.videoPacingMode {
        case .direct:
            return store.tr("Raw 0 ms buffer at all times (lowest possible latency)")
        case .balanced:
            return store.tr("0 ms while interacting · smooth pacing for videos")
        case .silky:
            return store.tr("Extra Wi-Fi smoothing buffer for uninterrupted video")
        }
    }
}
