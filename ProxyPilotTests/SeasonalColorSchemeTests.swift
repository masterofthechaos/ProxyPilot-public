import XCTest
@testable import ProxyPilot

@MainActor
final class SeasonalColorSchemeTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "SeasonalColorSchemeTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        setenv("PROXYPILOT_KEYCHAIN_SERVICE", "proxypilot.tests.\(suiteName!)", 1)
        setenv("PROXYPILOT_LEGACY_KEYCHAIN_SERVICE", "proxypilot.tests.legacy.\(suiteName!)", 1)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suiteName)
        unsetenv("PROXYPILOT_KEYCHAIN_SERVICE")
        unsetenv("PROXYPILOT_LEGACY_KEYCHAIN_SERVICE")
        super.tearDown()
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0,
        zone: TimeZone = .current
    ) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second
        ))!
    }

    func testScheduleBoundariesFollowLocalTime() {
        for identifier in ["America/New_York", "Asia/Tokyo", "Pacific/Honolulu"] {
            let zone = TimeZone(identifier: identifier)!
            func preset(_ date: Date) -> ProxyPilotGradientPreset? {
                SeasonalColorSchemeFlag.scheduledPreset(at: date, timeZone: zone)
            }
            XCTAssertNil(preset(date(2026, 11, 30, 23, 59, 59, zone: zone)))
            XCTAssertEqual(preset(date(2026, 12, 24, zone: zone)), .evergreen)
            XCTAssertEqual(preset(date(2026, 12, 26, 23, 59, 59, zone: zone)), .evergreen)
            XCTAssertEqual(preset(date(2026, 12, 27, zone: zone)), .gilded)
            XCTAssertEqual(preset(date(2027, 1, 6, 23, 59, 59, zone: zone)), .gilded)
            XCTAssertNil(preset(date(2027, 1, 7, zone: zone)))
            XCTAssertNil(preset(date(2027, 12, 24, zone: zone)))
        }
    }

    func testSeasonNeverRewritesTheSavedChoiceAndReturnsToIt() {
        defaults.set("sunset", forKey: ProxyPilotGradientPreset.defaultsKey)
        let vm = AppViewModel(defaults: defaults)

        vm.refreshSeasonalColorScheme(now: date(2026, 12, 24))
        XCTAssertEqual(vm.activeGradientPreset, .evergreen)
        vm.refreshSeasonalColorScheme(now: date(2026, 12, 27))
        XCTAssertEqual(vm.activeGradientPreset, .gilded)
        XCTAssertEqual(defaults.string(forKey: ProxyPilotGradientPreset.defaultsKey), "sunset")

        vm.refreshSeasonalColorScheme(now: date(2027, 1, 7))
        XCTAssertEqual(vm.activeGradientPreset, .sunset)
    }

    func testChoosingASchemeWinsForTheRestOfTheSeason() {
        let vm = AppViewModel(defaults: defaults)
        vm.refreshSeasonalColorScheme(now: date(2026, 12, 24))
        vm.chooseGradientPreset(.violet, now: date(2026, 12, 24))
        XCTAssertEqual(vm.activeGradientPreset, .violet)

        let relaunched = AppViewModel(defaults: defaults)
        relaunched.refreshSeasonalColorScheme(now: date(2026, 12, 28))
        XCTAssertEqual(relaunched.activeGradientPreset, .violet)
    }

    func testChoosingASchemeOutOfSeasonDoesNotOptOut() {
        let vm = AppViewModel(defaults: defaults)
        vm.refreshSeasonalColorScheme(now: date(2026, 11, 1))
        vm.chooseGradientPreset(.sunset, now: date(2026, 11, 1))
        XCTAssertEqual(vm.activeGradientPreset, .sunset)
        vm.refreshSeasonalColorScheme(now: date(2026, 12, 24))
        XCTAssertEqual(vm.activeGradientPreset, .evergreen)
    }

    func testResettingViewsRestoresTheSeasonalDefault() {
        let vm = AppViewModel(defaults: defaults)
        vm.refreshSeasonalColorScheme(now: date(2026, 12, 24))
        vm.chooseGradientPreset(.sunset, now: date(2026, 12, 24))
        vm.resetAllViewCustomizations()
        XCTAssertFalse(defaults.bool(forKey: SeasonalColorSchemeFlag.optOutDefaultsKey))
        vm.refreshSeasonalColorScheme(now: date(2026, 12, 24))
        XCTAssertEqual(vm.activeGradientPreset, .evergreen)
    }
}
