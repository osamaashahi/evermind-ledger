import SwiftUI

extension Color {
    static let pine = Color(red: 0.035, green: 0.218, blue: 0.213)
    static let lagoon = Color(red: 0.028, green: 0.408, blue: 0.365)
    static let nectar = Color(red: 1.0, green: 0.809, blue: 0.536)
    static let mist = Color(red: 0.72, green: 0.906, blue: 0.848)
    static let conversation = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground
            : UIColor(red: 0.957, green: 0.973, blue: 0.967, alpha: 1)
    })
    static let page = Color(uiColor: .systemGroupedBackground)
    static let paper = Color(uiColor: .secondarySystemGroupedBackground)
}

struct Wordmark: View {
    var inConversation = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach([23, 16, 21], id: \.self) { length in
                    Capsule().frame(width: CGFloat(length), height: 5)
                        .offset(x: length == 16 ? 3 : 0)
                }
            }
            .foregroundStyle(inConversation ? Color.accentColor : Color.mist)
            .accessibilityHidden(true)
            Text("Evermind")
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(inConversation ? Color.primary : Color.white)
        }
    }
}

/// A sunset over water. Use the right edge as the anchor so the amount has
/// room to grow on the leading side of the header.
struct Landscape: View {
    var vignette = false

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let unit = min(w / (vignette ? 190 : 390), h / 205)
            let x = w - (vignette ? 86 : 78) * unit
            let horizon = h - 70 * unit

            func disk(radius: CGFloat, opacity: Double) {
                let r = radius * unit
                let center = horizon - 44 * unit
                let rect = CGRect(x: x - r, y: center - r, width: 2 * r, height: 2 * r)
                context.fill(Path(ellipseIn: rect), with: .color(.nectar.opacity(opacity)))
            }
            disk(radius: 61, opacity: 0.04)
            disk(radius: 44, opacity: 0.08)
            disk(radius: 29, opacity: 1)

            func ridge(_ points: [(CGFloat, CGFloat)], color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: w, y: h))
                for (dx, dy) in points {
                    path.addLine(to: CGPoint(x: w - dx * unit, y: horizon + dy * unit))
                }
                path.addLine(to: CGPoint(x: 0, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            ridge([(0,-75),(22,-63),(33,-64),(68,-35),(85,-40),(116,-26),(139,-32),
                   (182,-9),(220,0),(275,38)], color: Color(red: 0.27, green: 0.56, blue: 0.48))
            ridge([(0,-46),(24,-34),(43,-36),(90,-5),(132,-18),(149,-17),
                   (170,-23),(231,1),(280,11),(350,53)], color: .lagoon)
            var water = Path()
            water.addRect(CGRect(x: 0, y: horizon, width: w, height: h - horizon))
            context.fill(water, with: .linearGradient(
                Gradient(colors: [.mist.opacity(0.35), .pine.opacity(0.4)]),
                startPoint: CGPoint(x: w, y: horizon), endPoint: CGPoint(x: w, y: h)
            ))
            for (index, length) in [25, 45, 31, 18, 30, 13].enumerated() {
                let width = CGFloat(length) * unit
                let start = x - width / 2 + (index.isMultiple(of: 2) ? -4 : 4) * unit
                let rect = CGRect(x: start, y: horizon + (3 + CGFloat(index) * 4) * unit,
                                  width: width, height: 1.5 * unit)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(.nectar.opacity(0.75)))
            }
            ridge([(0,-29),(16,-24),(37,-8),(57,0),(33,3),(63,13),(90,36),(170,65)], color: .pine)
            if vignette {
                ridge([(0,62),(42,49),(92,44),(121,27),(155,18),(210,-20)], color: .pine)
            } else {
                ridge([(0,45),(98,32),(152,10),(199,2),(231,-9),(310,-8),(400,-30)], color: .pine)
            }
        }
        .background(LinearGradient(colors: [.pine, .lagoon], startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay {
            if !vignette {
                LinearGradient(colors: [.pine, .pine.opacity(0.85), .clear],
                               startPoint: .leading, endPoint: UnitPoint(x: 0.77, y: 0.5))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
