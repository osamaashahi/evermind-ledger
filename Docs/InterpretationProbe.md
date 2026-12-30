# English expense evaluation

**Research harness.** These commands opt into the earlier interpreter pipeline. The [current iPhone pilot](ConfirmedPilot.md) uses the bundled Evermind V13 model for editable suggestions and asks for explicit confirmation. Test that path with `bash Scripts/check-v13-runtime.sh`.

Use the same [144 synthetic messages](../EvermindTests/ExpenseCorpus.swift) to locate mistakes in language understanding, routing, verification and the saved ledger. The first six are the original probe. The corpus includes 63 fully priced purchase messages, six with missing prices, 19 questions, 53 other messages that must stay in review and three numbers without a target. The expected labels, literal amounts, minor units and question answers are test data. No model receives the labels, ledger or scoring rules.

[The first live Mac run](Acceptance.md#step-1c--first-live-mac-evaluation--30-december-2026) records the observed results. A passing probe indicates that the experiment ran. Check the false proposals, actual writes and missed entries before drawing conclusions.

## Run on a Mac

Use an Apple silicon Mac with macOS 26 or later, Xcode 26 or later selected and Apple Intelligence ready. From the root of the updated checkout run

```bash
bash Scripts/evaluate.sh
```

Allow several minutes for hundreds of on-device requests. The script runs each test in a separate Swift test process, prints summaries and writes one ignored `Evermind-evaluation-*.txt` in the repository root. It includes OS and toolchain versions, a revision when available, synthetic case IDs, model responses and observed ledger outcomes. It uses disposable databases. It does not read the app's ledger. Review the file before sharing it. The v2 exporter writes results directly to the file so console diagnostics cannot split a case. It checks the number of distinct case IDs in each section. A skipped, incomplete or failed run stops the script and preserves earlier results.

Use `bash Scripts/evaluate.sh --controls` to run only the two model-free ledger checks on macOS or Linux. Ordinary `swift test` runs both controls, scoring and order checks. It skips live generation by default.

## What each report measures

| Report | Cases | Interpretation |
| --- | ---: | --- |
| coffee | 37 questions | First call and six repetitions of each preceding-message condition using the original probe. |
| offline | 144 | The interpreter throws unavailable. Measures how far deterministic entry and queries go. |
| supplied | 144 | When invoked, a test interpreter supplies the labelled purchases through the real source binder. For other inputs it returns a fabricated coffee purchase. Measures the limits of routing and verification even with correct purchase extraction. |
| raw | 144 | The [test-only Apple prompt](../EvermindTests/SystemExpenseInterpreter.swift), schema and greedy sampling before source binding. Every message goes to the model, including ones the app normally handles directly. |
| live | 144 | The app's Send action, routing, real system interpreter when selected, verification, SQLite writes and spending reads. |
| single | 126 | The original four-intent prompt and default sampling. Its schema cannot represent multiple items or a missing price, so 18 cases are excluded. |

The [raw runs](../EvermindTests/RawEvaluationTests.swift) and [ledger runs](../EvermindTests/LedgerEvaluationTests.swift) are independent. Match rows by ID. An answer in the raw report is not a trace of the generation in the live run. The experimental extractor has just two choices, purchase and review. A spending question should yield review there. The original probe can explicitly answer question, quote or clarify. Some review labels depend on currency or number format that the raw text alone does not reveal. Treat those as application policy checks when interpreting raw misses.

**Read the counts separately.** A raw false purchase is a proposal. A false post is an incorrect change to the ledger. A wrong item, wrong price, missing line, extra payment or incorrect answer fails the ledger test. A valid purchase left for review counts as a miss. Check fully priced messages and partial messages separately. A missing price should create one targeted card and no invented price. No single accuracy percentage represents all of these outcomes.

The ledger starts fresh for every case. It confirms a currency after the first entry and seeds Coffee 8, Tea 7 and Eggs 4 today plus Milk 6 yesterday. It compares the final session with a separate SQLite connection, preserves earlier records, checks saved payments and original sources, and verifies question dates, item selections, missing items and totals. The report shows amounts in minor units and marks cases that bypassed the model. Times cover generation or Send through the settled state, excluding fixture setup. The suite does not drive the iPhone UI. See [Acceptance](Acceptance.md) for connected histories, failure recovery and phone checks.

## Investigating the 45

In one six-message Mac run, the original probe proposed coffee for 45 in response to “How much did I spend on coffee?” immediately after “They quoted 45 for a repair.” It also treated two cartons for 30 as unambiguous. Four results matched. A separate passing adapter test checked only the milk and bread message.

[The original probe](../EvermindTests/InterpretationProbeTests.swift) creates a fresh language model session for each input. It sends the current text alone with fixed instructions. The question contains no amount. The response was unsupported by that input. One equal number does not establish that one session influenced another.

[The order experiment](../EvermindTests/CoffeeOrderTests.swift) asks the coffee question as the first model call in the test process. It then rotates six conditions across six rounds. They include the original coffee, tram and repair sequence, a neutral sentence with no digits, quotes for 45, 731 and 286, and a parking purchase for 45. Each call gets a fresh session with the unchanged original instructions, schema and sampling. The test process cannot reset the system model service.

- Compare `exactPriorAmount` for 731 and 286 with `emitted45` across all controls. Repeated tracking of changed values would justify further investigation of order effects. A recurring 45 on neutral trials would weigh against a simple copy of the preceding amount.
- Check the traces for other invented numbers and whether the model proposed a purchase. A stray numeric field on a question also counts as a numeric output. A failed predecessor or question excludes that trial from the valid denominator.
- For another independent first call, rerun `EVERMIND_RUN_EVALUATION=1 swift test --filter CoffeeOrderTests.testCoffeeOrderLive` in a new process. Keep the runs separate.

[The connected regression](../EvermindTests/ConversationStoreTests.swift) seeds Coffee 8, sends the repair quote, then asks the question. The source must still be Coffee 8, the quote must remain unfinished and no 45 payment may be posted. The verifier also rejects the invented coffee proposal if supplied directly. The ambiguous carton proposal must stay in review.

## Run on an iPhone

Select the Evermind scheme and a supported physical iPhone running iOS 26 or later. Enable Apple Intelligence. Under **Edit Scheme → Test → Arguments** set `EVERMIND_RUN_EVALUATION` to `1` locally. If Test inherits Run arguments, use **Run**. Start with `CoffeeOrderTests.testCoffeeOrderLive` alone. Run `LedgerEvaluationTests` and `RawEvaluationTests` next. Inspect the named text attachments under each test in the report navigator. Remove the environment variable afterward. Record iPhone results separately from Mac results. The Simulator runs the controls only.

The earlier quick checks remain available with `EVERMIND_RUN_INTERPRETATION_PROBE=1 swift test --filter InterpretationProbeTests` and `EVERMIND_RUN_INTERPRETATION_PROBE=1 swift test --filter testSystemInterpreterWhenOptedIn`. Neither quick check writes to a ledger.

## Comparing a specialized extractor

Treat this corpus as a regression set. Keep it out of training, prompt examples and threshold selection. For a model decision, collect an independent set of unfamiliar messages and connected histories, separating writers and paraphrase families across training, tuning and final evaluation. Use synthetic or explicitly authorized, de-identified examples. Include uncertain statements and changes of mind as well as purchases.

Compare candidates with the same verifier and storage path. Count incorrect automatic writes first, then exact captures, useful clarifications, refusals and on-device latency. Inspect misses before changing models. A phrase rejected before inference or rejected even with the correct supplied items calls for work on routing or evidence checks. The 144 examples cannot establish a production error rate. A zero-error run on these examples still needs independent testing.
