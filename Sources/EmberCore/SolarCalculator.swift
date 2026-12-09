import Foundation

public struct SolarTimes: Equatable, Sendable {
    public let sunrise: Date
    public let sunset: Date

    public init(sunrise: Date, sunset: Date) {
        self.sunrise = sunrise
        self.sunset = sunset
    }
}

public enum SolarCalculator {
    /// Calculates local sunrise and sunset times using the standard USNO/NOAA solar position algorithm.
    /// Falls back to 07:00 and 19:00 local time for polar day/night edge cases.
    public static func solarTimes(
        for date: Date,
        latitude: Double,
        longitude: Double,
        timeZone: TimeZone = .current
    ) -> SolarTimes {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let startOfDay = calendar.startOfDay(for: date)
        let dayOfYear = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)
        let tzOffsetHours = Double(timeZone.secondsFromGMT(for: date)) / 3600.0

        let sunriseHours = eventLocalHour(
            isSunrise: true,
            dayOfYear: dayOfYear,
            latitude: latitude,
            longitude: longitude,
            tzOffsetHours: tzOffsetHours
        ) ?? 7.0

        let sunsetHours = eventLocalHour(
            isSunrise: false,
            dayOfYear: dayOfYear,
            latitude: latitude,
            longitude: longitude,
            tzOffsetHours: tzOffsetHours
        ) ?? 19.0

        return SolarTimes(
            sunrise: startOfDay.addingTimeInterval(sunriseHours * 3600.0),
            sunset: startOfDay.addingTimeInterval(sunsetHours * 3600.0)
        )
    }

    private static func eventLocalHour(
        isSunrise: Bool,
        dayOfYear: Double,
        latitude: Double,
        longitude: Double,
        tzOffsetHours: Double
    ) -> Double? {
        let zenith = 90.833
        let lngHour = longitude / 15.0
        let t = dayOfYear + ((isSunrise ? 6.0 : 18.0) - lngHour) / 24.0

        // Sun's mean anomaly
        let m = (0.9856 * t) - 3.289

        // Sun's true longitude
        let lRaw = m + (1.916 * sinDeg(m)) + (0.020 * sinDeg(2.0 * m)) + 282.634
        let l = normalizeDegrees(lRaw)

        // Sun's right ascension
        var ra = normalizeDegrees(atanDeg(0.91764 * tanDeg(l)))
        let lQuadrant = floor(l / 90.0) * 90.0
        let raQuadrant = floor(ra / 90.0) * 90.0
        ra = (ra + (lQuadrant - raQuadrant)) / 15.0

        // Sun's declination
        let sinDec = 0.39782 * sinDeg(l)
        let cosDec = cos(asin(sinDec))

        // Sun's local hour angle
        let cosH = (cosDeg(zenith) - (sinDec * sinDeg(latitude))) / (cosDec * cosDeg(latitude))
        if cosH > 1.0 || cosH < -1.0 {
            return nil
        }

        let h: Double
        if isSunrise {
            h = (360.0 - acosDeg(cosH)) / 15.0
        } else {
            h = acosDeg(cosH) / 15.0
        }

        // Local mean time and UTC
        let localMeanTime = h + ra - (0.06571 * t) - 6.622
        let utcHours = normalizeHours(localMeanTime - lngHour)
        return normalizeHours(utcHours + tzOffsetHours)
    }

    private static func normalizeDegrees(_ value: Double) -> Double {
        let rem = value.truncatingRemainder(dividingBy: 360.0)
        return rem < 0 ? rem + 360.0 : rem
    }

    private static func normalizeHours(_ value: Double) -> Double {
        let rem = value.truncatingRemainder(dividingBy: 24.0)
        return rem < 0 ? rem + 24.0 : rem
    }

    private static func sinDeg(_ deg: Double) -> Double { sin(deg * .pi / 180.0) }
    private static func cosDeg(_ deg: Double) -> Double { cos(deg * .pi / 180.0) }
    private static func tanDeg(_ deg: Double) -> Double { tan(deg * .pi / 180.0) }
    private static func atanDeg(_ x: Double) -> Double { atan(x) * 180.0 / .pi }
    private static func acosDeg(_ x: Double) -> Double { acos(x) * 180.0 / .pi }
}
