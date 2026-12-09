import Foundation

public struct RGBMultipliers: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public static let neutral = RGBMultipliers(red: 1.0, green: 1.0, blue: 1.0)
    public static let pureRed = RGBMultipliers(red: 1.0, green: 0.0, blue: 0.0)

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0.0), 1.0)
        self.green = min(max(green, 0.0), 1.0)
        self.blue = min(max(blue, 0.0), 1.0)
    }
}

public enum ColorTemperature {
    public static let minKelvin: Double = 1000.0
    public static let maxKelvin: Double = 6500.0
    public static let minBrightness: Double = 0.10
    public static let maxBrightness: Double = 1.00

    // Reference unnormalized channels at 6500K so 6500K maps cleanly to (1, 1, 1).
    private static let refGreen6500: Double = 99.4708025861 * log(65.0) - 161.1195681661
    private static let refBlue6500: Double = 138.5177312231 * log(55.0) - 305.0447927307

    /// Converts a correlated color temperature in Kelvin (1000K–6500K) to normalized RGB multipliers.
    public static func rgbMultipliers(forKelvin kelvin: Double, pureRed: Bool = false) -> RGBMultipliers {
        if pureRed {
            return .pureRed
        }

        let clamped = min(max(kelvin, minKelvin), maxKelvin)
        let temp = clamped / 100.0

        let red = 1.0

        let rawGreen = 99.4708025861 * log(temp) - 161.1195681661
        let green = min(max(rawGreen / refGreen6500, 0.0), 1.0)

        let blue: Double
        if temp <= 19.0 {
            blue = 0.0
        } else {
            let rawBlue = 138.5177312231 * log(temp - 10.0) - 305.0447927307
            blue = min(max(rawBlue / refBlue6500, 0.0), 1.0)
        }

        return RGBMultipliers(red: red, green: green, blue: blue)
    }

    /// Clamps software dimming brightness to a safe floor so the display cannot be blacked out.
    public static func clampedBrightness(_ brightness: Double) -> Double {
        min(max(brightness, minBrightness), maxBrightness)
    }

    /// Builds a 256-entry linear gamma LUT for R, G, B channels combining color temperature and zero-PWM dimming.
    public static func gammaTables(
        kelvin: Double,
        pureRed: Bool,
        brightness: Double,
        tableSize: Int = 256
    ) -> (red: [Float], green: [Float], blue: [Float]) {
        let rgb = rgbMultipliers(forKelvin: kelvin, pureRed: pureRed)
        let dim = clampedBrightness(brightness)

        let rScale = Float(rgb.red * dim)
        let gScale = Float(rgb.green * dim)
        let bScale = Float(rgb.blue * dim)

        var rTable = [Float](repeating: 0, count: tableSize)
        var gTable = [Float](repeating: 0, count: tableSize)
        var bTable = [Float](repeating: 0, count: tableSize)

        let denom = Float(max(tableSize - 1, 1))
        for i in 0..<tableSize {
            let x = Float(i) / denom
            rTable[i] = x * rScale
            gTable[i] = x * gScale
            bTable[i] = x * bScale
        }

        return (rTable, gTable, bTable)
    }
}
