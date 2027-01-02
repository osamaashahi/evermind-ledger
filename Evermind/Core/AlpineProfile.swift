import Foundation

/// Projects a range of comparable spending totals onto the Daybook's time axis.
/// A zero is a point on the baseline. A missing measurement breaks the line.
struct AlpineProfile {
    static let inset: CGFloat = 22
    static let baseline: CGFloat = 70
    static let relief: CGFloat = 56

    let step: CGFloat
    let samples: [CGPoint?]

    init(fractions: [Double?], width: CGFloat) {
        let stride = max(0, width - 2 * Self.inset) / CGFloat(max(1, fractions.count))
        step = stride
        samples = fractions.enumerated().map { index, value in
            guard stride > 0, let value, value.isFinite else { return nil }
            return CGPoint(x: Self.inset + (CGFloat(index) + 0.5) * stride,
                           // Compress outliers for display only. Preserve the raw fractions for comparisons.
                           y: Self.baseline - CGFloat(min(1, max(0, value)).squareRoot()) * Self.relief)
        }
    }

    /// The illustrated slopes reach the edges of the screen. The chart line
    /// itself always starts and ends at real measurements.
    struct Slope {
        let skyline: [CGPoint]
        let line: ArraySlice<CGPoint>
        let peaks: [CGPoint]
        let fadeLeft: Bool
        let fadeRight: Bool
    }

    var slopes: [Slope] {
        samples.indices.split { samples[$0] == nil }.compactMap { indices in
            let points = indices.compactMap { samples[$0] }
            guard let first = points.first, let last = points.last else { return nil }
            let fadeLeft = indices.startIndex > 0 || points.count == 1
            let fadeRight = indices.endIndex < samples.count || points.count == 1
            func shoulder(_ edge: CGPoint, adjacent: CGPoint, side: CGFloat, fade: Bool) -> CGPoint {
                if fade {
                    // Never suggest a fall to zero in the remainder of a month or year.
                    return CGPoint(x: edge.x + side * min(step / 2, 9), y: edge.y)
                }
                let drop = max(0, edge.y - adjacent.y) * 0.35 + (Self.baseline - edge.y) * 0.09
                return CGPoint(x: edge.x + side * (step / 2 + Self.inset + 3), y: min(Self.baseline, edge.y + drop))
            }
            let left = shoulder(first, adjacent: points.dropFirst().first ?? first, side: -1, fade: fadeLeft)
            let right = shoulder(last, adjacent: points.dropLast().last ?? last, side: 1, fade: fadeRight)
            let anchors = [left] + points + [right]
            var random = AlpineGrain(seed: 1415)
            var cuts = [left]
            var peaks = [CGPoint]()
            var start = 0
            var end = 0
            for i in 1..<anchors.count {
                let a = anchors[i - 1], b = anchors[i]
                if i > 1, a.y <= b.y, a.y <= anchors[i - 2].y,
                   a.y < b.y || a.y < anchors[i - 2].y {
                    peaks.append(a)
                }
                // Positive weights give an irregular crest with no false extrema.
                let count = max(1, Int(ceil((b.x - a.x) / 2.3)))
                let weights = (0..<count).map { _ in random.next(0.18, 1.8) }
                let sum = weights.reduce(0, +)
                var cursor: CGFloat = 0
                for j in 1..<count {
                    cursor += weights[j - 1]
                    cuts.append(CGPoint(x: a.x + (b.x - a.x) * CGFloat(j) / CGFloat(count),
                                        y: a.y + (b.y - a.y) * cursor / sum))
                }
                cuts.append(b)
                if i == 1 { start = cuts.count - 1 }
                if i == points.count { end = cuts.count - 1 }
            }
            return Slope(skyline: cuts, line: cuts[start...end], peaks: peaks, fadeLeft: fadeLeft, fadeRight: fadeRight)
        }
    }
}

/// A repeatable texture. Redrawing, switching appearance or moving the
/// selection must leave the underlying engraving in the same place.
struct AlpineGrain {
    var seed: UInt32

    mutating func next(_ lower: CGFloat = 0, _ upper: CGFloat = 1) -> CGFloat {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return lower + (upper - lower) * CGFloat(seed) / 4_294_967_296
    }
}
