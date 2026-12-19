import SwiftUI
import AppKit
import GlanceCore

/// Aliases the underlying `SwiftUI.State<Value>` property wrapper directly so the app compiles
/// cleanly with macOS 27 Command Line Tools (where `SwiftUIMacros.StateMacro` is Xcode-only).
typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct GlanceApp: App {
    static let mainWindowID = "mirror-window"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ViewState private var store = MirrorStore()

    var body: some Scene {
        Window("Glance", id: Self.mainWindowID) {
            MirrorWindowView(store: store)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.automatic)
        .defaultSize(width: 420, height: 740)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(store.tr("About Glance")) {
                    store.isShowingAboutSheet = true
                }
            }
            CommandGroup(replacing: .newItem) {}
            CommandMenu(store.tr("Device")) {
                Button(store.tr("Wireless Wi-Fi Setup…")) {
                    store.isShowingWirelessSheet = true
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])

                Button(store.tr("Refresh Devices")) {
                    Task { await store.refreshDevices(silent: false) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button(store.tr("Larger Phone Size")) {
                    store.zoomIn()
                }
                .keyboardShortcut("+", modifiers: [.command])

                Button(store.tr("Smaller Phone Size")) {
                    store.zoomOut()
                }
                .keyboardShortcut("-", modifiers: [.command])

                Button(store.tr("Reset to 2XL Fit")) {
                    store.resetWindowSize()
                }
                .keyboardShortcut("0", modifiers: [.command])

                Button(store.settings.pinTopBar ? store.tr("Unpin Top Bar (Auto-Hide)") : store.tr("Pin Top Bar & FPS Visible")) {
                    store.settings.pinTopBar.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!store.connectionState.isMirroring)

                Divider()

                Button(store.tr("Capture Screenshot")) {
                    Task { await store.takeScreenshot() }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button(store.isRecording ? store.tr("Stop Screen Recording") : store.tr("Record Screen + Audio (MP4)")) {
                    Task { await store.toggleRecording() }
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Send Files or APK to Device…")) {
                    store.presentFilePickerAndSend()
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Launch Android App…")) {
                    store.isShowingAppLauncherPopover.toggle()
                }
                .keyboardShortcut("k", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Copy Screen Text / 2FA Code (OCR)")) {
                    Task { await store.copyTextFromScreenOCR() }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Type Mac Clipboard (Bypass Paste Lock)")) {
                    store.typeMacClipboardToPhone()
                }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(!store.connectionState.isMirroring)

                Divider()

                Button(store.isAudioMuted ? store.tr("Unmute MacBook Audio") : store.tr("Mute MacBook Audio")) {
                    store.toggleAudioMute()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring || !store.settings.audioMode.forwardsToMac)

                Button(store.tr("Toggle Phone Screen Off")) {
                    store.togglePhoneScreenPower()
                }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Expand Notifications")) {
                    store.activeSession?.expandNotifications()
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Expand Quick Settings")) {
                    store.activeSession?.expandQuickSettings()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button(store.tr("Rotate Display")) {
                    store.activeSession?.sendRotate()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring)

                Divider()

                Menu(store.tr("Language")) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            store.settings.language = lang
                        } label: {
                            if store.settings.language == lang {
                                Label(lang.nativeName, systemImage: "checkmark")
                            } else {
                                Text(lang.nativeName)
                            }
                        }
                    }
                }

                Divider()

                Button(store.tr("Disconnect")) {
                    store.disconnect()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring && !store.connectionState.isConnecting)
            }
        }

        MenuBarExtra {
            MenuBarView(store: store)
        } label: {
            Image(systemName: store.connectionState.isMirroring ? "iphone.gen3.radiowaves.left.and.right" : "iphone.gen3")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: MirrorStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        let activeStore = store
        MainActor.assumeIsolated {
            activeStore?.disconnect()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
