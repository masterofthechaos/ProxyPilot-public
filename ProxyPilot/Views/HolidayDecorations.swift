import SwiftUI

/// Icicle lights and light snow.
///
/// Drawn behind the content, so it shows in the gaps between cards and never covers
/// text or takes clicks. It animates only while the window is active, and holds still
/// with Reduce Motion on.
struct HolidayDecorations: View {
    let preset: ProxyPilotGradientPreset
    var lightsTopInset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorScheme) private var colorScheme

    /// Slow snow does not need more, and each frame redraws the whole window background.
    static let frameInterval: TimeInterval = 1.0 / 12.0

    var body: some View {
        if HolidaySeason.contains(Date()) {
            Group {
                if reduceMotion {
                    scene(at: 0)
                } else {
                    TimelineView(.animation(minimumInterval: Self.frameInterval, paused: !appearsActive)) { timeline in
                        scene(at: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func scene(at time: TimeInterval) -> some View {
        Canvas { context, size in
            drawSnow(in: context, size: size, time: time)
            var lights = context
            lights.translateBy(x: 0, y: lightsTopInset)
            drawIcicleLights(in: lights, size: size, time: time)
        }
    }

    // White snow disappears on a light window, so light mode uses a cool gray-blue.
    private var snowColor: Color {
        colorScheme == .dark ? .white : Color(proxyPilotHex: "#8FA6C4").vibrant(for: colorScheme)
    }

    private func drawSnow(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        for flake in HolidayScene.snowflakes(at: time, in: size) {
            context.fill(
                circle(at: flake.position, radius: flake.radius),
                with: .color(snowColor.opacity(flake.opacity))
            )
        }
    }

    private func drawIcicleLights(in context: GraphicsContext, size: CGSize, time: TimeInterval) {
        let wireColor = Color.secondary.opacity(0.35)
        var wire = Path()
        wire.move(to: CGPoint(x: 0, y: HolidayScene.wireY(at: 0)))
        for x in stride(from: CGFloat(4), through: size.width + 4, by: 4) {
            wire.addLine(to: CGPoint(x: x, y: HolidayScene.wireY(at: x)))
        }
        context.stroke(wire, with: .color(wireColor), lineWidth: 1)

        let warmWhite = Color(proxyPilotHex: colorScheme == .dark ? "#FFE9BF" : "#E0A93B")
            .vibrant(for: colorScheme)
        let schemeColors = preset.decorationColors(for: colorScheme)
        for (strandIndex, strand) in HolidayScene.icicleStrands(width: size.width).enumerated() {
            if let last = strand.bulbs.last {
                var drop = Path()
                drop.move(to: strand.anchor)
                drop.addLine(to: last)
                context.stroke(drop, with: .color(wireColor), lineWidth: 0.5)
            }
            // Every third strand picks up the chosen color scheme.
            let color = strandIndex.isMultiple(of: 3)
                ? schemeColors[(strandIndex / 3) % schemeColors.count]
                : warmWhite
            for (bulbIndex, bulb) in strand.bulbs.enumerated() {
                let brightness = HolidayScene.bulbBrightness(strand: strandIndex, bulb: bulbIndex, time: time)
                context.fill(circle(at: bulb, radius: 4), with: .color(color.opacity(0.16 * brightness)))
                context.fill(circle(at: bulb, radius: 1.5), with: .color(color.opacity(0.85 * brightness)))
            }
        }
    }
}

/// An occasional faint firework above the content, because opaque cards would hide it.
///
/// It takes no clicks, and the animation exists only for the few seconds of a burst.
/// Reduce Motion and inactive windows get none.
struct HolidayFireworks: View {
    let preset: ProxyPilotGradientPreset

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorScheme) private var colorScheme
    @State private var isLit = false

    private var canPlay: Bool { appearsActive && !reduceMotion }

    var body: some View {
        ZStack {
            if isLit && canPlay {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    Canvas { context, size in
                        if let firework = HolidayScene.firework(
                            at: timeline.date.timeIntervalSinceReferenceDate,
                            in: size,
                            isNewYear: HolidaySeason.isNewYear(timeline.date)
                        ) {
                            draw(firework, in: context)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: canPlay) { await runSchedule() }
    }

    private func runSchedule() async {
        isLit = false
        guard canPlay else { return }
        while !Task.isCancelled {
            let now = Date()
            let wait = HolidayScene.timeUntilNextFirework(
                at: now.timeIntervalSinceReferenceDate,
                isNewYear: HolidaySeason.isNewYear(now)
            )
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            guard HolidaySeason.contains(Date()) else { continue }
            isLit = true
            try? await Task.sleep(for: .seconds(HolidayScene.riseDuration + HolidayScene.burstDuration))
            isLit = false
        }
    }

    private func draw(_ firework: HolidayScene.Firework, in context: GraphicsContext) {
        let colors = preset.decorationColors(for: colorScheme)
        let peak = colorScheme == .dark ? 0.50 : 0.60

        switch firework.phase {
        case .rising(let progress):
            let eased = 1 - pow(1 - progress, 2)
            let y = firework.launchY + (firework.origin.y - firework.launchY) * eased
            var trail = Path()
            trail.move(to: CGPoint(x: firework.origin.x, y: y))
            trail.addLine(to: CGPoint(x: firework.origin.x, y: y + 14 * (1 - progress)))
            context.stroke(trail, with: .color(colors[0].opacity(peak * 0.5)), lineWidth: 1)

        case .bursting(let progress):
            let spread = firework.radius * (1 - pow(1 - progress, 3))
            let fade = peak * pow(1 - progress, 1.4)
            let gravity = 18 * progress * progress
            for spark in 0..<HolidayScene.sparkCount {
                let angle = Double(spark) / Double(HolidayScene.sparkCount) * 2 * .pi
                let reach = spread * (0.72 + 0.28 * HolidayScene.unit(spark, salt: firework.index))
                let tip = CGPoint(
                    x: firework.origin.x + cos(angle) * reach,
                    y: firework.origin.y + sin(angle) * reach + gravity
                )
                let tail = CGPoint(
                    x: firework.origin.x + cos(angle) * reach * 0.82,
                    y: firework.origin.y + sin(angle) * reach * 0.82 + gravity * 0.8
                )
                let color = colors[spark % colors.count].opacity(fade)
                var streak = Path()
                streak.move(to: tail)
                streak.addLine(to: tip)
                context.stroke(streak, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                context.fill(circle(at: tip, radius: 1.3), with: .color(color))
            }
        }
    }
}

private func circle(at center: CGPoint, radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(
        x: center.x - radius,
        y: center.y - radius,
        width: radius * 2,
        height: radius * 2
    ))
}
