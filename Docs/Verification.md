# Sumrise verification report

**Use fictional expenses for now.** The portable tests exercise Swift business logic, real SQLite databases and the local suggestion model. Check the GitHub Actions run for the exact revision being tested. Physical device checks remain open. A passing regression suite can still reproduce a known wrong interpretation.

## Feature coverage

| Feature | Verified in the workspace | Remaining iPhone check |
| --- | --- | --- |
| Daybook and dates | Fixed a past day opening under Today. A past date now opens a fixed range. Tested leap day, calendar boundaries and separated currency totals. | Start on yesterday, open its total, switch to Today and verify the date after midnight. |
| Manual and typed purchases | Exercised first-currency recovery, draft review, open prices, item corrections, decimal precision, edits and Undo. | Test the keyboard, sheet dismissal, focus order and retry after interruption. |
| Price book | The latest purchase now follows the original capture time even when an older price arrives later. Tested conversions, compatible units, trends and comparison amounts. | Verify the comparison does not add spending until confirmed. |
| Standalone questions and older records | Checked independent question scopes, read-only lookup, direct entry retries, older records and saved sources through edits. | Verify Pending opens a manual draft from another day, Ask, VoiceOver and large text. |
| Backup and restore | Checked a second SQLite store, current and historical purchases, currency repair, pending items, stale requests, invalid files, rollback and refusing populated destinations. | Test Files, key selection, cancellation, low disk space, backgrounding and import on another phone. |
| CSV | Verified exact decimal amounts, Unicode, embedded quotes, commas and formula-like labels. Only posted purchases are exported. | Inspect a saved file in Numbers. Keep exported files private. |
| Erasure | Checked one line of a shared message, remaining sibling entries, unrelated answers, a second purchase of the same name, a repaired price and a whole-journal reset. Checked synthetic text removal from the database and sidecars. | Check the confirmation dialogs, cancel path, restart and a fresh backup after erasure. Older external files stay with the owner. |
| V13 suggestions | Verified the packaged weights and JavaScriptCore bridge. The 144-message simulation produced zero false posts. The separate 972 non-purchase cases produced no model drafts. | Measure start time, peak memory, timeouts and lock recovery on supported hardware. |
| Questions | The parser got 650 of 743 opening requests exactly right. It answered 26 incorrectly and missed 58. Research question models remain offline. | Inspect the displayed item, period and source rows. Use manual filters for ambiguous questions. |

## Reproduce the checks

Run from the full development checkout using Swift 6, Python 3.12, Node 22 or newer and the SQLite and zlib development headers. The bridge needs macOS or JavaScriptCoreGTK 4.1 on Linux.

```sh
swift build -c release
bash Scripts/check-conversation.sh --full
bash Scripts/check-v13-runtime.sh
bash Scripts/query-improvement.sh validate
```

The full suite includes five opt-in live system-model tests that skip on Linux. They are separate from the V13 runtime tests. The Linux SwiftUI step checks syntax. The release build covers the portable core.

An isolated Linux test harness used Apple Swift Crypto 3.8.1 for the AES-GCM calls. It restored 10,000 fictional payments across two currencies, compared the entire snapshot, removed one purchase, then erased the journal. A single pass over source rows reduced this test from about 180 seconds to 29 seconds in the same workspace. These are development timings. The native target uses system CryptoKit and has no new package dependency. The repository includes the large SQLite round trip in `RecallScaleTests` and Apple-platform encryption tests in `JournalArchiveTests`.

For native verification, open **Evermind.xcodeproj** in Xcode 26 or later. Select the **Evermind** scheme and run **Product → Test** on a simulator. The UI suite includes a synthetic journal-data walkthrough. On a separate iPhone running iOS 17 or later follow [Daybook](Daybook.md) and [Journal data](JournalData.md). A physical device is required to verify locked-file protection.

## Scope and follow-up

This pass covers the current spending journal. The [roadmap](Plan.md) still includes basket allocation, merchant and category tracking, confirmed aliases, receipt scanning and shared payments. The [model handoff](ModelHandoff.md) lists the training dependencies and pending experiments. The current build uses an English parser and retains the QA bundle identifier. Unsent input is temporary.
