import SwiftUI
import UIKit

/// A separate opaque window covers the whole scene, including SwiftUI sheets,
/// file pickers and alerts, without tearing down their unsaved state.
struct JournalShield: UIViewRepresentable {
    let lock: JournalLock
    let covered: Bool
    let scheme: ColorScheme?

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ view: Anchor, context: Context) {
        view.lock = lock
        view.scheme = scheme
        view.update(covered)
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) {
        view.update(false)
    }

    final class Anchor: UIView {
        weak var lock: JournalLock?
        var scheme: ColorScheme?
        private var shield: UIWindow?
        private weak var original: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window {
                // Files or a full-screen sheet can temporarily detach the presenting view.
                original = window
                update(lock?.locked == true)
            }
        }

        func update(_ covered: Bool) {
            if !covered {
                guard let shield else { return }
                original?.accessibilityElementsHidden = false
                original?.isUserInteractionEnabled = true
                shield.isHidden = true
                original?.makeKey()
                self.shield = nil
                return
            }
            guard shield == nil, let original = window ?? self.original, let scene = original.windowScene, let lock else { return }
            self.original = original
            original.endEditing(true)
            original.accessibilityElementsHidden = true
            original.isUserInteractionEnabled = false
            let controller = UIHostingController(rootView: LockedJournal().environment(lock))
            controller.view.accessibilityViewIsModal = true
            let cover = UIWindow(windowScene: scene)
            cover.windowLevel = .alert + 1
            cover.backgroundColor = .systemBackground
            cover.overrideUserInterfaceStyle = scheme == .dark ? .dark : scheme == .light ? .light : .unspecified
            cover.rootViewController = controller
            shield = cover
            cover.makeKeyAndVisible()
        }
    }
}
