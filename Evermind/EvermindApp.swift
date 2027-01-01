import SwiftUI
import UIKit

@main
struct EvermindApp: App {
    nonisolated static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Sumrise"

    @AppStorage("daybookAppearance") private var appearance = DaybookAppearance.defaultMode
    @Environment(\.scenePhase) private var phase
    @State private var lock = JournalLock(authenticator: DeviceAuthentication())
    @State private var shortcut: JournalShortcut?
    private static let model = V13Runtime()
    @State private var ledger = LedgerSession(suggestionModel: EvermindApp.model, timeout: .seconds(30),
                                              regionalCurrency: { LedgerCurrency.suggested })

    var body: some Scene {
        WindowGroup {
            Group {
                if lock.locked && ledger.snapshot == nil {
                    LockedJournal()
                } else {
                    JournalScreen(ledger: ledger, shortcut: $shortcut)
                        .id(ledger.journalIdentity)
                        .background(JournalShield(lock: lock, inactive: phase != .active, appearance: appearance))
                        .allowsHitTesting(!lock.locked)
                        .accessibilityHidden(lock.locked)
                        .task {
                            if !lock.locked && UIApplication.shared.isProtectedDataAvailable {
                                await ledger.load()
                            }
                        }
                }
            }
            .onOpenURL { url in
                if let intent = JournalShortcut(url: url) { shortcut = intent }
            }
            .environment(lock)
            .background(DaybookWindowStyle(appearance: appearance).allowsHitTesting(false))
            .tint(.accentColor)
            .modifier(PrivacyCover())
            .onChange(of: phase, initial: true) { _, phase in
                if phase == .background {
                    // Keep unfinished drafts in memory behind the
                    // shield. Actual loss of file protection still purges them.
                    shortcut = nil
                    lock.endSession()
                } else if phase == .active && UIApplication.shared.isProtectedDataAvailable {
                    lock.becameActive()
                    Task { if !lock.locked && ledger.snapshot == nil { await ledger.load() } }
                }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.protectedDataWillBecomeUnavailableNotification
            )) { _ in
                shortcut = nil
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
                Task { if !lock.locked { await ledger.load() } }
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
