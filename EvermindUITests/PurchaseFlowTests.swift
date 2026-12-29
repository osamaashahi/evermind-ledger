import XCTest

@MainActor
final class PurchaseFlowTests: XCTestCase {
    private var app: XCUIApplication!

    private func start() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["EVERMIND_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        tap(app.buttons["openLedger"])
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 25), "Missing \(element)", file: file, line: line)
        if !element.isHittable { app.swipeUp() }
        element.tap()
    }

    private func enter(_ item: String, _ price: String) {
        tap(app.textFields["itemInput"])
        app.textFields["itemInput"].typeText(item)
        tap(app.textFields["amountInput"])
        app.textFields["amountInput"].typeText(price)
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["addExpense"])
    }

    private func checkTotal(_ expected: String, id: String = "todayAmount",
                            file: StaticString = #filePath, line: UInt = #line) {
        let total = app.staticTexts[id]
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let check = XCTNSPredicateExpectation(predicate: matches, object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 30), .completed,
                       "Expected \(expected) for \(id), found \(total.exists ? total.label : "missing")",
                       file: file, line: line)
    }

    private func replaceAmount(_ price: String) {
        let amount = app.textFields["editAmountInput"]
        XCTAssertTrue(amount.waitForExistence(timeout: 25))
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let count = (amount.value as? String)?.count ?? 0
        XCTAssertGreaterThan(count, 0)
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + price)
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["applyEdit"])
    }

    func testCurrencyRecoveryEditAndUndo() {
        start()
        checkTotal("0")
        capture("01 New ledger")
        enter("Oats", "4")
        XCTAssertTrue(app.buttons["currencySuggestion"].waitForExistence(timeout: 25))
        capture("02 Currency choice")
        app.terminate()
        app.launch()
        tap(app.buttons["openLedger"])
        checkTotal("0")
        tap(app.buttons["resumeSave"])
        tap(app.buttons["currencySuggestion"])
        checkTotal("4.00")

        enter("Tea", "2")
        checkTotal("6.00")
        app.terminate()
        app.launch()
        tap(app.buttons["openLedger"])
        checkTotal("6.00")
        capture("03 Saved expenses")
        tap(app.buttons.matching(identifier: "editExpense").firstMatch)
        replaceAmount("3")
        checkTotal("7.00")
        tap(app.buttons.matching(identifier: "undoExpense").firstMatch)
        tap(app.buttons["Undo expense"])
        checkTotal("4.00")

        app.terminate()
        app.launch()
        tap(app.buttons["openLedger"])
        checkTotal("4.00")
        XCTAssertEqual(app.buttons.matching(identifier: "undoExpense").count, 1)
    }

    func testFilterSpendingAndEditItsSource() {
        start()
        checkTotal("0")
        enter("Onions", "340")
        tap(app.buttons["currencySuggestion"])
        checkTotal("340.00")
        enter("Carrots", "280")
        checkTotal("620.00")
        enter("Flour", "280")
        checkTotal("900.00")

        let spending = app.buttons["showSpending"]
        if !spending.isHittable { app.swipeDown() }
        tap(spending)
        checkTotal("USD 900.00", id: "spending-USD")
        tap(app.segmentedControls.buttons["Today"])
        tap(app.buttons["chooseItems"])
        tap(app.buttons["select-Onions"])
        tap(app.buttons["select-Carrots"])
        tap(app.buttons["applyItems"])
        checkTotal("USD 620.00", id: "spending-USD")
        XCTAssertTrue(app.buttons["source-Onions"].exists)
        XCTAssertTrue(app.buttons["source-Carrots"].exists)
        XCTAssertFalse(app.buttons["source-Flour"].exists)
        capture("04 Onions and carrots")

        tap(app.buttons["source-Carrots"])
        tap(app.buttons["editSource"])
        replaceAmount("250")
        checkTotal("USD 590.00", id: "spending-USD")
        tap(app.buttons["source-Carrots"])
        let current = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Paid USD 250.00"))
        let original = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Paid USD 280.00"))
        XCTAssertTrue(current.firstMatch.waitForExistence(timeout: 25))
        XCTAssertTrue(original.firstMatch.waitForExistence(timeout: 25))
        capture("05 Expense history")
        tap(app.buttons["closeSource"])
        checkTotal("USD 590.00", id: "spending-USD")
    }
}
