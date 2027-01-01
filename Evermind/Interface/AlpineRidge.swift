import SwiftUI

/// Drawing only. The Daybook controls own interaction and accessibility.
struct AlpineRidge: View {
    let fractions: [Double?]
    let active: Int
    let phase: LunarPhase

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            GraphiteMountain(fractions: fractions, dark: scheme == .dark).equatable()
            Canvas { context, size in
                let profile = AlpineProfile(fractions: fractions, width: size.width)
                guard profile.samples.indices.contains(active), let point = profile.samples[active] else { return }
                if scheme == .dark {
                    let radius: CGFloat = fractions.count > 12 ? 7.4 : (fractions.count == 12 ? 8 : 8.4)
                    let disk = point.disk(radius)
                    let moon = Color.graphite(0xFFF1C8)
                    context.fill(Path(ellipseIn: point.disk(radius + 4.6)), with: .color(moon.opacity(0.09)))
                    context.fill(Path(ellipseIn: point.disk(radius + 2.4)), with: .color(moon.opacity(0.12)))
                    context.fill(Path(ellipseIn: disk), with: .color(Color.graphite(0x1B2925)))
                    let light = MoonPhaseShape(fraction: phase.fraction, waxing: phase.waxing)
                    context.fill(light.path(in: disk), with: .color(moon))
                    // Keep the outline visible even at new moon.
                    context.stroke(Path(ellipseIn: disk), with: .color(moon.opacity(0.83)), lineWidth: 0.85)
                } else {
                    let sun = Path(ellipseIn: point.disk(5.7))
                    context.fill(Path(ellipseIn: point.disk(9.8)), with: .color(.journalAccent.opacity(0.19)))
                    context.fill(sun, with: .color(.journalAccent))
                    context.stroke(sun, with: .color(.conversation), lineWidth: 1.55)
                }
            }
        }
        .frame(height: 86)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// Keep the cost of the engraved faces off the scrubbing path. Only the
// small foreground canvas depends on the user's current selection.
private struct GraphiteMountain: View, Equatable {
    let fractions: [Double?]
    let dark: Bool

    var body: some View {
        Canvas { context, size in
            let profile = AlpineProfile(fractions: fractions, width: size.width)
            let base = AlpineProfile.baseline
            var baseline = Path()
            baseline.move(to: CGPoint(x: AlpineProfile.inset, y: base))
            baseline.addLine(to: CGPoint(x: size.width - AlpineProfile.inset, y: base))
            context.stroke(baseline, with: .color(.journalLeader.opacity(0.72)),
                           style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [1, 4]))
            for slope in profile.slopes {
                // On day one (or in January) there is no slope yet.
                // Connect the lone marker to its tick without inventing terrain.
                if slope.line.count == 1, let point = slope.line.first {
                    if point.y < base {
                        var guide = Path()
                        guide.move(to: point)
                        guide.addLine(to: CGPoint(x: point.x, y: base))
                        context.stroke(guide, with: .color(.journalBody.opacity(0.55)),
                                       style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 3]))
                    }
                    continue
                }
                var mountain = Engraving(slope: slope, step: profile.step, dark: dark)
                mountain.draw(in: context)
            }
            let dense = fractions.count > 12
            for (i, sample) in profile.samples.enumerated() {
                guard let point = sample else {
                    if !dense || i.isMultiple(of: 2) {
                        let x = AlpineProfile.inset + (CGFloat(i) + 0.5) * profile.step
                        context.fill(Path(CGRect(x: x - 0.5, y: base - 2.5, width: 1, height: 5)),
                                     with: .color(.journalLeader))
                    }
                    continue
                }
                if dense { continue }
                if point.y == base {
                    // An isolated zero reads as a hollow point. Leave longer
                    // empty stretches free of repeated circles.
                    guard i > 0, i + 1 < fractions.count,
                          (fractions[i - 1] ?? 0) > 0, (fractions[i + 1] ?? 0) > 0 else { continue }
                    let ring = Path(ellipseIn: point.disk(2.8))
                    context.fill(ring, with: .color(.conversation))
                    context.stroke(ring, with: .color(.daybookInk), lineWidth: 1.25)
                } else {
                    let dot = Path(ellipseIn: point.disk(2.6))
                    context.fill(dot, with: .color(.daybookInk))
                    context.stroke(dot, with: .color(.conversation), lineWidth: 1.1)
                }
            }
        }
    }
}

private struct Engraving {
    let slope: AlpineProfile.Slope
    let step: CGFloat
    let dark: Bool

    private let base = AlpineProfile.baseline
    private let height = AlpineProfile.relief
    private var random = AlpineGrain(seed: 25933)
    private var shadows = Path()
    private var highlights = Path()
    private var detail = Path()
    private var scratches = Path()

    init(slope: AlpineProfile.Slope, step: CGFloat, dark: Bool) {
        self.slope = slope
        self.step = step
        self.dark = dark
    }

    // Pre-mixed sRGB tints of the journal paper, lettering and ruling.
    private var light: Color { dark ? .graphite(0xC9C6B6) : .paper }
    private var shadow: Color { dark ? .conversation : .graphite(0x373B33) }
    private var deep: Color { dark ? .paper : .graphite(0x59564D) }

    mutating func draw(in context: GraphicsContext) {
        guard let first = slope.line.first, let last = slope.line.last,
              let left = slope.skyline.first, let right = slope.skyline.last else { return }
        let line = Path { $0.addLines(Array(slope.line)) }
        guard slope.line.contains(where: { $0.y < base }) else {
            context.stroke(line, with: .color(.daybookInk.opacity(0.42)), lineWidth: 1)
            return
        }
        let face = Path { path in
            path.addLines(slope.skyline)
            path.addLine(to: CGPoint(x: right.x, y: base))
            path.addLine(to: CGPoint(x: left.x, y: base))
            path.closeSubpath()
        }
        var layer = context
        layer.clip(to: face)
        wash(face, in: layer, stops: [
            (0, .graphite(dark ? 0x989D8F : 0xDACFB6)),
            (0.34, .graphite(dark ? 0x636D62 : 0xC2B9AA)),
            (0.72, .graphite(dark ? 0x535C55 : 0x91887C)), (1, deep)
        ])
        carve(in: layer, from: left.x, to: right.x)
        wash(face, in: layer, stops: [
            (0, deep.opacity(0)), (0.32, deep.opacity(0.06)), (0.74, deep.opacity(0.37)), (1, deep.opacity(0.85))
        ])
        wash(face, in: layer, stops: [
            (0.54, .conversation.opacity(0)), (0.72, .conversation.opacity(0.08)),
            (0.89, .conversation.opacity(0.48)), (1, .conversation)
        ])
        // Feather the very last few points of illustration into the paper.
        // The data trace is deliberately drawn on top, unmasked.
        if slope.fadeLeft { fade(face, in: layer, from: first.x, to: left.x) }
        if slope.fadeRight { fade(face, in: layer, from: last.x, to: right.x) }
        let style = StrokeStyle(lineWidth: 1.18, lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color((dark ? shadow : light).opacity(0.52)), lineWidth: 2.48)
        context.stroke(line, with: .color(.journalBody), style: style)
    }

    private func wash(_ face: Path, in context: GraphicsContext, stops: [(CGFloat, Color)]) {
        let gradient = Gradient(stops: stops.map { Gradient.Stop(color: $0.1, location: $0.0) })
        context.fill(face, with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: base - height),
                                                 endPoint: CGPoint(x: 0, y: base)))
    }

    private func fade(_ face: Path, in context: GraphicsContext, from: CGFloat, to: CGFloat) {
        let gradient = Gradient(colors: [.conversation.opacity(0), .conversation])
        context.fill(face, with: .linearGradient(gradient, startPoint: CGPoint(x: from, y: 0),
                                                 endPoint: CGPoint(x: to, y: 0)))
    }

    private func elevation(at x: CGFloat) -> CGFloat {
        let points = slope.skyline
        var low = 0, high = points.count - 1
        while high > low + 1 {
            let mid = (low + high) / 2
            if points[mid].x < x { low = mid } else { high = mid }
        }
        let a = points[low], b = points[high]
        return a.toward(b, min(1, max(0, (x - a.x) / (b.x - a.x)))).y
    }

    private mutating func carve(in context: GraphicsContext, from left: CGFloat, to right: CGFloat) {
        // Interlock diagonal faces beneath broad slopes, then give each
        // measured local peak a stronger light and shadow of its own.
        var background = context
        background.opacity = 0.93
        var x = left - 25
        while x < right + 25 {
            let stride = random.next(10, 24)
            let y = elevation(at: x)
            let grade = (elevation(at: x + 11) - elevation(at: x - 11)) / 22
            let tilt = min(0.36, max(-1.12, grade * 0.53 + random.next(-0.78, -0.26)))
            let extra = random.next(8, 23)
            let foot = x + tilt * (base - y)
            let fan = min(stride * 1.42, (base - y + extra) * 0.77)
            let west = foot - fan * random.next(0.61, 1.11)
            let east = foot + fan * random.next(0.58, 1.23)
            rib(in: background, from: CGPoint(x: x - tilt * extra, y: y - extra),
                foot: foot, west: west, east: east, primary: false)
            x += stride
        }
        strokeCuts(in: background)
        for peak in slope.peaks where base - peak.y >= 4 {
            let span = min((base - peak.y) * 1.32, step * 1.22, 65)
            let foot = peak.x - span * random.next(0.24, 0.56)
            rib(in: context, from: peak, foot: foot, west: foot - span * 0.9, east: foot + span * 1.18, primary: true)
            strokeCuts(in: context)
        }
    }

    private mutating func fold(_ start: CGPoint, _ end: CGPoint, _ grain: CGFloat) -> [CGPoint] {
        let length = hypot(end.x - start.x, end.y - start.y)
        let count = max(3, Int((length / 3).rounded()))
        var drift = random.next(-1, 1)
        var points = [start]
        points.reserveCapacity(count + 1)
        for i in 1..<count {
            let t = CGFloat(i) / CGFloat(count)
            let span = grain * sin(.pi * t)
            drift = 0.48 * drift + random.next(-1, 1)
            var point = start.toward(end, t)
            point.x += drift * span
            point.y += random.next(-0.46, 0.46) * span
            points.append(point)
        }
        points.append(end)
        return points
    }

    private mutating func rib(in context: GraphicsContext, from top: CGPoint, foot: CGFloat,
                              west: CGFloat, east: CGFloat, primary: Bool) {
        let point = CGPoint(x: foot, y: base + 2)
        let drop = point.y - top.y, spread = east - west
        guard drop >= 2, spread >= 2 else { return }
        let spine = fold(top, point, min(2.2, spread * 0.095))
        let opacity = Double(primary ? random.next(0.74, 0.92) : random.next(0.26, 0.56))
        let left = fold(top, CGPoint(x: west, y: point.y), min(2.7, spread * 0.07))
        let right = fold(top, CGPoint(x: east, y: point.y), min(2.7, spread * 0.09))
        context.fill(Path { $0.addLines(spine + left.reversed()) }, with: .color(light.opacity(opacity)))
        context.fill(Path { $0.addLines(spine + right.reversed()) }, with: .color(shadow.opacity(opacity * 0.95)))

        // Short tapered cuts fan out from the same spine as the broad faces.
        for side in [CGFloat(-1), CGFloat(1)] {
            let width = (side < 0 ? west : east) - foot
            let count = Int(ceil(abs(width) / 2.5))
            for i in 0..<count {
                let t = (CGFloat(i) + random.next(0.05, 0.88)) / CGFloat(count)
                let end = CGPoint(x: foot + width * t, y: point.y)
                let start = spine[Int(random.next() * CGFloat(spine.count) * 0.27)]
                let a = start.toward(end, random.next(0.01, 0.32))
                let b = start.toward(end, random.next(0.63, 1.02))
                let grain = random.next(0.42, 1.34)
                let cut = fold(a, b, grain)
                if side < 0 { shadows.addLines(cut) } else { highlights.addLines(cut) }
                if random.next() < 0.67 {
                    var mid = a.toward(b, random.next(0.3, 0.74))
                    mid.x += side * random.next(0.85, 2.5)
                    let tone = (side < 0 ? shadow : light).opacity(Double(random.next(0.12, 0.56)))
                    context.fill(Path { $0.addLines(cut + [mid]) }, with: .color(tone))
                }
                if drop > 10 && random.next() < 0.72 {
                    let branch = start.toward(end, random.next(0.1, 0.64))
                    let tip = CGPoint(x: end.x + side * random.next(2.5, 7), y: end.y)
                    let split = fold(branch, branch.toward(tip, random.next(0.17, 0.63)), 0.67)
                    if random.next() < 0.4 { detail.addLines(split) } else { scratches.addLines(split) }
                }
            }
        }

        if primary {
            highlights.addLines(spine)
            for _ in 0..<Int(ceil(min(9, drop * 0.3))) {
                let a = spine[Int(random.next() * CGFloat(spine.count) * 0.43)]
                let edge = left[Int(CGFloat(left.count) * random.next(0.46, 0.98))]
                let b = a.toward(edge, random.next(0.22, 0.95))
                let glint = fold(a, b, 0.84)
                highlights.addLines(glint)
            }
        }
    }

    // Batch the hundreds of engraved lines into four strokes per layer.
    private mutating func strokeCuts(in context: GraphicsContext) {
        let opacity = dark ? 1.0 : 0.83
        context.stroke(shadows, with: .color(shadow.opacity(0.58 * opacity)), lineWidth: 0.59)
        context.stroke(highlights, with: .color(light.opacity(0.62 * opacity)), lineWidth: 0.63)
        context.stroke(detail, with: .color(shadow.opacity(0.62 * opacity)), lineWidth: 0.87)
        context.stroke(scratches, with: .color(light.opacity(0.75 * opacity)), lineWidth: 0.57)
        shadows = Path()
        highlights = Path()
        detail = Path()
        scratches = Path()
    }
}

private extension CGPoint {
    func toward(_ other: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: x + (other.x - x) * t, y: y + (other.y - y) * t)
    }

    func disk(_ radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
    }
}

private extension Color {
    static func graphite(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
              green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
