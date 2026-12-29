# Expense storage contract · V5.2

The [current SQL](../Memory/001_expenses.sql) and [16 synthetic tests](../Tests/test_memory.py) exercise a flat prototype. It stores messages, independent proposals and immutable decisions. Only an effective `save` contributes to spending. The [native v1 design](#native-v1-payments-and-lines) starts with payment headers and child lines in a separate database. Step 1A implements the [iPhone schema](../Evermind/Storage/LedgerSchema.swift), [Swift actor](../Evermind/Storage/LedgerStore.swift) and [upgrade tests](../EvermindTests/StorageTests.swift). The sections before native v1 describe the reference suite and the behavior to carry forward. The native app never opens it.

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

### Live answers in the first release

One SQL snapshot makes the fields within an answer agree. It does not imply that the app should archive every rendered answer. Label cards “Current”, show the actual date interval, and recompute their numbers, matching purchases, citations and gaps together on reopen or after a relevant change. Keep the original date interval even for “today”. Preserve the question and its explicit scope. If the scope cannot be recovered safely, ask instead of guessing. Replacing a visible result must not silently change its meaning.

**Reproducible limit.** Saving an open carrot proposal after a confirmed onion payment changes the live gap count but leaves the maximum decision sequence at 1. A query through sequence 1 omits open proposals. Keep the decision chain for purchase audit. If testing later justifies frozen chat answers, separately persist the requested words, resolved scope and dates, mappings, currency totals, matching revisions, original gaps and erasure dependencies.

## Native v1 payments and lines

**Step 1A scope.** Manual receipts use operation IDs. The single currency choice, active payments, pending drafts and immutable revisions are implemented. The app stores one currency per ledger at this stage. Subsequent support for changing the default must preserve the currency on every historical revision. Conversation processing, named reads and their evidence requirements remain future work.

Step 1A creates the iPhone store directly in its first format. There is no app upgrade from the unshipped prototype. Carry its behavioral tests forward without importing prototype rows or running the prototype initializer on iPhone.

- **Payment.** Give a purchase a stable payment ID. Each immutable revision has its own ID, decision order, source links, predecessor where applicable, payment day, currency code, fractional scale and total in minor units. Keep voids and review decisions auditable.
- **Line.** Each saved revision owns its lines. Keep the logical line ID across ordinary corrections, with a unique pair of revision and line IDs. Store the raw item label, canonical key and amount on the line. Quantity, unit, quoted amount and price basis can be absent. Never infer a quantity of one from a missing value.
- **Commit.** Until Step 4 each saved payment revision must have exactly one line equal to its total. Validate and commit header, line, evidence and decision together. If any part fails, roll back that write. A previously captured input must remain recoverable. An edit replaces the whole revision. Undo voids the payment.
- **Read.** Resolve the effective revision before applying item or day filters. Sum headers once for overall totals and matching lines once for item totals. “Milk 220, Tea 150” creates two independent payments. Route a shared basket to review until Step 4. Never add a header to its own lines.

### Preferences and money

- **First price.** The ledger starts without a currency. Store the original text, number format and send ID before asking. Maintain one recoverable currency question per ledger. A suggestion has no authority to post spending. Confirm with one serialized operation that persists the selection and binds outstanding inputs to it. Resume each input by its original ID. A retry or crash must never count it twice.
- **Later entries.** Use the ledger’s confirmed currency for new transactions. Capture the effective code and scale for each priced entry, including edits and linked replies. An unpriced card created before setup takes the first confirmed choice. Never recalculate historical values using new settings. Restore preferences with the ledger.
- **Formatting.** Use Apple platform metadata for supported currency codes, fraction digits, decimal separators, grouping characters and group sizes. Keep numeric parsing independent of the English interface. Validate the whole token and convert to integer minor units exactly. Unsupported metadata, ambiguous separators, excess precision or overflow require review. Never assume two fractional digits or a fixed country format.

### Store identity and upgrade checks

The prototype already sets SQLite `user_version = 1` and leaves `application_id = 0`. Use a dedicated native file and a distinct, fixed nonzero application ID. Before changing an existing store, verify both values and the expected layout. Initialize only a newly created empty store. Set identity, schema and version together. Leave prototype, foreign, unsupported or damaged files untouched and report the issue.

Use one transaction per supported upgrade. Apply the change, validate data and foreign keys, then update the version in that transaction. Roll back on any error. In Step 1A test the actual upgrade runner on two copies of a populated **native v1** fixture. Inject a test-only v2 migration, such as adding an index. Keep it out of the shipping migration list.

1. **Success.** Commit, close and reopen. Verify v2, the new index, unchanged payment and line IDs, revisions, amounts and source links. Reopening again must not rerun the change.
2. **Failure.** Inject a failure after the schema and version writes but before commit. Close and reopen. Verify v1, the original schema and rows, no new index and a usable store. Retry the upgrade successfully.

Repeat the checks for real migrations as they arise, including pending cards, voids, historical sources and currency totals. Export stable IDs and format version. Restore to a fresh store and verify links before using personal data.

### Step 2 · Quantities and clarification

Store a confirmed display unit per measurement kind, initially weight and volume. Keep the exact quantity, original unit and source text on each line. A preference may prefill a clearly labelled field. It cannot supply missing evidence. Explicit units override it for that entry. Resolve compatible units using platform metadata and keep conversions separate from the original amount. Do not convert counts to weights or volumes. Preferences and paid totals are independent.

Preserve the exact quantity and unit, original quoted amount and currency, both choices, confirmed basis and reply evidence. Two cartons for 300 total contribute 300. Two at 300 each contribute 600 by checked multiplication. For three items at 100 total, preserve 100 and the divisor 3. Round only for presentation. An inferred unit price must never replace the paid amount. A quantity challenge can use a single payment and a single line.

### Step 4 · Reconciliation

For each payment revision and currency, require the following equality in minor units.

`paid total = explicit lines + signed adjustments + remainder`

Fees and tax add to the payment when excluded from line prices. Explicit discounts subtract. Include each exactly once. The remainder is either an explicitly labelled derived amount or unallocated value. Never count it again as an explicit line. Require a nonnegative remainder. Block an inconsistent edit and ask for clarification before creating another revision. Correcting the total requires explicit authorization. A zero remainder with a named outstanding item needs review.

For overall and merchant spending count each payment once. For item spending include each matching line once. Explain any difference from unallocated amounts and unassigned adjustments. Bind every line and adjustment to the payment revision that owns it. Attaching another source must leave the payment and its subtotal unchanged.

## Remaining integration requirements

| Gap in the prototype | Native requirement and test |
| --- | --- |
| Capture settings | Persist the captured number format, currency state and resolved purchase day. Change region, clock and currency settings before resuming a purchase. Verify the original interpretation stays intact. |
| Async interpretation | Keep an active attempt ID per unfinished send. Accept a result only for that attempt and current target. Timeout or manual resolution must invalidate the attempt even if cancellation is ignored. |
| Durable review | Preserve each open card’s version, choices, original operands and target revision. Restore a pending question after reopening without another model call. Discard or answer it once. |
| Item and price evidence | Link each purchase to its exact item and amount ranges in the original message. Define half-open UTF-8 byte offsets. Check citations after emoji, accented names and repeated prices. Reject mismatched or out-of-bounds spans. |
| Visible outcomes | Record why an input was ignored, rejected, saved or left open. A declined or stale reply must be distinguishable from an interruption that can resume. |
| Live answer scope | Persist the question’s intended items and absolute day bounds. Recompute the answer after an edit and confirm that opening an old question never silently moves its dates. |

## Native storage and verification

One Swift actor should own the system SQLite connection and private prepared statements. Bind text with explicit UTF-8 lengths. Never suspend inside a transaction. Require SQLite 3.38+ with JSON and strict tables. After identifying the store, enable and verify foreign keys, recursive triggers, WAL and full synchronization. Keep the prototype initializer in the reference suite only.

Use synthetic data until device protection and recovery are verified. Protect the directory and existing files before opening. Create sidecars before writing user data. Verify complete file protection and backup exclusion on the database, WAL and SHM after creation, reopening and recreation. Lock the device during a save, unlock and retry with the same ID. Expect exactly one purchase. A locked store must never appear empty.

Ordinary undo preserves history. Permanent erasure needs a separate design covering shared messages, dependent evidence, derived indexes, sidecars and backup retention. The current triggers prohibit deletion.

Run `python3 -B -m unittest discover -s Tests -v` from the repository root. Six checks exercise native v1 DDL alongside the 16 prototype cases. The Swift tests cover the manual write path. Reproduce all 16 prototype scenarios against native storage by 1B. Use the Swift tests for interrupted writes, concurrent retries and rollback. File protection needs a physical iPhone. Test stale replies after relaunch once cards exist.
