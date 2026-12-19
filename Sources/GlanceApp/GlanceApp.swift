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
                Button("About Glance") {
                    store.isShowingAboutSheet = true
                }
            }
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Device") {
                Button("Wireless Wi-Fi Setup…") {
                    store.isShowingWirelessSheet = true
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])

                Button("Refresh Devices") {
                    Task { await store.refreshDevices(silent: false) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button("Larger Phone Size") {
                    store.zoomIn()
                }
                .keyboardShortcut("+", modifiers: [.command])

                Button("Smaller Phone Size") {
                    store.zoomOut()
                }
                .keyboardShortcut("-", modifiers: [.command])

                Button("Reset to 2XL Fit") {
                    store.resetWindowSize()
                }
                .keyboardShortcut("0", modifiers: [.command])

                Button(store.settings.pinTopBar ? "Unpin Top Bar (Auto-Hide)" : "Pin Top Bar & FPS Visible") {
                    store.settings.pinTopBar.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!store.connectionState.isMirroring)

                Divider()

                Button("Capture Screenshot") {
                    Task { await store.takeScreenshot() }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button(store.isRecording ? "Stop Screen Recording" : "Record Screen + Audio (MP4)") {
                    Task { await store.toggleRecording() }
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button("Send Files or APK to Device…") {
                    store.presentFilePickerAndSend()
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button("Launch Android App…") {
                    store.isShowingAppLauncherPopover.toggle()
                }
                .keyboardShortcut("k", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring)

                Button("Copy Screen Text / 2FA Code (OCR)") {
                    Task { await store.copyTextFromScreenOCR() }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button("Type Mac Clipboard (Bypass Paste Lock)") {
                    store.typeMacClipboardToPhone()
                }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(!store.connectionState.isMirroring)

                Divider()

                Button(store.isAudioMuted ? "Unmute MacBook Audio" : "Mute MacBook Audio") {
                    store.toggleAudioMute()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring || !store.settings.audioMode.forwardsToMac)

                Button("Toggle Phone Screen Off") {
                    store.togglePhoneScreenPower()
                }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(!store.connectionState.isMirroring)

                Button("Expand Notifications") {
                    store.activeSession?.expandNotifications()
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring)

                Button("Expand Quick Settings") {
                    store.activeSession?.expandQuickSettings()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!store.connectionState.isMirroring)

                Button("Rotate Display") {
                    store.activeSession?.sendRotate()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(!store.connectionState.isMirroring)

                Divider()

                Button("Disconnect") {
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
