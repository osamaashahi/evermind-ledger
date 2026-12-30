# When to build and when to automate

**The confirmation-first iPhone build is ready for fictional expenses.** V14 is paused. The [current QA build](../README.md) uses Swift for English shorthand, questions and simple expenses. The bundled Evermind V13 model can suggest one additional kind of draft, a single purchase with one explicit price. Apple Intelligence and data collection remain outside the expense flow.

## What a confirmation means

- For a sentence, **Review expenses** records the original message, its date and its number format. The draft has no effect on spending. Relaunch rebuilds it from that message and any verified model offsets. Unsaved edits in an open editor do not survive closing it.
- **Save** checks the displayed items, source spans, amounts and currency again and records the priced lines in one transaction. Each item has an independent source, edit and undo history. A missing price stays open on the original day. If the ledger has no currency, **Choose currency** starts the first-choice step. **Later** leaves those prices pending. Dismiss the draft before that step, or discard pending entries afterwards.
- For clear shorthand such as `Coffee 4`, the labeled composer button itself is the confirmation. The keyboard’s Done key only ends editing. A question reads confirmed entries and shows gaps. An isolated number requires an explicit target.
- The first version supports simple completed purchases with a price per item. Multiword item names work. Split payments, shared totals, other payers, quantities, inferred past dates, receipts and open-ended language need manual handling or later product work. Check the date and currency before saving.

## Finding an edited expense

Save “Yogurt for 150”, ask about today, then edit it to 180. The earlier answer and its read-only source still show 150. **View current spending** opens the updated total separately. The original message stays visible. The reply crosses out 150 diagonally and shows **180** beside it. Tap the reply for the full history. In a separate run, change 150 during review. The original message explains what you typed and 180 is the only saved version.

Start a **New chat** and ask “How much did I spend today?” The same yogurt contributes 180 once. Use the top-left menu to search for the original message and return to it. When a price is missing, send the number in the chat that contains the open item.

## How V13 fits into chat

Try “Just spent 4.75 on a latte.” with a decimal point and two-decimal currency. **Suggested by Evermind** should show latte and 4.75. Editing, dismissal and first-currency confirmation work like other drafts. Only the original message goes to the model. It receives no ledger handle, prior conversation, currency preference or network API. **Enter manually** and **Dismiss** remain available during the check.

1. Keep the existing Swift parser first. Shorthand, known questions, standalone prices and existing drafts never need V13. Multiple prices, unsupported clauses, ambiguous units and malformed amounts stay out of single-price inference. For “Paid 200 for milk and bought bread too.” the Swift draft keeps both items, including the missing price.
2. The [runtime](../Evermind/Core/V13Runtime.swift) loads the model on first use in a serial actor. Bundled JavaScript runs in the system JavaScriptCore context. User messages are function arguments. The script and compressed weights ship with the app. No browser, installed Node runtime, downloaded code, hosted service or third-party package is required on iPhone.
3. [Swift verification](../Evermind/Core/V13Suggestion.swift) requires agreement between the purchase intent, event and readiness decisions. Both predicted spans must select whole source text. The price must match the complete numeric token in the captured number format. The relationship between item and price must support a payment. A quantity or product number can look like a price, and a shop name can look like an item.
4. Only the review can change when inference finishes. A timeout, missing model or failed check leaves the message for manual entry. Late responses cannot overwrite an edit or dismissal. A completed suggestion survives restart. An interrupted attempt reopens in manual review. See the [v4 storage contract](Storage.md#native-v4-suggested-expenses).

## What the replay measures

Run `bash Scripts/check-v13-runtime.sh` on macOS or on Linux with the system JavaScriptCoreGTK 4.1 development headers and pkg-config. The Linux harness disables JIT. The [144-message fixture](../EvermindTests/ExpenseCorpus.swift) uses isolated ledgers with known purchases. The [replay](../EvermindTests/LedgerEvaluationTests.swift) taps every offered confirmation, even a mistaken one, without consulting the expected result. It checks revisions, prices, cards, sources and spending answers.

| Synthetic cases | Swift parser alone | Parser with V13 |
| --- | --- | --- |
| 69 purchases including six with missing prices | 60 exact (87.0%), nine manual | 64 exact (92.8%), five manual |
| Drafts offered for review | 33 | 37 |
| 19 questions | 16 exact answers, three clarifications | 16 exact answers, three clarifications |
| 53 other messages | 53 held | 53 held |
| Three standalone numbers | Three required a target | Three required a target |
| Incorrect writes or wrong answers | 0 | 0 |

The [separate retrieval evaluation](ConversationalRetrieval.md) covers multi-turn questions. The 19 questions above are a small regression check. On the independent 120-turn set, the app still gave 14 incorrect answers. Keep checking the scope and source purchases.

The four additional exact entries were sandwich, latte, train ticket and diapers. Five purchases still needed manual input, including comparisons, tip context and an indirect taxi price. The separate non-purchase replay uses 972 non-purchases from 1,335 intent examples. Of these, 30 reached V13 and none produced an expense draft after tightening the bid and offer checks. The first run incorrectly suggested a quoted fence bid.

We used these fixtures and reviewed mistakes from the broader reference export to refine the safeguards. This favors manual review when a purchase is unclear. These are regression checks on familiar examples. They cannot establish 98–99% accuracy on new conversations or justify automatic writes. Measure corrections, missed entries and completion time on independent examples before changing that decision.

## Reproduce the frozen model

Use Python 3.12, Node.js 22 or newer and a C++17 compiler. The first two commands verify bundled assets and a small sample. The last two reproduce and compare the full evaluation.

```sh
python3 -BS Scripts/export-v13.py --check
python3 -BS Scripts/check-v13.py
python3 -BS Intelligence/v13_evaluate.py --check --export .build/results-v13
python3 -BS Scripts/check-v13.py --reference --cases .build/results-v13/cases.csv
```

The packaged predictor matched all 9,705 reference decisions and 2,108 ready item and price span pairs under Node. Maximum absolute readiness score difference was 1.50 × 10⁻⁹. This comparison includes the original model’s mistakes. Both the native and fallback Base64 decoders also matched the 146 sampled messages in a separate JavaScriptCore check.

The bundle contains 35,736,635 bytes of compressed weights and 65,175 bytes of script. A Linux Swift and JavaScriptCore run showed the first draft in about 3.2 seconds. A separate JIT-disabled benchmark with pre-inflated weights measured approximately 257 MiB peak process memory and 135 ms median warm inference with native decoding. Its older decoder took about 8.6 seconds to initialize. These are cloud observations. Measure cold start, repeated use, memory pressure, lock and release on an iPhone, particularly an older iOS 17 device. The app requests model unloading on device lock and memory warnings.

## Release decisions

| Stage | Evidence needed | What the app may do |
| --- | --- | --- |
| Development now | Fictional expenses, parser control and local V13 tests | Suggest a draft. Require an explicit save for a model suggestion. Keep manual entry available. |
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
