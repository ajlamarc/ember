import Foundation

public enum DisplayPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case day
    case evening
    case night
    case pureRed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: return "Day"
        case .evening: return "Evening"
        case .night: return "Night"
        case .pureRed: return "Pure Red"
        }
    }

    public var subtitle: String {
        switch self {
        case .day: return "3400K"
        case .evening: return "1900K"
        case .night: return "1200K"
        case .pureRed: return "Red only"
        }
    }

    public var symbolName: String {
        switch self {
        case .day: return "sun.max.fill"
        case .evening: return "sunset.fill"
        case .night: return "moon.fill"
        case .pureRed: return "flame.fill"
        }
    }

    public var kelvin: Double {
        switch self {
        case .day: return 3400
        case .evening: return 1900
        case .night: return 1200
        case .pureRed: return 1000
        }
    }

    public var isPureRed: Bool {
        self == .pureRed
    }

    public var brightness: Double {
        switch self {
        case .day: return 1.0
        case .evening: return 0.85
        case .night: return 0.65
        case .pureRed: return 0.50
        }
    }
}
