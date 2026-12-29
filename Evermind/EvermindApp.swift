import SwiftUI
import UIKit

@main
struct EvermindApp: App {
    @State private var ledger = LedgerSession()

    var body: some Scene {
        WindowGroup {
            ConversationScreen(ledger: ledger)
                .tint(.accentColor)
                .modifier(PrivacyCover())
                .task { await ledger.load() }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification
                )) { _ in ledger.lock() }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification
                )) { _ in Task { await ledger.load() } }
        }
    }
}

struct PrivacyCover: ViewModifier {
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.privacySensitive()
            .overlay {
                if phase != .active {
                    ZStack {
                        Color.pine.ignoresSafeArea()
                        Wordmark()
                    }
                    .accessibilityHidden(true)
                }
            }
    }
}
