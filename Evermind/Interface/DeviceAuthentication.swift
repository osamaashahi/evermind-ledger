import LocalAuthentication
import SwiftUI

@MainActor
final class DeviceAuthentication: JournalAuthenticating {
    private var context: LAContext?

    func authenticate(_ action: JournalLock.Action,
                      reply: @escaping @MainActor @Sendable (JournalLock.Outcome) -> Void) {
        let context = LAContext()
        let policy: LAPolicy = action == .enable ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var error: NSError?
        let available = context.canEvaluatePolicy(policy, error: &error)
        if action == .enable && context.biometryType != .faceID {
            reply(.failed("Face ID is unavailable. Check Face ID & Passcode in iPhone Settings."))
            return
        }
        guard available else {
            reply(Self.outcome(for: error))
            return
        }

        let reason: String
        switch action {
        case .enable:
            context.localizedFallbackTitle = ""
            reason = "Turn on Face ID for Sumrise."
        case .disable: reason = "Turn off Face ID for Sumrise."
        case .unlock: reason = "Unlock your Sumrise journal."
        }
        self.context = context
        context.evaluatePolicy(policy, localizedReason: reason) { [weak self, weak context] success, error in
            let result: JournalLock.Outcome = success ? .verified : Self.outcome(for: error)
            Task { @MainActor in
                guard let self, let context, self.context === context else { return }
                self.context = nil
                reply(result)
            }
        }
    }

    func cancel() {
        context?.invalidate()
        context = nil
    }

    private nonisolated static func outcome(for error: Error?) -> JournalLock.Outcome {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel, .userFallback: return .cancelled
        case .biometryNotEnrolled: return .failed("Set up Face ID in iPhone Settings, then try again.")
        case .biometryNotAvailable: return .failed("Allow Face ID for Sumrise in iPhone Settings, then try again.")
        case .biometryLockout: return .failed("Unlock your iPhone with its passcode, then try again.")
        case .passcodeNotSet: return .failed("Set an iPhone passcode in Settings, then try again.")
        default: return .failed("Couldn’t verify your identity. Please try again.")
        }
    }
}

struct LockedJournal: View {
    @Environment(JournalLock.self) private var lock

    var body: some View {
        VStack(spacing: 18) {
            Wordmark()
            if let message = lock.message {
                Text(message).font(.subheadline).foregroundStyle(Color.journalBody)
                    .multilineTextAlignment(.center)
            }
            Button("Unlock Sumrise", action: lock.unlock)
                .buttonStyle(LedgerButtonStyle())
                .accessibilityIdentifier("unlockJournal")
                .disabled(lock.authenticating)
        }
        .frame(maxWidth: 300)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.conversation.ignoresSafeArea())
    }
}
