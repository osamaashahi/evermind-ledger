import XCTest

final class PurchaseFlowTests: XCTestCase {
    @MainActor
    func testCurrencyRecoveryEditAndUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["EVERMIND_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 12), "Missing \(element)")
            if !element.isHittable { app.swipeUp() }
            element.tap()
        }
        func enter(_ item: String, _ price: String) {
            tap(app.textFields["itemInput"])
            app.textFields["itemInput"].typeText(item)
            tap(app.textFields["amountInput"])
            app.textFields["amountInput"].typeText(price)
            if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
            tap(app.buttons["addExpense"])
        }
        func checkTotal(_ expected: String) {
            let total = app.staticTexts["todayAmount"]
            let matches = NSPredicate(format: "label == %@", expected)
            let check = XCTNSPredicateExpectation(predicate: matches, object: total)
            XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 10), .completed)
        }

        checkTotal("0")
        capture("01 New ledger")
        enter("Oats", "4")
        XCTAssertTrue(app.buttons["currencySuggestion"].waitForExistence(timeout: 10))
        capture("02 Currency choice")
        app.terminate()
        app.launch()
        checkTotal("0")
        tap(app.buttons["resumeSave"])
        tap(app.buttons["currencySuggestion"])
        checkTotal("4.00")

        enter("Tea", "2")
        checkTotal("6.00")
        app.terminate()
        app.launch()
        checkTotal("6.00")
        capture("03 Saved expenses")
        tap(app.buttons.matching(identifier: "editExpense").firstMatch)
        let amount = app.textFields["editAmountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 10))
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let count = (amount.value as? String)?.count ?? 0
        XCTAssertGreaterThan(count, 0)
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + "3")
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["applyEdit"])
        checkTotal("7.00")
        tap(app.buttons.matching(identifier: "undoExpense").firstMatch)
        tap(app.buttons["Undo expense"])
        checkTotal("4.00")

        app.terminate()
        app.launch()
        checkTotal("4.00")
        XCTAssertEqual(app.buttons.matching(identifier: "undoExpense").count, 1)
    }
}
