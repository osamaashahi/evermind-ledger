# English interpretation trial · Step 1A

[InterpretationProbeTests](../EvermindTests/InterpretationProbeTests.swift) uses six synthetic English phrases. They cover clear purchases, a quote, a question, an ambiguous quantity and a purchase beside a quoted price. The experiment never opens the ledger or writes a payment.

## What runs automatically

The control sends each free-form phrase to manual review and checks the original text survives unchanged. Run it with `swift test --filter InterpretationProbeTests.testWithoutModel` or as part of Product → Test. It measures the fallback only. It makes no claim about automatic interpretation accuracy.

## Optional model checks

Use a device with Apple Intelligence enabled and the on-device model available. The live test skips unsupported systems and simulators. A run on a Mac can reveal integration issues. Record the iPhone results separately for accuracy, latency and availability.

- **Mac.** With macOS 26 or later, Apple silicon and Xcode 26 or later selected, run `EVERMIND_RUN_INTERPRETATION_PROBE=1 swift test --filter InterpretationProbeTests` from the repository root. Read the two aggregate reports in the test output.
- **iPhone.** Connect a supported physical iPhone running iOS 26 or later. In Xcode select the Evermind scheme and that device. Under **Edit Scheme → Test → Arguments** set `EVERMIND_RUN_INTERPRETATION_PROBE` to `1` locally. If Test inherits Run arguments, use **Run**. Run both tests, open their activity attachments and remove the variable afterward. Keep personal scheme changes out of commits.

## How to read the report

Record platform, OS, availability and counts. The model receives each phrase in a fresh session without scoring data. Exact matches require the right intent and, for purchases, the right item and total. Generation errors count as failures and return the phrase for review. A false purchase proposal requires investigation.

A passing live test means the experiment completed. These familiar phrases cannot establish general accuracy, validate the future composer or replace the [release checks](Acceptance.md).
