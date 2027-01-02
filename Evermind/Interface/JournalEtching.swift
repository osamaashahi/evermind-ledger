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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: 12, y: 12)
            let ink: Color = active ? (scheme == .dark ? .chartSilver : .accentColor) : .journalBody
            let rim = Path(ellipseIn: CGRect(x: -10.6, y: -10.6, width: 21.2, height: 21.2))
            context.stroke(rim, with: .color(ink), lineWidth: 0.9)
            context.rotate(by: .degrees(-90))
            let ring = Path(ellipseIn: CGRect(x: -7, y: -7, width: 14, height: 14))
            context.stroke(ring, with: .color(ink), style: StrokeStyle(lineWidth: 4.4, dash: [12, 20, 10, 2]))
            context.stroke(ring, with: .color(ink.opacity(0.55)),
                           style: StrokeStyle(lineWidth: 4.4, dash: [16, 28], dashPhase: 30))
            context.stroke(ring, with: .color(active ? .chartBackground : .conversation),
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

    var body: some View {
        if let currency = slices.first?.id.currency {
            let layout = CategoryRingLayout(slices)
            VStack(spacing: 6) {
                if showCurrency {
                    Text(currency.code).font(.journalMeta(.footnote)).foregroundStyle(Color.journalMuted)
                }
                GeometryReader { proxy in
                    let scale = min(1, proxy.size.width / 346)
                    let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    ZStack {
                        ZStack {
                            ForEach(layout.segments) { segment in
                                EtchedSegment(segment: segment, scale: scale,
                                              dim: expanded?.currency == currency && expanded != segment.id,
                                              lift: expanded == segment.id ? 1 : 0)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { point in
                            guard scale > 0 else { return }
                            let local = CGPoint(x: (point.x - center.x) / scale, y: (point.y - center.y) / scale)
                            if let key = layout.hit(at: local, expanded: expanded) { toggle(key) }
                        }
                        .accessibilityHidden(true)
                        ForEach(layout.segments) { segment in
                            label(segment, scale: scale)
                                .position(x: center.x + segment.side * 132 * scale,
                                          y: center.y + segment.labelY)
                        }
                    }
                }
                .frame(height: layout.height)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Category chart, \(currency.code)")
                .accessibilityIdentifier("categoryRing-\(currency.code)")
            }
            .frame(maxWidth: 388)
            .frame(maxWidth: .infinity)
            .padding(.top, 14).padding(.bottom, 8)
        }
    }

    private func label(_ segment: CategoryRingLayout.Segment, scale: CGFloat) -> some View {
        let group = segment.slice.group
        let id = group.id
        let selected = expanded == id
        let amount = id.currency.journalAmount(group.amount)
        return Button { toggle(id) } label: {
            VStack(alignment: segment.side < 0 ? .leading : .trailing, spacing: 1) {
                Text(id.category.title).font(.footnote.weight(selected ? .bold : .medium))
                Text(verbatim: amount)
                    .font(.custom("EBGaramond-SemiBold", size: 19, relativeTo: .callout))
                    .monospacedDigit()
            }
            .foregroundStyle(Color.chartText)
            .lineLimit(1).minimumScaleFactor(0.55)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(width: 79 * scale, height: 44, alignment: segment.side < 0 ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(id.category.title)
        .accessibilityValue("\(id.currency.code) \(amount), \(group.share)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("categoryLabel-\(id.currency.code)-\(id.category.rawValue)")
    }
}

/// One animation drives the engraving, its rim, and the connector's inner
/// endpoint. The label and elbow stay fixed when the selection changes.
private struct EtchedSegment: View, Animatable {
    let segment: CategoryRingLayout.Segment
    let scale: CGFloat
    let dim: Bool
    var lift: CGFloat

    var animatableData: CGFloat {
        get { lift }
        set { lift = newValue }
    }

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            let offset = segment.offset(lift)
            let zoom = segment.scale(lift)
            var face = context
            face.translateBy(x: offset.x, y: offset.y)
            let drawingScale = CategoryRingLayout.plateScale * zoom
            face.scaleBy(x: drawingScale, y: drawingScale)
            face.opacity = dim ? 0.73 : 1
            drawRim(in: face)
            engrave(segment.slice, in: face)

            let color = Color.categoryInk(segment.id.category)
            let x = segment.direction.x * CategoryRingLayout.pinRadius
            let pin = CGPoint(x: x * zoom + offset.x,
                              y: segment.direction.y * CategoryRingLayout.pinRadius * zoom + offset.y)
            let elbow = segment.side * max(64, abs(x) + 14)
            let lineY = segment.labelY / max(0.01, scale)
            var line = Path()
            line.move(to: pin)
            line.addLine(to: CGPoint(x: elbow, y: lineY))
            line.addLine(to: CGPoint(x: 99 * segment.side, y: lineY))
            context.stroke(line, with: .color(color), lineWidth: 0.85 + 0.5 * lift)
            context.translateBy(x: pin.x, y: pin.y)
            context.fill(Self.circle(2.7), with: .color(.conversation))
            context.fill(Self.circle(1.8), with: .color(color))
        }
    }

    private static func circle(_ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
    }

    private func drawRim(in base: GraphicsContext) {
        var context = base
        let ink = GraphicsContext.Shading.color(Color.journalMuted.opacity(0.8))
        // Split between ticks so the lifted slice never cuts a compass star.
        let first = Int(ceil(segment.slice.start * 60))
        let last = Int(ceil(segment.slice.end * 60))
        guard first < last else { return }
        var wedge = Path()
        wedge.move(to: .zero)
        wedge.addArc(center: .zero, radius: 90, startAngle: .degrees(Double(first * 6 - 93)),
                     endAngle: .degrees(Double(last * 6 - 93)), clockwise: false)
        wedge.closeSubpath()
        if last - first < 60 { context.clip(to: wedge) }
        context.stroke(Self.circle(79), with: ink, lineWidth: 0.65)
        context.stroke(Self.circle(49), with: .color(.journalMuted.opacity(0.52)), lineWidth: 0.65)
        var star = Path()
        star.move(to: CGPoint(x: 0, y: -77))
        for (x, y) in [(-1, -81), (-4, -82), (-1, -83), (0, -86), (1, -83), (4, -82), (1, -81)] {
            star.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(y)))
        }
        star.closeSubpath()
        context.rotate(by: .degrees(Double(first * 6)))
        for i in first..<last {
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
        let count = 170 // Preserve the Soft prototype's hatch spacing at 132 pt.
        for i in 0..<count {
            let a = CGFloat(i) * 2 * .pi / CGFloat(count)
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
        let width: CGFloat = 21
        var arc = Path()
        if segment.whole {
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
