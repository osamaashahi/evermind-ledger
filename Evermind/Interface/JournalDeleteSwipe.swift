import SwiftUI
import UIKit

/// Use the space between the name and price first. If narrowing would
/// wrap a long row, slide it intact so the list never jumps under a finger.
private struct SwipeRowLayout: Layout {
    var travel: CGFloat
    let clearance: CGFloat

    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(proposal)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let row = subviews[0]
        var inset: CGFloat = 0
        // Edge-to-edge prices need a little breathing room beside Delete.
        let reserved = JournalSwipe.actionWidth + clearance
        let shift = travel + clearance * min(1, travel / JournalSwipe.actionWidth)
        if travel > 0, bounds.width > reserved {
            let narrow = ProposedViewSize(width: bounds.width - reserved, height: nil)
            let size = row.sizeThatFits(narrow)
            if size.height <= bounds.height && size.width <= bounds.width - reserved {
                inset = min(shift, reserved)
            }
        }
        // SwiftUI mirrors layout coordinates for right-to-left interfaces.
        row.place(at: CGPoint(x: bounds.minX - shift + inset, y: bounds.minY),
                  proposal: ProposedViewSize(width: bounds.width - inset, height: bounds.height))
    }
}

struct JournalDeleteSwipe: ViewModifier {
    let id: String
    @Binding var revealed: String?
    let pending: Bool
    let clearance: CGFloat
    let delete: () -> Void

    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rowSize = CGSize.zero
    @State private var translation: CGFloat?
    @GestureState private var legacyDrag = LegacyDrag.idle

    private enum LegacyDrag { case idle, vertical, horizontal(CGFloat) }

    private var swipe: JournalSwipe {
        JournalSwipe(width: rowSize.width, isOpen: revealed == id, rightToLeft: direction == .rightToLeft)
    }

    private var drag: CGFloat {
        if case .horizontal(let x) = legacyDrag { return x }
        return translation ?? 0
    }

    private var legacyIdle: Bool {
        if case .idle = legacyDrag { return true }
        return false
    }

    func body(content: Content) -> some View {
        let travel = swipe.distance(drag)
        let armed = swipe.target(drag) == .delete
        let tracking = !legacyIdle || translation != nil
        let row = SwipeRowLayout(travel: travel, clearance: clearance) {
            content.accessibilityAction(named: Text("Delete")) { delete() }
        }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { rowSize = $0 }
            .overlay(alignment: .trailing) {
                if travel > 0 {
                    deleteButton(travel: travel, armed: armed)
                        .transition(.identity)
                }
            }
            .contentShape(Rectangle())
            .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, new in new }
            .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: swipe.isOpen)
            .animation(reduceMotion || tracking ? nil : .smooth(duration: 0.23), value: tracking)
            .onDisappear {
                translation = nil
                if revealed == id { revealed = nil }
            }

        if #available(iOS 18.0, *) {
            row.gesture(JournalRowPan(changed: { translation = $0 }, ended: finish))
        } else {
            // iOS 17 has no UIGestureRecognizerRepresentable. Let List scroll
            // simultaneously, locking out Delete if the drag starts vertically.
            row.simultaneousGesture(DragGesture(minimumDistance: 16, coordinateSpace: .global)
                .updating($legacyDrag) { gesture, state, _ in
                    let delta = gesture.translation
                    switch state {
                    case .vertical: return
                    case .idle where !JournalSwipe.horizontal(x: delta.width, y: delta.height):
                        state = .vertical
                    default: state = .horizontal(delta.width)
                    }
                }
                .onEnded { gesture in
                    if case .vertical = legacyDrag { return }
                    let delta = gesture.translation
                    finish(CGPoint(x: delta.width, y: delta.height))
                })
        }
    }

    private func deleteButton(travel: CGFloat, armed: Bool) -> some View {
        Button(action: delete) {
            VStack(spacing: 1) {
                Image("Etching-delete").resizable().scaledToFit().frame(width: 24, height: 24)
                if rowSize.height >= 50 {
                    Text("Delete").font(.journal(.footnote)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .foregroundStyle(armed ? Color.journalOnAction : Color.accentColor)
            .frame(width: max(JournalSwipe.actionWidth, travel), height: rowSize.height)
            .background(armed ? Color.journalAccent : Color.journalAccent.opacity(0.09))
            .overlay(alignment: .leading) { Color.journalAccent.opacity(0.35).frame(width: 1) }
            // Clip the artwork inside the button so the accessible frame
            // and the visible hit target always describe the same area.
            .frame(width: travel, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(swipe.isOpen)
        .accessibilityHidden(!swipe.isOpen)
        .accessibilityLabel("Delete")
        .accessibilityIdentifier(pending ? "swipeDeletePending" : "swipeDeleteExpense")
    }

    private func finish(_ delta: CGPoint) {
        translation = nil
        guard JournalSwipe.horizontal(x: delta.x, y: delta.y) else { return }
        switch swipe.target(delta.x) {
        case .closed: revealed = nil
        case .revealed: revealed = id
        case .delete: delete()
        }
    }
}

@available(iOS 18.0, *)
private struct JournalRowPan: UIGestureRecognizerRepresentable {
    let changed: (CGFloat?) -> Void
    let ended: (CGPoint) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return JournalSwipe.horizontal(x: velocity.x, y: velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        // Use window coordinates so moving the button cannot affect the next sample.
        let delta = pan.translation(in: nil)
        switch pan.state {
        case .began, .changed: changed(delta.x)
        case .ended: ended(delta)
        default: changed(nil)
        }
    }
}
