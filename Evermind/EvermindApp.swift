import SwiftUI
import UIKit

@main
struct EvermindApp: App {
    nonisolated static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Sumrise"

    @AppStorage("daybookAppearance") private var appearance = DaybookAppearance.defaultMode
    @Environment(\.scenePhase) private var phase
    @State private var lock = JournalLock(authenticator: DeviceAuthentication())
    private static let model = V13Runtime()
    @State private var ledger = LedgerSession(suggestionModel: EvermindApp.model, timeout: .seconds(30),
                                              regionalCurrency: { LedgerCurrency.suggested })

    var body: some Scene {
        WindowGroup {
            Group {
                if lock.locked {
                    LockedJournal()
                } else {
                    JournalScreen(ledger: ledger)
                        .id(ledger.journalIdentity)
                        .task {
                            if !lock.locked && UIApplication.shared.isProtectedDataAvailable {
                                await ledger.load()
                            }
                        }
                }
            }
            .environment(lock)
            .preferredColorScheme(appearance.scheme)
            .tint(.accentColor)
            .modifier(PrivacyCover())
            .onChange(of: phase, initial: true) { _, phase in
                if phase == .background {
                    lock.endSession()
                    if lock.locked { ledger.lock() }
                } else if phase == .active && UIApplication.shared.isProtectedDataAvailable {
                    lock.becameActive()
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.protectedDataWillBecomeUnavailableNotification
            )) { _ in
                lock.endSession()
                ledger.lock()
                Task { await Self.model.unload() }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.didReceiveMemoryWarningNotification
            )) { _ in Task { await Self.model.unload() } }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )) { _ in
                if phase == .active { lock.becameActive() }
                if !lock.locked { Task { await ledger.load() } }
            }
        }
    }
}

struct PrivacyCover: ViewModifier {
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.privacySensitive()
            .accessibilityHidden(phase != .active)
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
