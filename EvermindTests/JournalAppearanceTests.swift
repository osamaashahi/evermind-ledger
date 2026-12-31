#if os(iOS) && !SWIFT_PACKAGE
import UIKit
import XCTest
@testable import Evermind

/// The hosted test target sees the app's compiled asset catalog and registered fonts.
final class JournalAppearanceTests: XCTestCase {
    @MainActor
    func testJournalFacesAreRegistered() {
        for name in ["EBGaramond-Medium", "EBGaramond-MediumItalic",
                     "EBGaramond-SemiBold", "EvermindMono-Medium"] {
            XCTAssertEqual(UIFont(name: name, size: 18)?.fontName, name)
        }
    }

    @MainActor
    func testAlpineArtworkUsesTheSameFraming() throws {
        let day = try XCTUnwrap(UIImage(named: "Alpine"))
        let night = try XCTUnwrap(UIImage(named: "Moonlight"))
        XCTAssertGreaterThan(day.size.height, 0)
        XCTAssertGreaterThan(night.size.height, 0)
        XCTAssertEqual(day.size.width / day.size.height, night.size.width / night.size.height, accuracy: 0.005)
    }
}
#endif
