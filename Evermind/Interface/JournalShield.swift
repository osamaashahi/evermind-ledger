import SwiftUI
import UIKit

/// A separate opaque window covers the whole scene, including SwiftUI sheets,
/// file pickers and alerts, without tearing down their unsaved state.
struct JournalShield: UIViewRepresentable {
    let lock: JournalLock
    let inactive: Bool
    let scheme: ColorScheme?

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.lock = lock
        view.scheme = scheme
        view.inactive = inactive
        view.update(inactive || lock.locked)
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) {
        view.update(false)
    }

    final class Anchor: UIView {
        weak var lock: JournalLock?
        var inactive = false
        var scheme: ColorScheme?
        private var shield: UIWindow?
        private weak var original: UIWindow?
        private var blocked = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window {
                // Files or a full-screen sheet can temporarily detach the presenting view.
                original = window
                update(inactive || lock?.locked == true)
            }
        }

        func update(_ covered: Bool) {
            guard covered, let lock else {
                if blocked {
                    original?.accessibilityElementsHidden = false
                    original?.isUserInteractionEnabled = true
                    blocked = false
                }
                if let shield {
                    let wasKey = shield.isKeyWindow
                    shield.isHidden = true
                    if wasKey { original?.makeKey() }
                    self.shield = nil
                }
                return
            }
            guard let original = window ?? self.original, let scene = original.windowScene else { return }
            let cover: UIWindow
            if let shield {
                cover = shield
            } else {
                let controller = UIHostingController(rootView: ShieldContent().environment(lock))
                controller.view.accessibilityViewIsModal = true
                cover = UIWindow(windowScene: scene)
                cover.windowLevel = .alert + 1
                cover.backgroundColor = UIColor(Color.conversation)
                cover.rootViewController = controller
                shield = cover
            }
            cover.overrideUserInterfaceStyle = scheme == .dark ? .dark : scheme == .light ? .light : .unspecified
            // App-switcher snapshots need a cover above UIKit dialogs too.
            // Keep transient system sheets and the keyboard's key window intact.
            if !inactive && lock.locked {
                original.endEditing(true)
                original.accessibilityElementsHidden = true
                original.isUserInteractionEnabled = false
                blocked = true
                if !cover.isKeyWindow { cover.makeKeyAndVisible() }
            } else {
                cover.isHidden = false
            }
        }
    }

    private struct ShieldContent: View {
        @Environment(JournalLock.self) private var lock

        var body: some View {
            if lock.locked {
                LockedJournal()
            } else {
                ZStack {
                    Color.conversation.ignoresSafeArea()
                    Wordmark()
                }
                .accessibilityHidden(true)
            }
        }
    }
}
