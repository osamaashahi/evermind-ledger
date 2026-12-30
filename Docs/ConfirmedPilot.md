# When to build and when to automate

**The confirmation-first iPhone build is ready for fictional expenses.** V14 is paused. The [current QA build](../README.md) uses a small local English grammar. Research models, the Apple interpreter and data collection are outside the app’s expense flow.

## What a confirmation means

- For a sentence, **Review expenses** records the original message, its date and its number format. The draft has no effect on spending. Relaunch rebuilds it from that message. Unsaved edits in an open editor do not survive closing it.
- **Save** checks the displayed items, source spans, amounts and currency again and records the priced lines in one transaction. Each item has an independent source, edit and undo history. A missing price stays open on the original day. If the ledger has no currency, **Choose currency** starts the first-choice step. **Later** leaves those prices pending. Dismiss the draft before that step, or discard pending entries afterwards.
- For clear shorthand such as `Coffee 4`, the labeled composer button itself is the confirmation. The keyboard’s Done key only ends editing. A question reads confirmed entries and shows gaps. An isolated number requires an explicit target.
- The first version supports simple completed purchases with a price per item. Multiword item names work. Split payments, shared totals, other payers, quantities, inferred past dates, receipts and open-ended language need manual handling or later product work. Check the date and currency before saving.

## What the replay measures

Run `swift test --filter testConfirmationFirstConversation`. The [144-message fixture](../EvermindTests/ExpenseCorpus.swift) uses isolated ledgers with known purchases. The [test](../EvermindTests/LedgerEvaluationTests.swift) simulates tapping each offered confirmation, including any mistaken ones, without consulting expected results. It checks new revisions, prices, cards, sources and spending answers.

| Synthetic cases | Outcome in the first pilot |
| --- | --- |
| 69 purchase messages, including 6 with a missing price | 60 exact after confirmation, including 33 review cards and 27 shorthand actions. Nine needed manual entry. |
| 19 spending questions | 13 exact answers, six unsupported questions held for review. |
| 53 other messages | All held for review. |
| 3 standalone numbers | All required an explicit target. |

There were zero incorrect writes in that replay. Exact purchase coverage was **60/69 (87.0%)**. The fixture is familiar and these actions assume approval. Real-world accuracy, user correction rates, latency and automatic recording safety remain unknown. The nine misses include comparisons, tips, extra context and less explicit phrasing.

A second regression check, `testNoExpenseDraftOnPreviouslyLabeledNonPurchases`, inspects non-purchase labels in two existing intent fixtures with 1,335 rows combined. It catches suggestions on ambiguous shorthand and other non-purchases. We used those fixtures to refine the checks. They have no exact item or price labels and cannot establish extraction accuracy. The [old model experiments](InterpretationProbe.md) use a separate session configuration.

## Next model step

Keep the iOS 17 deployment target. Apple Intelligence and iOS 27 are unnecessary for the app. The Apple adapter lives in the test target for historical comparisons. Next, evaluate the frozen Evermind V13 model as a source of editable suggestions. First reproduce its decisions, item and amount spans in an offline runtime, then measure size, memory, startup cost and latency on an iPhone. Preserve the existing confirmation and manual paths. V13 has a single-price contract. A longer multi-item message must never be reduced to one suggested purchase by dropping other lines. No V14 training is planned during this pilot.

## Release decisions

| Stage | Evidence needed | What the app may do |
| --- | --- | --- |
| Development now | Synthetic messages, model off or local tests | Suggest a draft. Require an explicit save for a model suggestion. Keep manual entry available. |
| Private beta with real data | Verify on iPhone that cancel never writes, save happens once, undo survives relaunch, arithmetic and currency checks pass, and export, permanent deletion and recovery work. Check file protection, logs, accessibility and migration on the oldest supported device. | Test confirmed purchases with a small opt-in group. Begin with feedback sharing off. Stop the pilot if a suggestion changes a balance before confirmation or a private value leaves unexpectedly. |
| Wider confirmation-first release | Measure completion, median time to a correct entry, edits, late corrections and abandonment against manual entry on comparable tasks. Include missed purchases and model-unavailable devices. Require a meaningful time benefit without increased ledger errors. | Offer an editable suggestion where it helps. Keep manual entry and undo. |
| Limited automatic recording | Compare in shadow mode on fresh, independently checked conversations. Seek 98–99% across exact precision, recall, F1 and accuracy, with separate proof for high-risk cases. Validate each supported language and number format. | Only consider enabling the proven subset, with a clear preference, immediate feedback, undo and a way to revert to confirmation. Default to review elsewhere. |

A user tapping **Save** on a clearly labeled draft is one confirmation. Avoid asking again for the same choice. For “Sam paid 60 for dinner”, do not prefill a personal payment. For uncertain amounts, ask one focused question and preserve the draft. Corrections and cancellations should be as easy as confirming.

## Learn privately first

1. **On the phone.** Keep the source message and confirmed ledger in protected local storage. Compare the suggestion to the corrected record locally, including late edits and undo. Save a personal naming preference only after explicit confirmation. Corrections apply prospectively. Never rewrite older expenses after an update. Users can delete preferences and reset learning.
2. **Optional quality summaries.** If later approved, ask separately for diagnostics. Default off. Count opportunities, suggestions, unchanged confirmations, edits by field, holds followed by manual entry, cancellations and reversals locally. Send only bounded, coarse batches with a model version and no per-event timeline. Never include text, hashes of text, item or merchant names, payers, exact amounts, receipt images, identifiers or location. Suppress small cohorts, limit contribution size and review infrastructure logs, including IP addresses. Assess re-identification risk before describing anything as anonymous. If those protections are unavailable, keep all counts local.
3. **Separate voluntary examples.** Aggregate counts can identify a problem but cannot teach a language model the correct spans. If users want to help, offer a separate action after a correction. Let them rewrite it as a fictional example with substituted details, inspect the exact text and intended answer, and explicitly share that one pair. Show what will be retained, who can access it, when it will expire and how withdrawal works. Never infer permission from beta enrollment or a correction. Treat even rewritten messages as potentially sensitive.
4. **Before any upload.** Define retention and deletion including derived datasets and trained artifacts, minimize transport logs, secure storage and access, review privacy disclosures and applicable obligations, and test opt-out, cancellation, deletion and network failure. Avoid a promise of anonymity or model unlearning without supporting controls. Ledger functionality must work with no consent and no network. V1 stays local unless the product's privacy scope is explicitly revised.

## Decide what to train next

An unchanged suggestion is weak evidence. Abandonment can mean either a bad suggestion or an interruption. A sample of corrections misses confident mistakes and users who give up. Use diagnostics to select problems, then gather separately consented examples and commission independent review of successes, holds and failures. Keep each contributor's examples in one partition. Quarantine untrusted submissions, isolate later time periods and keep a fresh evaluation set out of training and selection. A blind reviewer should see the message and label policy before seeing a model answer. Resolve disagreements separately.

Track two denominators. **Exact recall** counts every eligible expense, including holds and manual fallbacks. **Automatic precision** counts every proposed automatic write including wrong items, amounts, currencies, dates, payers and duplicates. Show coverage and wrong writes per 1,000 attempts. Never count a hold as a successful expense. The offline single-price score covers fewer fields than a production write.

For any automatic path, propose a stricter safety gate. Require the lower one-sided 95% confidence bound on its precision to exceed 99%, plus a separate review of severe errors. Under independent trials with zero mistakes, 299 proposed writes are just enough for this bound (0.05 raised to 1/299 is about 99.003%). To bound the severe-error rate below 0.1% at that confidence with zero incidents takes 2,995 independent opportunities. Repeated messages from one person are correlated. Use participant-level uncertainty estimates and targeted tests for wrong payers, signs, refunds, currency conflicts, mistaken totals and duplicates. A severe incident should stop expansion pending investigation.

Resume a model iteration when a specific failure recurs in independently reviewed conversations, enough relevant examples exist to train and evaluate separately, and there is a frozen comparison against the deployed version. Until then, prioritize the product.
