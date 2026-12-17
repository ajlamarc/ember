import AppKit
import CoreGraphics
import SwiftUI

@MainActor
final class EmberAppDelegate: NSObject, NSApplicationDelegate {
    let state = EmberState()

    func applicationDidFinishLaunching(_ notification: Notification) {
        state.startSystemIntegration()
    }

    func applicationWillTerminate(_ notification: Notification) {
        state.shutdown()
    }
}

@main
struct EmberApp: App {
    @NSApplicationDelegateAdaptor(EmberAppDelegate.self) private var appDelegate

    init() {
        // Ensure ColorSync settings are restored if terminated via signal.
        signal(SIGTERM) { _ in
            CGDisplayRestoreColorSyncSettings()
            exit(0)
        }
        signal(SIGINT) { _ in
            CGDisplayRestoreColorSyncSettings()
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(state: appDelegate.state)
        } label: {
            Image(systemName: appDelegate.state.isEnabled ? "flame.fill" : "flame")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}
