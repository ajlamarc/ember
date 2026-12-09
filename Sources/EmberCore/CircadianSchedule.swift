import Foundation

public struct ScheduleTransition: Equatable, Sendable {
    public let date: Date
    public let preset: DisplayPreset

    public init(date: Date, preset: DisplayPreset) {
        self.date = date
        self.preset = preset
    }
}

/// Kruse-aligned circadian schedule based on local sunrise and sunset:
/// - Sunrise -> Sunset - 1h:     Day (3400K, 100%)
/// - Sunset - 1h -> Sunset + 1h: Evening (1900K, 85%)
/// - Sunset + 1h -> Sunset + 2.5h: Night (1200K, 65%)
/// - Sunset + 2.5h -> Sunrise:   Pure Red (Red-only, 50%)
public enum CircadianSchedule {
    public static let eveningLeadSeconds: TimeInterval = 3600       // 1 hour before sunset
    public static let nightLagSeconds: TimeInterval = 3600          // 1 hour after sunset
    public static let pureRedLagSeconds: TimeInterval = 9000        // 2.5 hours after sunset

    public static func preset(for date: Date, solarTimes: SolarTimes) -> DisplayPreset {
        let eveningStart = solarTimes.sunset.addingTimeInterval(-eveningLeadSeconds)
        let nightStart = solarTimes.sunset.addingTimeInterval(nightLagSeconds)
        let pureRedStart = solarTimes.sunset.addingTimeInterval(pureRedLagSeconds)

        if date < solarTimes.sunrise {
            return .pureRed
        } else if date < eveningStart {
            return .day
        } else if date < nightStart {
            return .evening
        } else if date < pureRedStart {
            return .night
        } else {
            return .pureRed
        }
    }

    public static func nextTransition(
        after date: Date,
        solarTimes: SolarTimes,
        tomorrowSunrise: Date? = nil
    ) -> ScheduleTransition {
        let eveningStart = solarTimes.sunset.addingTimeInterval(-eveningLeadSeconds)
        let nightStart = solarTimes.sunset.addingTimeInterval(nightLagSeconds)
        let pureRedStart = solarTimes.sunset.addingTimeInterval(pureRedLagSeconds)

        if date < solarTimes.sunrise {
            return ScheduleTransition(date: solarTimes.sunrise, preset: .day)
        } else if date < eveningStart {
            return ScheduleTransition(date: eveningStart, preset: .evening)
        } else if date < nightStart {
            return ScheduleTransition(date: nightStart, preset: .night)
        } else if date < pureRedStart {
            return ScheduleTransition(date: pureRedStart, preset: .pureRed)
        } else {
            let nextMorning = tomorrowSunrise ?? solarTimes.sunrise.addingTimeInterval(86400)
            return ScheduleTransition(date: nextMorning, preset: .day)
        }
    }
}
