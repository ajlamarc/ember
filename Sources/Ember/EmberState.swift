import AppKit
import EmberCore
import Foundation
import Observation
import ServiceManagement

@Observable
@MainActor
final class EmberState {
    private enum Keys {
        static let isEnabled = "ember.isEnabled"
        static let autoSchedule = "ember.autoSchedule"
        static let kelvin = "ember.kelvin"
        static let pureRed = "ember.pureRed"
        static let brightness = "ember.brightness"
        static let selectedPreset = "ember.selectedPreset"
        static let latitude = "ember.latitude"
        static let longitude = "ember.longitude"
        static let hasSavedLocation = "ember.hasSavedLocation"
    }

    private let defaults = UserDefaults.standard
    private let displayController = DisplayController()
    private let locationProvider = LocationProvider()
    private var scheduleTimer: Timer?
    private var terminateObserver: NSObjectProtocol?

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.isEnabled)
            if isEnabled {
                if autoSchedule {
                    applyScheduledPreset(for: Date())
                } else {
                    applyCurrentSettings()
                }
            } else {
                displayController.restore()
            }
        }
    }

    var autoSchedule: Bool {
        didSet {
            defaults.set(autoSchedule, forKey: Keys.autoSchedule)
            if autoSchedule && isEnabled {
                applyScheduledPreset(for: Date())
            }
        }
    }

    var kelvin: Double {
        didSet {
            defaults.set(kelvin, forKey: Keys.kelvin)
        }
    }

    var pureRed: Bool {
        didSet {
            defaults.set(pureRed, forKey: Keys.pureRed)
        }
    }

    var brightness: Double {
        didSet {
            defaults.set(brightness, forKey: Keys.brightness)
        }
    }

    var selectedPreset: DisplayPreset? {
        didSet {
            defaults.set(selectedPreset?.rawValue, forKey: Keys.selectedPreset)
        }
    }

    var latitude: Double
    var longitude: Double
    var usingExactLocation: Bool

    var solarTimes: SolarTimes
    var nextTransition: ScheduleTransition

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Can fail when running unbundled via `swift run`.
            }
        }
    }

    init() {
        let hasSavedLoc = defaults.bool(forKey: Keys.hasSavedLocation)
        let fallback = LocationProvider.timezoneFallbackCoordinates()
        let lat = hasSavedLoc ? defaults.double(forKey: Keys.latitude) : fallback.latitude
        let lon = hasSavedLoc ? defaults.double(forKey: Keys.longitude) : fallback.longitude

        self.latitude = lat
        self.longitude = lon
        self.usingExactLocation = hasSavedLoc

        let now = Date()
        let times = SolarCalculator.solarTimes(for: now, latitude: lat, longitude: lon)
        self.solarTimes = times
        self.nextTransition = CircadianSchedule.nextTransition(after: now, solarTimes: times)

        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.autoSchedule = defaults.object(forKey: Keys.autoSchedule) as? Bool ?? true
        self.kelvin = defaults.object(forKey: Keys.kelvin) as? Double ?? DisplayPreset.day.kelvin
        self.pureRed = defaults.bool(forKey: Keys.pureRed)
        self.brightness = defaults.object(forKey: Keys.brightness) as? Double ?? DisplayPreset.day.brightness
        if let raw = defaults.string(forKey: Keys.selectedPreset) {
            self.selectedPreset = DisplayPreset(rawValue: raw)
        } else {
            self.selectedPreset = .day
        }

        locationProvider.onLocationUpdate = { [weak self] newLat, newLon in
            guard let self else { return }
            self.latitude = newLat
            self.longitude = newLon
            self.usingExactLocation = true
            self.defaults.set(newLat, forKey: Keys.latitude)
            self.defaults.set(newLon, forKey: Keys.longitude)
            self.defaults.set(true, forKey: Keys.hasSavedLocation)
            self.refreshSolarSchedule(for: Date())
        }
        locationProvider.requestLocation()

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.shutdown()
            }
        }

        if isEnabled {
            if autoSchedule {
                applyScheduledPreset(for: now)
            } else {
                applyCurrentSettings()
            }
        }

        startScheduleTimer()
    }

    func selectPreset(_ preset: DisplayPreset) {
        autoSchedule = false
        selectedPreset = preset
        kelvin = preset.kelvin
        pureRed = preset.isPureRed
        brightness = preset.brightness
        if !isEnabled {
            isEnabled = true
        } else {
            applyCurrentSettings()
        }
    }

    func updateManualKelvin(_ newValue: Double) {
        autoSchedule = false
        selectedPreset = nil
        pureRed = false
        kelvin = newValue
        if !isEnabled {
            isEnabled = true
        } else {
            applyCurrentSettings()
        }
    }

    func updateManualPureRed(_ enabled: Bool) {
        autoSchedule = false
        selectedPreset = enabled ? .pureRed : nil
        pureRed = enabled
        if !isEnabled {
            isEnabled = true
        } else {
            applyCurrentSettings()
        }
    }

    func updateManualBrightness(_ newValue: Double) {
        autoSchedule = false
        selectedPreset = nil
        brightness = ColorTemperature.clampedBrightness(newValue)
        if !isEnabled {
            isEnabled = true
        } else {
            applyCurrentSettings()
        }
    }

    func refreshLocation() {
        locationProvider.requestLocation()
    }

    func shutdown() {
        scheduleTimer?.invalidate()
        scheduleTimer = nil
        displayController.teardown()
    }

    private func startScheduleTimer() {
        scheduleTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onTimerTick()
            }
        }
    }

    private func onTimerTick() {
        let now = Date()
        refreshSolarSchedule(for: now)
        if isEnabled && !autoSchedule {
            // Re-assert LUT in case macOS silently reset display gamma.
            displayController.reapplyIfActive()
        }
    }

    private func refreshSolarSchedule(for date: Date) {
        let times = SolarCalculator.solarTimes(for: date, latitude: latitude, longitude: longitude)
        let tomorrow = date.addingTimeInterval(86400)
        let tomorrowTimes = SolarCalculator.solarTimes(for: tomorrow, latitude: latitude, longitude: longitude)
        self.solarTimes = times
        self.nextTransition = CircadianSchedule.nextTransition(
            after: date,
            solarTimes: times,
            tomorrowSunrise: tomorrowTimes.sunrise
        )

        if isEnabled && autoSchedule {
            applyScheduledPreset(for: date)
        }
    }

    private func applyScheduledPreset(for date: Date) {
        let preset = CircadianSchedule.preset(for: date, solarTimes: solarTimes)
        selectedPreset = preset
        kelvin = preset.kelvin
        pureRed = preset.isPureRed
        brightness = preset.brightness
        applyCurrentSettings()
    }

    private func applyCurrentSettings() {
        guard isEnabled else {
            displayController.restore()
            return
        }
        displayController.apply(kelvin: kelvin, pureRed: pureRed, brightness: brightness)
    }
}
