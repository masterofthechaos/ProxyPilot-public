import XCTest
@testable import ProxyPilot

final class HolidaySceneTests: XCTestCase {
    private let size = CGSize(width: 840, height: 1800)

    private var newYork: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        newYork.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testSeasonBoundaries() {
        XCTAssertFalse(HolidaySeason.contains(date(2026, 11, 30, hour: 23), calendar: newYork))
        XCTAssertTrue(HolidaySeason.contains(date(2026, 12, 1, hour: 0), calendar: newYork))
        XCTAssertTrue(HolidaySeason.contains(date(2027, 1, 6, hour: 23), calendar: newYork))
        XCTAssertFalse(HolidaySeason.contains(date(2027, 1, 7, hour: 0), calendar: newYork))
        XCTAssertFalse(HolidaySeason.contains(date(2027, 7, 4), calendar: newYork))
    }

    func testSeasonIgnoresTheUsersCalendarSystem() {
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = newYork.timeZone
        XCTAssertTrue(HolidaySeason.contains(date(2026, 12, 24), calendar: hebrew))
    }

    func testNewYearDays() {
        XCTAssertFalse(HolidaySeason.isNewYear(date(2026, 12, 30), calendar: newYork))
        XCTAssertTrue(HolidaySeason.isNewYear(date(2026, 12, 31), calendar: newYork))
        XCTAssertTrue(HolidaySeason.isNewYear(date(2027, 1, 1), calendar: newYork))
        XCTAssertFalse(HolidaySeason.isNewYear(date(2027, 1, 2), calendar: newYork))
    }

    func testSnowStaysSparseAndInBounds() {
        XCTAssertEqual(HolidayScene.snowflakeCount(in: .zero), 0)
        XCTAssertEqual(HolidayScene.snowflakeCount(in: CGSize(width: 5000, height: 5000)), 90)
        for time in [0, 1_000.5, 820_000_000.25] {
            for flake in HolidayScene.snowflakes(at: time, in: size) {
                XCTAssertTrue((-flake.radius...size.height + flake.radius).contains(flake.position.y))
                XCTAssertTrue((-10...size.width + 10).contains(flake.position.x))
                XCTAssertLessThanOrEqual(flake.opacity, 0.70)
            }
        }
    }

    func testSnowFallsDownward() {
        let before = HolidayScene.snowflakes(at: 100, in: size)
        let after = HolidayScene.snowflakes(at: 100.05, in: size)
        let falling = zip(before, after).filter { $1.position.y > $0.position.y }.count
        XCTAssertGreaterThan(falling, before.count * 9 / 10)
    }

    func testIcicleLightsStayWithinTheTitlebar() {
        XCTAssertTrue(HolidayScene.icicleStrands(width: 0).isEmpty)
        let strands = HolidayScene.icicleStrands(width: size.width)
        XCTAssertTrue(strands.allSatisfy { !$0.bulbs.isEmpty })
        XCTAssertLessThan(strands.flatMap(\.bulbs).map(\.y).max() ?? .infinity, 40)
    }

    func testNextFireworkIsAlwaysAheadAndLandsOnALaunch() {
        for isNewYear in [false, true] {
            for time in [0, 3.3, 19.99, 820_000_000.25] {
                let wait = HolidayScene.timeUntilNextFirework(at: time, isNewYear: isNewYear)
                XCTAssertGreaterThan(wait, 0)
                XCTAssertNotNil(HolidayScene.firework(at: time + wait + 0.01, in: size, isNewYear: isNewYear))
            }
        }
    }

    func testFireworksLeaveAQuietGap() throws {
        let start = HolidayScene.fireworkInterval * 1_000
        let rising = try XCTUnwrap(HolidayScene.firework(at: start + 0.5, in: size, isNewYear: false))
        guard case .rising = rising.phase else { return XCTFail("Expected rising") }
        let burst = try XCTUnwrap(HolidayScene.firework(at: start + 1.5, in: size, isNewYear: false))
        guard case .bursting = burst.phase else { return XCTFail("Expected bursting") }
        XCTAssertEqual(rising.origin, burst.origin)
        XCTAssertNil(HolidayScene.firework(at: start + 4, in: size, isNewYear: false))
        XCTAssertNil(HolidayScene.firework(at: start + 19.9, in: size, isNewYear: false))
    }
}
