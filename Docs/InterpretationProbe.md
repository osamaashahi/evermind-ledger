# English interpretation trial · Step 1A

**Status · Unrun.** [InterpretationProbeTests](../EvermindTests/InterpretationProbeTests.swift) is an optional experiment in the test target. It has no access to a ledger. It uses six fixed synthetic phrases, covering clear purchases, a quote, a question, an ambiguous quantity and a purchase beside a quoted price.

## Run in Xcode

1. Use Xcode 26 or later and a physical iPhone with iOS 26 or later and the Apple on-device model available. Select the Evermind scheme.
2. Edit the scheme locally. Under **Test → Arguments**, set the environment variable `EVERMIND_RUN_INTERPRETATION_PROBE` to `1`. If Test inherits Run arguments, add the variable under **Run** instead.
3. Run both methods in **InterpretationProbeTests**. Open each activity in the test report and inspect the retained attachment. Record the device, OS and counts with the run. Remove the variable when finished. Keep local scheme changes out of commits.

The control sends every free-form message to manual review with its original wording intact. It measures the fallback only. The live run starts a new Apple session for each phrase. It scores the predicted intent and, for purchases, the exact item and total. Generation failures count as errors and route to review. The live test skips on simulators or when the model is unavailable.

A passing run only means the experiment completed. Review the counts separately. A false purchase proposal is a safety concern. Neither trial posts an expense. These familiar phrases cannot establish general accuracy, validate the future composer or replace the [release checks](Acceptance.md).
