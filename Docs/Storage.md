# Expense storage contract · V5.2

The [current SQL](../Memory/001_expenses.sql) and [16 synthetic tests](../Tests/test_memory.py) exercise a flat prototype. It stores messages, independent proposals and immutable decisions. Only an effective `save` contributes to spending. The [native v1 design](#native-v1-payments-and-lines) starts with payment headers and child lines in a separate database. Step 1A implements the [iPhone schema](../Evermind/Storage/LedgerSchema.swift), [Swift actor](../Evermind/Storage/LedgerStore.swift) and [upgrade tests](../EvermindTests/StorageTests.swift). Step 1B adds [native spending reads](../Evermind/Storage/SpendingReader.swift) and an upgrade to v2. Step 1C adds [conversation storage](../Evermind/Storage/ConversationStore.swift) in v3. The sections before native v1 describe the reference suite and the behavior to carry forward. The native app never opens it.

## Native Daybook quantities

The journal reads active purchases, missing-price cards and waiting drafts from the existing native store. Only active purchases count toward spending. A manual entry with no price saves the input and one open card together in a transaction. Supplying the price keeps the original day and quantity. The display time comes from the original receipt.

A measured line uses the reserved `quantity_decimal` and `unit` columns. Optional quantities travel with draft, evidence and purchase records. Previous records without a quantity remain unmeasured. A correction writes a complete new revision and leaves the earlier revision available to saved answers.

The line amount is the full payment in integer minor units. Per-unit prices are calculated from the amount and quantity for comparison. Volume, weight, counts and packs stay separate. Comparable purchases share an item identity, currency code, scale and unit type. Price quotes can be dismissed without writing a purchase.

## Prototype today · From capture to decision

1. **Capture.** Commit [receive.sql](../Memory/receive.sql) before interpretation. Bind the send ID, thread, exact body, receipt time in milliseconds, time zone, locale and optional reply target. Retrying the same ID preserves the original clock and settings. Changing the body, thread or target under that ID fails. A deliberate repeat gets a new ID.
2. **Interpret.** Work outside the write transaction. A message without a `processed` row remains recoverable. Resolve relative dates against its original clock and time zone, even after travel or midnight.
3. **Recheck and stage.** Begin a serialized write transaction. If the message is already processed, load its existing outcome. Otherwise use [stage.sql](../Memory/stage.sql) once per independent part. Supply a stable proposal ID, zero-based part number and reason. Leave uncertain item or day hints null. A direct reply resolves an existing proposal and cannot create new ones.
4. **Decide.** Use [decide.sql](../Memory/decide.sql) for verified parts. A clear expense can cite the original message. Leave uncertain parts open. A later answer must cite a fresh message bound to that exact proposal in the same thread. Each proposal accepts one decision.
5. **Finish.** Run [finish.sql](../Memory/finish.sql) last, even for a question with zero expenses. Deferred foreign keys require the source and evidence to be processed by commit. Roll back the entire transaction on any statement or commit error. Acknowledge success only after commit. Finish a question before querying so it cannot flag itself as unfinished.

For “Paid 200 for milk and bought bread too,” save 20,000 minor units for milk given a confirmed currency with two fractional digits. Leave bread open. A reply of “100” bound to the bread proposal makes the total 300 in that currency. The bread citation includes both messages.

## Corrections, cancellation and late replies

Use a fresh message and the exact reviewed revision for a correction or undo. A correction appends a complete replacement. A `void` removes that purchase from current totals. A `discard` closes an open proposal and leaves any targeted purchase unchanged. The schema checks the target at staging and allows only one successor. Never retarget a stale edit automatically.

**Remaining gap.** Rejecting a late or wrong-thread answer rolls back the decision. Its separately committed message can remain unprocessed forever. A competing edit can also leave a stale proposal open. The Swift writer should recheck the target, finish permanently inapplicable replies with no spending change, and offer dismissal or fresh review for obsolete proposals. Leave transient failures retryable. Persist a rejection reason if the UI must explain it after restart. The prototype has no such outcome field or structured card choices.

## Grounding and query scope

The caller verifies purchase intent, item identity, payment date, amount and currency. A number in a quote or plan does not establish payment. Keep source operands separate from derived values. Ask whether “two for 300” means 300 total or 300 each when ambiguous. Use checked integer minor units and validate supported currency codes and scales. SQL checks positive integers and uppercase code shape. Quantity, unit price, basket reconciliation, aliases and exact text spans need additional storage.

Use a typed request for [spending.sql](../Memory/spending.sql). Bind all parameters explicitly.

| Parameter | Caller contract |
| --- | --- |
| `:items` | Encode verified canonical keys as a JSON array. Reserve `[]` for explicit all-item requests. Preserve unresolved names separately and disclose them. An empty resolution must never broaden a named query to all spending. |
| `:start_day`, `:end_day` | Validate Gregorian `YYYY-MM-DD` purchase days. Include the start and exclude the end. Null leaves that bound open. |
| `:through` | Bind null for live reads. For confirmed history, use a previously observed integer decision sequence from this store. Reject fabricated or foreign cutoffs. |

One statement returns unordered rows across all threads. Resolve successors at the cutoff before applying item or day filters. A moved purchase must disappear from its old month. The sequence orders decisions even when timestamps tie.

| Row | Meaning |
| --- | --- |
| `snapshot` | Decision cutoff. Historical reads omit unfinished work. The cutoff alone cannot recreate an earlier review queue. |
| `purchase`, `subtotal` | Each matching revision and the exact sum per currency come from the same set. Consume the entire result before display. Overflow invalidates the whole answer. |
| `missing` | A requested key has no confirmed match. Report the gap even if another key has a subtotal. The same key may also have a pending proposal. |
| `pending` | A proposal could affect the scope, including either side of an edit. Look up the card by message ID and part. |
| `unprocessed` | A message has unknown relevance. Report separately from known pending expenses. |

Before calling a live total complete, check three things. Every requested name must be accounted for, every named item must have a matching purchase, and no relevant pending or unprocessed work may be outstanding. For an explicit all-items query, only the last check applies. A successful empty read can report “No recorded purchases”. A failed or incomplete read cannot.

While showing an answer, use the revision IDs from the same read for its citations. [history.sql](../Memory/history.sql) follows each selected revision back through its predecessors with the original message and decision evidence. A later edit must leave that citation reproducible.

### What a revision checkpoint can recover

The manual spending view refreshes its totals, sources and gaps from one consistent read. A chat answer preserves the original calculation, including its absolute date range. A person can open current spending for that range separately.

**Reproducible limit.** Saving an open carrot proposal after a confirmed onion payment changes the live gap count but leaves the maximum decision sequence at 1. A query through sequence 1 omits open proposals. Keep the decision chain for purchase audit. The native v6 app separately captures the evidence needed to reopen an answer.

## Native v1 payments and lines

**Step 1A scope.** Manual receipts use operation IDs. The first version stores one confirmed currency, active payments, pending drafts and immutable revisions. The v2 upgrade retains those payments and moves the default to its own table.

Step 1A creates the iPhone store directly in its first format. There is no app upgrade from the unshipped prototype. Carry its behavioral tests forward without importing prototype rows or running the prototype initializer on iPhone.

- **Payment.** Give a purchase a stable payment ID. Each immutable revision has its own ID, decision order, source links, predecessor where applicable, payment day, currency code, fractional scale and total in minor units. Keep voids and review decisions auditable.
- **Line.** Each saved revision owns its lines. Keep the logical line ID across ordinary corrections, with a unique pair of revision and line IDs. Store the raw item label, canonical key and amount on the line. Quantity, unit, quoted amount and price basis can be absent. Never infer a quantity of one from a missing value.
- **Commit.** Until Step 4 each saved payment revision must have exactly one line equal to its total. Validate and commit header, line, evidence and decision together. If any part fails, roll back that write. A previously captured input must remain recoverable. An edit replaces the whole revision. Older journals can contain voided payments.
- **Read.** Resolve the effective revision before applying item or day filters. Sum headers once for overall totals and matching lines once for item totals. “Milk 220, Tea 150” creates two independent payments. Route a shared basket to review until Step 4. Never add a header to its own lines.

### Native v2 spending reads

[SpendingQuery](../Evermind/Core/Spending.swift) distinguishes all items from an explicit list. The controls pass every requested label to SQLite. An unseen name stays in scope. A blank selection, invalid day or reversed range fails before any amounts appear. The UI includes the last day of a range and converts it to an exclusive upper bound using Gregorian calendar arithmetic. A selected day stays fixed while inspecting or editing its sources.

- **Matching.** Compare full normalized labels after case folding, Unicode canonical normalization and whitespace cleanup. Recognize the verified English pairs onion/onions, carrot/carrots and egg/eggs at read time. Keep the stored spelling. Preserve distinct labels such as milk and milk powder. No dictionary limits what can be entered.
- **Totals.** One read transaction pins a snapshot. Exclude superseded revisions before applying day and item filters. The matching purchases are both the visible contributions and the operands for checked integer addition by currency. Overflow fails the whole read. No exchange rate is applied.
- **Gaps.** Include pending drafts only where they could affect the selected items and dates. Account for both sides of a pending move and flag unfinished removals. Explain a pending-only match once. Report a missing name even when another requested name has a total. An empty successful result and an unavailable ledger have distinct states.
- **Evidence.** Follow each cited revision back to its first receipt. Validate identity, original amount, item and day and retain a first-price repair’s discarded input. A session change invalidates an outstanding read. After an edit the active filter reruns with the same dates and names. A changed purchase can leave the result entirely.
- **History.** A test or caller can pin confirmed revisions using a checkpoint containing a store token, revision sequence and operation ID. Check the tuple against this database. A checkpoint cannot recover the pending queue or serve as an archived answer. The manual screen always shows current results. The v3 conversation persists the original query separately.

### Native v3 conversation

[ChatInput](../Evermind/Core/Conversation.swift) retains the exact message, send ID, civil day, number format and currency at send. The database records the capture clock and time zone. A separate transaction then stages the explicitly approved shorthand list, saves a verified question scope, holds a standalone number or puts the sentence in review. A failed second line rolls back the first. Reopening shows a received message with Retry and Dismiss. Retry keeps the same send ID. This prevents a replacement typed after a failure from being recorded alongside an automatic replay. Interrupted interpretation returns to review.

| State | What the person can do |
| --- | --- |
| Received or processing | Retry or dismiss an interrupted capture. Legacy processing attempts return to review on reopen. |
| Review | Inspect the original, approve a proposed draft, edit its contents, manually record purchases or dismiss. Confirming a priced multiword name records its full lookup key. Intent checks still apply. |
| Number | Choose one specific open card or dismiss. The typed price retains its original format. A successful link consumes this number once. |
| Posted | Each ordered part has its own identity, literal item, optional UTF-8 evidence and either an open price card, a receipt or a dismissal. A receipt may still need first-currency confirmation. |
| Question | Preserve the requested names and absolute half-open date range. From v6 onward, save matching revisions, gaps and totals in the same transaction. A filter adjustment in live spending never rewrites the question or answer. |
| Linked or discarded | A later reply or interpretation completion cannot reopen the original target. |

A price reply must identify both its parent and part. Completing it writes the reply text, receipt and amount together. Before the first currency confirmation, a priced receipt stays pending. An explicit code different from a waiting first choice goes to review. Overriding a typed code in the picker requires a second explicit choice. Confirmation binds earlier open questions about prices to that currency. Later preference changes affect future purchases. The source sheet shows the original message and any later price reply.

For a sentence, [ExpenseProposal](../Evermind/Core/ExpenseProposal.swift) derives an editable preview from the captured text and number format. The default [session](../Evermind/Core/LedgerSession.swift) starts no interpreter. An untouched save re-derives the proposal inside the transaction, compares message identity, currency, day, format and each line, and checks the total. A duplicate, stale or dismissed proposal cannot post. Before currency selection, use the maximum number of fractional digits across prices for the preview. After selection, the bound currency sets the precision. Invalid precision and integer overflow fail without rounding.

A manual edit retains the original message and typed currency hint. Corrected prices have their own input values without invented byte ranges. An unpriced sibling can stay open once when it still matches the source. Unsaved editor changes are temporary. The captured message, verified V13 offsets, submitted prices and subsequent ledger history survive relaunch. A software update can change the suggestion derived from an open message. The person reviews the current suggestion before it becomes a transaction.

The research harness explicitly supplies an evaluation interpreter to the session. That configuration starts model work outside the write transaction. The default 15-second deadline runs independently. An interpreter can ignore cancellation, so the store checks the current attempt again before accepting the result. Every proposed line must agree with a supported purchase construction, full amount token and exact UTF-8 evidence. A refusal, timeout or failed check leaves the original available for manual review.

### Native v4 suggested expenses

The [v4 migration](../Evermind/Storage/LedgerSchema.swift) adds two nullable fields to existing chat rows. A review can carry one `suggestion_attempt` ID or one `v13_prediction`. The prediction contains the model decision, score and Unicode scalar offsets into the original input. It has no operation ID. We store no generated item text, conversation transcript from the model, or separate training records.

The [app session](../Evermind/Core/LedgerSession.swift) submits eligible text after capture and outside the database transaction. Only the matching review and attempt can accept the result. Reopening clears unfinished attempts without resending any text. Completed predictions are checked against the original message on every read. If the bound currency has changed, the new precision must also fit. Unsupported results, runtime errors and a 30-second timeout leave manual review available.

Approving a draft revalidates the displayed proposal in the write transaction. Editing, approving or dismissing clears the suggestion and invalidates any pending job. A late response cannot change the new state. Only explicit approval can create parts or pending receipts for a suggestion. First currency confirmation still controls when these count toward spending.

### Native v5 chats and revisions

The [v5 migration](../Evermind/Storage/LedgerSchema.swift) groups existing messages in the original chat without rewriting their input. The generated `chat_messages.chat_id` reads the optional `ChatInput.threadID` and falls back to the original chat ID. Chat names and the selected chat persist across launches. Unsent composer text stays in memory per chat and clears on lock or relaunch.

The [chat view of a snapshot](../Evermind/Core/Chats.swift) filters messages and open price targets by chat. The store also checks the chat of a standalone price against its target in the write transaction. The ledger, default currency and spending queries remain shared.

The [spending reader](../Evermind/Storage/SpendingReader.swift) groups earlier revisions by purchase ID. The [price comparison](../Evermind/Core/ExpenseEditHistory.swift) finds the last different amount even after a name or date correction. When someone changes a price before the first save, the chat can display an unambiguous typed price from the original text. That hint creates no payment or revision. Only the effective saved version contributes to spending.

### Native v6 saved answers

[LedgerSchema](../Evermind/Storage/LedgerSchema.swift) adds a nullable answer to each question. The original send first captures the message. [SpendingReader](../Evermind/Storage/SpendingReader.swift) excludes that message from unfinished expenses and writes the resolved question and answer together. A failed transaction leaves the input available for retry. SQLite rejects replacements, including attempts to backfill older questions with current figures.

A saved answer contains the ledger checkpoint, ordered revision IDs, integer totals per currency, pending receipt IDs, open price labels, unmatched items and the count of other unfinished entries. On read, the store fetches the exact immutable rows and verifies the totals against them. New matching rules, later prices, edits and undos cannot change those sources. A total that overflowed keeps its error. An older question without an answer offers a separate live lookup. Its original figures cannot be verified.

[Conversational retrieval](ConversationalRetrieval.md) uses the existing v6 fields. A query with no serialized operation remains a total. A comparison stores both scopes and two saved answers at one checkpoint. A clarification stores a non-executable marker and no monetary result. A new question may reuse the preceding scope in this chat, and an explicit plural reference can combine two compatible single-item scopes. Capture order limits those reads even when a message is retried. Reopening an old question never runs the language parser again.

The [regression tests](../EvermindTests/FrozenAnswerTests.swift) include two questions at revision zero with different gaps, repeated identical questions, cross-chat changes, migration rollback and interrupted writes. Explicit erasure removes dependent answers and preserves unrelated operands.

### Deleting an expense

The journal uses [one erasure transaction](../Evermind/Storage/JournalArchive.swift) for individual deletions and for undoing a new save. Before deleting, the store checks every payment revision, open price and pending draft against the displayed values. It also checks that an unfinished review still has its original input and has no posted items. If a selected entry has changed, the entire operation stops.

The store deletes the selected entries and their supporting records, including prior drafts, price replies, edits, review predictions and dependent saved answers. It removes the original text of a shared message while preserving its other items, their prices and quantities. If other drafts from that message still await a currency choice, their original ISO hint survives separately. Independent payments with the same name remain intact.

The version 7 schema accepts journals containing earlier voids and restorations. Deleting a restored purchase removes all of its revisions, including the intervening void receipts. Unrelated history stays intact. Version 6 backups have the same table layout and remain readable.

### Preferences and money

- **First price.** The ledger starts without a currency. Store the original text, number format and send ID before asking. Maintain one recoverable currency question per ledger. A suggestion has no authority to post spending. Confirm with one serialized operation that persists the selection and binds outstanding inputs to it. Resume each input by its original ID. A retry or crash must never count it twice.
- **Later entries.** Use the ledger’s confirmed currency for new transactions. Capture the effective code and scale for each priced entry, including edits and linked replies. An unpriced card created before setup takes the first confirmed choice. Never recalculate historical values using new settings. Restore preferences with the ledger.
- **Change the default.** Register the new code and scale and switch the preference in one transaction. Require an explicit confirmation and no unfinished receipt. A database trigger checks the default for a new payment and its predecessor’s currency for a correction or void. Scale is immutable per code.
- **Formatting.** Use Apple platform metadata for supported currency codes, fraction digits, decimal separators, grouping characters and group sizes. Keep numeric parsing independent of the English interface. Validate the whole token and convert to integer minor units exactly. Unsupported metadata, ambiguous separators, excess precision or overflow require review. Never assume two fractional digits or a fixed country format.

### Store identity and upgrade checks

The prototype already sets SQLite `user_version = 1` and leaves `application_id = 0`. Use a dedicated native file and a distinct, fixed nonzero application ID. Before changing an existing store, verify both values and the expected layout. Initialize only a newly created empty store. Set identity, schema and version together. Leave prototype, foreign, unsupported or damaged files untouched and report the issue.

Use one transaction per upgrade. The [production v1 → v2 migration](../Evermind/Storage/LedgerSchema.swift) preserves the code and scale referenced by existing payments, creates the default preference and assigns the ledger a stable identity. Validate the new schema, version and foreign keys before commit. A failure must leave the old file usable.

1. **Success.** Reopen a populated v1 file twice. Verify exact source and line IDs, prices, prior repairs, edits, voids, pending drafts and the original currency. Verify an empty store still needs a first choice.
2. **Failure.** Inject a failure after writing schema and version but before commit. Reopen at v1 and compare schema, rows and keys. Retry successfully. Repeat with the production v3 → v4, v4 → v5, v5 → v6 and v6 → v7 migrations and a test-only v7 → v8 change to ensure the upgrade runner remains reusable.

### Step 2 · Quantities and clarification

Store a confirmed display unit per measurement kind, initially weight and volume. Keep the exact quantity, original unit and source text on each line. A preference may prefill a clearly labelled field. It cannot supply missing evidence. Explicit units override it for that entry. Resolve compatible units using platform metadata and keep conversions separate from the original amount. Do not convert counts to weights or volumes. Preferences and paid totals are independent.

Preserve the exact quantity and unit, original quoted amount and currency, both choices, confirmed basis and reply evidence. Two cartons for 300 total contribute 300. Two at 300 each contribute 600 by checked multiplication. For three items at 100 total, preserve 100 and the divisor 3. Round only for presentation. An inferred unit price must never replace the paid amount. A quantity challenge can use a single payment and a single line.

### Step 4 · Reconciliation

For each payment revision and currency, require the following equality in minor units.

`paid total = explicit lines + signed adjustments + remainder`

Fees and tax add to the payment when excluded from line prices. Explicit discounts subtract. Include each exactly once. The remainder is either an explicitly labelled derived amount or unallocated value. Never count it again as an explicit line. Require a nonnegative remainder. Block an inconsistent edit and ask for clarification before creating another revision. Correcting the total requires explicit authorization. A zero remainder with a named outstanding item needs review.

For overall and merchant spending count each payment once. For item spending include each matching line once. Explain any difference from unallocated amounts and unassigned adjustments. Bind every line and adjustment to the payment revision that owns it. Attaching another source must leave the payment and its subtotal unchanged.

## Continuing checks as interpretation expands

| Gap in the prototype | Native requirement and test |
| --- | --- |
| Capture settings | Persist the captured number format, currency state and resolved purchase day. Change region, clock and currency settings before resuming a purchase. Verify the original interpretation stays intact. |
| Async interpretation | Keep an active attempt ID per unfinished send. Accept a result only for that attempt and current target. Timeout or manual resolution must invalidate the attempt even if cancellation is ignored. |
| Durable review | Preserve each open card’s version, choices, original operands and target revision. Restore a pending question after reopening without another model call. Discard or answer it once. |
| Item and price evidence | Link each purchase to its exact item and amount ranges in the original message. Define half-open UTF-8 byte offsets. Check citations after emoji, accented names and repeated prices. Reject mismatched or out-of-bounds spans. |
| Visible outcomes | Record why an input was ignored, rejected, saved or left open. A declined or stale reply must be distinguishable from an interruption that can resume. |
| Saved answer scope | Reopen the original answer after an edit. Its amounts, sources, gaps and dates must stay fixed. Open the separate current view to see the edit. |

## Native storage and verification

One Swift actor should own the system SQLite connection and private prepared statements. Bind text with explicit UTF-8 lengths. Never suspend inside a transaction. Require SQLite 3.38+ with JSON and strict tables. After identifying the store, enable and verify foreign keys, recursive triggers, WAL and full synchronization. Keep the prototype initializer in the reference suite only.

Use synthetic data until device protection and recovery are verified. Protect the directory and existing files before opening. Create sidecars before writing user data. Verify complete file protection and backup exclusion on the database, WAL and SHM after creation, reopening and recreation. Lock the device during a save, unlock and retry with the same ID. Expect exactly one purchase. A locked store must never appear empty.

The [journal data controls](JournalData.md) use explicit erasure transactions. Only the local guards needed for the operation are suspended. Their definitions are restored and the schema is checked before commit. Erasing an active expense also removes linked receipts and dependent answers. Whole-journal erasure rotates the ledger identity. See [archive tests](../EvermindTests/JournalArchiveTests.swift).

Run `python3 -B -m unittest discover -s Tests -v` from the repository root for nine native schema tests and 16 prototype cases. Run `swift test` for the native store, retrieval and session tests plus all 16 reference histories through a Swift caller. See [Step 1B checks](Acceptance.md#step-1b-checks) for the distinction between native and reference coverage. Physical file protection still needs device testing. The native suite separately covers stale replies after relaunch.
