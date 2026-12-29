# Evermind Ledger

A private iPhone expense ledger built with SwiftUI and system SQLite. The goal is to record an everyday expense in a sentence and explain every total.

**Step 1B · QA build.** Enter an item, amount and day. Confirm the currency after the first priced entry. Open **Spending** to choose items and dates, see confirmed totals in each currency and inspect any contributing expense. Pending entries and missing names are shown separately. Conversational entry starts in 1C. Measurement preferences and receipt scanning come later.

Use synthetic expenses only. The QA store is excluded from device backups. Undo preserves history. Export, permanent erasure and recovery on another device are still pending.

## Run on an iPhone or Simulator

1. Open [Evermind.xcodeproj](Evermind.xcodeproj) in Xcode 26 or newer. Select the shared **Evermind** scheme and an iPhone running iOS 17 or later. For a physical device, select your development team under Signing & Capabilities.
2. Choose **Product → Run**. Try adding Oats for 4. Choose Later at the currency prompt, terminate the app and reopen. The receipt should be waiting and spending should still be zero.
3. Choose currency, then add Tea for 2. Today's spending should be 6. Edit Tea to 3 and expect 7. Undo Tea and reopen. Only Oats should remain, with the original currency.
4. In a fresh ledger enter Onions for 340, Carrots for 280 and Flour for 280. Open **Spending → Today → All items**. Select Onions and Carrots and tap **Apply**. Check for 620 and exactly two entries. Tap Carrots, edit the amount to 250 and check for 590. Reopen Carrots to see both prices.
5. To test another currency, open **About this ledger → Change currency**. Confirm the new default and add an expense. Existing entries keep their original currency. Today and Spending show separate amounts without conversion.
6. Choose **Product → Test** for core tests and automated iPhone walkthroughs. Each UI test uses a separate ledger with a unique test identifier. [The language experiment](Docs/InterpretationProbe.md) is optional and never writes purchases.

The app uses the QA identifier `com.osamaashahi.evermindledger.qa`. A Simulator run cannot establish on-device file protection. Follow the [device checks](Docs/Acceptance.md) on a physical iPhone before trusting this build with real data.

## Repository

Use the separate [osamaashahi/evermind-ledger](https://github.com/osamaashahi/evermind-ledger) project. All paths below are relative to its root. The earlier `osamaashahi/evermind` repository supplies historical evidence only. Do not import its app, personal data, lab, or test targets.

## Start here

| Document | Use it for |
| --- | --- |
| [Product and build plan](Docs/Plan.md) | V5.2 decisions, first conversation, design priorities and delivery order · [Review PDF](Docs/Evermind-Ledger-V5.2.pdf) |
| [Acceptance playbook](Docs/Acceptance.md) | Exact inputs, expected effects, negative cases and release checks |
| [Storage contract](Docs/Storage.md) | SQL calls, transaction boundaries, evidence, corrections and integration risks |

Step 1A verifies manual storage on iPhone. Step 1B verifies exact reads. Step 1C brings those pieces together in the first conversational workflow. Shorthand like “Atta 1400, Matcha 650” should work without a model or a preloaded grocery list. Free-form interpretation has its own evaluation.

## Run the storage checks

`swift test` runs the platform-independent Swift core and XCTest suite on macOS 14+ or Linux with Swift 6 and system SQLite development headers. The [package](Package.swift) has no third-party dependencies. It omits the iPhone UI. The manual review control runs automatically. Live model testing requires explicit opt-in on a supported device.

The [GitHub workflow](.github/workflows/ledger.yml) runs the SQL and Swift suites on Linux and the Xcode scheme on an available iPhone Simulator. See [the latest runs](https://github.com/osamaashahi/evermind-ledger/actions) for current results.

### SQL checks

From this directory, run `python3 -B -m unittest discover -s Tests -v`. Use Python with SQLite 3.38 or newer, strict tables and built-in JSON functions. Eight tests exercise the actual DDL embedded in [LedgerSchema.swift](Evermind/Storage/LedgerSchema.swift). Sixteen more cover the earlier flat prototype. Each test uses a disposable local store. No installation or network access is required.

[SwiftPM replays the 16 reference histories](EvermindTests/ReferenceParityTests.swift) against the original SQL, including 31 conversations. The [native scale test](EvermindTests/RecallScaleTests.swift) separately reopens 10,000 payments and checks 429 matching revisions and two currency subtotals. The app stores manual entries. Conversation-specific checks still need the 1C composer and reply controls. See [coverage and limitations](Docs/Acceptance.md#step-1b-checks).

## Project boundaries

- Use English for the interface and conversation in the first release. Preserve item names as entered. Device number formats and confirmed preferences work independently of language. No regional defaults are hard-coded.
- Confirm a suggested currency after the first priced purchase and use it for that entry and subsequent purchases. From Step 2, ask for preferred units separately when weight or volume first appears. Preserve explicit units.
- Use SwiftUI, a small Swift core and Apple's system SQLite. Evermind owns the memory, verification, calculations and retrieval code. The text release uses only Apple's optional on-device model for generative interpretation. No external packages, remote inference or app-managed model downloads.
- Start with a single personal ledger. Keep testing isolated from the previous Evermind app. Use synthetic data until protection, erasure and recovery have been verified.
- Treat receipts as another source for a payment. A scan must never double the amount already recorded. Defer general personal memory, bills, inventory and alerts.
