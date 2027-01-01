import SwiftUI
import UIKit

@main
struct EvermindApp: App {
    nonisolated static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Sumrise"

    @AppStorage("daybookAppearance") private var appearance = DaybookAppearance.defaultMode
    private static let model = V13Runtime()
    @State private var ledger = LedgerSession(suggestionModel: EvermindApp.model, timeout: .seconds(30),
                                              regionalCurrency: { LedgerCurrency.suggested })

    var body: some Scene {
        WindowGroup {
            JournalScreen(ledger: ledger)
                // Drop all per-journal sheets, caches and unsent text on lock, restore or erasure.
                .id(ledger.journalIdentity)
                .preferredColorScheme(appearance.scheme)
                .tint(.accentColor)
                .modifier(PrivacyCover())
                .task { await ledger.load() }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification
                )) { _ in
                    ledger.lock()
                    Task { await Self.model.unload() }
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: UIApplication.didReceiveMemoryWarningNotification
                )) { _ in Task { await Self.model.unload() } }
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
                        Color.conversation.ignoresSafeArea()
                        Wordmark()
                    }
                    .accessibilityHidden(true)
                }
            }
    }
}
