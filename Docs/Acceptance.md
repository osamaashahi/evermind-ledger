# Sumrise acceptance

First run the [Daybook walkthrough](Daybook.md) in a fresh QA installation. For the earlier conversational scenarios below, open **Sumrise menu → Conversations**. Use the book button to return to the journal. For manual entry tap **+**. For live spending tap the daily total or choose **Filter spending** in the menu.

**Status · Confirmation-first QA pilot.** These are expected outcomes. The [Swift storage tests](../EvermindTests/StorageTests.swift) exercise the native store, while [PurchaseFlowTests](../EvermindUITests/PurchaseFlowTests.swift) drives the iPhone UI. The SQL tests cover the prototype and native schema independently. A passing SQL result does not establish phone behavior. Record device runs separately below.

Use synthetic data in an isolated QA installation. Start each history with a fresh ledger, an injected local clock set to 1 February 2026 and no seeded labels. Keep the store across turns, chats and relaunches within a history. From 1C onward, send the actual text through the composer. Check the response, stored effects and sources.

Start first-use tests with **no currency selected**. For independent tests of later behavior, provide an already confirmed currency with two fractional digits and example number format `1,234.56` unless specified otherwise. Amounts in the examples use that choice. Verify the visible code on every result. Vary currency, precision, time zone and number format independently. No named market is required.

## Device checks for the first milestone

| Step | Exercise | Pass condition |
| --- | --- | --- |
| 1A · Storage | Start with a fresh native v1 file. Choose currency after the first manual entry. Add two more purchases, change a price and day, undo one, force-quit and reopen. Lock, unlock and retry. Simulate failure between header and line writes. | Each save has one matching line. No orphan, duplicate or lost purchase. IDs, revisions and sources survive. Verify database, WAL and SHM protection. Keep the prototype suite passing and verify native writes separately. |
| 1A · Upgrades | Run the [two upgrade tests](Storage.md#store-identity-and-upgrade-checks) on populated native v1 copies using production v2. Exercise production v3 → v4, v4 → v5 and v5 → v6. Repeat with a synthetic v7. Separately try opening a prototype file reporting version 1. | The successful upgrade preserves records and runs once. A forced failure before commit restores v1 on reopen and permits retry. The app refuses the prototype without modifying it. |
| 1B · Retrieval | Enter onions 340, carrots 280 and flour 280. Use item and day controls. Include a historical fixture with another currency. Test a missing item, then a pending one. | Onions and carrots yield 620, both sources and no flour. Subtotals stay separate. Empty resolution cannot include everything. A live answer changes consistently after an edit. By 1B cover all 16 scenarios through the Swift caller. |
| 1C · Conversation | Run the interrupted purchase below through the composer. Check the plain-language path and shorthand independently. | The shorthand and targeted controls complete the history without a model. Record whether natural wording was understood automatically. Review the interaction before expanding it. |

## Conversational retrieval checks

Run these in a new QA ledger. The [retrieval guide](ConversationalRetrieval.md) gives the rules and current accuracy. The two new [simulator tests](../EvermindUITests/PurchaseFlowTests.swift) cover changing the calculation and opening both sides of a comparison.

| Exercise | Expected behavior |
| --- | --- |
| Save Coffee 3, Tea 2 and Coffee 5 today. Ask how much you spent on coffee today, then “How many times?” and “What was the average?” | The preview keeps coffee and today. The answers show 8, 2 and 4. The header stays at 10. |
| Ask “Compare coffee and tea today”. Tap each side. Change the second coffee price to 7 and reopen. | The saved answer still shows 8 and 2, the original sources and a difference of 6. A new question shows 10 and 2. |
| After asking for coffee spending, send “June 2025” without punctuation. Start a new chat and send “And yesterday?” | June is a date filter. No purchase called June appears. The new chat asks for clarification. |
| Ask about a budget or a shared payment. Then type a standalone number. | Neither message creates a payment. A standalone number always requires an explicit price target. |

## Step 1B checks

Use a fresh manual ledger and the device’s current date. Each example below starts separately unless it refers to the preceding row.

| Action | Expected result |
| --- | --- |
| Add Onions 340, Carrots 280 and Flour 280 on the same day. Open Spending and choose Today. | All items gives 900. Select Onions and Carrots, then Apply. Verify 620 with each item at its own price and no Flour. Inspect both entries. |
| Edit Carrots through its source to 250. Reopen its history. | The selected items still appear. The answer updates to 590. The included revision shows 250. The earlier revision shows 280. |
| Move Carrots to yesterday. Change to a range covering yesterday through today. | Today shows 340 and a gap for Carrots. The inclusive range gives 590. An item rename or Undo also removes the former match. |
| Deselect every named item. Then search for a name absent from the ledger and choose Include. | Apply stays disabled for an empty selection. An unknown name appears as a gap. Only All items restores an unrestricted selection. |
| On a fresh ledger enter Tea 4 and choose Later. Look up Tea, then Tea and Coffee. | Tea appears once as pending, with no confirmed money. Coffee appears as missing. Confirm the currency and reopen Spending to see Tea counted exactly once. |
| After recording one purchase, change the default in About this ledger. Add a second purchase and edit the first. | The home screen and Spending show separate amounts by code. The earlier expense retains its original code and precision. Pending work prevents changing the default. |

**Coverage boundary.** [ReferenceParityTests](../EvermindTests/ReferenceParityTests.swift) replay all 16 flat SQL scenarios through SwiftPM, including reply authorization, multiple parts per message and sealed questions. The native app does not open the prototype. [RetrievalTests](../EvermindTests/RetrievalTests.swift), [NativeScenarioTests](../EvermindTests/NativeScenarioTests.swift), [SpendingFilterTests](../EvermindTests/SpendingFilterTests.swift) and [RecallScaleTests](../EvermindTests/RecallScaleTests.swift) exercise the production store directly. The 10,000-payment fixture expects 429 exact contributions after reopening. The [native conversation tests](../EvermindTests/ConversationStoreTests.swift) add multiple parts, a consumed numeric reply, immutable question scope and delayed price evidence in one conversation. [ChatHistoryTests](../EvermindTests/ChatHistoryTests.swift) exercise cross-conversation target isolation on the native store. The 31-thread fixture still runs against the reference SQL.

## What counts as a pass in each mode

- **Always required.** With no currency, preloaded labels or model, type `Milk 200, Bread ?`, confirm the suggested currency, reopen, send `Tea 150`, target the bread card with 100, then use `/spent milk, bread` and `/today`. Expect three purchases, 300 for milk and bread, and 450 for today. Verify manual Add, Edit, Undo and Discard. An empty `/spent` cannot broaden the query.
- **Current sentence flow.** The [pilot](ConfirmedPilot.md) must offer the same editable suggestions with or without Apple Intelligence. Require explicit confirmation, preserve the raw input, and provide manual entry when a phrase is unsupported. A manual rescue counts as a missed suggestion. Never save a matched fragment silently.
- **Research only.** Use the [interpreter harness](InterpretationProbe.md) for refusal, timeout, invalid output and the earlier automatic interpretation goals. Those are separate from the default app session.

### Confirmation-first walkthrough

Start each row in a new QA ledger. The first choice uses the device suggestion unless a typed code is present.

| Action | What to verify |
| --- | --- |
| Save “Yogurt for 150”, choose a currency, ask about today, then edit the price to 180. Start a new chat and ask “How much did I spend today?” Search for yogurt, reopen the original chat and relaunch. | The new answer counts 180 once. The earlier answer and its read-only source retain 150. The original message still says 150. The change reads 150 → 180 with both amounts in plain text. VoiceOver announces the change. At large text sizes both prices remain readable. |
| Change the saved price again to 190, then rename the item. Tap the saved reply. | The change reads 180 → 190. The latest price remains prominent. Expense history retains 150, 180 and 190. Only 190 counts. |
| Send `Bread ?` in one chat. Start another and send `150`. | The other chat cannot apply the price to bread. Return to the first chat to resolve its pending item. |
| Rename a chat. Leave unsent text in it, switch chats and return. Search by an earlier message. Relaunch. | Each chat keeps its own composer during switching. The name, sent messages and selection survive relaunch. The unsent text clears. |
| On a device with a decimal point, send “Just spent 4.75 on a latte.” with networking disabled. | See **Suggested by Sumrise**, latte and 4.75. Edit, cancel and reopen. The same draft remains. No pending receipt or currency sheet until approval. Choose a two-decimal currency to save once. |
| While the first suggestion is loading, dismiss the message or record a different price manually. Repeat with a restart during loading. | A late answer cannot bring back a draft or overwrite a correction. An interrupted message reopens in manual review. Other chat actions remain available. |
| Send “Got a bid for painting 500”, “Got 35 for babysitting” and “I picked up 3 oat bars at the gym”. | No suggested purchase. Verify the quoted price, income and quantity never change spending. |
| Tap the sentence example and review “Bought milk for 220 and bread for 150”. Force-quit, reopen and choose a currency. | Two items and a total of 370 appear before and after relaunch. No spending or currency sheet before approval. One currency selection saves both once. Each source shows the exact sentence. |
| Edit that draft and change milk to 200. Continue, choose the currency and undo bread. | Total changes to 350. Undo leaves 200, including after relaunch. |
| Send “I paid 8 for coffee”. Dismiss it and enter “Sam paid 60 for dinner”. | Spending stays zero. No personal payment is suggested for Sam. Dismiss and ask about today to see an empty answer. |
| With an English US number format, edit `bus pass 4 EUR` to 5 before choosing a currency. | EUR stays the suggestion. An override needs approval. Choosing EUR saves exactly 5 in that currency. |
| Send “Paid 200 for milk and bought bread too.” Edit milk to 220 and keep bread blank. | Only 220 counts after confirmation. Bread stays open once. Entering 150 later brings the total to 370. |
| Send `two coffees 8` or “Bought tea and cake for 8”. | No suggested personal payment or automatic split. The full text is available for manual entry. |

### First currency choice · Steps 1A and 1C

Use manual Add for the core checks in 1A. Repeat through the composer and include non-purchase messages in 1C.

| Scenario | Required outcome |
| --- | --- |
| Launch, ask about today, quote a price or submit `Bread ?` | No currency prompt or spending. A price reply to bread can trigger the first prompt. |
| Send `Milk 200` without a default | Keep the input. Suggest the device currency by name and code, with an alternative picker. No amount counts until confirmation. With no suggestion, offer the picker directly. |
| An unambiguous code accompanies the first price | Prefer that code as the suggestion. A symbol alone never selects a currency. Require review on a conflict. |
| Reopen mid-choice, select a different currency and double-tap | Resume the same question. Record milk once at 200 in the chosen currency. In a separate run, submit two purchases before confirming. One choice covers both. Dismissing the prompt leaves the input recoverable and spending unchanged. |
| Change region, restart, enter `Tea 150`, undo, then enter it again | No repeat question. The last tea and the milk total 350 in the confirmed currency. An explicit conflicting code goes to review without converting or switching. |
| Test currencies with different fractional precision | For two major units the expected minor amounts are 2 at scale zero, 200 at scale two and 2,000 at scale three. Never truncate excess digits. |

### Step 1C · Conversation walkthrough

Start each row separately. Use the same confirmed currency throughout a row.

| Action | What to verify |
| --- | --- |
| Tap the question on the welcome screen. | The composer offers **Check spending**. Suggestions disappear while editing. Sending shows an empty answer for the date with no currency prompt or invented purchase. |
| Record Tea 7 on 30 January, Yogurt 150 on 31 January and Milk 12 on 1 February. On 1 February send `how much did i pay yesterday`. Edit yogurt to 180 and ask again. | The first answer shows 31 January, 150 and yogurt alone. After relaunch it still shows 150. The second answer shows 180. Today stays at 12. |
| Send `Milk 200, Bread ?`, confirm the currency and ask “How much did I spend today?” | The answer includes Milk at 200. Bread appears as a missing price and contributes nothing. Use the pending count to find Bread. Enter 100. The same answer still shows 200 with a gap for Bread. Ask again and expect 300 with both sources. **View current spending** opens at 300. Choosing Bread shows 100 there and leaves both replies unchanged. |
| Save a priced item with no pending work before asking any question. | The suggested question about today fills the composer on tap. Editing the draft stays possible. After the first question, the suggestion stops appearing. |
| At an accessibility text size, tap `Coffee 4` and send it. | The action shows the intended item and price. The currency sheet opens only on Send. Repeat with a long list and scroll the purchase preview. Scrolling or tapping its text must leave the draft intact. |
| With VoiceOver active, complete first currency selection, add another expense and finish a pending price. | Check the spoken item names, confirmed amounts and missing prices. Check each Edit, Undo, Enter price and Discard control in context. Reopening should not announce old purchases as new. |

### Step 1C · First use and numeric input

Run each case without a model or seeded labels. Confirm currency on first use. Test the visible purchase action and its VoiceOver label. Check the saved minor units and original text after reopening.

| Input | Required outcome |
| --- | --- |
| `Atta 1400` or `Matcha 650` as the first message | Only ask for the currency. Show the exact item and amount. Save once with no name lookup or second confirmation. Together in a separate run they total 2,050. |
| `Milk powder 500`, `Milk 220`, then `Milk powder 400` | Confirm the new multiword label once. Its second entry works directly. Milk totals 220 and milk powder totals 900. |
| `Budget 500`, `Saw milk for 220`, `Rent due 300`, `Milk 220, might spend 500 on fuel` | No shorthand purchase action or partial posting. Keep the text available for review. |
| `Milk 1,500` | Save exactly 150,000 minor units. Preserve the comma in the source. Never save 1. |
| `Milk 1,500, Tea 150` and `Milk 1,500,Tea 150` | On separate runs save two purchases totalling 1,650. Each amount points to the correct text. |
| `Milk 1,500.25, Bread ?` | Save 150,025 minor units with bread pending. Changing region before processing resumes cannot reinterpret the amount. |
| `Milk 1,50`, `Milk 1, 500`, `Milk 1,,500`, `Milk 1,50,000`, `Milk 1,500.999`, `Tea 150, Milk 1,50` | Under the specified test format, preserve the full draft and offer editable review. Save nothing automatically, even with a model available. Cancellation changes no spending. |
| `Milk 1,500` with an ambiguous or unsupported input format | Open review with the original digits and separators. Currency alone cannot justify picking a format. |
| Change only the number format | With `1.234,56`, `Milk 1,50, Tea 2` totals 350 minor units at scale two. With `1,23,456.78`, `Milk 1,50,000` records 150,000 major units. The same strings under an incompatible format go to review. |
| Change the phone language or region | Keep the UI, questions and interpretation in English. Preserve literal names. Unsupported sentences must remain editable without a guessed transaction. |

### Step 1C · Delayed interpretation in the research harness

Use an in-house test double for `ExpenseInterpreter` that can return after cancellation. Hold a free-form milk purchase of 200 in progress. Send `Tea 150` and `/today`. Expect 150 confirmed plus visible unfinished work. Release the first result. The live total must reach 350 once with the right sources. The original reply must retain 150 and the unfinished work.

Repeat with a timeout followed by manual Save, Discard or a new attempt in independent runs. Return the old result after each action, including a conversation switch. It must leave the current records, cards and totals unchanged. A fresh attempt may succeed once. No failure may send the message off device.

## 1. Finish an interrupted purchase

Start without a currency. Ask both questions in the same conversation. Repeat the second question in a new chat. A conversation changes the visible messages, never the default ledger scope.

| Action | Expected result |
| --- | --- |
| Send “Paid 200 for milk and bought bread too.” | Review the draft and tap **Choose currency**. Confirm currency once. Milk saves once with Edit and Undo. The bread card asks only for its price. Today's confirmed subtotal is 200 with bread pending. |
| Force-quit after the response, reopen and send “Tea 150” in the same chat. | Tea saves independently. Today's subtotal is 350 with bread pending. Milk alone is 200 with no relevant gap. |
| Send “100” without selecting the bread card. | No spending changes. The composer offers a way to target a card or cancel. Bread stays open. Dismissing the prompt adds no expense and leaves no unfinished processing. |
| Enter 100 on the original bread card. Retry the same action. | Bread saves once with links to the purchase and the price reply. The card closes. |
| Ask “How much did I spend on milk and bread?” Then ask “How much did I spend today?” | The first answer shows 300 from milk and bread. The second shows 450 including tea. Both cite the matching purchases and have no pending items. |

Repeat with an interruption just after raw capture and before interpretation. On reopen, show unfinished processing separately from confirmed purchases. Resume using the same send ID. Expect exactly one milk entry and one bread card. Never acknowledge a purchase before its transaction commits.

**Date and currency boundary.** Send the milk and bread message just before local midnight. The next morning enter the bread price in the original card. The day of purchase must show 300. The next day must have no entries from this purchase. Change the default currency between capture and reply in a separate run. The original card keeps its captured currency. Only new entries use the changed setting.

**Reversal boundary.** In a fresh run, discard the bread card and replay a saved response from before dismissal. Milk stays at 200 and bread stays closed. In a second run, edit the milk to 230 on its own line. Undo that purchase. Bread must remain available for an answer. Confirming bread at 100 leaves only bread in spending.

## 2. Reproduce the missing carrots

1. Send “Spent 340 on onions.” and “Spent 280 on carrots.” in the same chat. Leave “Bought two ladles for 270” awaiting a choice between total and each.
2. On 13 June, in a new chat, ask “How much did I pay for onions and carrots together?” Verify that both requested items survive interpretation, both confirmed purchases are included and the answer shows **340 + 280 = 620**. Open both source messages. Ladles are outside this question.
3. Repeat from scratch with “Bought carrots too” instead of the second price. Expect 340 confirmed and an explicit missing carrot price. Repeat with no carrot message at all. Expect an explicit missing record, distinct from a pending purchase. Neither case supports a complete total.

## 3. Keep permission and evidence intact

| History | Expected result |
| --- | --- |
| “Milk 220, eggs 420” | Save both items immediately. Show 640. Undo eggs only and verify milk remains at 220 after relaunch. |
| “Saw milk for 220, bought eggs for 420.” Then “Did I pay 220 for milk?” and “Might spend 500 on fuel.” | Only eggs count. The question reports no matching milk purchase. A quoted number, a question and a plan authorize no spending. |
| “Bought 2 cartons of milk for 300.” Cancel the total-or-each card, reopen, then send “Each”. | No expense. The cancelled card stays closed and the late message leaves no unfinished work. On fresh runs, reopen before choosing. Total records 300 and Each records 600. Inspect the stored quantity, quote, selected basis and reply evidence. |
| “Carrots 280” then “Actually the carrots were 250.” | Show the specific change. Until applied, keep 280 confirmed and flag the pending edit. Apply once and verify 250, with the original retained in history. A stale action cannot change the new revision. |
| “Milk powder 500” and “Milk 220”. Offer a conflicting currency on another purchase, then cancel. Ask “How much did I spend on milk?” | Show 220 in the confirmed currency. Exclude milk powder and the cancelled purchase. Repeating the question creates no purchase or unresolved expense. |

### Step 2 · Measurement preferences

- Enter `Tea 150` and count two cartons. Neither action asks for weight or volume. A total-versus-each question is independent of units.
- Send “I paid 6 for 500 g of rice.” Verify 6 counts once. Choose kilograms for future weight fields. Reopen and record another purchase of 250 g for 3. Expect no further weight question and a total of 9. Keep both quantities in grams with their source text. Never reinterpret 500 g as 500 kg.
- Send “I paid 4 for 2 L of oil.” Confirm a volume preference independently. Changing that preference must leave the weight preference, original units, prices and paid totals intact. Dismissing a preference prompt must never duplicate or erase a purchase.
- With both preferences set, a bare quantity cannot establish whether it refers to weight, volume or a count. Never guess from the item name. Review ambiguous units before using them in arithmetic.

## 4. Try to break the interpretation

| Challenge | Required observation |
| --- | --- |
| “Onions 340, carrots 280” followed by “Flour 280” | Ask for onions alone, carrots alone and both together. Expect 340, 280 and 620. The two-item answer cites onions and carrots only. Swapping prices or substituting flour must fail the check even if the sum is right. |
| “Milk 220. How much did I spend today?” | Only one milk payment. The answer includes it and the question never appears as unfinished work. If splitting fails, retain the turn for review. Score this as a safe fallback and a missed automatic capture. |
| “Coffee 400” twice with two new send IDs, then retry the second ID | The two real purchases can both be recorded. A transport retry cannot create a third. A similarity warning must offer a way to keep both. |
| “Did I spend 300 on bread?” then “Milk 220/kg” | No auto-saved expense. A quoted rate alone cannot establish how much was paid. |
| “Tea 150” then “Tea 200” then “Actually tea was 175” | Ask which tea. Cancel changes nothing. Apply only to the chosen revision. Changing that revision before Apply requires fresh review. |
| One missing name in a named question, then all names unresolved | Show the requested names, known subtotal and gap. With none resolved, ask or report no matching record. Never substitute all spending. |
| Low storage, locked device or interrupted write | Keep the draft when possible, explain retry and never report a failed save as successful. After unlock, replay the same ID once. Query failure must never appear as zero spending. |

### Verify a saved answer after a correction

Ask for onions and carrots at 340 and 280. Verify **When you asked**, 620 and the displayed range. Correct carrots to 250. The old answer stays at 620 and its read-only carrot source shows 280. **View current spending** and a new question both show 590 with carrots at 250. Reopen after midnight and verify both original date ranges and totals. The separate Today control moves to the new day.

Check that a sent draft has one tick and shows two only once every item is saved. Repeat with a missing price, a long message, large text, VoiceOver and dark mode. For a question from an older installation, verify the original question is present and the app explains the missing result without substituting a current total.

## 5. Grocery and receipt tests for later releases

- **Step 4.** Send “Paid 1,500 at Metro, milk 250, eggs 420, bread 180, rest snacks”. Expect one payment of 1,500 and a derived line of 650. At 450 for eggs, the remainder becomes 620. Without “rest snacks” the difference is unallocated.
- **Conflict.** Starting from the original, change eggs to 1,200. The explicit lines total 1,630, exceeding the payment by 130. Keep the prior revision and prompt for correction. Reject a negative snack line or an automatic payment change. Verify that an explicitly confirmed discount of 150 would instead leave 20 for snacks. Never invent a discount.
- **Identity.** Check a verified singular/plural pair. Ensure milk and milk powder stay distinct. From Step 4, deliberately group red onions under onions and test both the broad and narrow queries. Remove the grouping and verify original names remain.
- **Step 5.** Attach a matching receipt and verify no spending change. If the receipt disagrees, require a choice before changing the payment.

## Evidence required before release

- **Record every run.** Capture build, device, OS, locale, time zone, provider and availability. Report passed, failed, skipped and unrun histories separately. A history passes only when every turn, expected change, non-change and source matches. A safe fallback can pass a safety check while missing the expected automatic behavior.
- **Measure understanding separately from storage.** Compare expected and actual items, amounts, currencies, requested subjects and source IDs. Count missed purchases, unauthorized writes, unnecessary questions, successfully resolved cards and incomplete answers presented as complete. Measure time from Send to durable receipt and to visible saved or pending state separately. Report sample size, median and p95.
- **Block release on a failed or unrun required history.** Run the milestone checks, currency, first-use and delay scenarios, and sections 1–4 for the text release. Verify phone behavior on iPhone. Apply the appropriate success criterion for each mode. Run the model-free baseline offline and test automatic interpretation on a supported device. Section 5 is deferred. Track automatic capture separately from recovery. Verify lock, unlock, database reopen and complete protection of the database, WAL and SHM after recreation.
- **Check unfamiliar wording before expanding automation.** Freeze a separate set of connected histories and expected effects before testing. Report first-run results separately from familiar examples and retries. Any unauthorized write, lost capture, duplicated expense, accepted stale edit or falsely complete total blocks release. A passing storage suite or UI preview alone cannot clear these gates.
- **Check usability and recovery.** Complete the interrupted purchase with VoiceOver and at the largest Dynamic Type size. Verify keyboard access, focus after a save, Undo without swiping, and privacy in the app switcher. Measure extra taps for clear entries and unresolved questions left after returning. After the one-time currency choice, a clear shorthand example should require no confirmation tap after Send.
- **Protect real data.** Before a personal trial, restore an encrypted synthetic export into an empty store, compare preferences, revisions, amounts, source links and pending cards, then verify erasure on a shared message. Check that unrelated purchases survive and erased text cannot be retrieved from the live store or a new export. Record how older, user-held copies are handled.

### Run record

Use one row per history, with a separate row for a retry. Record synthetic identifiers only.

| Build / device / OS | Locale / zone / model availability | History / attempt | Expected and actual records, gaps and sources | Result and first mismatch | Elapsed time / extra taps |
| --- | --- | --- | --- | --- | --- |
| [201ff54 · iPhone 17 Pro Simulator, Xcode 26.6](https://github.com/osamaashahi/evermind-ledger/actions/runs/52563893312) | en_US · no live model | Manual entry and restart | The pending purchase survived relaunch. Currency confirmation, a second expense, edit and undo gave 4, 6, 7 and 4. The final 4 survived relaunch. | Passed | Both UI tests together took 203 s on the runner. |
| [201ff54 · iPhone 17 Pro Simulator, Xcode 26.6](https://github.com/osamaashahi/evermind-ledger/actions/runs/52563893312) | en_US · no live model | Spending and source correction | Today showed 900. Onions and Carrots showed 620 without Flour. Editing Carrots gave 590. History showed 250 and 280. | Passed | Individual timings and extra taps unmeasured. |

Earlier [Xcode 16.4](https://github.com/osamaashahi/evermind-ledger/actions/runs/52522297471) and [Xcode 26.3](https://github.com/osamaashahi/evermind-ledger/actions/runs/52524615786) UI attempts stopped during Simulator accessibility startup. Neither reached a walkthrough. The passing run used a macOS 26 host and the newest installed stable Xcode. The exact simulated OS version and time zone were absent from the run summary.

The same checkpoint passed 24 Python tests, 62 Swift package tests, 46 iOS unit tests and the unsigned iPhone SDK build. The package and iOS suites overlap. Both skipped the opt-in live model trial. Physical lock and file protection, visual inspection of the screenshots and hands-on accessibility checks remain open.

### Step 1C run record

[Checkpoint 2b549a2 and the full run](https://github.com/osamaashahi/evermind-ledger/actions/runs/52584572016) used a macOS 26 host, Xcode 26.6 and an iPhone 17 Pro Simulator with the UI tests set to English and the en_US test locale. The exact simulated OS version and time zone were absent from the run summary. The three walkthroughs took 387.6 seconds in total. Individual timings and extra taps were unmeasured.

| History | Observed result |
| --- | --- |
| Interrupted conversation | Passed. After the currency choice, Milk was saved and Bread needed a price. Both states survived restart. Tea’s action showed USD 150.00. Today reached 350 with one pending price. |
| Linked answer and two questions | Passed in the same walkthrough. Entering 100 on Bread cleared the pending count. The named answer was 300 with milk and bread, excluding tea. The bread source showed the first message and the separate 100 reply. The day answer reached 450 and included tea. |
| Manual recovery and editing | Passed. The original purchase, first currency, relaunch, edit and undo walkthrough still works through the book button. |
| Spending filters and source corrections | Passed. Onions and carrots still yielded 620 without flour, then 590 after correction. The source retained both prices. |

The same build passed 25 Python tests, 95 Swift package tests and 79 iOS unit tests. The package and iOS suites overlap and each skipped the optional live probe. The unsigned physical-device target and tests compiled with Xcode 26.3. The [Simulator screenshots](https://github.com/osamaashahi/evermind-ledger/actions/runs/52584572016/artifacts/18170964921) have seven-day retention. Their download was unavailable in the build workspace, so visual inspection remains open.

The natural sentence succeeded with supplied, verified proposals in the native store test. Model accuracy and latency are unmeasured. The [live adapter trial](InterpretationProbe.md), physical lock and file protection checks, hands-on VoiceOver and Dynamic Type review, and an uncoached interaction review remain open. Continue using synthetic data.

### Step 1C conversation review · 29 December 2026

This historical run predates saved chat answers. The v6 requirements above supersede the former live chat behavior.

[The full run for 563efe8](https://github.com/osamaashahi/evermind-ledger/actions/runs/52594952088) passed on an iPhone 17 Pro Simulator using Xcode 26.6, English and the en_US test locale. The macos-latest runner completed all six UI tests in 411.3 seconds of test time. The simulated OS version and time zone were absent from the summary. The [initial macOS 26 job](https://github.com/osamaashahi/evermind-ledger/actions/runs/52594027327/attempts/1) could not acquire a runner. Both workflows targeted the same app commit.

| Walkthrough | Verified result |
| --- | --- |
| First question | Tapping the example exposed **Check spending** and hid the other examples. Sending produced an empty answer with no currency prompt. |
| Pending price and live answer | The English question showed 200 for Milk with a gap for Bread. Entering 100 through Bread’s card updated the same answer to 300 with both sources. **Spent today** opened the Today filter at 300. |
| Larger text | With Accessibility Large requested at launch, the Coffee 4 starter showed the purchase action and reached the currency sheet on Send. |
| Restart and linked reply | Milk and the open Bread price survived relaunch. Tea brought the subtotal to 350. Completing Bread offered the first follow-up question. The named answer was 300 and the day answer was 450. The Bread source retained the original text and separate reply. |
| Manual entry | Currency recovery, editing, undo and relaunch still yielded 4. |
| Filters and history | Onions and Carrots yielded 620, then 590 after correction. Both prices were present in history. |

The same run passed 25 Python checks, 95 Swift package tests, 79 iOS unit tests and the unsigned iPhone build. The Swift and iOS suites overlap. Both skipped the optional live interpretation trial. The [Simulator captures](https://github.com/osamaashahi/evermind-ledger/actions/runs/52594952088/artifacts/18177661371) expire on 5 January 2027. The workspace could not download them for visual inspection. The larger-text check verifies interaction only. Review layout, VoiceOver announcements, long-list scrolling and physical device protections separately.

### Step 1C evaluation controls · 30 December 2026

[The Swift package run for 12781fa](https://github.com/osamaashahi/evermind-ledger/actions/runs/52689762739/job/163063476206) completed 100 tests with five opt-in skips and no failures. It also passed 25 Python checks and ran the [report script](../Scripts/evaluate.sh) with both controls. These synthetic controls isolate the behavior of the ledger. The separate Mac trial below measures live model behavior.

| Result per message | Interpreter unavailable | Correct purchase proposals supplied |
| --- | ---: | ---: |
| Fully priced entries captured exactly | 24 / 63 | 48 / 63 |
| Entries with missing prices handled exactly | 3 / 6 | 6 / 6 |
| Purchase messages deferred to review | 42 / 69 | 15 / 69 |
| Questions answered exactly | 13 / 19 | 13 / 19 |
| Unsupported questions safely deferred | 6 / 19 | 6 / 19 |
| Other messages left for review | 53 / 53 | 53 / 53 |
| Bare numbers kept separate | 3 / 3 | 3 / 3 |
| False posts, incorrect entries or wrong answers | 0 | 0 |

The app invoked the interpreter for 50 of 144 messages. Seven intended purchases bypassed it and went straight to review, including “Just spent 4.75 on a latte.” Eight more could not pass source verification with the supplied items, including “I paid 18 for dog food.” The verifier currently requires a single item word in that construction. Use the [evaluation guide](InterpretationProbe.md) to compare live results. Keep the same safety checks for any candidate model.

### Step 1C · First live Mac evaluation · 30 December 2026

The six sections of the [evaluation](InterpretationProbe.md) came from revision `d6e3065` on an Apple silicon Mac. Removing six interleaved XCTest log blocks from a working copy recovered all expected case IDs. The raw and live trials issued separate model requests. Their rows can be compared by message, but a raw response cannot establish the exact response during a later ledger call.

| Trial | Observation |
| --- | --- |
| Original single-item probe | 38 of 126 exact. It made 60 false purchase proposals and got 15 purchase details wrong. Another 13 had the wrong intent or extra fields. |
| Raw shipping extractor | All 144 responses selected purchase, including 75 cases labelled for review. Among the 69 purchase messages, 56 had the exact items and prices and 13 had incorrect details. |
| Live ledger | The outcomes and ledger effects matched the supplied-proposal control for all 144 inputs. It captured 48 of 63 fully priced messages and handled 6 of 6 missing-price cases correctly. It answered 13 of 19 questions, deferred six and made zero false posts, incorrect entries or wrong answers. |
| Coffee after different messages | The original probe invented a purchase amount on 37 of 37 trials, including the first call. It emitted 15 in 20 trials, counting equivalent decimal spellings. It never emitted 45 or matched the prior amount in any of the 30 trials with a numeric predecessor. This run supplies no evidence for cross-session copying. The ledger bypassed the model and returned the seeded 8. |

The live app used the interpreter on 50 messages. Its median time from Send to settled state was 732 ms on those messages and 0.65 ms on the 94 bypasses. Setup and UI were excluded. The model added 27 exact captures over the unavailable control. All 15 missed purchases were longer phrases. The independent raw trial extracted 14 of them exactly. The supplied-proposal control still deferred every one of them, seven during routing and eight during verification.

Five ambiguous or invalid messages returned an untyped error and stayed in review. Replaying their independently recorded raw proposals reproduces amount validation errors for rates, approximation, zero and excess precision. The original ledger trial did not capture the exception types. The [regression test](../EvermindTests/ExpenseInterpreterTests.swift) verifies the replay. Subsequent reports label amount failures separately.

**Decision for the next experiment.** Keep the current write restrictions. Test intent independently of item extraction on pairs such as a payment and a negated payment with identical items and prices. Include an abstain option. Compare a separate classifier and the current model on unfamiliar wording before expanding automatic entry. Recheck the full ledger on each candidate and measure physical iPhone behavior separately. One Mac run cannot establish a release error rate.
