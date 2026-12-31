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
    func testRakaposhiHasDistinctPaperAndInkWithMatchingFraming() throws {
        let paper = try XCTUnwrap(UIImage(named: "Rakaposhi", in: .main,
                                         compatibleWith: UITraitCollection(userInterfaceStyle: .light)))
        let ink = try XCTUnwrap(UIImage(named: "Rakaposhi", in: .main,
                                       compatibleWith: UITraitCollection(userInterfaceStyle: .dark)))
        XCTAssertEqual(paper.size, ink.size)
        XCTAssertGreaterThan(paper.size.height, 0)
        XCTAssertEqual(paper.size.width / paper.size.height, 476.0 / 195.0, accuracy: 0.005)
        XCTAssertNotEqual(try XCTUnwrap(paper.pngData()), try XCTUnwrap(ink.pngData()))
    }
}
#endif
