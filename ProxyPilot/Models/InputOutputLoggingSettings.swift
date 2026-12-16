import Foundation

enum InputOutputLoggingRetention: String, CaseIterable, Identifiable {
    case untilQuit
    case thirtyMinutes
    case oneHour
    case twoHours
    case sixHours
    case twelveHours
    case twentyFourHoursDefault
    case sevenDays
    case thirtyDays
    // Older preferences may still contain this raw value.
    case twentyFourHoursMaximum

    static var pickerOptions: [Self] {
        allCases.filter { $0 != .twentyFourHoursMaximum }
    }

    var id: Self { self }

    var pickerSelection: Self {
        self == .twentyFourHoursMaximum ? .twentyFourHoursDefault : self
    }

    var title: String {
        switch self {
        case .twentyFourHoursDefault, .twentyFourHoursMaximum:
            return "24 hours (default)"
        case .untilQuit:
            return "Until I quit ProxyPilot"
        case .thirtyMinutes:
            return "30 minutes"
        case .oneHour:
            return "1 hour"
        case .twoHours:
            return "2 hours"
        case .sixHours:
            return "6 hours"
        case .twelveHours:
            return "12 hours"
        case .sevenDays:
            return "7 days"
        case .thirtyDays:
            return "30 days"
        }
    }

    var helperText: String {
        switch self {
        case .twentyFourHoursDefault, .twentyFourHoursMaximum:
            return "ProxyPilot will delete any saved inputs or outputs after 24 hours."
        case .untilQuit:
            return "ProxyPilot will delete any saved inputs or outputs when you close the app."
        case .thirtyMinutes:
            return "ProxyPilot will delete any saved inputs or outputs after 30 minutes."
        case .oneHour:
            return "ProxyPilot will delete any saved inputs or outputs after 1 hour."
        case .twoHours:
            return "ProxyPilot will delete any saved inputs or outputs after 2 hours."
        case .sixHours:
            return "ProxyPilot will delete any saved inputs or outputs after 6 hours."
        case .twelveHours:
            return "ProxyPilot will delete any saved inputs or outputs after 12 hours."
        case .sevenDays:
            return "ProxyPilot will delete any saved inputs or outputs after 7 days."
        case .thirtyDays:
            return "ProxyPilot will delete any saved inputs or outputs after 30 days."
        }
    }

    var durationSeconds: TimeInterval? {
        switch self {
        case .untilQuit:
            return nil
        case .thirtyMinutes:
            return 30 * 60
        case .oneHour:
            return 60 * 60
        case .twoHours:
            return 2 * 60 * 60
        case .sixHours:
            return 6 * 60 * 60
        case .twelveHours:
            return 12 * 60 * 60
        case .twentyFourHoursDefault, .twentyFourHoursMaximum:
            return 24 * 60 * 60
        case .sevenDays:
            return 7 * 24 * 60 * 60
        case .thirtyDays:
            return 30 * 24 * 60 * 60
        }
    }
}
