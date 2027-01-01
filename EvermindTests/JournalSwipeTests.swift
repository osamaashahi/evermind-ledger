import XCTest
@testable import Evermind

final class JournalSwipeTests: XCTestCase {
    func testPartialSwipeRevealsAndFullSwipeDeletesAcrossRowSizesAndDirections() {
        for width: CGFloat in [260, 340, 390, 620] {
            for rtl in [true, false] {
                let swipe = JournalSwipe(width: width, isOpen: false, rightToLeft: rtl)
                let trailing = rtl ? width : -width
                XCTAssertEqual(swipe.target(0.30 * trailing), .revealed)
                XCTAssertEqual(swipe.target(0.55 * trailing), .revealed)
                XCTAssertEqual(swipe.target(0.87 * trailing), .delete)
                XCTAssertEqual(swipe.distance(2 * trailing), width)
                XCTAssertEqual(swipe.distance(-trailing), 0)
                XCTAssertEqual(swipe.target(-trailing), .closed)
            }
        }
    }

    func testOpenRowClosesOnReverseSwipeAndNeverDeletesFromSmallMovements() {
        let open = JournalSwipe(width: 340, isOpen: true, rightToLeft: false)
        XCTAssertEqual(open.distance(0), JournalSwipe.actionWidth)
        XCTAssertEqual(open.target(18), .revealed)
        XCTAssertEqual(open.target(60), .closed)
        XCTAssertEqual(open.target(-18), .revealed)
        XCTAssertEqual(open.target(-210), .delete)
        let closed = JournalSwipe(width: 340, isOpen: false, rightToLeft: false)
        XCTAssertEqual(closed.target(-17), .closed)
        XCTAssertEqual(JournalSwipe(width: 0, isOpen: false, rightToLeft: false).target(-250), .closed)
    }

    func testVerticalAndDiagonalDragsStayWithTheList() {
        XCTAssertFalse(JournalSwipe.horizontal(x: 0, y: 0))
        XCTAssertFalse(JournalSwipe.horizontal(x: -15, y: 90))
        XCTAssertFalse(JournalSwipe.horizontal(x: 100, y: -95))
        XCTAssertTrue(JournalSwipe.horizontal(x: -100, y: 10))
        XCTAssertTrue(JournalSwipe.horizontal(x: 100, y: -12))
    }
}
