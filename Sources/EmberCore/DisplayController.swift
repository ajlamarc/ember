import AppKit
import CoreGraphics
import Foundation

@MainActor
public final class DisplayController {
    private var lastApplied: (kelvin: Double, pureRed: Bool, brightness: Double)?
    private var isEnabled: Bool = false
    private var wakeObserver: NSObjectProtocol?
    private var callbackRegistered = false
    private var refreshWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var refreshToggle = false

    public init() {
        registerSystemObservers()
    }

    public func teardown() {
        restore()
        closeRefreshWindows()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if callbackRegistered {
            CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, Unmanaged.passUnretained(self).toOpaque())
            callbackRegistered = false
        }
    }

    public func apply(kelvin: Double, pureRed: Bool, brightness: Double) {
        isEnabled = true
        lastApplied = (kelvin, pureRed, brightness)

        let tables = ColorTemperature.gammaTables(
            kelvin: kelvin,
            pureRed: pureRed,
            brightness: brightness
        )

        var red = tables.red
        var green = tables.green
        var blue = tables.blue

        for displayID in activeDisplayIDs() {
            CGSetDisplayTransferByTable(
                displayID,
                UInt32(red.count),
                &red,
                &green,
                &blue
            )
        }

        flushDisplayCompositors()
    }

    public func restore() {
        isEnabled = false
        lastApplied = nil
        CGDisplayRestoreColorSyncSettings()
        flushDisplayCompositors()
    }

    public func reapplyIfActive() {
        guard isEnabled, let lastApplied else { return }
        apply(kelvin: lastApplied.kelvin, pureRed: lastApplied.pureRed, brightness: lastApplied.brightness)
    }

    /// Forces WindowServer to composite a frame on every connected screen so
    /// newly applied gamma LUTs take effect immediately on idle secondary monitors.
    private func flushDisplayCompositors() {
        refreshToggle.toggle()
        let activeScreens = NSScreen.screens
        var seenIDs = Set<CGDirectDisplayID>()

        for screen in activeScreens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let displayID = CGDirectDisplayID(number.uint32Value)
            seenIDs.insert(displayID)

            let window = refreshWindows[displayID] ?? makeRefreshWindow(for: screen)
            refreshWindows[displayID] = window

            let origin = NSPoint(x: screen.frame.minX, y: screen.frame.minY)
            if window.frame.origin != origin {
                window.setFrameOrigin(origin)
            }

            window.contentView?.layer?.backgroundColor = NSColor(
                white: 0,
                alpha: refreshToggle ? 0.004 : 0.008
            ).cgColor
            window.orderFrontRegardless()
        }

        // Clean up windows for disconnected displays
        for (displayID, window) in refreshWindows where !seenIDs.contains(displayID) {
            window.orderOut(nil)
            refreshWindows.removeValue(forKey: displayID)
        }
    }

    private func makeRefreshWindow(for screen: NSScreen) -> NSWindow {
        let rect = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 1, height: 1)
        let window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.canHide = false
        window.isReleasedWhenClosed = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        view.wantsLayer = true
        window.contentView = view
        return window
    }

    private func closeRefreshWindows() {
        for window in refreshWindows.values {
            window.orderOut(nil)
        }
        refreshWindows.removeAll()
    }

    private func activeDisplayIDs() -> [CGDirectDisplayID] {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return [CGMainDisplayID()]
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displays, &displayCount) == .success else {
            return [CGMainDisplayID()]
        }
        return Array(displays.prefix(Int(displayCount)))
    }

    private func registerSystemObservers() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                self?.reapplyIfActive()
            }
        }

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        if CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, userInfo) == .success {
            callbackRegistered = true
        }
    }
}

private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    let controller = Unmanaged<DisplayController>.fromOpaque(userInfo).takeUnretainedValue()
    Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(300))
        controller.reapplyIfActive()
    }
}
