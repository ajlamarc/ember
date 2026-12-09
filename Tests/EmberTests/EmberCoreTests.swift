import Foundation
import Testing
@testable import EmberCore

@Suite("Color Temperature & Gamma LUT Tests")
struct ColorTemperatureTests {
    @Test("6500K maps to neutral white (1, 1, 1)")
    func neutralAt6500K() {
        let rgb = ColorTemperature.rgbMultipliers(forKelvin: 6500)
        #expect(abs(rgb.red - 1.0) < 0.001)
        #expect(abs(rgb.green - 1.0) < 0.001)
        #expect(abs(rgb.blue - 1.0) < 0.001)
    }

    @Test("1900K and below eliminate blue completely")
    func zeroBlueAt1900KAndBelow() {
        for kelvin in [1900.0, 1500.0, 1200.0, 1000.0] {
            let rgb = ColorTemperature.rgbMultipliers(forKelvin: kelvin)
            #expect(rgb.blue == 0.0)
            #expect(rgb.red == 1.0)
            #expect(rgb.green > 0.0 && rgb.green < 1.0)
        }
    }

    @Test("Green and blue decrease monotonically as Kelvin drops")
    func monotonicWarming() {
        let temps = [6500.0, 4500.0, 3400.0, 2700.0, 1900.0, 1200.0, 1000.0]
        let results = temps.map { ColorTemperature.rgbMultipliers(forKelvin: $0) }
        for i in 1..<results.count {
            #expect(results[i].green < results[i - 1].green)
            #expect(results[i].blue <= results[i - 1].blue)
        }
    }

    @Test("Pure Red mode zeroes green and blue across all brightness levels")
    func pureRedZeroesGreenAndBlue() {
        let tables = ColorTemperature.gammaTables(kelvin: 6500, pureRed: true, brightness: 0.5)
        #expect(tables.red.count == 256)
        #expect(tables.green.allSatisfy { $0 == 0.0 })
        #expect(tables.blue.allSatisfy { $0 == 0.0 })
        #expect(abs(tables.red.last! - 0.5) < 0.001)
    }

    @Test("Brightness clamps to safe 10% floor")
    func brightnessFloor() {
        #expect(ColorTemperature.clampedBrightness(0.0) == 0.10)
        #expect(ColorTemperature.clampedBrightness(-0.5) == 0.10)
        #expect(ColorTemperature.clampedBrightness(1.5) == 1.00)
    }
}

@Suite("Solar Calculator & Circadian Schedule Tests")
struct SolarScheduleTests {
    @Test("New York winter sunrise and sunset are within expected local windows")
    func newYorkWinterSolarTimes() {
        let tz = TimeZone(identifier: "America/New_York")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!

        let times = SolarCalculator.solarTimes(for: date, latitude: 40.7128, longitude: -74.0060, timeZone: tz)
        let riseHour = cal.component(.hour, from: times.sunrise)
        let setHour = cal.component(.hour, from: times.sunset)

        // NYC on Dec 9: sunrise ~7:08 AM, sunset ~4:29 PM
        #expect(riseHour == 7)
        #expect(setHour == 16)
        #expect(times.sunrise < times.sunset)
    }

    @Test("Tokyo winter sunrise and sunset handle positive UTC offset across day boundary")
    func tokyoWinterSolarTimes() {
        let tz = TimeZone(identifier: "Asia/Tokyo")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!

        let times = SolarCalculator.solarTimes(for: date, latitude: 35.6762, longitude: 139.6503, timeZone: tz)
        let riseHour = cal.component(.hour, from: times.sunrise)
        let setHour = cal.component(.hour, from: times.sunset)

        // Tokyo on Dec 9: sunrise ~6:39 AM, sunset ~4:28 PM
        #expect(riseHour == 6)
        #expect(setHour == 16)
        #expect(times.sunrise < times.sunset)
    }

    @Test("Circadian schedule transitions through Day -> Evening -> Night -> Pure Red")
    func circadianTransitions() {
        let cal = Calendar(identifier: .gregorian)
        let sunrise = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 7, minute: 0))!
        let sunset = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 17, minute: 0))!
        let solar = SolarTimes(sunrise: sunrise, sunset: sunset)

        // Pre-dawn (5:00 AM) -> Pure Red
        #expect(CircadianSchedule.preset(for: sunrise.addingTimeInterval(-7200), solarTimes: solar) == .pureRed)
        // Midday (12:00 PM) -> Day
        #expect(CircadianSchedule.preset(for: sunrise.addingTimeInterval(5 * 3600), solarTimes: solar) == .day)
        // Golden hour (4:30 PM, 30m before sunset) -> Evening
        #expect(CircadianSchedule.preset(for: sunset.addingTimeInterval(-1800), solarTimes: solar) == .evening)
        // Early evening (5:30 PM, 30m after sunset) -> Evening
        #expect(CircadianSchedule.preset(for: sunset.addingTimeInterval(1800), solarTimes: solar) == .evening)
        // After dark (6:30 PM, 1.5h after sunset) -> Night
        #expect(CircadianSchedule.preset(for: sunset.addingTimeInterval(5400), solarTimes: solar) == .night)
        // Late night (8:00 PM, 3h after sunset) -> Pure Red
        #expect(CircadianSchedule.preset(for: sunset.addingTimeInterval(3 * 3600), solarTimes: solar) == .pureRed)
    }
}
