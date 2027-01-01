#if os(iOS) && !SWIFT_PACKAGE
import UIKit
import XCTest
@testable import Evermind

/// The hosted test target sees the app's compiled asset catalog and registered fonts.
final class JournalAppearanceTests: XCTestCase {
    func testWidgetIsEmbeddedWithArtworkAndNavigationScheme() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("SumriseWidget.appex")))
        let config = try XCTUnwrap(widget.infoDictionary?["NSExtension"] as? [String: Any])
        XCTAssertEqual(config["NSExtensionPointIdentifier"] as? String, "com.apple.widgetkit-extension")
        XCTAssertNotNil(widget.url(forResource: "Assets", withExtension: "car"))
        let urls = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertTrue(urls.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains("sumrise") == true })
    }

    @MainActor
    func testSystemClearsTheWindowOverrideAfterEitherTheme() {
        let window = UIWindow(frame: .zero)
        let anchor = DaybookWindowStyle.Anchor()
        anchor.appearance = .dark
        window.addSubview(anchor)
        XCTAssertEqual(window.overrideUserInterfaceStyle, .dark)
        anchor.appearance = .system
        XCTAssertEqual(window.overrideUserInterfaceStyle, .unspecified)
        anchor.appearance = .light
        XCTAssertEqual(window.overrideUserInterfaceStyle, .light)
        anchor.appearance = .system
        XCTAssertEqual(window.overrideUserInterfaceStyle, .unspecified)
    }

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
