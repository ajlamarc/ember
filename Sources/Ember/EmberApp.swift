import AppKit
import CoreGraphics
import SwiftUI

@main
struct EmberApp: App {
    @State private var state = EmberState()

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
            MenuBarView(state: state)
        } label: {
            Image(systemName: state.isEnabled ? "flame.fill" : "flame")
                .symbolRenderingMode(.hierarchical)
        }
        .menuBarExtraStyle(.window)
    }
}
