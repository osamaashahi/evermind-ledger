import SwiftUI
import UIKit

/// Both the press that starts on the small dial and subsequent drags on
/// the expanded dial feed the same selection. Only release commits a swipe.
@Observable
final class SundialPicker {
    // Keep the drawing above the list until its return animation finishes.
    private(set) var phase: LunarPhase?
    private(set) var isOpen = false
    private(set) var highlighted = DaybookPeriod.daily
    var source = CGRect.zero
    @ObservationIgnored var panel = CGRect.zero
    @ObservationIgnored private var scrub: SundialScrub?

    func open(_ period: DaybookPeriod, phase: LunarPhase) {
        highlighted = period
        self.phase = phase
        isOpen = true
        scrub = nil
    }

    func move(_ location: CGPoint, from start: CGPoint) {
        guard isOpen else { return }
        if scrub == nil { scrub = SundialScrub(highlighted) }
        if let target = scrub?.update(translation: location.y - start.y, location: location, panel: panel),
           target != highlighted {
            highlighted = target
        }
    }

    func release(_ select: (DaybookPeriod) -> Void) {
        let commit = scrub?.moved == true
        scrub = nil
        if commit && isOpen {
            close()
            select(highlighted)
        }
    }

    func close() {
        isOpen = false
        scrub = nil
    }

    // Committing a week or year can change the date represented by the moon.
    func returning(to target: LunarPhase) {
        if phase != nil && !isOpen { phase = target }
    }

    func didReturn() {
        if !isOpen { phase = nil }
    }
}

/// A single UIKit recognizer keeps the finger through the overlay transition.
/// The list can scroll normally until the long press has been recognized.
struct SundialControl: UIViewRepresentable {
    let picker: SundialPicker
    let period: DaybookPeriod
    let phase: LunarPhase
    let select: (DaybookPeriod) -> Void
    @Environment(\.colorScheme) private var scheme

    init(picker: SundialPicker, period: DaybookPeriod, phase: LunarPhase, select: @escaping (DaybookPeriod) -> Void) {
        self.picker = picker
        self.period = period
        self.phase = phase
        self.select = select
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .custom)
        button.accessibilityIdentifier = "daybookSundial"
        button.accessibilityLabel = "Choose period"
        button.accessibilityHint = "Choose Daily, Weekly, Monthly or Yearly."
        button.addTarget(context.coordinator, action: #selector(Coordinator.open), for: .touchUpInside)
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hold(_:)))
        hold.minimumPressDuration = 0.28
        hold.allowableMovement = 12
        button.addGestureRecognizer(hold)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.control = self
        let detail = scheme == .dark ? "\(phase.name), \(phase.percent)% illuminated"
            : "Day \(phase.yearDay) of \(phase.yearLength)"
        button.accessibilityValue = "\(period.rawValue), \(detail)"
    }

    @MainActor final class Coordinator: NSObject {
        var control: SundialControl
        private var origin = CGPoint.zero

        init(_ control: SundialControl) { self.control = control }

        @objc func open() { control.picker.open(control.period, phase: control.phase) }

        @objc func hold(_ gesture: UILongPressGestureRecognizer) {
            let location = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                origin = location
                open()
            case .changed:
                control.picker.move(location, from: origin)
            case .ended:
                control.picker.release(control.select)
            case .cancelled, .failed:
                control.picker.close()
            default: break
            }
        }
    }
}

/// Present above the list so the dial is never clipped by the summary cell.
struct SundialMenu: ViewModifier {
    let index: Daybook
    let selected: String
    let today: String
    let period: DaybookPeriod
    let page: JournalPage
    let perform: (JournalAction) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var picker = SundialPicker()

    func body(content: Content) -> some View {
        content
            .environment(picker)
            .accessibilityHidden(picker.isOpen)
            .overlay {
                if let phase = picker.phase {
                    SundialPresentation(picker: picker, phase: phase, index: index, selected: selected, today: today) { view in
                        if view != period { perform(.inspect(selected, view)) }
                    }
                    .transition(.identity)
                    .allowsHitTesting(picker.isOpen)
                    .accessibilityHidden(!picker.isOpen)
                }
            }
            .onChange(of: scenePhase) { if scenePhase != .active { picker.close() } }
            .onChange(of: page) { picker.close() }
            .onChange(of: selected) { picker.close() }
            .onChange(of: period) { picker.close() }
    }
}

/// The floating artwork starts exactly over the header. Its paper backing
/// opens from a disc into the picker, then follows the same path in reverse.
private struct SundialPresentation: View {
    let picker: SundialPicker
    let phase: LunarPhase
    let index: Daybook
    let selected: String
    let today: String
    let select: (DaybookPeriod) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var expanded = false

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.frame(in: .global)
            let width = max(1, min(360, bounds.width - 36))
            let height: CGFloat = textSize.isAccessibilitySize ? 250 : 220
            let panel = CGRect(x: (bounds.width - width) / 2, y: 54, width: width, height: height)
            let center = CGPoint(x: panel.minX + width * 0.76, y: panel.minY + height * 0.375)
            let diameter = min(width * 0.4, 140)
            let source = picker.source.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            let size = expanded ? diameter : source.width
            let backing = expanded ? panel : source
            let paper = RoundedRectangle(cornerRadius: expanded ? 17 : source.width / 2)

            Color.black.opacity(expanded ? 0.13 : 0)
                .ignoresSafeArea()
                .onTapGesture { picker.close() }
                .accessibilityHidden(true)
            paper.fill(Color.conversation)
                .overlay { paper.strokeBorder(Color.journalRule.opacity(expanded ? 1 : 0), lineWidth: 0.6) }
                .frame(width: backing.width, height: backing.height)
                .shadow(color: .black.opacity(expanded ? 0.09 : 0), radius: 10, y: 5)
                .position(x: backing.midX, y: backing.midY)

            SundialOptions(picker: picker, index: index, selected: selected, today: today, select: select)
                .frame(width: width, height: height)
                .scaleEffect(expanded ? 1 : source.width / width, anchor: UnitPoint(x: 0.76, y: 0.375))
                .offset(x: expanded ? 0 : source.midX - center.x, y: expanded ? 0 : source.midY - center.y)
                .opacity(expanded ? 1 : 0)
                .position(x: panel.midX, y: panel.midY)
                .onChange(of: panel.offsetBy(dx: bounds.minX, dy: bounds.minY), initial: true) { _, frame in
                    picker.panel = frame
                }
            Button { picker.close() } label: {
                Sundial(phase: phase, scrubbing: false)
                    .frame(width: size, height: size)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close period picker")
            .accessibilityIdentifier("closeSundial")
            .position(x: expanded ? center.x : source.midX, y: expanded ? center.y : source.midY)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 9, coordinateSpace: .global)
            .onChanged { value in
                guard picker.panel.contains(value.startLocation) else { return }
                picker.move(value.location, from: value.startLocation)
            }
            .onEnded { _ in picker.release(select) })
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { picker.close() }
        .onChange(of: picker.isOpen, initial: true) { _, open in
            let motion: Animation? = reduceMotion ? nil : .smooth(duration: open ? 0.24 : 0.18)
            withAnimation(motion, completionCriteria: .removed) {
                expanded = open
            } completion: {
                if !open { picker.didReturn() }
            }
        }
    }
}

private struct SundialOptions: View {
    let picker: SundialPicker
    let index: Daybook
    let selected: String
    let today: String
    let select: (DaybookPeriod) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    private let angles: [Double] = [-38, -13, 13, 38]

    var body: some View {
        let view = picker.highlighted
        let window = view.window(in: index, selected: selected)
        let angle = angles[DaybookPeriod.allCases.firstIndex(of: view) ?? 0]
        let tracking: Animation? = reduceMotion ? nil : .smooth(duration: 0.16)
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .topLeading) {
                DialArc()
                    .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
                    .stroke(Color.journalPending.opacity(0.72), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: drawn)
                DialPointer(angle: angle)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    .animation(tracking, value: angle)
                    .allowsHitTesting(false)
                ForEach(Array(DaybookPeriod.allCases.enumerated()), id: \.offset) { i, option in
                    let point = DialArc.point(angles[i], radius: 144, in: proxy.size)
                    choice(option, active: option == view)
                        .frame(width: point.x + 8, height: 44, alignment: .trailing)
                        .position(x: (point.x + 8) / 2, y: point.y)
                        .opacity(drawn || reduceMotion ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14).delay(0.016 * Double(i)), value: drawn)
                }
                readout(window, view)
                    .animation(tracking, value: view)
                    .frame(width: w * 0.46)
                    .position(x: w * 0.76, y: h * 0.842)
            }
            .buttonStyle(.plain)
            .frame(width: w, height: h)
            .contentShape(Rectangle())
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onAppear { drawn = true }
        .sensoryFeedback(.selection, trigger: view)
    }

    private func choice(_ option: DaybookPeriod, active: Bool) -> some View {
        Button {
            picker.close()
            select(option)
        } label: {
            HStack(spacing: 7) {
                Text(option.rawValue).font(.journal(.callout))
                    .foregroundStyle(active ? Color.accentColor : Color.daybookInk)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Circle()
                    .strokeBorder(active ? Color.accentColor : Color.journalPending, lineWidth: 1)
                    .background(active ? Color.accentColor : Color.conversation, in: Circle())
                    .frame(width: active ? 10 : 8, height: active ? 10 : 8)
                    .frame(width: 16)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: active)
        }
        .accessibilityIdentifier("period-\(option.rawValue)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func readout(_ window: DaybookPeriod.Window, _ view: DaybookPeriod) -> some View {
        let totals = window.summary.totals
        let value: String
        if let totals {
            if let item = totals.first, totals.count == 1 {
                value = item.key.journalAmount(item.value) + " " + item.key.code
            } else {
                value = totals.isEmpty ? "0" : "\(totals.count) currencies"
            }
        } else {
            value = "Unavailable"
        }
        return VStack(spacing: 2) {
            Text(verbatim: value).font(.journal(.body)).monospacedDigit().lineLimit(1)
                .contentTransition(reduceMotion ? .identity : .numericText())
            Text(view.title(for: window, today: today))
                .contentTransition(reduceMotion ? .identity : .opacity)
                .font(.caption).foregroundStyle(Color.journalBody).lineLimit(2)
        }
        .minimumScaleFactor(0.65)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sundialPreview")
    }
}

/// Interpolate the angle, so the ring and needle follow the same curve on
/// narrow phones and at larger text sizes, including mid-swipe reversals.
private struct DialPointer: Shape {
    var angle: Double
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = DialArc.point(angle, radius: 144, in: rect.size)
        var path = Path()
        path.addEllipse(in: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16))
        path.move(to: DialArc.point(angle, radius: 132, in: rect.size))
        path.addLine(to: DialArc.point(angle, radius: 94, in: rect.size))
        return path
    }
}

private struct DialArc: Shape {
    static func point(_ degrees: Double, radius: CGFloat, in size: CGSize) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: size.width * (275 - radius * CGFloat(cos(radians))) / 360,
                       y: size.height * (120 + radius * CGFloat(sin(radians))) / 240)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: Self.point(-51, radius: 144, in: rect.size))
        for degree in -50...51 {
            path.addLine(to: Self.point(Double(degree), radius: 144, in: rect.size))
        }
        for i in -30...30 {
            let degree = Double(i) * 1.7
            path.move(to: Self.point(degree, radius: 134, in: rect.size))
            path.addLine(to: Self.point(degree, radius: i.isMultiple(of: 5) ? 124 : 130, in: rect.size))
        }
        return path
    }
}
