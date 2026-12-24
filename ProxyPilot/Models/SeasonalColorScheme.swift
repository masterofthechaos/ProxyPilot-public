import Foundation

/// Date-gated feature flag for the 2026-27 holiday color schemes.
///
/// While a window is open the seasonal scheme is shown in place of the saved one.
/// The saved choice is never rewritten, so it simply returns when the season ends.
/// Choosing a scheme in Customization opts out for the rest of the season.
enum SeasonalColorSchemeFlag {
    static let optOutDefaultsKey = "proxypilot.customization.seasonalScheme2026OptOut"

    private struct Window {
        let preset: ProxyPilotGradientPreset
        let start: DateComponents
        /// Exclusive, at local midnight.
        let end: DateComponents
    }

    private static let windows = [
        // Red and green through 11:59 p.m. on December 26.
        Window(
            preset: .evergreen,
            start: DateComponents(year: 2026, month: 12, day: 1),
            end: DateComponents(year: 2026, month: 12, day: 27)
        ),
        // Gold until January 7.
        Window(
            preset: .gilded,
            start: DateComponents(year: 2026, month: 12, day: 27),
            end: DateComponents(year: 2027, month: 1, day: 7)
        )
    ]

    /// The scheme the calendar calls for, in the user's time zone. Nil out of season.
    static func scheduledPreset(at date: Date, timeZone: TimeZone = .current) -> ProxyPilotGradientPreset? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return windows.first { window in
            guard let start = calendar.date(from: window.start),
                  let end = calendar.date(from: window.end) else { return false }
            return date >= start && date < end
        }?.preset
    }

    /// The scheme to show instead of the saved one, or nil to use the saved one.
    static func activePreset(
        defaults: UserDefaults,
        at date: Date = Date(),
        timeZone: TimeZone = .current
    ) -> ProxyPilotGradientPreset? {
        guard !defaults.bool(forKey: optOutDefaultsKey) else { return nil }
        return scheduledPreset(at: date, timeZone: timeZone)
    }
}
