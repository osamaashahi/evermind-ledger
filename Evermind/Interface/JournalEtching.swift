import SwiftUI

/// Same vector plates as the canvas, tinted using the journal's ink.
struct JournalEtching: View {
    let category: ExpenseCategory
    var item: String? = nil
    var size: CGFloat = 27

    private var asset: String {
        if let item, category == .groceries {
            let key = ItemName.key(item)
            if ["milk", "bread", "rice", "eggs"].contains(key) { return key }
        }
        return category.rawValue
    }

    var body: some View {
        Image("Etching-" + asset)
            .renderingMode(.template)
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct CategoryHeading: View {
    let group: JournalCategory
    let open: Bool
    let showCurrency: Bool
    let chartVisible: Bool
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let key = group.id
        let code = key.currency
        let amount = (showCurrency ? code.code + " " : "") + code.journalAmount(group.amount)
        let layout = typeSize.isAccessibilitySize || amount.count > 10
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 7))
        return Button(action: toggle) {
            HStack(spacing: 10) {
                if chartVisible {
                    Circle().fill(Color.categoryInk(key.category)).frame(width: 10, height: 10)
                        .frame(width: 27)
                } else {
                    JournalEtching(category: key.category)
                        .foregroundStyle(open ? Color.accentColor : Color.journalBody)
                }
                layout {
                    HStack(spacing: 7) {
                        Text(key.category.title).font(.journal(.body))
                            .foregroundStyle(open ? Color.accentColor : Color.daybookInk)
                        Text(group.share).font(.journalItalic(.footnote)).foregroundStyle(Color.journalMuted)
                        JournalLeader()
                    }
                    Text(verbatim: amount).monospacedDigit().font(.journal(.headline))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .font(.caption2).foregroundStyle(Color.journalMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 55).padding(.vertical, 1)
            .overlay(alignment: .top) { Color.journalRule.frame(height: 0.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("category-\(code.code)-\(key.category.rawValue)")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
    }
}

/// A small version of the divided ring stays legible in the grouping row.
struct CategoryChartEmblem: View {
    let active: Bool

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: 12, y: 12)
            let ink: Color = active ? .accentColor : .journalBody
            let rim = Path(ellipseIn: CGRect(x: -10.6, y: -10.6, width: 21.2, height: 21.2))
            context.stroke(rim, with: .color(ink), lineWidth: 0.9)
            context.rotate(by: .degrees(-90))
            let ring = Path(ellipseIn: CGRect(x: -7, y: -7, width: 14, height: 14))
            context.stroke(ring, with: .color(ink), style: StrokeStyle(lineWidth: 4.4, dash: [12, 20, 10, 2]))
            context.stroke(ring, with: .color(ink.opacity(0.55)),
                           style: StrokeStyle(lineWidth: 4.4, dash: [16, 28], dashPhase: 30))
            context.stroke(ring, with: .color(active ? .journalPale : .conversation),
                           style: StrokeStyle(lineWidth: 3, dash: [0.75, 1.35]))
        }
        .frame(width: 24, height: 24)
    }
}

struct CategoryRing: View {
    let slices: [JournalCategory.Slice]
    let expanded: JournalCategory.ID?
    let showCurrency: Bool
    let toggle: (JournalCategory.ID) -> Void

    private let radius: CGFloat = 86

    var body: some View {
        if let focus = slices.first(where: { $0.id == expanded }) ?? slices.first {
            ZStack {
                Canvas { context, _ in
                    context.translateBy(x: radius, y: radius)
                    drawRim(in: context)
                    for slice in slices { engrave(slice, in: context) }
                }
                VStack(spacing: 0) {
                    if showCurrency {
                        Text(focus.id.currency.code).font(.caption2).foregroundStyle(Color.journalMuted)
                    }
                    Text(focus.group.share).font(.journal(.largeTitle)).monospacedDigit()
                    Text(focus.id.category.title).font(.footnote.weight(.medium))
                        .foregroundStyle(Color.categoryInk(focus.id.category))
                }
                .lineLimit(1).minimumScaleFactor(0.65).frame(width: 96)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .onTapGesture(coordinateSpace: .local) { point in
                let dx = point.x - radius, dy = point.y - radius
                guard hypot(dx, dy) >= 42 else { return }
                let turns = Double(atan2(dx, -dy)) / (2 * .pi)
                let fraction = turns < 0 ? turns + 1 : turns
                if let hit = slices.first(where: { fraction < $0.end }) { toggle(hit.id) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Category chart, \(focus.id.currency.code)")
            .accessibilityValue("\(focus.id.category.title), \(focus.group.share)")
            .accessibilityHint("Use the category rows below to explore spending.")
            .accessibilityIdentifier("categoryRing-\(focus.id.currency.code)")
            .frame(maxWidth: .infinity)
            .padding(.top, 2).padding(.bottom, 12)
        }
    }

    private static func circle(_ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
    }

    private func drawRim(in base: GraphicsContext) {
        var context = base
        let ink = GraphicsContext.Shading.color(Color.journalMuted.opacity(0.8))
        context.stroke(Self.circle(79), with: ink, lineWidth: 0.65)
        context.stroke(Self.circle(49), with: .color(.journalMuted.opacity(0.52)), lineWidth: 0.65)
        var star = Path()
        star.move(to: CGPoint(x: 0, y: -77))
        for (x, y) in [(-1, -81), (-4, -82), (-1, -83), (0, -86), (1, -83), (4, -82), (1, -81)] {
            star.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(y)))
        }
        star.closeSubpath()
        for i in 0..<60 {
            if i.isMultiple(of: 15) {
                context.fill(star, with: ink)
            } else {
                var tick = Path()
                tick.move(to: CGPoint(x: 0, y: -79))
                tick.addLine(to: CGPoint(x: 0, y: i.isMultiple(of: 5) ? -84 : -81.5))
                context.stroke(tick, with: ink, lineWidth: 0.65)
            }
            context.rotate(by: .degrees(6))
        }
    }

    // The engraving is shared by every slice. Only the clipping path changes
    // with spending, so the strokes stay still when a category opens.
    private static let plate: (hatch: Path, shade: Path) = {
        func point(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
            CGPoint(x: radius * sin(angle), y: -radius * cos(angle))
        }
        var hatch = Path(), shade = Path()
        for i in 0..<204 {
            let a = CGFloat(i) * 2 * .pi / 204
            let lean = 0.17 + 0.045 * sin(6 * a)
            let depth = 58 + 4 * sin(11 * a) + 2 * sin(CGFloat(i * 17))
            hatch.move(to: point(48, a))
            hatch.addQuadCurve(to: point(80, a + lean), control: point(64, a + lean * 0.28))
            shade.move(to: point(48, a + 0.018))
            shade.addLine(to: point(depth, a - 0.08))
            shade.move(to: point(79, a))
            shade.addLine(to: point(70 + 3 * sin(7 * a), a - 0.05))
        }
        return (hatch, shade)
    }()

    private func engrave(_ slice: JournalCategory.Slice, in base: GraphicsContext) {
        var context = base
        let color = Color.categoryInk(slice.id.category)
        let ink = GraphicsContext.Shading.color(color)
        let width: CGFloat = expanded == slice.id ? 27 : 21
        var arc = Path()
        if slices.count == 1 {
            arc = Self.circle(64)
        } else {
            let gap = min(0.0025, (slice.end - slice.start) / 6)
            arc.addArc(center: .zero, radius: 64, startAngle: .degrees((slice.start + gap) * 360 - 90),
                       endAngle: .degrees((slice.end - gap) * 360 - 90), clockwise: false)
        }
        let band = arc.strokedPath(StrokeStyle(lineWidth: width))
        context.clip(to: band)
        context.fill(band, with: .color(color.opacity(0.17)))
        context.stroke(Self.plate.hatch, with: ink, lineWidth: 1.1)
        context.stroke(Self.plate.shade, with: ink, lineWidth: 0.65)
        context.stroke(Self.circle(64 - width / 2), with: ink, lineWidth: 3)
        context.stroke(Self.circle(64 + width / 2), with: ink, lineWidth: 3)
        context.stroke(Self.circle(61 + width / 2), with: ink, lineWidth: 0.8)
    }
}
