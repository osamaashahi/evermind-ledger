import XCTest

@MainActor
final class PurchaseFlowTests: XCTestCase {
    private var app: XCUIApplication!

    private func start(chat: Bool = false, largeText: Bool = false) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["EVERMIND_UI_TEST_ID"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        }
        launch(chat: chat)
    }

    private func launch(chat: Bool = false) {
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 60), "Launch did not reach the foreground")
        if chat { openMenuItem("conversations", label: "Conversations") }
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

    private func enter(_ item: String, _ price: String?, quantity: String? = nil) {
        tap(app.buttons["newExpense"])
        tap(app.textFields["itemInput"])
        app.textFields["itemInput"].typeText(item)
        if let price {
            tap(app.textFields["amountInput"])
            app.textFields["amountInput"].typeText(price)
        }
        if let quantity {
            tap(app.textFields["quantityInput"])
            app.textFields["quantityInput"].typeText(quantity)
        }
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["addExpense"])
    }

    private func checkTotal(_ expected: String, id: String = "dayTotal",
                            file: StaticString = #filePath, line: UInt = #line) {
        let total = id == "dayTotal" ? app.buttons[id] : app.staticTexts[id]
        let matches = NSPredicate(format: "exists == true AND label == %@", expected)
        let check = XCTNSPredicateExpectation(predicate: matches, object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 30), .completed,
                       "Expected \(expected) for \(id), found \(total.exists ? total.label : "missing")",
                       file: file, line: line)
    }

    private func replaceAmount(_ price: String, in amount: XCUIElement) {
        XCTAssertTrue(amount.waitForExistence(timeout: 25))
        amount.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let count = (amount.value as? String)?.count ?? 0
        XCTAssertGreaterThan(count, 0)
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + price)
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
    }

    private func replaceAmount(_ price: String) {
        replaceAmount(price, in: app.textFields["editAmountInput"])
        tap(app.buttons["applyEdit"])
    }

    func testJournalDataAndErasureGuards() {
        start()
        enter("Tea", "5")
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 5.00")
        tap(app.buttons["dayPurchase-Tea"])
        tap(app.buttons["eraseExpense"])
        tap(app.alerts.buttons["Cancel"])
        tap(app.buttons["Close"])
        checkTotal("USD 5.00")
        openMenuItem("settings", label: "Currency and settings")
        tap(app.buttons["journalData"])
        XCTAssertTrue(app.buttons["exportCSV"].waitForExistence(timeout: 15))
        tap(app.buttons["createBackup"])
        XCTAssertTrue(app.staticTexts["backupKey"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Save encrypted backup"].isEnabled)
        app.terminate()
        launch()
        checkTotal("USD 5.00")
        tap(app.buttons["dayPurchase-Tea"])
        tap(app.buttons["eraseExpense"])
        tap(app.alerts.buttons["Erase permanently"])
        checkTotal("USD 0.00")
        app.terminate()
        launch()
        checkTotal("USD 0.00")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
    }

    func testCurrencyRecoveryEditAndUndo() {
        start()
        checkTotal("0")
        capture("01 New ledger")
        enter("Oats", "4")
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
        tap(app.buttons["undoExpense"])
        let confirm = NSPredicate(format: "label == %@ AND identifier != %@", "Undo expense", "undoExpense")
        tap(app.buttons.matching(confirm).firstMatch)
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
        checkTotal("0")
        enter("Onions", "340")
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 340.00")
        enter("Carrots", "280")
        checkTotal("USD 620.00")
        enter("Flour", "280")
        checkTotal("USD 900.00")

        openMenuItem("showSpending", label: "Filter spending")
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
        XCTAssertTrue(paid("USD 250.00").waitForExistence(timeout: 25))
        XCTAssertTrue(paid("USD 280.00").waitForExistence(timeout: 25))
        capture("05 Expense history")
        tap(app.buttons["closeSource"])
        checkTotal("USD 590.00", id: "spending-USD")
    }

    private func fillStarter(_ id: String, expecting action: String) {
        tap(app.buttons[id])
        let send = app.buttons["sendMessage"]
        XCTAssertTrue(send.waitForExistence(timeout: 20))
        XCTAssertTrue(send.label.contains(action), "Unexpected send action \(send.label)")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        XCTAssertFalse(app.buttons["starterSentence"].exists)
        XCTAssertFalse(app.buttons["starterPurchase"].exists)
        XCTAssertFalse(app.buttons["starterMixed"].exists)
        XCTAssertFalse(app.buttons["starterToday"].exists)
    }

    private func post(_ text: String, expecting action: String? = nil) {
        let field = app.descendants(matching: .any).matching(identifier: "chatInput").firstMatch
        let send = app.buttons["sendMessage"]
        tap(field)
        field.typeText(text)
        XCTAssertTrue(send.waitForExistence(timeout: 20))
        if let action {
            XCTAssertTrue(send.label.contains(action), "Unexpected send action \(send.label)")
        }
        tap(send)
    }

    private func answer(_ label: String) {
        let predicate = NSPredicate(format: "identifier == %@ AND label == %@", "chatTotal-USD", label)
        let match = app.staticTexts.matching(predicate).firstMatch
        if !match.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(match.waitForExistence(timeout: 25), "Missing answer \(label)")
    }

    private func status(_ label: String) -> XCUIElement {
        let predicate = NSPredicate(format: "identifier BEGINSWITH %@ AND label ENDSWITH %@", "messageStatus-", label)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    private func paid(_ amount: String) -> XCUIElement {
        let label = NSPredicate(format: "label == %@", "Paid \(amount)")
        return app.descendants(matching: .any).matching(label).firstMatch
    }

    private func checkSpentToday(_ amount: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "identifier == %@ AND label == %@", "chatToday", "Spent today, \(amount)")
        XCTAssertTrue(app.buttons.matching(predicate).firstMatch.waitForExistence(timeout: 25),
                      "Expected today's spending to be \(amount)", file: file, line: line)
    }

    private func checkDraftTotal(_ amount: String, file: StaticString = #filePath, line: UInt = #line) {
        // Resolve against the current app process. A previous XCUIElement can
        // still refer to the accessibility tree from before termination.
        let total = app.staticTexts.matching(identifier: "draftTotal").firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 30), "No draft total", file: file, line: line)
        XCTAssertEqual(total.label, amount, file: file, line: line)
    }

    func testDaybookFirstRunAndPendingManualPrice() {
        start()
        checkTotal("0")
        XCTAssertEqual(app.staticTexts["daybookTitle"].label, "Sumrise")
        XCTAssertTrue(app.buttons["newExpense"].exists)
        XCTAssertEqual(app.buttons["askEvermind"].label, "Ask Sumrise")
        fillStarter("tryTea", expecting: "Choose currency for Tea 180")
        XCTAssertFalse(app.buttons["dayPurchase-Tea"].exists)
        tap(app.buttons["sendMessage"])
        tap(app.buttons["currencySuggestion"])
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
        XCTAssertEqual(app.textFields["quantityInput"].value as? String, "1 pack")
    }

    func testDiscardManualPendingKeepsSpendingAndHistoryClean() {
        start()
        enter("Tea", "180")
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 180.00")
        tap(app.buttons["dayPurchase-Tea"])
        let save = app.buttons["applyEdit"]
        XCTAssertTrue(save.waitForExistence(timeout: 25))
        XCTAssertFalse(save.isEnabled)
        tap(app.buttons["Close"])
        enter("Rice", nil, quantity: "500 g")
        let pending = app.buttons["price-Rice"]
        XCTAssertTrue(pending.waitForExistence(timeout: 25))
        pending.press(forDuration: 1.2)
        tap(app.buttons["Discard pending entry"])
        tap(app.buttons["Discard entry"])
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: pending)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 15), .completed)
        checkTotal("USD 180.00")
        app.terminate()
        launch()
        checkTotal("USD 180.00")
        XCTAssertFalse(app.buttons["price-Rice"].exists)
    }

    func testDaybookReviewAndAskLastPrice() {
        start()
        post("Bought 2L milk for 410 and bread for 150", expecting: "Review")
        checkDraftTotal("560")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        tap(app.buttons["confirmDraft"])
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 560.00")
        XCTAssertTrue(app.buttons["dayPurchase-milk"].exists)
        XCTAssertTrue(app.buttons["dayPurchase-bread"].exists)
        tap(app.buttons["askEvermind"])
        fillStarter("askLast", expecting: "Check spending")
        tap(app.buttons["sendMessage"])
        checkTotal("USD 205.00 / L", id: "answerUnitPrice")
        capture("20 Last price per litre")
        tap(app.buttons["answerCompare"])
        let quantity = app.textFields["offerQuantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 25))
        XCTAssertEqual(quantity.value as? String, "2")
        tap(app.buttons["Close without saving"])
        tap(app.buttons["backToDaybook"])
        checkTotal("USD 560.00")
    }

    func testPriceBookQuoteNeedsConfirmationAndKeepsBothPurchases() {
        start()
        enter("Milk", "410", quantity: "2 L")
        tap(app.buttons["currencySuggestion"])
        checkTotal("USD 410.00")

        post("Is 1.5 L of milk for 300 cheaper?", expecting: "Compare")
        let cheaper = NSPredicate(format: "identifier == %@ AND label CONTAINS %@",
                                  "priceVerdict", "USD 5 less per L")
        let verdict = app.descendants(matching: .any).matching(cheaper).firstMatch
        XCTAssertTrue(verdict.waitForExistence(timeout: 25))
        capture("21 Compare a quote without recording it")
        tap(app.buttons["Close without saving"])
        checkTotal("USD 410.00")

        openMenuItem("priceBook", label: "Price book")
        tap(app.buttons["priceBookCompare"])
        replaceAmount("1.5", in: app.textFields["offerQuantity"])
        let price = app.textFields["offerAmount"]
        tap(price)
        price.typeText("300")
        if app.buttons["Done"].exists { tap(app.buttons["Done"]) }
        XCTAssertTrue(verdict.waitForExistence(timeout: 25))
        tap(app.buttons["savePriceOffer"])
        tap(app.buttons["Save purchase"])
        let items = NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                "priceBookItem-", "200 / L")
        tap(app.buttons.matching(items).firstMatch)
        XCTAssertTrue(app.staticTexts["Price history · USD / L"].waitForExistence(timeout: 25))
        for amount in ["USD 300.00 for 1.5 L", "USD 410.00 for 2 L"] {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", amount)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 25), "Missing price history row for \(amount)")
        }
        capture("22 Price history after confirming a purchase")
        app.terminate()
        launch()
        checkTotal("USD 710.00")
    }

    func testConversationDraftSurvivesRelaunchAndWaitsForConfirmation() {
        start(chat: true)
        let message = "Bought milk for 220 and bread for 150"
        fillStarter("starterSentence", expecting: "Review")
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        tap(app.buttons["sendMessage"])
        checkDraftTotal("370")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        checkSpentToday("0")
        capture("14 Two expenses awaiting review")

        app.terminate()
        launch(chat: true)
        let pending = app.buttons["chatPendingCount"]
        XCTAssertTrue(pending.waitForExistence(timeout: 60), "Expected a pending draft after loading the ledger")
        XCTAssertTrue(pending.label.contains("1 pending"), pending.label)
        checkSpentToday("0")
        checkDraftTotal("370")
        capture("14b Restored draft before confirmation")
        tap(app.buttons["confirmDraft"])
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 370.00")
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        tap(app.buttons["saved-bread"])
        XCTAssertTrue(app.staticTexts["sourceMessage"].waitForExistence(timeout: 25))
        XCTAssertEqual(app.staticTexts["sourceMessage"].label, message)
        tap(app.buttons["closeSource"])

        post("I paid 8 for coffee", expecting: "Review")
        XCTAssertTrue(app.buttons["confirmDraft"].waitForExistence(timeout: 25))
        checkSpentToday("USD 370.00")
        tap(app.buttons["confirmDraft"])
        checkSpentToday("USD 378.00")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        post("How much did I spend today?", expecting: "Check spending")
        answer("USD 378.00")
    }

    func testYogurtCorrectionSurvivesChatSwitchAndRelaunch() {
        start(chat: true)
        post("Yogurt 150", expecting: "Choose currency")
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 150.00")
        post("How much did I spend today?", expecting: "Check spending")
        answer("USD 150.00")
        if !app.buttons["edit-Yogurt"].isHittable { app.swipeDown() }
        tap(app.buttons["edit-Yogurt"])
        replaceAmount("180")
        checkSpentToday("USD 180.00")
        let updated = "Updated Yogurt from USD 150.00 to USD 180.00"
        XCTAssertEqual(app.buttons["saved-Yogurt"].label, updated)
        answer("USD 150.00")
        capture("18 Corrected yogurt with the original answer")
        tap(app.buttons["chatFilters"])
        checkTotal("USD 180.00", id: "spending-USD")
        tap(app.buttons["Done"])
        answer("USD 150.00")

        tap(app.buttons["newChat"])
        XCTAssertTrue(app.buttons["starterToday"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["saved-Yogurt"].exists)
        post("How much did I spend today?", expecting: "Check spending")
        answer("USD 180.00")
        tap(app.buttons["chatHistory"])
        tap(app.textFields["chatSearch"])
        app.textFields["chatSearch"].typeText("yogurt")
        let match = NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS[c] %@", "chatRow-", "Yogurt")
        tap(app.buttons.matching(match).firstMatch)
        answer("USD 150.00")
        app.terminate()
        launch(chat: true)
        checkSpentToday("USD 180.00")
        answer("USD 150.00")
        tap(app.buttons["chatSource-Yogurt"])
        XCTAssertTrue(paid("USD 150.00").waitForExistence(timeout: 25))
        XCTAssertFalse(paid("USD 180.00").exists)
        XCTAssertFalse(app.buttons["editSource"].exists)
        tap(app.buttons["closeSource"])

        let saved = app.buttons["saved-Yogurt"]
        if !saved.isHittable { app.swipeDown() }
        XCTAssertTrue(saved.waitForExistence(timeout: 30))
        XCTAssertEqual(saved.label, updated)
        tap(saved)
        XCTAssertTrue(app.staticTexts["sourceMessage"].waitForExistence(timeout: 25))
        XCTAssertEqual(app.staticTexts["sourceMessage"].label, "Yogurt 150")
        XCTAssertTrue(paid("USD 180.00").waitForExistence(timeout: 25))
        if !app.buttons["editSource"].exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["editSource"].waitForExistence(timeout: 25))
    }

    func testFullBreakdownUsesOnlyOriginalRevisions() {
        start(chat: true)
        post("Tea 2, Milk 4, Coffee 3, Yogurt 1", expecting: "Choose currency")
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 10.00")
        post("/today", expecting: "Check spending")
        answer("USD 10.00")
        post("Oil 5", expecting: "Save")
        checkSpentToday("USD 15.00")
        if !app.buttons["expandAnswer"].isHittable { app.swipeDown() }
        tap(app.buttons["expandAnswer"])
        checkTotal("USD 10.00", id: "originalTotal-USD")
        XCTAssertFalse(app.buttons["originalSource-Oil"].exists)
        tap(app.buttons["originalSource-Tea"])
        XCTAssertTrue(paid("USD 2.00").waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["editSource"].exists)
        tap(app.buttons["closeSource"])
        tap(app.buttons["Done"])
        answer("USD 10.00")
    }

    func testStandalonePriceOnlyTargetsTheCurrentChat() {
        start(chat: true)
        post("Bread ?", expecting: "Add price later")
        XCTAssertTrue(app.buttons["price-Bread"].waitForExistence(timeout: 15))
        tap(app.buttons["newChat"])
        XCTAssertTrue(app.buttons["starterToday"].waitForExistence(timeout: 15))
        post("30", expecting: "Choose an expense")
        XCTAssertTrue(app.buttons["dismissMessage"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["target-Bread"].exists)
        tap(app.buttons["chatPendingCount"])
        XCTAssertTrue(app.buttons["price-Bread"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["dismissMessage"].exists)
    }

    func testOnDeviceSuggestionWaitsForConfirmationAndFirstCurrency() {
        start(chat: true)
        let message = "Just spent 4.75 on a latte."
        post(message, expecting: "Review")

        // The first unresolved message loads the bundled model. A fast device
        // can finish before XCTest sees the progress indicator.
        let suggestion = app.staticTexts["modelSuggested"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 60), "Expected an on-device suggestion")
        checkDraftTotal("4.75")
        XCTAssertTrue(status("Saved to chat").waitForExistence(timeout: 15))
        XCTAssertFalse(status("Expense saved").exists)
        checkSpentToday("0")
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        XCTAssertFalse(app.buttons["saved-latte"].exists)
        XCTAssertTrue(app.buttons["dismissMessage"].exists)
        capture("17 On-device suggestion before confirmation")

        tap(app.buttons["editDraft"])
        let item = app.textFields["reviewItem"]
        XCTAssertTrue(item.waitForExistence(timeout: 25))
        XCTAssertEqual(item.value as? String, "latte")
        XCTAssertEqual(app.textFields["reviewAmount"].value as? String, "4.75")
        tap(app.buttons["Cancel"])
        checkSpentToday("0")

        tap(app.buttons["confirmDraft"])
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 4.75")
        XCTAssertTrue(status("Expense saved").waitForExistence(timeout: 15))
        XCTAssertFalse(suggestion.exists)
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        tap(app.buttons["saved-latte"])
        let source = app.staticTexts["sourceMessage"]
        XCTAssertTrue(source.waitForExistence(timeout: 25))
        XCTAssertEqual(source.label, message)
    }

    func testEditOneDraftPriceAndUndoOneExpense() {
        start(chat: true)
        post("Bought milk for 220 and bread for 150", expecting: "Review")
        tap(app.buttons["editDraft"])
        let firstAmount = app.textFields.matching(identifier: "reviewAmount").firstMatch
        XCTAssertTrue(firstAmount.waitForExistence(timeout: 25))
        XCTAssertEqual(firstAmount.value as? String, "220")
        XCTAssertEqual(app.textFields.matching(identifier: "reviewItem").firstMatch.value as? String, "milk")
        capture("15 Edit proposed expenses")
        replaceAmount("200", in: firstAmount)
        tap(app.buttons["saveReview"])
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 350.00")
        tap(app.buttons["undo-bread"])
        tap(app.buttons["Undo expense"])
        checkSpentToday("USD 200.00")
        app.terminate()
        launch(chat: true)
        checkSpentToday("USD 200.00")
        XCTAssertTrue(app.buttons["saved-milk"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["saved-bread"].exists)
    }

    func testCorrectedDraftStillSuggestsTypedCurrency() {
        start(chat: true)
        post("bus pass 4 EUR", expecting: "Review")
        tap(app.buttons["editDraft"])
        replaceAmount("5", in: app.textFields["reviewAmount"])
        tap(app.buttons["saveReview"])
        let suggested = app.buttons["currencySuggestion"]
        XCTAssertTrue(suggested.waitForExistence(timeout: 25))
        XCTAssertTrue(suggested.label.contains("EUR"))
        tap(suggested)
        checkSpentToday("EUR 5.00")
    }

    func testDismissDraftAndHoldAnotherPayersMessage() {
        start(chat: true)
        post("I paid 8 for coffee", expecting: "Review")
        XCTAssertTrue(app.buttons["confirmDraft"].waitForExistence(timeout: 25))
        tap(app.buttons["dismissMessage"])
        post("Sam paid 60 for dinner")
        XCTAssertTrue(app.buttons["reviewMessage"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["confirmDraft"].exists)
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        checkSpentToday("0")
        capture("16 Another payer held for review")
        tap(app.buttons["dismissMessage"])
        post("How much did I spend today?", expecting: "Check spending")
        XCTAssertTrue(app.staticTexts["chatEmpty"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["chatPendingCount"].exists)
    }

    private func priceBread() {
        tap(app.buttons["price-Bread"])
        let price = app.textFields["priceInput"]
        tap(price)
        price.typeText("100")
        if app.buttons["finishTyping"].exists { app.buttons["finishTyping"].tap() }
        tap(app.buttons["savePrice"])
    }

    private func supplyBreadPrice() {
        priceBread()
        XCTAssertTrue(app.buttons["saved-Bread"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["chatPendingCount"].exists)
    }

    func testWelcomeQuestionAndEmptyAnswer() {
        start(chat: true)
        XCTAssertTrue(app.buttons["starterToday"].waitForExistence(timeout: 25))
        capture("10 Conversation welcome")
        fillStarter("starterToday", expecting: "Check spending")
        XCTAssertFalse(app.staticTexts["chatEmpty"].exists)
        tap(app.buttons["sendMessage"])
        XCTAssertTrue(app.staticTexts["chatEmpty"].waitForExistence(timeout: 25))
        let question = NSPredicate(format: "label == %@", "How much did I spend today?")
        XCTAssertTrue(app.descendants(matching: .any).matching(question).firstMatch.exists)
        XCTAssertFalse(app.buttons["currencySuggestion"].exists)
        XCTAssertFalse(app.staticTexts["chatTotal-USD"].exists)
        capture("11 Empty spending answer")

        post("Coffee 4", expecting: "Choose currency")
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 4.00")
        XCTAssertTrue(app.staticTexts["chatEmpty"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.staticTexts["chatTotal-USD"].exists)
        post("/today", expecting: "Check spending")
        answer("USD 4.00")
    }

    func testFollowUpsKeepItemAndPeriodWhenChangingMetric() {
        start(chat: true)
        post("Coffee 3, Tea 2", expecting: "Choose currency")
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 5.00")
        post("Coffee 5", expecting: "Save")
        checkSpentToday("USD 10.00")

        post("How much did I spend on coffee today?", expecting: "Check spending")
        answer("USD 8.00")
        post("How many times?", expecting: "Check spending · Count · coffee")
        checkTotal("2 recorded expenses", id: "chatCount")
        post("What was the average?", expecting: "Check spending · Average · coffee")
        checkTotal("USD 4.00", id: "chatAverage-USD")
        checkSpentToday("USD 10.00")
    }

    func testCompareItemsShowsBothReadOnlySources() {
        start(chat: true)
        post("Coffee 7, Tea 3", expecting: "Choose currency")
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 10.00")
        post("Compare coffee and tea today", expecting: "Check spending")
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
        checkSpentToday("USD 10.00")
    }

    func testYesterdayQuestionIgnoresTodaysPayment() {
        start(chat: true)
        post("Coffee 4", expecting: "Choose currency")
        tap(app.buttons["currencySuggestion"])
        checkSpentToday("USD 4.00")

        post("how much did i pay yesterday", expecting: "Check spending")
        XCTAssertTrue(app.staticTexts["chatEmpty"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.buttons["reviewMessage"].exists)
        XCTAssertFalse(app.buttons["chatSource-Coffee"].exists)
        XCTAssertFalse(app.staticTexts["chatTotal-USD"].exists)
        checkSpentToday("USD 4.00")
    }

    func testPendingPriceInEnglishAnswer() {
        start(chat: true)
        fillStarter("starterMixed", expecting: "Choose currency")
        XCTAssertTrue(app.buttons["sendMessage"].label.contains("Bread"))
        tap(app.buttons["sendMessage"])
        tap(app.buttons["currencySuggestion"])
        XCTAssertTrue(app.buttons["saved-Milk"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["price-Bread"].exists)
        post("How much did I spend today?", expecting: "Check spending")
        answer("USD 200.00")
        let gap = app.descendants(matching: .any).matching(identifier: "chatPending").firstMatch
        XCTAssertTrue(gap.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["chatSource-Milk"].exists)
        XCTAssertFalse(app.buttons["chatSource-Bread"].exists)
        capture("12 Confirmed spending with a price still needed")

        tap(app.buttons["chatPendingCount"])
        supplyBreadPrice()
        checkSpentToday("USD 300.00")
        answer("USD 200.00")
        XCTAssertTrue(gap.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["chatSource-Bread"].exists)

        tap(app.buttons["chatFilters"])
        checkTotal("USD 300.00", id: "spending-USD")
        tap(app.buttons["chooseItems"])
        tap(app.buttons["select-Bread"])
        tap(app.buttons["applyItems"])
        checkTotal("USD 100.00", id: "spending-USD")
        tap(app.buttons["Done"])
        answer("USD 200.00")
        XCTAssertTrue(gap.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["chatSource-Bread"].exists)

        post("How much did I spend today?", expecting: "Check spending")
        answer("USD 300.00")
        XCTAssertTrue(app.buttons["chatSource-Bread"].waitForExistence(timeout: 15))
        tap(app.buttons["chatToday"])
        checkTotal("USD 300.00", id: "spending-USD")
        XCTAssertTrue(app.segmentedControls.buttons["Today"].isSelected)
    }

    func testLargeTextPurchaseStarter() {
        start(chat: true, largeText: true)
        fillStarter("starterPurchase", expecting: "Coffee 4")
        capture("13 Purchase draft at Accessibility Large")
        tap(app.buttons["sendMessage"])
        XCTAssertTrue(app.buttons["currencySuggestion"].waitForExistence(timeout: 25))
    }

    func testInterruptedConversationAndBothAnswers() {
        start(chat: true)
        post("Milk 200, Bread ?")
        tap(app.buttons["currencySuggestion"])
        XCTAssertTrue(app.buttons["saved-Milk"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["price-Bread"].exists)
        capture("06 Milk saved and bread waiting")
        app.terminate()
        launch(chat: true)
        XCTAssertTrue(app.buttons["price-Bread"].waitForExistence(timeout: 25))
        post("Tea 150", expecting: "Save Tea USD 150.00")
        XCTAssertTrue(app.buttons["saved-Tea"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["chatPendingCount"].label.contains("1 pending"))
        XCTAssertTrue(app.buttons["chatToday"].label.contains("350.00"))
        tap(app.buttons["chatPendingCount"])
        supplyBreadPrice()
        XCTAssertTrue(app.buttons["followUpToday"].waitForExistence(timeout: 10))
        post("/spent milk, bread", expecting: "Check spending")
        answer("USD 300.00")
        XCTAssertTrue(app.buttons["chatSource-Milk"].exists)
        XCTAssertFalse(app.buttons["chatSource-Tea"].exists)
        capture("07 Milk and bread")
        tap(app.buttons["chatSource-Bread"])
        XCTAssertTrue(app.staticTexts["sourceMessage"].waitForExistence(timeout: 25))
        XCTAssertEqual(app.staticTexts["sourceMessage"].label, "Milk 200, Bread ?")
        XCTAssertEqual(app.staticTexts["sourceReply"].label, "100")
        capture("08 Linked price evidence")
        tap(app.buttons["closeSource"])
        post("/today", expecting: "Check spending")
        answer("USD 450.00")
        XCTAssertTrue(app.buttons["chatSource-Tea"].exists)
        capture("09 All three purchases")
    }
}
