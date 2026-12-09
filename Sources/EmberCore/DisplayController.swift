import AppKit
import CoreGraphics
import Foundation

@MainActor
public final class DisplayController {
    private var lastApplied: (kelvin: Double, pureRed: Bool, brightness: Double)?
    private var isEnabled: Bool = false
    private var wakeObserver: NSObjectProtocol?
    private var callbackRegistered = false

    public init() {
        registerSystemObservers()
    }

    public func teardown() {
        restore()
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
    }

    public func restore() {
        isEnabled = false
        lastApplied = nil
        CGDisplayRestoreColorSyncSettings()
    }

    public func reapplyIfActive() {
        guard isEnabled, let lastApplied else { return }
        apply(kelvin: lastApplied.kelvin, pureRed: lastApplied.pureRed, brightness: lastApplied.brightness)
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
