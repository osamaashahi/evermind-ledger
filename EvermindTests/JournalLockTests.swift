import Foundation
import XCTest
@testable import Evermind

final class JournalLockTests: XCTestCase {
    @MainActor
    private final class Authenticator: JournalAuthenticating {
        var requests: [JournalLock.Action] = []
        var replies: [@MainActor @Sendable (JournalLock.Outcome) -> Void] = []

        func authenticate(_ action: JournalLock.Action,
                          reply: @escaping @MainActor @Sendable (JournalLock.Outcome) -> Void) {
            requests.append(action)
            replies.append(reply)
        }

        // Keep old replies so tests can simulate a racing callback.
        func cancel() {}
    }

    private func preferences() -> UserDefaults {
        let suite = "JournalLockTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }

    @MainActor
    func testChangeProtectionRequiresVerificationAndSurvivesLaunch() async {
        let defaults = preferences()
        let auth = Authenticator()
        let lock = JournalLock(authenticator: auth, defaults: defaults)
        lock.becameActive()
        XCTAssertFalse(lock.enabled)
        XCTAssertFalse(lock.locked)
        XCTAssertTrue(auth.requests.isEmpty)
        lock.setEnabled(true)
        XCTAssertFalse(lock.enabled)
        auth.replies[0](.failed("Not enrolled"))
        XCTAssertFalse(lock.enabled)
        XCTAssertEqual(lock.message, "Not enrolled")
        lock.setEnabled(true)
        auth.replies[1](.verified)
        XCTAssertTrue(lock.enabled)
        XCTAssertFalse(lock.locked)
        XCTAssertNil(lock.message)

        let relaunched = JournalLock(authenticator: auth, defaults: defaults)
        XCTAssertTrue(relaunched.locked)
        relaunched.setEnabled(false)
        XCTAssertEqual(auth.requests, [.enable, .enable])
        relaunched.becameActive()
        auth.replies[2](.verified)
        XCTAssertFalse(relaunched.locked)
        relaunched.setEnabled(false)
        auth.replies[3](.cancelled)
        XCTAssertTrue(relaunched.enabled)
        relaunched.setEnabled(false)
        auth.replies[4](.verified)
        XCTAssertEqual(auth.requests, [.enable, .enable, .unlock, .disable, .disable])
        XCTAssertFalse(JournalLock(authenticator: auth, defaults: defaults).locked)
        relaunched.endSession()
        XCTAssertFalse(relaunched.locked)
    }

    @MainActor
    func testCancellationAndFailureStayLockedUntilExplicitRetry() async {
        let auth = Authenticator()
        let lock = JournalLock(authenticator: auth, defaults: preferences())
        lock.setEnabled(true)
        auth.replies[0](.verified)
        lock.endSession()
        XCTAssertTrue(lock.locked)
        lock.becameActive()
        lock.becameActive()
        lock.unlock()
        XCTAssertTrue(lock.authenticating)
        XCTAssertEqual(auth.requests, [.enable, .unlock])
        auth.replies[1](.cancelled)
        lock.becameActive()
        XCTAssertTrue(lock.locked)
        XCTAssertFalse(lock.authenticating)
        XCTAssertEqual(auth.requests.count, 2)
        lock.unlock()
        auth.replies[2](.failed("Try again"))
        XCTAssertTrue(lock.locked)
        lock.unlock()
        auth.replies[3](.verified)
        XCTAssertFalse(lock.locked)
        XCTAssertNil(lock.message)
        lock.endSession()
        XCTAssertTrue(lock.locked)
    }

    @MainActor
    func testBackgroundInvalidatesEveryOutstandingRequest() async {
        let auth = Authenticator()
        let lock = JournalLock(authenticator: auth, defaults: preferences())
        lock.setEnabled(true)
        lock.endSession()
        auth.replies[0](.verified)
        XCTAssertFalse(lock.enabled)
        lock.setEnabled(true)
        auth.replies[1](.verified)
        lock.setEnabled(false)
        lock.endSession()
        auth.replies[2](.verified)
        XCTAssertTrue(lock.enabled)
        lock.becameActive()
        lock.endSession()
        lock.becameActive()
        auth.replies[3](.verified)
        XCTAssertTrue(lock.locked)
        XCTAssertTrue(lock.authenticating)
        auth.replies[4](.verified)
        XCTAssertFalse(lock.locked)
    }
}
