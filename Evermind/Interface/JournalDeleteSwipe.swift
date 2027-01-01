import SwiftUI
import UIKit

/// A native List swipe translates the entire cell. Here only the entry
/// button moves, inside the existing clipping shape and fixed border.
struct JournalDeleteSwipe: ViewModifier {
    let id: String
    @Binding var revealed: String?
    let pending: Bool
    let delete: () -> Void

    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var translation: CGFloat?
    @GestureState private var legacyDrag = LegacyDrag.idle

    private enum LegacyDrag { case idle, vertical, horizontal(CGFloat) }

    private var swipe: JournalSwipe {
        JournalSwipe(width: width, isOpen: revealed == id, rightToLeft: direction == .rightToLeft)
    }

    private var distance: CGFloat {
        if case .horizontal(let x) = legacyDrag { return swipe.distance(x) }
        return swipe.distance(translation ?? 0)
    }

    func body(content: Content) -> some View {
        let travel = distance
        let row = content
            .accessibilityAction(named: Text("Delete")) { delete() }
            .offset(x: swipe.rightToLeft ? travel : -travel)
            .overlay(alignment: .trailing) {
                Button(action: delete) {
                    Image(systemName: "trash")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: travel)
                        .frame(maxHeight: .infinity)
                        .background(Color.red)
                        .clipped()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(swipe.isOpen)
                .accessibilityHidden(!swipe.isOpen)
                .accessibilityLabel("Delete")
                .accessibilityIdentifier(pending ? "swipeDeletePending" : "swipeDeleteExpense")
            }
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: swipe.isOpen)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
