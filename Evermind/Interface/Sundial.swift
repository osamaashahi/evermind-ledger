import SwiftUI

/// The outer limb is a semicircle. The signed width of the terminator
/// moves it across the disk from crescent through quarter to gibbous.
struct MoonPhaseShape: Shape {
    let fraction: Double
    let waxing: Bool

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let outer = waxing ? radius : -radius
        let inner = outer * CGFloat(1 - 2 * fraction)
        let k: CGFloat = 0.55228475
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + x, y: rect.midY + y)
        }
        var path = Path()
        path.move(to: p(0, -radius))
        path.addCurve(to: p(outer, 0), control1: p(k * outer, -radius), control2: p(outer, -k * radius))
        path.addCurve(to: p(0, radius), control1: p(outer, k * radius), control2: p(k * outer, radius))
        path.addCurve(to: p(inner, 0), control1: p(k * inner, radius), control2: p(inner, k * radius))
        path.addCurve(to: p(0, -radius), control1: p(inner, -k * radius), control2: p(k * inner, -radius))
        path.closeSubpath()
        return path
    }
}

struct Sundial: View {
    let phase: LunarPhase
    let scrubbing: Bool

    init(day: String) {
        self.init(phase: LunarPhase(day: day), scrubbing: false)
    }

    init(phase: LunarPhase, scrubbing: Bool) {
        self.phase = phase
        self.scrubbing = scrubbing
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: Position?

    private struct Position: Equatable {
        var hand: Double
        var light: Double

        init(_ phase: LunarPhase, night: Bool) {
            hand = night ? phase.lunation : phase.solarTurn
            light = phase.waxing ? phase.fraction : 2 - phase.fraction
        }

        // Cross midnight and the new moon along the short arc.
        func nearest(to old: Self) -> Self {
            var result = self
            result.hand += (old.hand - hand).rounded()
            result.light += 2 * ((old.light - light) / 2).rounded()
            return result
        }
    }

    var body: some View {
        let night = scheme == .dark
        let target = Position(phase, night: night)
        let current = position ?? target
        DialFace(night: night, hand: current.hand, light: current.light)
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
            .onAppear { position = target }
            .onChange(of: target) { old, new in
                withAnimation(reduceMotion || scrubbing ? nil : .easeOut(duration: 0.34)) {
                    position = new.nearest(to: position ?? old)
                }
            }
    }
}

private struct DialFace: View, Animatable {
    let night: Bool
    var hand: Double
    var light: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(hand, light) }
        set { hand = newValue.first; light = newValue.second }
    }

    private var pigment: Color { night ? rgb(0xDEC28A) : rgb(0xAA5029) }

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 128
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            drawRings(in: context)
            if night { drawMoon(in: context) } else { drawSun(in: context) }
            context.rotate(by: .radians(hand * 2 * .pi))
            context.translateBy(x: 0, y: -50.8)
            context.fill(disk(4.05), with: .color(.conversation))
            context.stroke(disk(4.05), with: .color(pigment), lineWidth: 0.9)
            context.fill(disk(2.25), with: .color(.journalAccent))
            context.fill(polygon([(0, 4.8), (-1.9, 8.8), (0, 10.8), (1.9, 8.8)]), with: .color(pigment))
        }
    }

    private func drawRings(in context: GraphicsContext) {
        let glow = Gradient(colors: [pigment.opacity(0.21), pigment.opacity(0.11), pigment.opacity(0)])
        context.fill(disk(59), with: .radialGradient(glow, center: .zero, startRadius: 0, endRadius: 59))
        context.stroke(disk(50.8), with: .color(pigment.opacity(0.68)), lineWidth: 0.6)
        context.stroke(disk(45.2), with: .color(pigment.opacity(0.8)), lineWidth: 0.6)
        context.stroke(disk(42.6), with: .color(pigment.opacity(0.39)),
                       style: StrokeStyle(lineWidth: 0.9, lineCap: .round, dash: [0.1, 2.5]))
        context.stroke(DialPrint.shared.ticks, with: .color(pigment.opacity(0.55)), lineWidth: 0.6)
        context.stroke(DialPrint.shared.hours, with: .color(pigment), lineWidth: 0.83)
        context.stroke(DialPrint.shared.axes, with: .color(pigment.opacity(0.65)), lineWidth: 0.6)
        var tilted = context
        tilted.rotate(by: .degrees(-28))
        let ellipse = Path(ellipseIn: CGRect(x: -61, y: -18, width: 122, height: 36))
        tilted.stroke(ellipse, with: .color(pigment.opacity(0.77)), lineWidth: 0.6)
    }

    private func drawSun(in base: GraphicsContext) {
        var context = base
        context.scaleBy(x: 1.07, y: 1.07)
        let art = DialPrint.shared
        context.fill(art.rays, with: .color(pigment))
        context.stroke(art.rays, with: .color(pigment), lineWidth: 0.21)
        context.stroke(disk(27.8), with: .color(pigment), lineWidth: 0.7)
        let gradient = Gradient(colors: [rgb(0xCE5B2F), rgb(0xDF7836), rgb(0xEDAC59)])
        context.fill(disk(27), with: .linearGradient(gradient, startPoint: CGPoint(x: -27, y: -27),
                                                    endPoint: CGPoint(x: -15, y: 27)))
        context.clip(to: disk(27))
        context.stroke(art.latitudes, with: .color(rgb(0x8E3720).opacity(0.52)), lineWidth: 0.53)
        context.stroke(art.grain, with: .color(rgb(0xFEE6B4).opacity(0.48)), lineWidth: 0.57)
    }

    private func drawMoon(in base: GraphicsContext) {
        var context = base
        context.fill(DialPrint.shared.stars, with: .color(pigment))
        context.stroke(DialPrint.shared.dust, with: .color(pigment.opacity(0.57)),
                       style: StrokeStyle(lineWidth: 0.86, lineCap: .round))
        context.scaleBy(x: 1.1, y: 1.1)
        let gradient = Gradient(colors: [rgb(0x31423D), rgb(0x25332E)])
        context.fill(disk(27), with: .radialGradient(gradient, center: CGPoint(x: -2.7, y: -4.3),
                                                    startRadius: 0, endRadius: 32))
        drawSurface(in: context, tint: rgb(0x92A69A).opacity(0.43))
        let cycle = light - 2 * floor(light / 2)
        let moon = MoonPhaseShape(fraction: min(cycle, 2 - cycle), waxing: cycle <= 1)
        var lit = context
        lit.clip(to: moon.path(in: CGRect(x: -27, y: -27, width: 54, height: 54)))
        lit.fill(disk(27), with: .color(rgb(0xFFEDBC)))
        drawSurface(in: lit, tint: rgb(0x8C6F41))
        context.stroke(disk(27), with: .color(rgb(0xFFE3A1).opacity(0.87)), lineWidth: 0.72)
    }

    private func drawSurface(in base: GraphicsContext, tint: Color) {
        var context = base
        let art = DialPrint.shared
        context.clip(to: disk(27))
        context.fill(art.seas, with: .color(tint.opacity(0.39)))
        context.stroke(art.shadow, with: .color(tint.opacity(0.38)), lineWidth: 0.32)
        context.stroke(art.grain, with: .color(tint.opacity(0.39)), lineWidth: 0.57)
        context.fill(art.craters, with: .color(tint.opacity(0.48)))
        context.translateBy(x: 0.35, y: -0.4)
        context.stroke(art.craters, with: .color(tint.opacity(0.66)), lineWidth: 0.45)
    }
}

private func rgb(_ value: UInt32) -> Color {
    Color(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255,
          blue: Double(value & 255) / 255)
}

private func disk(_ radius: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
}

private func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
    var path = Path()
    path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
    path.closeSubpath()
    return path
}

/// Fixed 128-point engraving. Keeping the paths independent of the date
/// avoids regenerating hundreds of marks when scrubbing or changing theme.
private struct DialPrint {
    static let shared = DialPrint()

    var ticks = Path(), hours = Path(), axes = Path(), rays = Path()
    var latitudes = Path(), shadow = Path(), grain = Path()
    var stars = Path(), dust = Path(), seas = Path(), craters = Path()

    private init() {
        var seed: UInt32 = 72911
        func random() -> CGFloat {
            seed = 1_664_525 &* seed &+ 1_013_904_223
            return CGFloat(seed) / 4_294_967_296
        }
        func radial(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
            CGPoint(x: radius * sin(angle), y: -radius * cos(angle))
        }
        for i in 0..<120 {
            let angle = CGFloat(i) * .pi / 60
            if i.isMultiple(of: 10) {
                hours.move(to: radial(46, angle))
                hours.addLine(to: radial(i.isMultiple(of: 30) ? 55 : 51, angle))
            } else {
                ticks.move(to: radial(i.isMultiple(of: 5) ? 46.5 : 48, angle))
                ticks.addLine(to: radial(i.isMultiple(of: 5) ? 50 : 49.2, angle))
            }
        }
        for i in 0..<4 {
            let angle = CGFloat(i) * .pi / 2
            axes.move(to: radial(30, angle))
            axes.addLine(to: radial(58, angle))
        }
        for i in 0..<96 {
            let angle = CGFloat(i) * .pi / 48
            let length: CGFloat = i.isMultiple(of: 4) ? 40 : (i.isMultiple(of: 2) ? 37 : 33)
            let tip = radial(length - random() * 2.8, angle)
            rays.move(to: radial(29.5 + random() * 0.8, angle - 0.007))
            rays.addLine(to: tip)
            rays.addLine(to: radial(29.5 + random() * 0.8, angle + 0.007))
            rays.closeSubpath()
        }
        for i in 0..<48 {
            let y = -27 + CGFloat(i) * 1.15
            let x = sqrt(max(0, 729 - y * y))
            latitudes.move(to: CGPoint(x: -x, y: y))
            latitudes.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: 0, y: y * 1.15))
            let h = -26 + CGFloat(i) * 1.1
            shadow.move(to: CGPoint(x: -27, y: h + 6))
            shadow.addLine(to: CGPoint(x: 27, y: h - 6))
        }
        for _ in 0..<530 {
            let radius = sqrt(random()) * 26.6
            let angle = 2 * CGFloat.pi * random()
            let x = radius * cos(angle), y = radius * sin(angle)
            grain.move(to: CGPoint(x: x, y: y))
            grain.addLine(to: CGPoint(x: x + random() * 0.95 + 0.14, y: y))
        }
        for _ in 0..<94 {
            let angle = 2 * CGFloat.pi * random()
            let point = radial(31 + 26 * random(), angle)
            dust.move(to: point)
            dust.addLine(to: CGPoint(x: point.x + 0.1, y: point.y))
        }
        let sky: [(CGFloat, CGFloat, CGFloat)] = [
            (-47, -30, 3.5), (-37, 38, 1.9), (-53, 19, 1.4), (-33, -20, 1.8), (34, 11, 2.2),
            (40, -34, 2.8), (48, 30, 3.6), (30, -47, 1.8), (22, -33, 1.1), (-9, 36, 1.2)
        ]
        for (x, y, r) in sky {
            stars.addPath(polygon([(x, y - r), (x + 0.15*r, y - 0.15*r), (x + 0.82*r, y),
                                   (x + 0.15*r, y + 0.15*r), (x, y + r), (x - 0.15*r, y + 0.15*r),
                                   (x - 0.82*r, y), (x - 0.15*r, y - 0.15*r)]))
        }
        seas.addPath(polygon([(-23,-7), (-18,-9), (-16,-13), (-10,-14), (-8,-17), (-1,-16),
                              (2,-13), (-1,-9), (-7,-8), (-8,-6), (-5,-3), (-8,0), (-14,-1),
                              (-14,3), (-18,4), (-21,0)]))
        seas.addPath(polygon([(-12,2), (-5,2), (-4,8), (-11,11), (-15,10), (-17,5)]))
        seas.addPath(polygon([(4,-9), (7,-13), (13,-11), (15,-7), (12,-4), (16,-3), (17,1),
                              (14,5), (9,3), (4,-1), (6,-5)]))
        seas.addPath(polygon([(14,5), (19,3), (20,7), (16,9), (12,8)]))
        seas.addPath(polygon([(20,-9), (24,-9), (23,-5), (19,-4), (18,-7)]))
        let pits: [(CGFloat, CGFloat, CGFloat)] = [
            (-7,14,1.3), (7,19,2.1), (14,9,1.4), (2,-22,2.4), (-20,8,1.6), (-12,-6,1.8),
            (-4,3,1.1), (22,2,1.1), (20,-12,0.8), (12,-16,1.1), (-3,18,2.4)
        ]
        for (x, y, radius) in pits {
            craters.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }
    }
}
