import SwiftUI
import UIKit

/// Both the press that starts on the small dial and subsequent drags on
/// the expanded dial feed the same selection. Only release commits a swipe.
@Observable
final class SundialPicker {
    private(set) var phase: LunarPhase?
    private(set) var highlighted = DaybookPeriod.daily
    @ObservationIgnored var panel = CGRect.zero
    @ObservationIgnored private var scrub: SundialScrub?

    func open(_ period: DaybookPeriod, phase: LunarPhase) {
        highlighted = period
        self.phase = phase
        scrub = nil
    }

    func move(_ location: CGPoint, from start: CGPoint) {
        guard phase != nil else { return }
        if scrub == nil { scrub = SundialScrub(highlighted) }
        if let target = scrub?.update(translation: location.y - start.y, location: location, panel: panel) {
            highlighted = target
        }
    }

    func release(_ select: (DaybookPeriod) -> Void) {
        let commit = scrub?.moved == true
        scrub = nil
        if commit && phase != nil {
            close()
            select(highlighted)
        }
    }

    func close() {
        phase = nil
        scrub = nil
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var picker = SundialPicker()

    func body(content: Content) -> some View {
        content
            .environment(picker)
            .accessibilityHidden(picker.phase != nil)
            .overlay {
                ZStack(alignment: .top) {
                    if let phase = picker.phase {
                        Color.black.opacity(0.13)
                            .ignoresSafeArea()
                            .onTapGesture { picker.close() }
                            .accessibilityHidden(true)
                        SundialOptions(picker: picker, phase: phase, index: index, selected: selected, today: today) { view in
                            if view != period { perform(.inspect(selected, view)) }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 54)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.82, anchor: UnitPoint(x: 0.76, y: 0.47)).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: picker.phase != nil)
            }
            .onChange(of: scenePhase) { if scenePhase != .active { picker.close() } }
            .onChange(of: page) { picker.close() }
            .onChange(of: selected) { picker.close() }
            .onChange(of: period) { picker.close() }
    }
}

private struct SundialOptions: View {
    let picker: SundialPicker
    let phase: LunarPhase
    let index: Daybook
    let selected: String
    let today: String
    let select: (DaybookPeriod) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var drawn = false
    private let angles: [Double] = [-38, -13, 13, 38]

    var body: some View {
        let view = picker.highlighted
        let window = view.window(in: index, selected: selected)
        let angle = angles[DaybookPeriod.allCases.firstIndex(of: view) ?? 0]
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack(alignment: .topLeading) {
                DialArc()
                    .trim(from: 0, to: drawn || reduceMotion ? 1 : 0)
                    .stroke(Color.journalPending.opacity(0.72), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.32), value: drawn)
                Capsule().fill(Color.accentColor)
                    .frame(width: w * 0.105, height: 1.3)
                    .offset(x: -w * 0.31)
                    .rotationEffect(.degrees(-angle))
                    .position(x: w * 0.764, y: h * 0.5)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.17), value: angle)
                ForEach(Array(DaybookPeriod.allCases.enumerated()), id: \.offset) { i, option in
                    let radians = angles[i] * .pi / 180
                    let x = w * (0.764 - 0.4 * CGFloat(cos(radians)))
                    let y = h * (0.5 + 0.6 * CGFloat(sin(radians)))
                    choice(option, active: option == view)
                        .frame(width: x + 8, height: 44, alignment: .trailing)
                        .position(x: (x + 8) / 2, y: y)
                        .opacity(drawn || reduceMotion ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16).delay(0.024 * Double(i)), value: drawn)
                }
                Button { picker.close() } label: {
                    Sundial(phase: phase, scrubbing: false)
                        .frame(width: min(w * 0.4, 140), height: min(w * 0.4, 140))
                        .contentShape(Circle())
                }
                .accessibilityLabel("Close period picker")
                .accessibilityIdentifier("closeSundial")
                .position(x: w * 0.76, y: h * 0.375)
                readout(window, view)
                    .frame(width: w * 0.46)
                    .position(x: w * 0.76, y: h * 0.842)
            }
            .buttonStyle(.plain)
            .frame(width: w, height: h)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 9, coordinateSpace: .global)
                .onChanged { value in picker.move(value.location, from: value.startLocation) }
                .onEnded { _ in picker.release(select) })
        }
        .frame(maxWidth: 360)
        .frame(height: textSize.isAccessibilitySize ? 250 : 220)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background(Color.conversation, in: RoundedRectangle(cornerRadius: 17))
        .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Color.journalRule, lineWidth: 0.6) }
        .shadow(color: .black.opacity(0.09), radius: 10, y: 5)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { picker.panel = $0 }
        .onAppear { drawn = true }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { picker.close() }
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
                    .overlay {
                        if active { Circle().stroke(Color.accentColor, lineWidth: 1).frame(width: 16, height: 16) }
                    }
                    .frame(width: 16)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: active)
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
                .font(.caption).foregroundStyle(Color.journalBody).lineLimit(2)
        }
        .minimumScaleFactor(0.65)
        .multilineTextAlignment(.center)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: view)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sundialPreview")
    }
}

private struct DialArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ degrees: Double, _ radius: CGFloat) -> CGPoint {
            let a = degrees * .pi / 180
            return CGPoint(x: rect.width * (275 - radius * CGFloat(cos(a))) / 360,
                           y: rect.height * (120 + radius * CGFloat(sin(a))) / 240)
        }
        path.move(to: point(-51, 144))
        for degree in -50...51 { path.addLine(to: point(Double(degree), 144)) }
        for i in -30...30 {
            let degree = Double(i) * 1.7
            path.move(to: point(degree, 134))
            path.addLine(to: point(degree, i.isMultiple(of: 5) ? 124 : 130))
        }
        return path
    }
}
