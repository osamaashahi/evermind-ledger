import Foundation
import Observation

@MainActor
protocol JournalAuthenticating: AnyObject {
    func authenticate(_ action: JournalLock.Action,
                      reply: @escaping @MainActor @Sendable (JournalLock.Outcome) -> Void)
    func cancel()
}

/// Only the preference survives a launch. A successful unlock belongs to one
/// foreground session, including when a system prompt temporarily makes it inactive.
@MainActor
@Observable
final class JournalLock {
    enum Action: Sendable { case enable, disable, unlock }
    enum Outcome: Sendable { case verified, cancelled, failed(String) }

    private static let key = "requireFaceID"
    private let defaults: UserDefaults
    private let authenticator: any JournalAuthenticating
    private var request: UUID?
    private var promptOnActivation: Bool
    private(set) var enabled: Bool
    private(set) var locked: Bool
    private(set) var message: String?
    var authenticating: Bool { request != nil }

    init(authenticator: any JournalAuthenticating, defaults: UserDefaults = .standard) {
        let required = defaults.bool(forKey: Self.key)
        self.defaults = defaults
        self.authenticator = authenticator
        enabled = required
        locked = required
        promptOnActivation = required
    }

    func becameActive() {
        guard promptOnActivation else { return }
        promptOnActivation = false
        unlock()
    }

    func endSession() {
        // Invalidate the request before cancelling. A late callback must never
        // reopen the journal or switch off protection in a later session.
        request = nil
        authenticator.cancel()
        locked = enabled
        promptOnActivation = enabled
        message = nil
    }

    func unlock() {
        guard locked else { return }
        promptOnActivation = false
        verify(.unlock)
    }

    func clearSetupMessage() {
        if !locked && !authenticating { message = nil }
    }

    func setEnabled(_ newValue: Bool) {
        guard !locked, newValue != enabled else { return }
        verify(newValue ? .enable : .disable)
    }

    private func verify(_ action: Action) {
        guard request == nil else { return }
        message = nil
        let token = UUID()
        request = token
        authenticator.authenticate(action) { [weak self] outcome in
            guard let self, self.request == token else { return }
            self.request = nil
            switch outcome {
            case .verified:
                switch action {
                case .unlock:
                    self.locked = false
                case .enable, .disable:
                    self.enabled = action == .enable
                    self.defaults.set(self.enabled, forKey: Self.key)
                }
            case .cancelled: break
            case .failed(let reason): self.message = reason
            }
        }
    }
}
