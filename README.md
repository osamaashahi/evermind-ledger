# Sumrise

A private iPhone spending journal built with SwiftUI and system SQLite. **Daybook** puts daily totals and purchases on the first screen. Tap **+** for a new expense or use the composer to log purchases and ask questions. A blank price stays pending until you fill it in. The first priced save asks which currency to use.

The **Sumrise menu → Appearance** picker switches between Dark ink, Warm paper and System. Both Rakaposhi scenes and all fonts are bundled for offline use.

**Price book** compares measured purchases of the same item in the same currency. Try “Bought 2L milk for 410 and bread for 150” and then “Is 1.5 L of milk for 300 cheaper?” Review the comparison before recording anything. The [Daybook walkthrough](Docs/Daybook.md) covers the new screens, price history and device checks.

The pilot runs locally in English. The built-in Swift parser handles shorthand, questions and simple sentences. Evermind V13 can suggest an editable draft for other single-price purchases. No account, network connection or Apple Intelligence is required.

Use synthetic expenses only. The QA store is excluded from device backups. Undo preserves history. Open **Currency and settings → Journal data** for [encrypted backup, restore, CSV export and erasure](Docs/JournalData.md). Verify recovery on an isolated device before personal use.

See the [feature verification report](Docs/Verification.md) for coverage, known errors and remaining device tests.

## Run on an iPhone or Simulator

1. Open [Evermind.xcodeproj](Evermind.xcodeproj) in Xcode 26 or newer. Select the shared **Evermind** scheme and an iPhone running iOS 17 or later. For a physical device, select your development team under Signing & Capabilities.
2. Choose **Product → Run**. Type “Bought milk for 220 and bread for 150” into the Daybook composer. Tap **Review expenses**. Verify both items, the total of **370** and zero spending. Quit and reopen to check recovery.
3. Tap **Edit**, change milk to 200, and continue to currency. Choose your currency. Ask “How much did I spend today?” Expect **350**. Return to Daybook, open the bread row and choose **Undo expense**. The earlier answer stays at **350**. Ask again and expect **200**.
4. Try “I paid 8 for coffee” and tap **Dismiss**. Spending stays at **200**. “Sam paid 60 for dinner” should offer manual entry with no suggested personal payment.
5. With a decimal point and a currency that allows cents, send “Just spent 4.75 on a latte.” Look for **Suggested by Sumrise** and check that spending stays unchanged until you confirm. Try editing and dismissing too. On a first run you can enter details manually while V13 loads.
6. Try the [interrupted purchase walkthrough](Docs/Acceptance.md#1-finish-an-interrupted-purchase) in a separate test ledger. It covers a missing price, another expense and spending questions.
7. Choose **Product → Test** to run the iOS unit tests and isolated Simulator walkthroughs. The [live interpretation checks](Docs/InterpretationProbe.md) are separate research experiments.

### Reading a conversation

Open **Sumrise menu → Conversations** to view the last selected chat. The book button returns to Daybook.

- Tap the pencil to start a **New chat**. Open the top-left menu or swipe from the left edge to find a conversation by title or by any original message. Use the chat’s menu to rename it or restore its automatic name.
- All chats share a ledger and default currency. A standalone price can only go to an open item in the current chat. Daybook uses the last selected conversation for new messages. Unsent text stays in memory while you switch chats and clears on lock or relaunch.
- The examples fill an editable draft. The action below the field shows what sending will do. For a long purchase list, scroll through the preview and use the separate arrow to send.
- Tap a saved reply to see the original entry. **Edit** and **Undo** act on that purchase. A pending price stays with its original message. Tap the pending count to return to it.
- One tick means the message is saved to this chat. Two ticks mean all its expenses are in the ledger. A clock marks an interrupted send. Everything stays on this device.
- Save “Yogurt for 150”, ask about today and then edit the price to **180**. The original message stays intact. A thin diagonal line crosses 150 beside the current **180**. Only 180 counts. Tap the purchase for its full edit history. The earlier answer still counts 150.
- **When you asked** shows the original totals, purchases and missing prices. Tap a row to see its evidence at that time. **View current spending** opens a separate, editable filter for the same date range. Ask again to keep a new answer in chat.
- Earlier app versions saved only the question. For those messages the app explains why the old result is unavailable and offers current spending.

### What the composer understands

- Review explicit payments such as “I paid 8 for coffee”, “I spent 1,500 on groceries”, “The tram ticket cost me 12” or “Bought soap for 4 and toothpaste for 6”. Each line needs its own amount. “Bought milk and bread for 8” needs manual review.
- Try “Paid 200 for milk and bought bread too.” Edit the price now or leave bread open. The subtotal includes just milk. Finishing the bread card later keeps the original date and currency.
- Enter one new word and a price or `?`. Separate purchases with commas. Grouping and decimal separators follow the number format at capture. A malformed entry sends the whole list to review. A new multiword name needs explicit confirmation before shorthand reuse.
- Ask “How much did I pay yesterday?” or “How much did I spend on milk and bread yesterday?” Yesterday means the previous local calendar day when you sent the question. Use `/today` or `/yesterday` for a daily total, or `/spent milk, bread` for those items across all dates. Each answer separates currencies and links to the original purchases.
- Follow up in the same chat with “And last week?”, “How many times?”, “What was the average?” or “Show those purchases”. Try “Compare coffee and tea this month”. Check the item names and dates above **Send**. Both sides of a comparison keep their original receipts after edits.
- A standalone price asks you to select a card. It cannot silently settle the last purchase. Dismiss, retry and manual review are available when appropriate.
- If details are uncertain, **Enter details** opens the editor with the original message visible. The app keeps a local message history, including dismissals. Closing the editor drops unsaved changes.

The app uses the QA identifier `com.osamaashahi.evermindledger.qa`. A Simulator run cannot establish on-device file protection. Follow the [device checks](Docs/Acceptance.md) on a physical iPhone before trusting this build with real data.

## Repository

Use the separate [osamaashahi/evermind-ledger](https://github.com/osamaashahi/evermind-ledger) project. All paths below are relative to its root. The earlier `osamaashahi/evermind` repository supplies historical evidence only. Do not import its app, personal data, lab, or test targets.

## Start here

| Document | Use it for |
| --- | --- |
| [Daybook for iPhone](Docs/Daybook.md) | Native app setup, first run, comparisons and device checks |
| [Product and build plan](Docs/Plan.md) | V5.2 decisions, first conversation, design priorities and delivery order · [Review PDF](Docs/Evermind-Ledger-V5.2.pdf) |
| [Conversational retrieval](Docs/ConversationalRetrieval.md) | Supported questions, follow-ups, limitations and independent evaluation |
| [Acceptance playbook](Docs/Acceptance.md) | Exact inputs, expected effects, negative cases and release checks |
| [Storage contract](Docs/Storage.md) | SQL calls, transaction boundaries, evidence, corrections and integration risks |

Step 1A verifies manual storage on iPhone. Step 1B verifies exact reads. Step 1C brings those pieces together in the first conversational workflow. Shorthand like “Atta 1400, Matcha 650” should work without a model or a preloaded grocery list. Free-form interpretation has its own evaluation.

## Model training and next steps

[Model handoff](Docs/ModelHandoff.md) covers the on-device V13 draft pipeline, Q4 baseline, Q5 experiment, evaluation limits and how to resume training.

## Evaluate conversation accuracy

Run `swift test --filter RetrievalDialogueTests` to replay 749 synthetic turns including 455 follow-ups through SQLite. The [retrieval report](Docs/ConversationalRetrieval.md) separates 621/629 exact regression results from 86/120 exact results on the final independent set. The pilot can misunderstand scope. Verify the dates, items and source rows.

The [Q5 automated query experiments](Intelligence/Query/Q5/README.md#results) train competing correction models, generate targeted conversations and rank candidates against independent controls. On 1,858 turns Q5 reached 87.03% exact accuracy versus 88.86% for Q4. The correct plan was absent from 187 of Q5’s 241 mistakes. The pilot remains unchanged. Run `bash Scripts/query-improvement.sh fit` for a development search or `bash Scripts/query-improvement.sh check` to reproduce the [ten-route comparison](Intelligence/Query/Q5/metrics.md).

The [Q4 conversational recovery experiment](Intelligence/Query/Q4/README.md#results) compares nine approaches on 1,658 turns. Keeping a pending question for one turn raised accuracy on the new repair chats from 48.50% to 65.50%. Q4 still sometimes loses an item filter or reverses a comparison and remains outside the app. Run `bash Scripts/query-recovery.sh check` to reproduce the [eleven-dataset comparison](Intelligence/Query/Q4/metrics.md).

The [Q3 joint query experiment](Intelligence/Query/Q3/README.md#results) compares five approaches on 1,458 turns. Q3 cut wrong answers from 114 to 60 relative to Q2. It scored 92.87% exact turns overall and 75.56% on 60 new three-turn conversations. The app still uses its existing question parser. Run `bash Scripts/query-joint.sh check` to reproduce training and the [ten-dataset comparison](Intelligence/Query/Q3/metrics.md).

The [Q2 verifier experiment](Intelligence/Query/Q2/README.md#results) compares four approaches on 1,128 turns. Q2 reduced incorrect answers from 33 to 27 compared with the Q1 hybrid. It reached 96.1% exact turns overall and 88.3% on the new independent set. Q2 remains outside the app. Run `bash Scripts/query-verifier.sh check` to reproduce training and evaluation.

The [Q1 query experiment](Intelligence/Query/README.md#results) compares the current parser, a trained query model and a hybrid on 948 turns. Q1 correctly interpreted 176 of 180 new blind turns, up from 152. Both experimental routes introduced new mistakes on older questions. The app still uses the original parser. Run `bash Scripts/check-query-model.sh` to retrain and replay the comparison.

Use `bash Scripts/check-v13-runtime.sh` to run the actual Swift and JavaScriptCore path on macOS or Linux with the system JavaScriptCoreGTK 4.1 development headers. Compare it with the parser-only control using the same 144 messages and a separate non-purchase check. The [pilot notes](Docs/ConfirmedPilot.md) explain the results, safety boundaries and full model comparison.

The earlier interpreter pipeline remains available for research. On a supported Apple silicon Mac, run `bash Scripts/evaluate.sh` to compare the raw model, the full ledger, the original probe and the preceding-amount experiment. Use `bash Scripts/evaluate.sh --controls` on macOS or Linux for the model-free runs. The [evaluation guide](Docs/InterpretationProbe.md) explains the 144 cases, local report and iPhone instructions.

### Evermind Intelligence

[V13 jointly scores a purchase and a hold](Docs/IntentV13.md). It recovered six additional purchases and returned eight more incorrect proposals than V12 on 3,256 fully labeled messages. Exact F1 rounded to 83.8% for both. [Try V13 locally or compare all 31 variants](Intelligence/V13/README.md). The [confirmation-first iPhone pilot](Docs/ConfirmedPilot.md) keeps financial messages on device and makes feedback sharing a separate future decision.

[V12 expands the candidate list and learns from actual model mistakes](Docs/IntentV12.md). On 3,217 fully labeled messages it returned nine more correct purchases and 16 fewer errors than V11. Exact precision was 84.9% and recall 83.4%. The 35 new public messages showed no improvement over V11. V12 remains offline. [Replay all 27 variants or try V12](Intelligence/V12/README.md).

[V11 trains a joint transaction model and separate checker](Docs/IntentV11.md). On 3,182 fully labeled test messages V11 gave seven fewer false proposals and six fewer exact purchases than V9. V9 led that comparison on exact proposal F1. [Replay all 23 variants or try V11 offline](Intelligence/V11/README.md).

[V10 learns numerical roles and item names with product numbers](Docs/IntentV10.md). Across 3,036 comparable messages, personal-payment F1 rose to 92.9% and item F1 to 83.7%, but exact proposal F1 slipped from 84.1% to 83.1%. V9 led that comparison. Both are offline research. [Reproduce the 19-way comparison and test English messages](Intelligence/V10/README.md).

[V9 combines a trained neural extractor with independent verification](Docs/IntentV9.md). Across 2,418 fully labeled test messages, 539 of 631 proposals were exactly correct. On the new public test the model produced only 16 correct proposals out of 30. This research model stays outside the app. [Reproduce the comparison and try V9 offline](Intelligence/V9/README.md).

[V8 selects transaction fields together](Docs/IntentV8.md). Exact proposal precision reached 89.5% on 420 new synthetic messages and 65.5% on 127 public travel excerpts. The experiment remains outside the app. [Compare all 13 variants and try V8 offline](Intelligence/V8/README.md).

[V7 learns to extract the item, personal payment and group bill](Docs/IntentV7.md). On 387 blind synthetic messages, 89 of 108 proposals were fully correct. It remains a research experiment. [Reproduce the evaluation and offline tester](Intelligence/V7/README.md).

[V6 separates expense recognition from verification eligibility](Docs/IntentV6.md). Across 818 new synthetic messages, it recognized 357 of 373 expenses. It also marked 34 ineligible messages ready for verification. V6 remains in research. [Try it offline or reproduce V6 and the V6B follow-up](Intelligence/V6/README.md).

The [V5 experiment](Docs/IntentV5.md) compares nine classifiers on 3,841 evaluation messages. V5 reduced false referrals from 108 to 83 on earlier sets and missed one additional purchase. On 477 new synthetic messages, precision reached 98.1% with 81.8% recall. V5 remains research-only. [Reproduce the comparison or build the offline lab](Intelligence/V5/README.md).

The [independent classifier comparison](Docs/IndependentIntentResults.md) reproduced the submitted model from the same training data as V3 combined. On 2,708 earlier messages it found 34 more purchases than V4B and sent 59 more nonpurchases to verification. [Replay the results or try all six models offline](Docs/IndependentIntentResults.md#offline-replay).

The [V4 comparison](Docs/IntentV4.md) covers five classifiers on 3,364 messages. V4B reduced false referrals by 26.7% while improving recall on the earlier benchmark, but missed the original development requirement. Both V4 models stay in research. [Try all five offline](Docs/IntentV4.md#run-locally).

The [V3 comparison](Docs/IntentV3.md) adds public expense examples and separately tests synthetic pairs. Both candidates found 146 of 147 held-out project purchases. False referrals increased on other samples. V3 stays outside the app. [Try all three models offline](Docs/IntentV3.md#run-locally).

The [V2 comparison](Docs/IntentV2.md) improves English intent accuracy and recall on synthetic messages, with more incorrect purchase referrals than [V1](Docs/IntentResearch.md). [Try both models offline](Docs/IntentV2.md#run-locally) or [prepare a private writing study](Docs/Study/README.md). The selected classifier runs only in tests. [Reproduce the results](Intelligence/README.md) or try V1 on fictional messages locally with `python3 -B -S Intelligence/inspect_intent.py`. Neither requires Apple Intelligence, a network connection or access to a ledger.

## Run checks in the cloud workspace

Run `bash Scripts/check-conversation.sh` before each checkpoint. The quick path checks SwiftUI syntax, runs the conversation, price, storage and draft tests, then checks the 144-message pilot replay and non-purchase regressions. It also checks the bundled V13 code, weights and 23 reference predictions. It needs Swift 6, SQLite and zlib headers, Python 3.12 and Node.js 22 or newer. It works on Linux and macOS 14+ without Apple Intelligence.

Run `bash Scripts/check-conversation.sh --full` for the full Swift suite, Python storage and intelligence tests, reproducibility checks and both interpreter controls. Use Python 3.12 and a C++17 compiler for the research checks. Neither mode invokes Apple Intelligence or a hosted model. The [package](Package.swift) has no third-party dependencies.

The [GitHub workflow](.github/workflows/ledger.yml) keeps the Linux regression job on code pushes to main. Only pull requests and manual runs start Xcode, the iPhone Simulator walkthroughs and the unsigned device build. To run those separately, use **Actions → Ledger checks → Run workflow**. Leave the optional test name empty for all checks. Enter an exact method such as `testConversationDraftSurvivesRelaunchAndWaitsForConfirmation` to build and rerun just that simulator walkthrough. If hosted Apple silicon capacity is unavailable, select `macos-15-intel`. The workflow selects the newest stable Xcode on the runner. SwiftUI compilation, interaction and screenshot checks require a Mac with Xcode. [View runs](https://github.com/osamaashahi/evermind-ledger/actions).

### SQL checks

From this directory, run `python3 -B -m unittest discover -s Tests -v`. Use Python with SQLite 3.38 or newer, strict tables and built-in JSON functions. Nine tests exercise the actual DDL embedded in [LedgerSchema.swift](Evermind/Storage/LedgerSchema.swift). Sixteen more cover the earlier flat prototype. Each test uses a disposable local store. No installation or network access is required.

[SwiftPM replays the 16 reference histories](EvermindTests/ReferenceParityTests.swift) against the original SQL, including 31 conversations. The [native scale test](EvermindTests/RecallScaleTests.swift) separately reopens 10,000 payments and checks 429 matching revisions and two currency subtotals. The [conversation tests](EvermindTests/ConversationStoreTests.swift) cover single-conversation recovery, pending prices, original messages and linked replies. The [chat history tests](EvermindTests/ChatHistoryTests.swift) cover switching chats, search and price isolation. The [edit history tests](EvermindTests/ExpenseEditHistoryTests.swift) cover corrections before and after saving. The [saved answer tests](EvermindTests/FrozenAnswerTests.swift) cover the original calculations, missing prices and cited revisions across restarts. See [coverage and limitations](Docs/Acceptance.md#step-1b-checks).

## Project boundaries

- Use English for the interface and conversation in the first release. Preserve item names as entered. Device number formats and confirmed preferences work independently of language. No regional defaults are hard-coded.
- Confirm a suggested currency after the first priced purchase and use it for that entry and subsequent purchases. From Step 2, ask for preferred units separately when weight or volume first appears. Preserve explicit units.
- Use SwiftUI, a small Swift core and Apple's system SQLite. Sumrise owns the memory, verification, calculations and retrieval code. The pilot uses a Swift parser and a bundled V13 runtime with the system JavaScriptCore framework and zlib. Apple's Foundation Models adapter runs only in opt-in evaluations. No external packages, remote inference or app-managed model downloads.
- Start with a single personal ledger. Keep testing isolated from the previous Evermind app. Use synthetic data until protection, erasure and recovery have been verified.
- Treat receipts as another source for a payment. A scan must never double the amount already recorded. Defer general personal memory, bills, inventory and alerts.
