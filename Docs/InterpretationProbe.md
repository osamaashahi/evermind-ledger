# English interpretation trials · Steps 1A and 1C

[InterpretationProbeTests](../EvermindTests/InterpretationProbeTests.swift) uses six synthetic English phrases. They cover clear purchases, a quote, a question, an ambiguous quantity and a purchase beside a quoted price. The experiment never opens the ledger or writes a payment.

[ExpenseInterpreterTests](../EvermindTests/ExpenseInterpreterTests.swift) also exercises the [app adapter](../Evermind/Core/ExpenseInterpreter.swift). Its optional live test expects “Paid 200 for milk and bought bread too.” to yield two exact items with a price only for milk. The verifier checks source ranges and the complete purchase grammar independently. This test has no ledger access. In the app, eligible verified purchases can save automatically.

## What runs automatically

The control sends each free-form phrase to manual review and checks the original text survives unchanged. Run it with `swift test --filter InterpretationProbeTests.testWithoutModel` or as part of Product → Test. It measures the fallback only. It makes no claim about automatic interpretation accuracy.

[InterpretationSessionTests](../EvermindTests/InterpretationSessionTests.swift) hold and release an in-house test interpreter to exercise late completions, cancellation, refusal and timeout. [ConversationStoreTests](../EvermindTests/ConversationStoreTests.swift) also replay the natural purchase and questions with supplied proposals. Record these as integration checks. Only a live run measures what Apple actually proposed.

## Optional model checks

Use a device with Apple Intelligence enabled and the on-device model available. The live test skips unsupported systems and simulators. A run on a Mac can reveal integration issues. Record the iPhone results separately for accuracy, latency and availability.

- **Mac.** With macOS 26 or later, Apple silicon and Xcode 26 or later selected, run `EVERMIND_RUN_INTERPRETATION_PROBE=1 swift test --filter InterpretationProbeTests` from the repository root. Read the two aggregate reports in the test output. Repeat with the filter `ExpenseInterpreterTests.testSystemInterpreterWhenOptedIn` to check the shipping adapter.
- **iPhone.** Connect a supported physical iPhone running iOS 26 or later. In Xcode select the Evermind scheme and that device. Under **Edit Scheme → Test → Arguments** set `EVERMIND_RUN_INTERPRETATION_PROBE` to `1` locally. If Test inherits Run arguments, use **Run**. Run the probe tests and the shipping adapter test, open their activity attachments and remove the variable afterward. Keep personal scheme changes out of commits.

## How to read the report

Record platform, OS, availability and counts. The model receives each phrase in a fresh session without scoring data. Exact matches require the right intent and, for purchases, the right item and total. Generation errors count as failures and return the phrase for review. Check the live report’s MATCH and MISMATCH rows for the expected and observed answers. Keep runs separate. A retry cannot establish which phrases failed on an earlier run.

The probe asks the model to classify every phrase. In the app, the parser routes the repair quote to review and the coffee question to a read. The verifier rejects an automatic purchase for the ambiguous carton price. Run `swift test --filter testProbeQuoteQuestionAndAmbiguousQuantityCannotAutoPost` to exercise those three cases against a disposable ledger, including a deliberately incorrect purchase proposal.

A passing live test means the experiment completed. These familiar phrases cannot establish general accuracy, validate every composer input or replace the [release checks](Acceptance.md).
