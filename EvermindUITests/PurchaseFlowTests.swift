import XCTest

@MainActor
final class PurchaseFlowTests: XCTestCase {
    private var app: XCUIApplication!

    private func start(largeText: Bool = false) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["EVERMIND_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        }
        launch()
    }

    private func launch() {
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60), "Launch did not reach the foreground")
    }

    private func openMenuItem(_ id: String, label: String) {
        tap(app.buttons["daybookMenu"])
        // Some system menu presentations expose the title alone.
        let match = NSPredicate(format: "identifier == %@ OR label == %@", id, label)
        tap(app.buttons.matching(match).firstMatch)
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

    private func dragLeft(on row: XCUIElement, full: Bool) {
        // Stop before lifting so velocity cannot turn a short reveal into a full swipe.
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        let end = row.coordinate(withNormalizedOffset: CGVector(dx: full ? 0.05 : 0.62, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    private func tapRevealedDelete(on row: XCUIElement, identifier: String) {
        dragLeft(on: row, full: false)
        let action = app.buttons[identifier]
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts.firstMatch.exists, "A short drag must only reveal the action")
        XCTAssertTrue(action.isHittable)
        action.tap()
    }

    private func enter(_ item: String, _ price: String?, quantity: String? = nil) {
        tap(app.buttons["newExpense"])
        let itemField = app.textFields["itemInput"]
        XCTAssertTrue(itemField.waitForExistence(timeout: 20))
        if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { tap(itemField) }
        itemField.typeText(item)
        checkField(itemField, value: item)
        if let price {
            let amount = app.textFields["amountInput"]
            tap(amount)
            amount.typeText(price)
            checkField(amount, value: price)
        }
        if let quantity {
            if app.buttons["finishTyping"].exists { tap(app.buttons["finishTyping"]) }
            tap(app.buttons["moreDetails"])
            let count = app.textFields["quantityInput"]
            tap(count)
            count.typeText(quantity)
            checkField(count, value: quantity)
        }
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["addExpense"])
    }

    private func checkTotal(_ expected: String, id: String = "dayTotal", timeout: TimeInterval = 30,
                            file: StaticString = #filePath, line: UInt = #line) {
        let total = id == "dayTotal" ? app.buttons[id] : app.staticTexts[id]
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let check = XCTNSPredicateExpectation(predicate: matches, object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: timeout), .completed,
                       "Expected \(expected) for \(id), found \(total.exists ? total.label : "missing")",
                       file: file, line: line)
    }

    private func replaceAmount(_ price: String, in amount: XCUIElement) {
        XCTAssertTrue(amount.waitForExistence(timeout: 25))
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let count = (amount.value as? String)?.count ?? 0
        XCTAssertGreaterThan(count, 0)
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + price)
        checkField(amount, value: price)
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
    }

    private func checkField(_ field: XCUIElement, value: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 10), .completed,
                       "Expected \(field.identifier) to contain \(value), found \(String(describing: field.value))",
                       file: file, line: line)
    }

    private func replaceAmount(_ price: String) {
        replaceAmount(price, in: app.textFields["editAmountInput"])
        tap(app.buttons["applyEdit"])
    }

    #if targetEnvironment(simulator)
    // A fresh CI simulator has no enrolled face. Verify failed setup, then
    // supply only the locked preference at launch, with real iOS authentication.
    func testFaceIDSettingsAndLockedLaunch() {
        start()
        openMenuItem("settings", label: "Settings")
        let toggle = app.switches.matching(identifier: "requireFaceID").firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        XCTAssertEqual(toggle.value as? String, "0")
        // SwiftUI exposes the entire labeled row as a switch. Hit the
        // actual control even when the row label does not forward taps.
        if !toggle.isHittable { app.swipeUp() }
        let x = toggle.frame.width > 100 ? 0.9 : 0.5
        toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        let error = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'faceIDError' OR label CONTAINS 'try again' OR label CONTAINS 'Face ID is unavailable'"
        )).firstMatch
        if !error.waitForExistence(timeout: 4) { app.swipeUp() }
        capture("Face ID unavailable")
        XCTAssertTrue(error.waitForExistence(timeout: 10), "Missing Face ID guidance. \(app.debugDescription)")
        XCTAssertEqual(toggle.value as? String, "0")
        tap(app.buttons["Done"])
        checkTotal("USD 0.00")

        app.terminate()
        app.launchArguments += ["-requireFaceID", "YES"]
        launch()
        let unlock = app.buttons["unlockJournal"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["dayTotal"].exists)
        XCTAssertFalse(app.buttons["daybookMenu"].exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch.exists)
        capture("Locked journal")
    }
    #endif

    func testMonthlyTrendsFromDaybook() {
        start()
        enter("Electricity", "1000", quantity: "25 kWh")
        checkTotal("USD 1,000.00")
        openMenuItem("trends", label: "Trends")
        let utilities = app.buttons["trendCategory-utilities"]
        XCTAssertTrue(utilities.waitForExistence(timeout: 25))
        let peaks = app.buttons["trendPeaksToggle"]
        XCTAssertTrue(peaks.waitForExistence(timeout: 10))
        if !peaks.isSelected { tap(peaks) }
        capture("Monthly spending")
        tap(peaks)
        XCTAssertFalse(peaks.isSelected)
        let comparison = app.buttons["trendCompare"]
        let lastMonth = comparison.label
        tap(comparison)
        tap(app.buttons["trendCompareLastYear"])
        XCTAssertTrue(comparison.waitForExistence(timeout: 10))
        XCTAssertNotEqual(comparison.label, lastMonth)
        capture("All spending with comparison")
        for period in ["Weekly", "Yearly", "Monthly"] {
            let button = app.buttons["trendInterval-\(period)"]
            tap(button)
            XCTAssertTrue(button.isSelected)
            XCTAssertTrue(utilities.waitForExistence(timeout: 10))
            if period != "Monthly" { capture("\(period) spending") }
        }
        tap(utilities)
        let electricity = app.buttons["trendItem-Electricity"]
        XCTAssertTrue(electricity.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["trendInterval-Monthly"].isSelected)
        XCTAssertTrue(peaks.waitForExistence(timeout: 10))
        XCTAssertFalse(peaks.isSelected)
        tap(peaks)
        capture("Utility items")
        tap(peaks)
        XCTAssertFalse(peaks.isSelected)
        XCTAssertTrue(electricity.exists)
        tap(app.buttons["trendCompare"])
        capture("Choose comparison month")
        tap(app.buttons["trendCompareLastYear"])
        XCTAssertTrue(peaks.waitForExistence(timeout: 10))
        XCTAssertFalse(peaks.isSelected)
        capture("Custom comparison without peaks")
        tap(peaks)
        XCTAssertTrue(peaks.isSelected)
        tap(electricity)
        XCTAssertTrue(app.buttons["trendReceipts"].waitForExistence(timeout: 25))
        capture("Electricity usage and average cost")
        tap(app.buttons["trendReceipts"])
        capture("Electricity receipts")
    }

    func testDaybookPeriodCycleAndDrillDown() {
        start()
        post("Tea 25, Milk", expecting: "Save")
        checkTotal("USD 25.00")
        let total = app.buttons["dayTotal"]
        checkField(total, value: "Daily")
        let ridge = app.descendants(matching: .any).matching(identifier: "daybookRidge").firstMatch
        XCTAssertTrue(ridge.waitForExistence(timeout: 10))
        tap(total)
        checkTotal("USD 25.00", id: "searchTotal-USD")
        XCTAssertTrue(app.buttons["choosePeriod"].label.contains("Today"))
        XCTAssertTrue(app.buttons["chooseCategory"].label.contains("All categories"))
        tap(app.buttons["backToDaybook"])
        checkField(total, value: "Daily")
        XCTAssertTrue(app.buttons["showEntries"].isSelected)
        tap(app.buttons["groupByCategory"])
        XCTAssertTrue(app.buttons["groupByCategory"].isSelected)
        XCTAssertFalse(app.sheets.firstMatch.exists)
        tap(app.buttons["showEntries"])
        checkField(total, value: "Daily")
        XCTAssertTrue(app.buttons["dayPurchase-Tea"].waitForExistence(timeout: 10))
        let dial = app.buttons["daybookSundial"]
        XCTAssertTrue(dial.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["period-Daily"].exists)
        tap(dial)
        XCTAssertTrue(app.buttons["period-Daily"].isSelected)
        capture("Sundial period picker")
        tap(app.buttons["closeSundial"])
        checkField(total, value: "Daily")
        XCTAssertFalse(app.buttons["All expenses"].exists)
        for period in ["Weekly", "Monthly", "Yearly", "Daily"] {
            tap(dial)
            let option = app.buttons["period-\(period)"]
            tap(option)
            checkField(total, value: period)
            XCTAssertFalse(option.exists)
            checkTotal("USD 25.00")
            XCTAssertTrue(app.buttons["pendingCount"].exists)
            XCTAssertTrue(ridge.waitForExistence(timeout: 10))
            capture("Daybook \(period)")
            if period == "Monthly" {
                tap(total)
                checkTotal("USD 25.00", id: "searchTotal-USD")
                XCTAssertFalse(app.buttons["choosePeriod"].label.contains("All dates"))
                capture("Monthly expenses")
                tap(app.buttons["backToDaybook"])
                checkField(total, value: "Monthly")
                ridge.swipeLeft()
                XCTAssertFalse(app.buttons["clearRidgePreview"].exists)
                checkField(total, value: "Monthly")
                XCTAssertTrue(app.buttons["pendingCount"].waitForExistence(timeout: 10))
            }
        }
        let center = dial.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.55, thenDragTo: center.withOffset(CGVector(dx: 0, dy: 30)),
                     withVelocity: .slow, thenHoldForDuration: 0.25)
        checkField(total, value: "Weekly")
        tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'subtotal-'")).firstMatch)
        checkField(total, value: "Daily")
        XCTAssertTrue(app.buttons["dayPurchase-Tea"].waitForExistence(timeout: 15))
    }

    func testLiveArtworkAndDaybookSettings() {
        start()
        openMenuItem("settings", label: "Settings")
        let theme = app.segmentedControls.firstMatch
        func preview(_ mode: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "preview-\(mode)").firstMatch
        }
        tap(theme.buttons["System"])
        let current = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'preview-'")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 12))
        let system = current.identifier == "preview-Ink" ? "Ink" : "Paper"
        for mode in ["Ink", "Paper"] {
            tap(theme.buttons[mode])
            XCTAssertTrue(preview(mode).waitForExistence(timeout: 12), "Preview should update while Settings is open")
            capture("Settings \(mode)")
            tap(theme.buttons["System"])
            XCTAssertTrue(preview(system).waitForExistence(timeout: 12), "System should restore the device appearance")
        }
        XCTAssertFalse(app.switches["showSundial"].exists)
        XCTAssertFalse(app.staticTexts["Show Sundial"].exists)
        tap(app.buttons["daybookPeriod"])
        tap(app.buttons["Monthly"])
        tap(app.buttons["Done"])
        checkField(app.buttons["dayTotal"], value: "Monthly")
        app.terminate()
        launch()
        checkField(app.buttons["dayTotal"], value: "Monthly")
        XCTAssertTrue(app.buttons["daybookSundial"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chooseDate"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "daybookRidge").firstMatch.exists)
        capture("Monthly with Sundial")
        tap(app.buttons["chooseDate"])
        tap(app.buttons["This month"])
        checkField(app.buttons["dayTotal"], value: "Monthly")
        tap(app.buttons["daybookSundial"])
        XCTAssertTrue(app.buttons["period-Monthly"].isSelected)
        tap(app.buttons["period-Daily"])
        checkField(app.buttons["dayTotal"], value: "Daily")
    }

    func testCategoryOpensMatchingExpenses() {
        start()
        post("Milk 20, Bread 10, Taxi 50", expecting: "Save")
        checkTotal("USD 80.00")
        let chart = app.buttons["categoryChartToggle"]
        let ring = app.descendants(matching: .any).matching(identifier: "categoryRing-USD").firstMatch
        XCTAssertFalse(chart.exists)
        tap(app.buttons["groupByCategory"])
        XCTAssertTrue(ring.waitForExistence(timeout: 10))
        XCTAssertTrue(chart.isSelected)
        let groceries = app.buttons["categoryLabel-USD-groceries"]
        checkField(groceries, value: "USD 30, 38%")
        XCTAssertFalse(groceries.isSelected)
        XCTAssertTrue(app.buttons["category-USD-transport"].exists)
        capture("Category chart")
        // The left side is Groceries (30 out of 80), starting clockwise at 12.
        ring.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: -49, dy: 0)).tap()
        XCTAssertTrue(app.buttons["categoryTrends"].waitForExistence(timeout: 10))
        XCTAssertTrue(groceries.isSelected)
        checkField(app.buttons["category-USD-groceries"], value: "Expanded")
        capture("Groceries selected on ring")
        tap(groceries)
        checkField(app.buttons["category-USD-groceries"], value: "Collapsed")
        tap(app.buttons["category-USD-groceries"])
        XCTAssertTrue(groceries.isSelected)
        tap(chart)
        XCTAssertFalse(chart.isSelected)
        XCTAssertFalse(ring.exists)
        checkField(app.buttons["category-USD-groceries"], value: "Expanded")
        XCTAssertTrue(app.buttons["categoryTrends"].waitForExistence(timeout: 10))
        capture("Daybook by category")
        checkTotal("USD 80.00")
        tap(app.buttons["showEntries"])
        XCTAssertTrue(app.buttons["dayPurchase-Milk"].waitForExistence(timeout: 10))
        openMenuItem("menuEntries", label: "All expenses")
        checkTotal("USD 80.00", id: "searchTotal-USD")
        tap(app.buttons["chooseCategory"])
        tap(app.buttons["Groceries"])
        checkTotal("USD 30.00", id: "searchTotal-USD")
        XCTAssertTrue(app.buttons["dayPurchase-Milk"].exists)
        XCTAssertFalse(app.buttons["dayPurchase-Taxi"].exists)
        capture("Groceries in All expenses")
    }

    func testJournalDataAndErasureGuards() {
        start()
        enter("Tea", "5")
        checkTotal("USD 5.00")
        tap(app.buttons["dayPurchase-Tea"])
        tap(app.buttons["Close"])
        checkTotal("USD 5.00")
        openMenuItem("settings", label: "Settings")
        tap(app.buttons["journalData"])
        XCTAssertTrue(app.buttons["eraseJournal"].waitForExistence(timeout: 15))
        for name in ["exportCSV", "createBackup", "chooseBackup", "restoreJournal", "mergeBackup"] {
            XCTAssertFalse(app.buttons[name].exists)
        }
        app.terminate()
        launch()
        checkTotal("USD 5.00")
        tap(app.buttons["dayPurchase-Tea"])
        tap(app.buttons["deleteExpense"])
        XCTAssertFalse(app.alerts.firstMatch.exists)
        checkTotal("USD 0.00")
        app.terminate()
        launch()
        checkTotal("USD 0.00")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
    }

    func testCurrencyRecoveryEditAndUndo() {
        start()
        checkTotal("USD 0.00")
        capture("01 New ledger")
        post("Oats 4 USD", expecting: "Choose currency")
        XCTAssertTrue(app.buttons["currencySuggestion"].waitForExistence(timeout: 25))
        capture("02 Currency choice")
        app.terminate()
        launch()
        checkTotal("0")
        tap(app.buttons["resumeSave"])
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 4.00")

        enter("Tea", "2")
        checkTotal("USD 6.00")
        app.terminate()
        launch()
        checkTotal("USD 6.00")
        capture("03 Saved expenses")
        tap(app.buttons["dayPurchase-Tea"])
        replaceAmount("3")
        checkTotal("USD 7.00")
        tap(app.buttons["dayPurchase-Tea"])
        tap(app.buttons["deleteExpense"])
        XCTAssertFalse(app.alerts.firstMatch.exists)
        checkTotal("USD 4.00")

        app.terminate()
        launch()
        checkTotal("USD 4.00")
        XCTAssertTrue(app.buttons["dayPurchase-Oats"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
        let purchases = NSPredicate(format: "identifier BEGINSWITH %@", "dayPurchase-")
        XCTAssertEqual(app.buttons.matching(purchases).count, 1)
    }

    func testFilterSpendingAndEditItsSource() {
        start()
        checkTotal("USD 0.00")
        enter("Onions", "340")
        checkTotal("USD 340.00")
        enter("Carrots", "280")
        checkTotal("USD 620.00")
        enter("Flour", "280")
        checkTotal("USD 900.00")

        openMenuItem("menuEntries", label: "All expenses")
        checkTotal("USD 900.00", id: "searchTotal-USD")
        tap(app.buttons["choosePeriod"])
        tap(app.buttons["Today"])
        tap(app.buttons["chooseItems"])
        tap(app.buttons["select-Onions"])
        tap(app.buttons["select-Carrots"])
        tap(app.buttons["applyItems"])
        checkTotal("USD 620.00", id: "searchTotal-USD")
        XCTAssertTrue(app.buttons["dayPurchase-Onions"].exists)
        XCTAssertTrue(app.buttons["dayPurchase-Carrots"].exists)
        XCTAssertFalse(app.buttons["dayPurchase-Flour"].exists)
        capture("04 Onions and carrots")

        tap(app.buttons["dayPurchase-Carrots"])
        replaceAmount("250")
        checkTotal("USD 590.00", id: "searchTotal-USD")
        tap(app.buttons["dayPurchase-Carrots"])
        tap(app.buttons["entryHistory"])
        XCTAssertTrue(paid("USD 280.00").waitForExistence(timeout: 25))
        capture("05 Expense history")
        tap(app.buttons["Close entry history"])
        tap(app.buttons["Close"])
        checkTotal("USD 590.00", id: "searchTotal-USD")
    }

    private func fillStarter(_ id: String, expecting action: String) {
        tap(app.buttons[id])
        let send = app.buttons["saveTyped"]
        XCTAssertTrue(send.waitForExistence(timeout: 20))
        XCTAssertTrue(send.label.contains(action), "Unexpected send action \(send.label)")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
    }

    private func post(_ text: String, expecting action: String? = nil, focused: Bool = false) {
        let field = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        let save = app.buttons["saveTyped"]
        if focused {
            // Ask already focused the composer. A second tap during the
            // keyboard animation can land on a key at the field's old position.
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        } else {
            tap(field)
            if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { tap(field) }
        }
        field.typeText(text)
        let entered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [entered], timeout: 20), .completed,
                       "Expected \(text), received \(String(describing: field.value))")
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        // iOS can expose just one line of a wrapped text field. The two
        // buttons always flank that field and align at the bottom of the bar.
        let leading = app.buttons.matching(NSPredicate(format: "identifier == 'newExpense' OR identifier == 'exitAsk'")).firstMatch
        XCTAssertTrue(leading.waitForExistence(timeout: 8))
        let left = leading.frame, right = save.frame, input = field.frame
        XCTAssertEqual(left.maxY, right.maxY, accuracy: 2, "Send should sit inside the composer")
        XCTAssertLessThan(left.midX, input.midX)
        XCTAssertLessThan(input.midX, right.midX)
        XCTAssertFalse(app.buttons["Clear input"].exists)
        if let action {
            let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", action),
                                                     object: save)
            XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 8), .completed,
                           "Expected \(action) for \(text), found \(save.label)")
        }
        tap(save)
    }

    private func ask(_ text: String) {
        tap(app.buttons["askEvermind"])
        XCTAssertFalse(app.textFields["questionInput"].exists)
        post(text, expecting: "Ask about spending", focused: true)
    }

    private func answer(_ label: String) {
        let predicate = NSPredicate(format: "identifier == %@ AND label == %@", "chatTotal-USD", label)
        let match = app.staticTexts.matching(predicate).firstMatch
        if !match.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(match.waitForExistence(timeout: 25), "Missing answer \(label)")
    }

    private func paid(_ amount: String) -> XCUIElement {
        let label = NSPredicate(format: "label == %@", "Paid \(amount)")
        return app.descendants(matching: .any).matching(label).firstMatch
    }

    private func checkDraftTotal(_ amount: String, file: StaticString = #filePath, line: UInt = #line) {
        // Resolve against the current app process. A previous XCUIElement can
        // still refer to the accessibility tree from before termination.
        let total = app.staticTexts.matching(identifier: "draftTotal").firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 30), "No draft total", file: file, line: line)
        XCTAssertEqual(total.label, amount, file: file, line: line)
    }

    func testFirstOutsideTapDismissesComposerWithoutOpeningMenu() {
        start()
        let field = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        tap(field)
        field.typeText("milk")
        let menu = app.buttons["daybookMenu"]
        // Tap the physical position even when the dismissal layer covers the button.
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let settings = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "settings", "Settings"
        )).firstMatch
        XCTAssertFalse(settings.waitForExistence(timeout: 1))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertEqual(field.value as? String, "milk")
        tap(menu)
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
    }

    func testJournalEntrySafetyAndKeyboard() {
        start()
        checkTotal("USD 0.00")
        let field = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        post("Milk 0,500")
        let warning = app.buttons["composerError"]
        XCTAssertTrue(warning.waitForExistence(timeout: 15), "Missing correction guidance. \(app.debugDescription)")
        XCTAssertTrue(warning.label.contains("0.50") && warning.label.contains("500"))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        checkField(field, value: "Milk 0,500")
        checkTotal("USD 0.00")

        app.terminate()
        launch()
        post("Bought 6 oranges for 170", expecting: "Save")
        checkTotal("USD 170.00")
        // An embedded Return must leave both lines in the composer until
        // the inline arrow is tapped. post() checks the field before sending.
        post("Tea 25\nBread 5", expecting: "Save")
        checkTotal("USD 200.00")
        let question = "How much did I spend today?"
        ask(question)
        answer("USD 200.00")
        tap(app.buttons["editQuestion"])
        checkField(field, value: question)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        capture("Edit a spending question")
    }

    func testCloseAndDeleteDraft() {
        start()
        post("Dragon fruit", expecting: "Check details")
        XCTAssertTrue(app.textFields["reviewItem"].waitForExistence(timeout: 40))
        tap(app.buttons["Close"])
        XCTAssertTrue(pendingReview.waitForExistence(timeout: 15))
        app.terminate()
        launch()
        tap(pendingReview)
        tap(app.buttons["deleteDraft"])
        XCTAssertFalse(app.alerts.firstMatch.exists)
        checkTotal("USD 0.00")
        let deleted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: pendingReview)
        XCTAssertEqual(XCTWaiter.wait(for: [deleted], timeout: 15), .completed)
        app.terminate()
        launch()
        checkTotal("USD 0.00")
        XCTAssertFalse(pendingReview.exists)
    }

    func testElectricityHistoryAndCategories() {
        start()
        post("Electricity 17320", expecting: "Save")
        checkTotal("USD 17,320.00")
        let expense = app.buttons["dayPurchase-Electricity"]
        tap(expense)
        let category = app.buttons["expenseCategory"]
        XCTAssertTrue(category.waitForExistence(timeout: 15))
        checkField(category, value: "Utilities")
        tap(app.buttons["moreDetails"])
        let quantity = app.textFields["quantityInput"]
        tap(quantity)
        quantity.typeText("433")
        if app.buttons["finishTyping"].exists { tap(app.buttons["finishTyping"]) }
        tap(app.buttons["applyEdit"])
        checkTotal("USD 17,320.00")
        tap(expense)
        tap(app.buttons["moreDetails"])
        checkField(quantity, value: "433 kWh")
        tap(app.buttons["moreDetails"])
        XCTAssertTrue(app.staticTexts["entryRate"].label.contains("40.00 / kWh"))
        tap(app.buttons["entryHistory"])
        let change = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Added quantity' AND label CONTAINS '433 kWh'")).firstMatch
        if !change.isHittable { app.swipeUp() }
        XCTAssertTrue(change.waitForExistence(timeout: 15))
        XCTAssertFalse(paid("USD 17,320.00").exists)
        capture("Electricity change history")
        tap(app.buttons["Close entry history"])
        tap(app.buttons["Close"])

        post("Milk 10, Water tanker 3500", expecting: "Save")
        checkTotal("USD 20,830.00")
        post("How much did I spend on utilities today?", expecting: "Check spending")
        answer("USD 20,820.00")
        capture("Water tanker in Utilities")
        tap(app.buttons["Close"])
        ask("How much did I spend on groceries today?")
        answer("USD 10.00")
        tap(app.buttons["Close"])
        openMenuItem("menuEntries", label: "All expenses")
        tap(app.buttons["chooseCategory"])
        tap(app.buttons["Utilities"])
        checkTotal("USD 20,820.00", id: "searchTotal-USD")
        XCTAssertFalse(app.buttons["dayPurchase-Milk"].exists)
        capture("Utilities filter")
    }

    func testCountedExpenseAndManualQuantity() {
        start()
        enter("Carrots", "50", quantity: "6")
        checkTotal("USD 50.00")
        // Exercise the ordinary launch path with a saved currency.
        app.terminate()
        launch()
        checkTotal("USD 50.00")
        post("6 oranges for 170")
        checkTotal("USD 220.00")
        XCTAssertFalse(app.textFields["reviewItem"].exists)
        app.terminate()
        launch()
        checkTotal("USD 220.00")
        for item in ["oranges", "Carrots"] {
            tap(app.buttons["dayPurchase-\(item)"])
            tap(app.buttons["moreDetails"])
            checkField(app.textFields["quantityInput"], value: "6 pcs")
            tap(app.buttons["Close"])
        }
    }

    func testCompactJournalSpacing() {
        start()
        post("Tea 25, Milk, Bread 150")
        checkTotal("USD 175.00")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)

        checkCompactRows(["dayPurchase-Tea", "price-Milk", "dayPurchase-Bread"])
    }

    private func checkCompactRows(_ identifiers: [String]) {
        func rowFrames() -> [CGRect] {
            let rows = identifiers.map { app.buttons[$0] }
            for row in rows { XCTAssertTrue(row.waitForExistence(timeout: 10)) }
            return rows.map { $0.frame }.sorted { $0.minY < $1.minY }
        }

        let day = rowFrames()
        capture("Compact Daybook")
        openMenuItem("menuEntries", label: "All expenses")
        XCTAssertTrue(app.textFields["expenseSearch"].waitForExistence(timeout: 10))
        let timeline = rowFrames()
        capture("Compact All expenses")

        // Native swipe actions can expose the full cell as the accessibility
        // frame. Compare row alignment and vertical density in both lists.
        for frames in [day, timeline] {
            for frame in frames {
                XCTAssertEqual(frame.minX, day[0].minX, accuracy: 1)
                XCTAssertEqual(frame.maxX, day[0].maxX, accuracy: 1)
                XCTAssertGreaterThanOrEqual(frame.height, 44)
                XCTAssertLessThanOrEqual(frame.height, 56, "Single-line entries should stay compact at default text size")
            }
            for (first, next) in zip(frames, frames.dropFirst()) {
                XCTAssertEqual(next.minY, first.maxY, accuracy: 1, "Rows should share a divider without a gap")
            }
        }
    }

    func testLongPressDeletesOnlySelectedExpense() {
        start()
        post("Tea 25, Bread 150")
        checkTotal("USD 175.00")
        app.buttons["dayPurchase-Tea"].press(forDuration: 1.2)
        tap(app.buttons.matching(NSPredicate(format: "identifier == 'deleteExpense' OR label == 'Delete expense'")).firstMatch)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        checkTotal("USD 150.00")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
        XCTAssertTrue(app.buttons["dayPurchase-Bread"].exists)
    }

    func testMixedSaveUndoAndPermanentDeletion() {
        start()
        post("Tea 25")
        checkTotal("USD 25.00")
        post("Milk, Bread 150", expecting: "Add price later")
        checkTotal("USD 175.00")
        XCTAssertTrue(app.buttons["price-Milk"].exists)
        XCTAssertFalse(app.textFields["reviewItem"].exists)
        tap(app.buttons["undoLastChange"])
        checkTotal("USD 25.00")
        XCTAssertFalse(app.buttons["price-Milk"].exists)
        XCTAssertFalse(app.buttons["dayPurchase-Bread"].exists)
        let tea = app.buttons["dayPurchase-Tea"]
        // The row stops participating in hit testing while the composer is
        // focused. Capture its physical position before activating the field.
        let rowFrame = tea.frame
        let rowCenter = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: rowFrame.midX, dy: rowFrame.midY))
        let field = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        tap(field)
        field.typeText("Coffee 7")
        rowCenter.tap()
        XCTAssertFalse(app.buttons["applyEdit"].waitForExistence(timeout: 1))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        checkField(field, value: "Coffee 7")
        tap(tea)
        XCTAssertTrue(app.buttons["applyEdit"].waitForExistence(timeout: 8))
        tap(app.buttons["Close"])
        dragLeft(on: tea, full: true)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        checkTotal("USD 0.00")
        XCTAssertFalse(app.buttons["undoLastChange"].exists)
        checkField(field, value: "Coffee 7")
        app.terminate()
        launch()
        checkTotal("USD 0.00")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
    }

    func testSearchExpensesAndCompleteTwoPrices() {
        start()
        post("Tea 25, Milk, Bread")
        checkTotal("USD 25.00")
        tap(app.buttons["pendingCount"])
        tap(app.buttons["price-Milk"])
        let price = app.textFields["priceInput"]
        XCTAssertTrue(price.waitForExistence(timeout: 15))
        price.typeText("50")
        tap(app.buttons["saveNextPrice"])
        let next = app.textFields.matching(NSPredicate(format: "label == 'Price for Bread'")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        next.typeText("15")
        tap(app.buttons["savePrice"])
        XCTAssertTrue(app.staticTexts["All caught up."].waitForExistence(timeout: 15))
        tap(app.buttons["backToDaybook"])
        checkTotal("USD 90.00")
        openMenuItem("menuEntries", label: "All expenses")
        let search = app.textFields["expenseSearch"]
        tap(search)
        search.typeText("mil")
        checkTotal("USD 50.00", id: "searchTotal-USD")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
        tap(app.buttons["Done"])
        tap(app.buttons["dayPurchase-Milk"])
        tap(app.buttons["Close"])
        checkField(search, value: "mil")
        tap(app.buttons["clearExpenseSearch"])
        XCTAssertTrue(app.buttons["dayPurchase-Tea"].waitForExistence(timeout: 15))
    }

    func testAutomaticIntentAndChoice() {
        start()
        post("Coffee 25", expecting: "Save")
        checkTotal("USD 25.00")
        post("How much did I spend on coffee today?", expecting: "Check spending")
        answer("USD 25.00")
        tap(app.buttons["Close"])
        post("coffee today", expecting: "Choose search or expense")
        let search = app.buttons["Search spending"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Add expense"].exists)
        capture("Search or add a purchase")
        // iOS 26 can show a popover with outside-tap cancellation instead
        // of a separate Cancel button.
        if app.buttons["Cancel"].exists {
            tap(app.buttons["Cancel"])
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.24)).tap()
        }
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
        let field = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        checkField(field, value: "coffee today")
        tap(app.buttons["saveTyped"])
        tap(app.buttons["Search spending"])
        answer("USD 25.00")
        tap(app.buttons["Close"])
        checkTotal("USD 25.00")
        post("coffee today", expecting: "Choose search or expense")
        tap(app.buttons["Add expense"])
        let item = app.textFields["itemInput"]
        XCTAssertTrue(item.waitForExistence(timeout: 20))
        XCTAssertEqual((item.value as? String)?.lowercased(), "coffee")
        let amount = app.textFields["amountInput"]
        tap(amount)
        amount.typeText("5")
        if app.buttons["finishTyping"].exists { tap(app.buttons["finishTyping"]) }
        tap(app.buttons["addExpense"])
        checkTotal("USD 30.00")
        XCTAssertFalse(app.buttons["saveTyped"].exists)
        XCTAssertFalse(app.buttons["pendingCount"].exists)
    }

    func testWeekdayDialAndContainedSwipe() {
        start()
        post("Tea 25, Milk 40", expecting: "Save")
        checkTotal("USD 65.00")
        let tea = app.buttons["dayPurchase-Tea"]
        let strip = app.descendants(matching: .any).matching(identifier: "weekdayDial").firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 15))
        let earlier = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.5))
        let later = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5))
        later.press(forDuration: 0.08, thenDragTo: earlier, withVelocity: .slow, thenHoldForDuration: 0.15)
        checkTotal("USD 0.00")
        XCTAssertFalse(tea.exists)
        XCTAssertTrue(app.buttons["returnToday"].exists)
        capture("Weekday scrub")
        earlier.press(forDuration: 0.08, thenDragTo: later, withVelocity: .slow, thenHoldForDuration: 0.15)
        if app.buttons["returnToday"].exists {
            // Small differences in the system touch samples can leave a
            // partial step at the end. Continue past the Today limit.
            earlier.press(forDuration: 0.08, thenDragTo: later, withVelocity: .slow, thenHoldForDuration: 0.15)
        }
        checkTotal("USD 65.00")
        XCTAssertTrue(tea.waitForExistence(timeout: 10))
        let frame = tea.frame
        let action = app.buttons["swipeDeleteExpense"]
        XCTAssertFalse(action.exists)
        dragLeft(on: tea, full: false)
        capture("Delete stays inside the row")
        XCTAssertTrue(action.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(action.isHittable, action.debugDescription)
        XCTAssertGreaterThanOrEqual(action.frame.minX, frame.minX - 1)
        XCTAssertLessThanOrEqual(action.frame.maxX, frame.maxX + 1)
        XCTAssertEqual(action.frame.midY, frame.midY, accuracy: 2)
        // The purchase's accessibility frame includes its overlay. Check
        // the actual Delete target and its tap, not a gap between AX frames.
        XCTAssertGreaterThanOrEqual(tea.frame.minX, frame.minX - 1)
        XCTAssertEqual(action.frame.width, 76, accuracy: 2)
        XCTAssertEqual(tea.frame.midY, action.frame.midY, accuracy: 2)
        checkTotal("USD 65.00")
        tap(action)
        checkTotal("USD 40.00")
        XCTAssertFalse(tea.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testDaySwipeAndDraftDestination() {
        start()
        let total = app.buttons["dayTotal"]
        XCTAssertTrue(total.waitForExistence(timeout: 20))
        total.swipeRight()
        XCTAssertTrue(app.buttons["returnToday"].waitForExistence(timeout: 8))
        let date = app.staticTexts["composerDate"]
        XCTAssertFalse(date.exists)
        let field = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        tap(field)
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        let earlier = date.label
        field.typeText("Milk 250")
        total.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: date)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
        tap(app.buttons["returnToday"])
        XCTAssertFalse(date.exists)
        tap(field)
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        XCTAssertEqual(date.label, earlier)
        checkField(field, value: "Milk 250")
        tap(app.buttons["moveDraft"])
        XCTAssertFalse(date.exists)
        tap(app.buttons["saveTyped"])
        checkTotal("USD 250.00")
    }

    func testDaybookFirstRunAndPendingManualPrice() {
        start()
        checkTotal("USD 0.00")
        XCTAssertEqual(app.staticTexts["daybookTitle"].label, "Sumrise")
        XCTAssertTrue(app.buttons["newExpense"].exists)
        XCTAssertEqual(app.buttons["askEvermind"].label, "Ask Sumrise")
        fillStarter("tryTea", expecting: "Save Tea USD 180")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
        tap(app.buttons["saveTyped"])
        checkTotal("USD 180.00")
        XCTAssertTrue(app.buttons["dayPurchase-Tea"].exists)

        enter("Bread", nil, quantity: "1 pack")
        XCTAssertTrue(app.buttons["price-Bread"].waitForExistence(timeout: 25))
        checkTotal("USD 180.00")
        capture("19 Daybook with one missing price")
        app.terminate()
        launch()
        checkTotal("USD 180.00")
        tap(app.buttons["pendingCount"])
        priceBread()
        XCTAssertTrue(app.staticTexts["All caught up."].waitForExistence(timeout: 25))
        tap(app.buttons["backToDaybook"])
        checkTotal("USD 280.00")
        XCTAssertFalse(app.buttons["pendingCount"].exists)
        tap(app.buttons["dayPurchase-Bread"])
        checkTotal("USD 100.00 / pack", id: "entryRate")
        tap(app.buttons["moreDetails"])
        XCTAssertEqual(app.textFields["quantityInput"].value as? String, "1 pack")
    }

    func testDiscardManualPendingKeepsSpendingAndHistoryClean() {
        start()
        enter("Tea", "180")
        checkTotal("USD 180.00")
        tap(app.buttons["dayPurchase-Tea"])
        let save = app.buttons["applyEdit"]
        XCTAssertTrue(save.waitForExistence(timeout: 25))
        XCTAssertFalse(save.isEnabled)
        tap(app.buttons["Close"])
        enter("Rice", nil, quantity: "500 g")
        let pending = app.buttons["price-Rice"]
        XCTAssertTrue(pending.waitForExistence(timeout: 25))
        tapRevealedDelete(on: pending, identifier: "swipeDeletePending")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: pending)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 15), .completed)
        checkTotal("USD 180.00")
        app.terminate()
        launch()
        checkTotal("USD 180.00")
        XCTAssertFalse(app.buttons["price-Rice"].exists)
    }

    func testDirectSaveAndAskLastPrice() {
        start()
        post("Bought 2L milk for 410 and bread for 150", expecting: "Save")
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        checkTotal("USD 560.00")
        let milk = app.buttons["dayPurchase-milk"]
        let bread = app.buttons["dayPurchase-bread"]
        XCTAssertTrue(milk.waitForExistence(timeout: 10))
        XCTAssertTrue(milk.label.contains("205.00 / L"), milk.label)
        XCTAssertTrue(bread.exists)
        XCTAssertFalse(bread.label.contains(" / "), bread.label)
        capture("Daybook with and without a unit price")
        ask("How much did I pay for milk last time?")
        checkTotal("USD 410.00", id: "answerPaid")
        checkTotal("USD 205.00 / L", id: "answerUnitPrice")
        capture("20 Last price per litre")
        tap(app.buttons["answerCompare"])
        let quantity = app.textFields["offerQuantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 25))
        XCTAssertEqual(quantity.value as? String, "2")
        tap(app.buttons["Close without saving"])
        tap(app.buttons["Close"])
        checkTotal("USD 560.00")
    }

    func testQuantityReminderAndEggRecall() {
        start()
        post("6 Desi eggs for 170", expecting: "Save")
        checkTotal("USD 170.00")
        post("Desi eggs 180", expecting: "Save")
        XCTAssertFalse(app.buttons["saveQuantities"].exists)
        checkTotal("USD 350.00")
        post("how much have i been spending on eggs", expecting: "Check spending")
        answer("USD 350.00")
        capture("Eggs includes desi eggs")
        tap(app.buttons["Close"])
        post("Desi eggs 200", expecting: "Save")
        checkTotal("USD 550.00")
        app.terminate()
        launch()
        checkTotal("USD 550.00")
        tap(app.buttons["dayPurchase-Desi eggs"].firstMatch)
        XCTAssertTrue(app.buttons["useLastQuantity"].waitForExistence(timeout: 15))
        tap(app.buttons["useLastQuantity"])
        checkField(app.textFields["quantityInput"], value: "6 pcs")
    }

    func testShopAndVarietyPriceHistory() {
        start()
        post("1 L Milk 250", expecting: "Save")
        checkTotal("USD 250.00")
        tap(app.buttons["dayPurchase-Milk"])
        tap(app.buttons["moreDetails"])
        let shop = app.textFields["shopInput"]
        let variety = app.textFields["varietyInput"]
        tap(shop)
        XCTAssertEqual(shop.label, "Shop/Brand")
        shop.typeText("West Market")
        checkField(shop, value: "West Market")
        tap(variety)
        variety.typeText("Whole")
        checkField(variety, value: "Whole")
        if app.buttons["finishTyping"].exists { tap(app.buttons["finishTyping"]) }
        capture("Optional shop or brand and variety")
        tap(app.buttons["applyEdit"])
        checkTotal("USD 250.00")
        post("1 L Milk (Whole) 260 at Fresh Mart, 1 L Milk (Skim) 190 at East Market", expecting: "Save")
        checkTotal("USD 700.00")
        app.terminate()
        launch()
        checkTotal("USD 700.00")
        let whole = app.buttons.matching(NSPredicate(format: "identifier == 'dayPurchase-Milk' AND label CONTAINS 'Whole'")).firstMatch
        tap(whole)
        tap(app.buttons["entryPriceHistory"])
        XCTAssertTrue(app.staticTexts["Last paid by shop or brand · USD / L"].waitForExistence(timeout: 25))
        capture("Whole milk prices by shop")
        // Assert the receipt rows in the opened series, not the whole app.
        let history = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'priceHistoryRow-'"))
        for (name, amount) in [("West Market", "250"), ("Fresh Mart", "260")] {
            let row = history.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, amount)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "Missing \(name) at \(amount)")
        }
        XCTAssertEqual(history.count, 2)
        XCTAssertFalse(history.matching(NSPredicate(format: "label CONTAINS 'East Market'")).firstMatch.exists)
    }

    func testOneTapPriceComparisonAndHistory() {
        start()
        enter("Milk", "410", quantity: "2 L")
        checkTotal("USD 410.00")

        post("Is 1.5 L of milk for 300 cheaper?", expecting: "Compare")
        let cheaper = NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
                                  "priceVerdict", "USD 5 less per L")
        let verdict = app.descendants(matching: .any).matching(cheaper).firstMatch
        XCTAssertTrue(verdict.waitForExistence(timeout: 25))
        capture("21 Compare a quote without recording it")
        tap(app.buttons["Close without saving"])
        checkTotal("USD 410.00")

        tap(app.buttons["dayPurchase-Milk"])
        tap(app.buttons["entryPriceHistory"])
        tap(app.buttons["Compare a new price"])
        replaceAmount("1.5", in: app.textFields["offerQuantity"])
        let price = app.textFields["offerAmount"]
        tap(price)
        price.typeText("300")
        checkField(price, value: "300")
        checkField(app.textFields["offerQuantity"], value: "1.5")
        if app.buttons["finishTyping"].exists { tap(app.buttons["finishTyping"]) }
        XCTAssertTrue(verdict.waitForExistence(timeout: 25))
        tap(app.buttons["savePriceOffer"])
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Price history · USD / L"].waitForExistence(timeout: 25))
        for amount in ["USD 300.00 for 1.5 L", "USD 410.00 for 2 L"] {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", amount)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 25), "Missing price history row for \(amount)")
        }
        capture("22 Price history after saving a purchase")
        app.terminate()
        launch()
        checkTotal("USD 710.00")
        tap(app.buttons.matching(identifier: "dayPurchase-Milk").firstMatch)
        tap(app.buttons["entryHistory"])
        XCTAssertTrue(app.staticTexts["Original entry"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Price history · USD / L"].exists)
        capture("23 Entry timeline")
        tap(app.buttons["Close entry history"])
        tap(app.buttons["entryTrends"])
        XCTAssertTrue(app.buttons["trendsFilter"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Milk"].exists)
        capture("24 Milk in Trends")
    }

    // Stable method names are also used as the workflow's required coverage
    // checks. Exercise their Daybook equivalents without a transcript.
    func testConversationDraftSurvivesRelaunchAndWaitsForConfirmation() {
        start()
        post("coffee 8 USD", expecting: "Choose currency")
        XCTAssertTrue(app.buttons["currencySuggestion"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        app.terminate()
        launch()
        checkTotal("0")
        tap(app.buttons["resumeSave"])
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 8.00")
        post("I paid 6 for tea", expecting: "Save")
        checkTotal("USD 14.00")
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        XCTAssertTrue(app.buttons["dayPurchase-tea"].exists)
        capture("06 Typed payments in Daybook")
    }

    func testEditOneDraftPriceAndUndoOneExpense() {
        start()
        post("Bought milk for 7 and bread for 3", expecting: "Save")
        checkTotal("USD 10.00")
        tap(app.buttons["dayPurchase-milk"])
        replaceAmount("8")
        checkTotal("USD 11.00")
        tap(app.buttons["dayPurchase-bread"])
        tap(app.buttons["deleteExpense"])
        XCTAssertFalse(app.alerts.firstMatch.exists)
        checkTotal("USD 8.00")
        XCTAssertTrue(app.buttons["dayPurchase-milk"].exists)
        XCTAssertFalse(app.buttons["dayPurchase-bread"].exists)
    }

    func testCorrectedDraftStillSuggestsTypedCurrency() {
        start()
        post("bus pass 4 EUR", expecting: "Choose currency")
        let suggested = app.buttons["currencySuggestion"]
        XCTAssertTrue(suggested.waitForExistence(timeout: 25))
        XCTAssertTrue(suggested.label.contains("EUR"))
        tap(suggested)
        checkTotal("EUR 4.00")
        tap(app.buttons["dayPurchase-bus pass"])
        replaceAmount("5")
        checkTotal("EUR 5.00")
    }

    func testDismissDraftAndHoldAnotherPayersMessage() {
        start()
        post("Sam paid 60 for dinner", expecting: "Check details")
        XCTAssertTrue(app.textFields["reviewItem"].waitForExistence(timeout: 40))
        XCTAssertNotEqual(app.textFields["reviewAmount"].value as? String, "60")
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        tap(app.buttons["Close"])
        checkTotal("USD 0.00")
        let pending = pendingReview
        XCTAssertTrue(pending.waitForExistence(timeout: 15))
        tapRevealedDelete(on: pending, identifier: "swipeDeletePending")
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: pending)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 15), .completed)
        checkTotal("USD 0.00")
        XCTAssertFalse(app.buttons["pendingCount"].exists)
    }

    private var pendingReview: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'review-'")).firstMatch
    }

    func testPendingDetailsAndReadOnlyComposer() {
        start()
        post("Dragon fruit", expecting: "Check details")
        let item = app.textFields["reviewItem"]
        XCTAssertTrue(item.waitForExistence(timeout: 40))
        checkField(item, value: "Dragon fruit")
        tap(app.buttons["Close"])
        checkTotal("USD 0.00")
        tap(app.buttons["pendingCount"])
        tap(pendingReview)
        XCTAssertTrue(item.waitForExistence(timeout: 15))
        checkField(item, value: "Dragon fruit")
        let amount = app.textFields["reviewAmount"]
        tap(amount)
        amount.typeText("170")
        checkField(amount, value: "170")
        if app.buttons["finishTyping"].exists { tap(app.buttons["finishTyping"]) }
        tap(app.buttons["saveReview"])
        XCTAssertTrue(app.staticTexts["All caught up."].waitForExistence(timeout: 25))
        tap(app.buttons["backToDaybook"])
        checkTotal("USD 170.00")
        ask("How much did I spend today?")
        answer("USD 170.00")
        tap(app.buttons["Close"])
        ask("Tea 150")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "clarifySpending").firstMatch.waitForExistence(timeout: 20))
        tap(app.buttons["Close"])
        checkTotal("USD 170.00")
        post("Tea 25, Milk", expecting: "Save")
        checkTotal("USD 195.00")
        checkCompactRows(["dayPurchase-Tea", "price-Milk", "dayPurchase-Dragon fruit"])
    }

    func testWelcomeQuestionAndEmptyAnswer() {
        start()
        XCTAssertFalse(app.buttons["recentQuestions"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["typeExpense"].exists)
        tap(app.buttons["daybookMenu"])
        XCTAssertTrue(app.buttons["All expenses"].waitForExistence(timeout: 15) || app.buttons["menuEntries"].exists)
        XCTAssertFalse(app.buttons["conversations"].exists)
        XCTAssertFalse(app.buttons["Conversations"].exists)
        tap(app.buttons.matching(NSPredicate(format: "identifier == 'menuEntries' OR label == 'All expenses'")).firstMatch)
        tap(app.buttons["backToDaybook"])
        ask("How much did I spend today?")
        XCTAssertTrue(app.staticTexts["chatEmpty"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        capture("07 Empty spending lookup")
    }

    func testStandaloneQuestionsDoNotInheritOrWrite() {
        start()
        post("Coffee 7, Tea 3")
        checkTotal("USD 10.00")
        post("How much did I spend on coffee today?", expecting: "Check spending")
        answer("USD 7.00")
        tap(app.buttons["Close"])
        ask("How much did I spend today?")
        answer("USD 10.00")
        tap(app.buttons["Close"])
        ask("Tea 150")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "clarifySpending").firstMatch.waitForExistence(timeout: 20))
        tap(app.buttons["Close"])
        checkTotal("USD 10.00")
    }

    func testPendingPriceInEnglishAnswer() {
        start()
        post("Milk 200, Bread ?", expecting: "Add price later")
        checkTotal("USD 200.00")
        ask("How much did I spend today?")
        answer("USD 200.00")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "pendingExpense").firstMatch.waitForExistence(timeout: 20))
        tap(app.buttons["Close"])
        priceBread()
        checkTotal("USD 300.00")
    }

    func testLargeTextPurchaseStarter() {
        start(largeText: true)
        fillStarter("tryTea", expecting: "Save")
        tap(app.buttons["saveTyped"])
        checkTotal("USD 180.00")
    }

    func testInterruptedConversationAndBothAnswers() {
        start()
        post("Paid 200 for Milk and bought Bread too.", expecting: "Add price later")
        checkTotal("USD 200.00")
        app.terminate()
        launch()
        post("Tea 150", expecting: "Save")
        checkTotal("USD 350.00")
        priceBread()
        checkTotal("USD 450.00")
        ask("How much did I spend on milk and bread?")
        answer("USD 300.00")
        tap(app.buttons["Close"])
        ask("How much did I spend today?")
        answer("USD 450.00")
    }

    func testOnDeviceSuggestionWaitsForConfirmationAndFirstCurrency() {
        start()
        post("Just spent 4.75 on a latte.", expecting: "Check details")
        let suggestion = app.staticTexts["modelSuggested"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 60))
        checkDraftTotal("4.75")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        tap(app.buttons["editDraft"])
        XCTAssertTrue(app.textFields["reviewItem"].waitForExistence(timeout: 25))
        XCTAssertEqual(app.textFields["reviewAmount"].value as? String, "4.75")
        tap(app.buttons["Close"])
        tap(app.buttons["confirmDraft"])
        checkTotal("USD 4.75")
        XCTAssertTrue(app.buttons["dayPurchase-latte"].exists)
    }

    private func priceBread() {
        tap(app.buttons["price-Bread"])
        let price = app.textFields["priceInput"]
        tap(price)
        price.typeText("100")
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["savePrice"])
    }

    func testCompareItemsShowsBothReadOnlySources() {
        start()
        post("Coffee 7, Tea 3", expecting: "Save")
        checkTotal("USD 10.00")
        ask("Compare coffee and tea today")
        let difference = app.staticTexts["chatDifference-USD"]
        XCTAssertTrue(difference.waitForExistence(timeout: 25))
        XCTAssertTrue(difference.label.lowercased().contains("usd 4.00 more for coffee"))
        capture("Compare coffee and tea")

        for (side, item, amount) in [("comparisonFirst", "Coffee", "USD 7.00"),
                                     ("comparisonSecond", "Tea", "USD 3.00")] {
            tap(app.buttons[side])
            checkTotal(amount, id: "originalTotal-USD")
            tap(app.buttons["originalSource-\(item)"])
            XCTAssertTrue(paid(amount).waitForExistence(timeout: 25))
            XCTAssertFalse(app.buttons["editSource"].exists)
            tap(app.buttons["closeSource"])
            tap(app.buttons["Done"])
        }
        tap(app.buttons["Close"])
        checkTotal("USD 10.00")
    }

    func testWidgetDestinationsOnlyNavigate() {
        start()
        checkTotal("USD 0.00")
        app.open(URL(string: "sumrise://new")!)
        XCTAssertTrue(app.textFields["itemInput"].waitForExistence(timeout: 20))
        tap(app.buttons["Close"])
        app.open(URL(string: "sumrise://today")!)
        XCTAssertTrue(app.buttons["dayTotal"].waitForExistence(timeout: 20))
        checkField(app.buttons["dayTotal"], value: "Daily")
        app.open(URL(string: "sumrise://ask")!)
        post("Tea 150", expecting: "Ask about spending", focused: true)
        XCTAssertTrue(app.buttons["editQuestion"].waitForExistence(timeout: 20))
        tap(app.buttons["Close"])
        checkTotal("USD 0.00")
    }

    func testPriceDraftAndReadOnlyCorrection() {
        start()
        post("Tea 25, Milk, Bread 150", expecting: "Save")
        checkTotal("USD 175.00")
        post("170", expecting: "Choose an expense")
        let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Milk ·'")).firstMatch
        tap(choice)
        let price = app.textFields["priceInput"]
        XCTAssertTrue(price.waitForExistence(timeout: 20))
        checkField(price, value: "170")
        tap(app.buttons["Cancel"])
        let composer = app.descendants(matching: .any).matching(identifier: "expenseInput").firstMatch
        checkField(composer, value: "170")
        tap(app.buttons["saveTyped"])
        tap(choice)
        tap(app.buttons["savePrice"])
        checkTotal("USD 345.00")
        ask("Tea 150")
        tap(app.buttons["editQuestion"])
        checkField(composer, value: "Tea 150")
        XCTAssertTrue(app.buttons["exitAsk"].waitForExistence(timeout: 15))
        capture("Pending price and read-only correction")
        tap(app.buttons["saveTyped"])
        tap(app.buttons["Close"])
        checkTotal("USD 345.00")
    }

    func testStandaloneNumberRequiresAnExplicitTarget() {
        start()
        post("Bread ?, Milk ?", expecting: "Add price later")
        XCTAssertTrue(app.buttons["price-Bread"].waitForExistence(timeout: 20))
        post("10", expecting: "Choose an expense")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bread ·'")).firstMatch)
        tap(app.buttons["savePrice"])
        checkTotal("USD 10.00")
        XCTAssertTrue(app.buttons["price-Milk"].exists)
        XCTAssertFalse(app.buttons["price-Bread"].exists)
    }
}
