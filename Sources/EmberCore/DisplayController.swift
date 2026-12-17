import AppKit
import CoreGraphics
import Foundation

@MainActor
public final class DisplayController {
    /// Cumulative retry cadence after wake/unlock/monitor changes: 0.2s, 1.0s, 2.5s, 5.0s.
    /// External displays and ColorSync often take 1–3+ seconds to finish link training and ICC loading.
    public static let defaultReapplyDelaysMilliseconds: [Int] = [200, 800, 1500, 2500]

    private static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    /// Optional hook invoked on wake, unlock, or display configuration changes before reapplying LUTs,
    /// allowing callers (e.g., circadian schedulers) to refresh target settings for the current time.
    public var onSystemDisplayEvent: (@MainActor () -> Void)?

    private var lastApplied: (kelvin: Double, pureRed: Bool, brightness: Double)?
    private var isEnabled: Bool = false
    private var isObserving = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultCenterObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var callbackRegistered = false
    private var reapplyTask: Task<Void, Never>?
    private var refreshWindows: [CGDirectDisplayID: NSWindow] = [:]
    private var refreshToggle = false
    private var lutNudgeToggle = false
    private var applyGeneration: UInt64 = 0
    private let reapplyDelaysMilliseconds: [Int]

    public init(
        autoStartObserving: Bool = true,
        reapplyDelaysMilliseconds: [Int] = DisplayController.defaultReapplyDelaysMilliseconds
    ) {
        self.reapplyDelaysMilliseconds = reapplyDelaysMilliseconds
        if autoStartObserving {
            startObserving()
        }
    }

    public func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        registerSystemObservers()
    }

    public func teardown() {
        reapplyTask?.cancel()
        reapplyTask = nil
        restore()
        closeRefreshWindows()

        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        for observer in defaultCenterObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultCenterObservers.removeAll()

        for observer in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        distributedObservers.removeAll()

        if callbackRegistered {
            CGDisplayRemoveReconfigurationCallback(
                displayReconfigurationCallback,
                Unmanaged.passUnretained(self).toOpaque()
            )
            callbackRegistered = false
        }
        isObserving = false
    }

    /// Returns gamma LUT tables with an optional imperceptible red-channel delta to
    /// prevent WindowServer from short-circuiting identical-table calls after hardware resets.
    internal nonisolated static func gammaTables(
        kelvin: Double,
        pureRed: Bool,
        brightness: Double,
        forceRefresh: Bool,
        nudgeToggle: Bool
    ) -> (red: [Float], green: [Float], blue: [Float]) {
        var tables = ColorTemperature.gammaTables(
            kelvin: kelvin,
            pureRed: pureRed,
            brightness: brightness
        )
        if forceRefresh, !tables.red.isEmpty {
            let delta: Float = nudgeToggle ? 0.0001 : 0.0002
            tables.red[tables.red.count - 1] = max(0.0, tables.red[tables.red.count - 1] - delta)
        }
        return tables
    }

    internal nonisolated static func shouldHandleReconfiguration(flags: CGDisplayChangeSummaryFlags) -> Bool {
        !flags.contains(.beginConfigurationFlag)
    }

    @discardableResult
    public func apply(kelvin: Double, pureRed: Bool, brightness: Double, forceRefresh: Bool = false) -> Bool {
        isEnabled = true
        lastApplied = (kelvin, pureRed, brightness)
        applyGeneration &+= 1

        if forceRefresh {
            lutNudgeToggle.toggle()
        }

        let tables = Self.gammaTables(
            kelvin: kelvin,
            pureRed: pureRed,
            brightness: brightness,
            forceRefresh: forceRefresh,
            nudgeToggle: lutNudgeToggle
        )

        var red = tables.red
        var green = tables.green
        var blue = tables.blue

        var allSucceeded = true
        for displayID in activeDisplayIDs() {
            let status = CGSetDisplayTransferByTable(
                displayID,
                UInt32(red.count),
                &red,
                &green,
                &blue
            )
            if status != .success {
                allSucceeded = false
            }
        }

        flushDisplayCompositors()
        return allSucceeded
    }

    public func restore() {
        reapplyTask?.cancel()
        reapplyTask = nil
        isEnabled = false
        lastApplied = nil
        CGDisplayRestoreColorSyncSettings()
        flushDisplayCompositors()
    }

    @discardableResult
    public func reapplyIfActive(forceRefresh: Bool = true) -> Bool {
        guard isEnabled, let lastApplied else { return true }
        return apply(
            kelvin: lastApplied.kelvin,
            pureRed: lastApplied.pureRed,
            brightness: lastApplied.brightness,
            forceRefresh: forceRefresh
        )
    }

    /// Handles a system wake, unlock, or display reconfiguration event by notifying
    /// listeners, immediately reapplying the LUT (0ms) to minimize flashes on already-connected
    /// monitors, and scheduling a coalesced multi-stage retry sequence for slow external displays.
    public func handleSystemDisplayEvent() {
        let generationBefore = applyGeneration
        onSystemDisplayEvent?()
        if applyGeneration == generationBefore {
            _ = reapplyIfActive(forceRefresh: true)
        }
        scheduleReapplySequence()
    }

    private func scheduleReapplySequence() {
        reapplyTask?.cancel()
        guard isEnabled else {
            reapplyTask = nil
            return
        }

        let delays = reapplyDelaysMilliseconds
        reapplyTask = Task { @MainActor [weak self] in
            for delayMs in delays {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled, let self else { return }
                let succeeded = self.reapplyIfActive(forceRefresh: true)
                if !succeeded && delayMs == delays.last {
                    // One extra fallback retry if a display was still transitioning at the final stage.
                    try? await Task.sleep(for: .milliseconds(2000))
                    guard !Task.isCancelled else { return }
                    _ = self.reapplyIfActive(forceRefresh: true)
                }
            }
        }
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
        let workspaceNotifications: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        for name in workspaceNotifications {
            let observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleSystemDisplayEvent()
                }
            }
            workspaceObservers.append(observer)
        }

        let screenParamsObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemDisplayEvent()
            }
        }
        defaultCenterObservers.append(screenParamsObserver)

        let screenUnlockedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.screenUnlockedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemDisplayEvent()
            }
        }
        distributedObservers.append(screenUnlockedObserver)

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
    // Ignore pre-reconfiguration notifications; act only once the display configuration has settled.
    guard DisplayController.shouldHandleReconfiguration(flags: flags), let userInfo else { return }
    let controller = Unmanaged<DisplayController>.fromOpaque(userInfo).takeUnretainedValue()
    Task { @MainActor in
        controller.handleSystemDisplayEvent()
    }
}
