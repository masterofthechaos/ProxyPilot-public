import CoreGraphics
import Foundation

/// The dates holiday decorations appear, in the user's own time zone.
enum HolidaySeason {
    /// December 1 through January 6.
    static func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = monthAndDay(of: date, calendar: calendar)
        return parts.month == 12 || (parts.month == 1 && parts.day <= 6)
    }

    /// New Year's Eve and New Year's Day get fireworks more often.
    static func isNewYear(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = monthAndDay(of: date, calendar: calendar)
        return (parts.month == 12 && parts.day == 31) || (parts.month == 1 && parts.day == 1)
    }

    /// The season is Gregorian even when the user's calendar is not.
    private static func monthAndDay(of date: Date, calendar: Calendar) -> (month: Int, day: Int) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return (gregorian.component(.month, from: date), gregorian.component(.day, from: date))
    }
}

/// Geometry for the decorations. Every value is a pure function of time and size,
/// so the view holds no particle state.
enum HolidayScene {
    struct Snowflake: Equatable {
        let position: CGPoint
        let radius: CGFloat
        let opacity: Double
    }

    struct IcicleStrand: Equatable {
        let anchor: CGPoint
        let bulbs: [CGPoint]
    }

    struct Firework: Equatable {
        enum Phase: Equatable {
            case rising(progress: Double)
            case bursting(progress: Double)
        }
        let index: Int
        let origin: CGPoint
        let launchY: CGFloat
        let radius: CGFloat
        let phase: Phase
    }

    static let fireworkInterval: TimeInterval = 20
    static let newYearFireworkInterval: TimeInterval = 7
    static let riseDuration: TimeInterval = 1.1
    static let burstDuration: TimeInterval = 2.0
    static let sparkCount = 22

    /// Repeatable value in 0..<1 for an item, so layout never flickers between frames.
    static func unit(_ index: Int, salt: Int) -> Double {
        var value = UInt64(bitPattern: Int64((index &* 73_856_093) ^ (salt &* 19_349_663)))
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        value ^= value >> 31
        return Double(value >> 11) / Double(UInt64(1) << 53)
    }

    /// Sparse on purpose: about one flake per 16,000 square points, never more than 90.
    static func snowflakeCount(in size: CGSize) -> Int {
        guard size.width > 0, size.height > 0 else { return 0 }
        return min(90, max(12, Int(size.width * size.height / 16_000)))
    }

    static func snowflakes(at time: TimeInterval, in size: CGSize) -> [Snowflake] {
        (0..<snowflakeCount(in: size)).map { index in
            let depth = unit(index, salt: 1)
            let radius = 1.0 + depth * 1.8
            let speed = 12.0 + depth * 18.0
            let travel = Double(size.height) + radius * 2
            let y = (unit(index, salt: 2) * travel + time * speed)
                .truncatingRemainder(dividingBy: travel) - radius
            let sway = sin(time * (0.25 + unit(index, salt: 3) * 0.35) + unit(index, salt: 4) * 2 * .pi)
            let x = unit(index, salt: 5) * Double(size.width) + sway * 10
            return Snowflake(
                position: CGPoint(x: x, y: y),
                radius: radius,
                opacity: 0.30 + depth * 0.40
            )
        }
    }

    static func icicleStrands(width: CGFloat) -> [IcicleStrand] {
        let spacing: CGFloat = 24
        guard width > 0 else { return [] }
        return (0...Int(width / spacing)).map { index in
            let x = CGFloat(index) * spacing + spacing / 2
            let anchor = CGPoint(x: x, y: wireY(at: x))
            let bulbCount = 1 + Int(unit(index, salt: 6) * 4)
            let bulbs = (1...bulbCount).map { CGPoint(x: x, y: anchor.y + CGFloat($0) * 7) }
            return IcicleStrand(anchor: anchor, bulbs: bulbs)
        }
    }

    /// The wire sags gently between clips.
    static func wireY(at x: CGFloat) -> CGFloat {
        2 + 4 * abs(sin(x / 120 * .pi))
    }

    /// Slow twinkle between dim and lit.
    static func bulbBrightness(strand: Int, bulb: Int, time: TimeInterval) -> Double {
        let seed = strand &* 31 &+ bulb
        let wave = sin(time * (0.6 + unit(seed, salt: 7) * 0.8) + unit(seed, salt: 8) * 2 * .pi)
        return 0.65 + 0.35 * wave
    }

    static func timeUntilNextFirework(at time: TimeInterval, isNewYear: Bool) -> TimeInterval {
        let interval = isNewYear ? newYearFireworkInterval : fireworkInterval
        return ((time / interval).rounded(.down) + 1) * interval - time
    }

    /// At most one firework at a time, with a quiet gap between them.
    static func firework(at time: TimeInterval, in size: CGSize, isNewYear: Bool) -> Firework? {
        guard size.width > 0, size.height > 0 else { return nil }
        let interval = isNewYear ? newYearFireworkInterval : fireworkInterval
        let index = Int((time / interval).rounded(.down))
        let elapsed = time - Double(index) * interval
        let phase: Firework.Phase
        if elapsed < riseDuration {
            phase = .rising(progress: elapsed / riseDuration)
        } else if elapsed < riseDuration + burstDuration {
            phase = .bursting(progress: (elapsed - riseDuration) / burstDuration)
        } else {
            return nil
        }
        return Firework(
            index: index,
            origin: CGPoint(
                x: size.width * (0.15 + 0.70 * unit(index, salt: 9)),
                y: size.height * (0.14 + 0.28 * unit(index, salt: 10))
            ),
            launchY: size.height,
            radius: 46 + 34 * unit(index, salt: 11),
            phase: phase
        )
    }
}
