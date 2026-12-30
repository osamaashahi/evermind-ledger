# Evermind Ledger · Product and build plan

**V5.2 · Review draft for iPhone**

This revision supersedes V5.1. Build in the separate `osamaashahi/evermind-ledger` repository. Use the old `osamaashahi/evermind` project only as a reference. Steps 1–3 define the proposed text-first release. Steps 4–5 are later increments. [Storage](Storage.md) describes the database. [Acceptance](Acceptance.md) defines how to judge the app. The [README](../README.md) tracks what actually runs.

**Current implementation after V13.** The [confirmation-first pilot](ConfirmedPilot.md) takes precedence over automatic interpretation goals below. The iPhone app shows editable sentence drafts from the Swift parser or the bundled Evermind V13 model and requires approval. Model training is paused. The earlier experiment remains available in the test target.

## The promise

Tell Evermind what you paid in your own words. After a one-time currency choice, it records clear purchases immediately, asks the smallest useful question when something matters, and can explain every amount later. Someone standing at a checkout should be able to put the phone away while a question is still open.

Start with one private ledger, text input, local storage and spending questions. Keep the app useful without a network connection, account or available language model.

**English only for V1.** Use English for the interface, instructions, interpretation, questions and replies. Roman Urdu, translation, transliteration and mixed-language understanding are outside this release. Preserve literal product and merchant names as entered. “Atta” can be a label without a language pack. If a sentence is unsupported, offer editable review in English. Language does not select currency, number format or units.

## Ask for preferences when they first matter

**Currency · Step 1A onward.** Start with no selected currency and no setup screen. After the first priced purchase is submitted, preserve the entry and ask **“Which currency should I use for your expenses?”** Show the suggested name and ISO code with **Use this currency** and **Choose another**. Suggest a clear currency code from the purchase first, otherwise use the device’s currency metadata. If neither is available, show the picker. Never treat a symbol, language or region as confirmation.

- **Before confirmation** keep the entry recoverable and outside spending. A query, quote or unpriced item alone never triggers setup. A price reply can be the first priced purchase. One outstanding choice covers any additional entries. Restore it after restart.
- **On confirmation** apply the chosen currency to the first entry and all subsequent transactions. Validate each amount at the selected precision and save clear purchases once without asking the person to retype. An explicit conflicting currency requires review. Never convert, silently relabel an amount or let a model change the preference.
- **After confirmation** use the saved choice across chats, restarts, travel and device setting changes. Display the code alongside amounts. Only a deliberate change in Settings affects new entries. Earlier purchases and open replies keep their original currency.

**Measurements · Step 2.** Start with weight and volume. After the first explicit measurement of each kind, suggest its unit once as the default for that kind. Offer a compatible alternative. For example, “I paid 6 for 500 g of rice” can suggest grams. Choosing kilograms changes future weight fields and comparison displays. The entry remains 500 g and its paid total remains 6. A later explicit unit always wins for that entry without changing the preference.

Ask only when useful. A price-only entry triggers no unit setup. A clear paid total can save before a display preference is chosen. Keep the first currency question ahead of optional unit choices. Use a default in a clearly labelled weight or volume field. Never turn a bare number into weight or volume. “Two cartons” is a count and says nothing about package size. Do not infer a conversion between weight and volume. Defer other measures such as length and distance until a use case requires them.

## First complete conversation · Step 1C

This example starts with an empty ledger. Amounts below use the currency chosen in the first row. Test the same ledger outcomes with the shorthand and controls below. Report automatic understanding and assisted completion separately.

| Action | Visible outcome |
| --- | --- |
| Send “Paid 200 for milk and bought bread too.” | Ask for currency once. After confirmation, show “Milk saved · 200” with the selected code. Ask “How much was the bread?” with **Enter price** and **Discard**. |
| Close the app, reopen it and send “Tea 150”. | Tea is saved. Today shows **350 confirmed · 1 pending**. The bread question stays on the original message. |
| Enter 100 on the bread card. | Bread is saved once against its original purchase day. The card closes. A delayed second tap has no effect. |
| Ask “How much did I spend on milk and bread?” | **300** with milk 200 and bread 100. Tap either line to see its source. Bread also shows the later reply. |
| Ask “How much did I spend today?” | **450** with three contributing entries. A question never adds spending. |

These are synthetic checks on one local day. Repeat across midnight with a reply the next morning. Keep bread on the original shopping day. A reply that explicitly changes the day requires review.

## Proposed defaults for review

| Choice | Default and rationale |
| --- | --- |
| When to save | Once currency is set, sending an unambiguous purchase confirms it. Show Edit and Undo beside the entry. Ask only when the answer could change the financial record. |
| Preferences | Ask once for currency on the first priced entry and once per measurement kind when first used. No hard-coded region, currency or unit system. |
| Time and scope | Today uses the local calendar. An unqualified item question spans **all recorded dates** across the ledger. Show that range in the answer and offer a date filter. A clarification inherits its purchase’s day and currency. |
| Replies | Price entry requires an explicitly targeted card. No automatic binding by age or position. A person can log a different expense while a question stays open. |
| Private by default | Use built-in Apple capabilities. Keep all text and processing on device. No account, remote inference, third-party dependencies or app-managed model downloads. |
| Delivery | Use the new `evermind-ledger` repository. Start in a separate QA container with synthetic purchases. Do not import records from the previous app. |

## What works without a language model

Offline and model-free are different conditions. Apple Foundation Models can run locally when available. Either way, a person can log a purchase, finish a card, edit, undo and inspect a total.

| Supported input | Contract |
| --- | --- |
| `Atta 1400`, `Matcha 650` | Each works as the first entry on an empty ledger. Only the currency choice is required. No item list or earlier purchase is needed. |
| `Milk 1,500, Tea 150` | With the example number format `1,234.56`, save milk at 1,500 and tea at 150. The two purchases total 1,650. |
| `Milk 200, Bread ?` | Comma-separated entries. A single question mark in place of a price opens a targeted price card. The milk counts immediately. |
| `/spent milk, bread` | A nonempty list of named items over all recorded dates. Show unresolved names. Never broaden an empty or failed selection to all spending. |
| `/today` or `/yesterday` | All recorded purchases for that local calendar day, with separate currency subtotals. Save the exact dates with the answer. The Today control remains live. |
| “How much did I pay yesterday?” or “How much did I spend on milk and bread yesterday?” | Use the previous calendar day relative to the message. Preserve any requested item names. Both forms also support “today”. |
| Price, Edit, Undo and Discard controls | Use the selected card or revision ID. A bare number in the main composer cannot target a card. |

**First use.** Accept a new label consisting of a word in Unicode letters and combining marks followed by a space and one price or `?`. Once currency is set, `Atta 1400` changes the Send action to **Save Atta** with the formatted amount and currency. One tap saves it. Show the same action to VoiceOver. For a list, show which items will be saved and which still need a price. This makes the purchase action explicit without a second confirmation. Never require a grocery dictionary.

**When to ask.** A shape like “words followed by a number” can also describe a quote, budget, plan or correction. Keep questions, intent cues such as “budget” or “refund”, extra numbers, rates and ambiguous text out of direct entry. In the model-free composer, a new multiword label goes to editable review. After explicit confirmation, its full label can be used directly. Never let a name override intent checks. Preserve the original text. Use case folding, canonical Unicode normalization and whitespace cleanup for lookup, with only verified plural pairs. Keep “milk powder” distinct from “milk”.

**Read the whole amount first.** Obtain decimal and grouping separators and primary and secondary group sizes from the device number format at capture. Use the selected currency’s precision from platform metadata. No region or currency branches. Validate the complete amount, then convert directly to positive integer minor units with overflow checks. A comma after an amount or `?` starts a new entry when followed by a label, with optional whitespace.

With format `1,234.56`, both `Milk 1,500,Tea 150` and the spaced version total 1,650. With format `1.234,56`, `Milk 1,50, Tea 2` totals 3.50 in a two-decimal currency. These are examples of formatting rules. If a number is ambiguous, malformed or too precise, preserve the full draft for review. Never post a prefix, round silently or let a model guess a repair. Require every part of a shorthand list to be valid. An explicit `Bread ?` is a valid part.

## Interpretation without ledger access

Try explicit commands and complete shorthand first. For free-form messages, use one in-house Swift protocol, `ExpenseInterpreter`, with an `async throws` operation. It accepts the original message and bounded context. It returns ordered proposals, source ranges and uncertainties in Evermind types. The caller owns verification, card binding, writes and arithmetic. Only the adapter needs to know Apple model types.

- **Release scope.** Steps 1A–3 use only Apple Foundation Models for optional generative interpretation. Retain the in-house shorthand and manual fallback. Any future change to dependencies, downloads or off-device processing would require a separate product and privacy decision. There is no automatic provider fallback.
- **Failure and delay.** Commit the input before starting interpretation. Keep the composer usable and show which message is processing. Refusal, unavailability, timeout or invalid output leaves the original input available for review. Recheck the send ID, active attempt and any target revision in one write transaction before applying a result. Discard late results after cancellation, manual resolution or retry. Never hold the database transaction open while awaiting the interpreter.

### Step 2 proposal for review

Keep explicit commands, shorthand, currency precision, arithmetic, duplicate protection and database writes deterministic. For ordinary sentences, evaluate an English intent classifier and an extractor that selects exact item and amount spans and links each price to its purchase. A new multiword item such as “dog food” should need no dictionary entry. The words and numbers alone cannot prove a payment happened. “I paid 18 for dog food” and “I nearly paid 18 for dog food” need different outcomes. Send uncertain intent, an unresolved amount or conflicting clauses to review. Never let a proposed number become a payment without source evidence.

Use the [evaluation protocol](InterpretationProbe.md) to distinguish an inference miss from a routing or verification limit. Compare an in-house on-device candidate with the current adapter before changing the release plan. Keep the current conservative posting rules until independent tests support a specific expansion.

## Interaction decisions

- **One screen first.** Open to a short chronological conversation, a compact Today summary and a reachable composer. Use a plain example in the empty state. No onboarding tour. A pending count opens the oldest unresolved card without hiding newer entries.
- **Fast on the ordinary path.** With the purchase action and default currency visible, “Milk 220” and “Onions 340, carrots 280” express purchases. Show each saved line with Edit and Undo. “Saw milk for 220”, a rate per kg, a question, an intention or a cancelled purchase cannot trigger automatic spending. For an unclear price observation, ask whether it was paid.
- **Show exactly what changed.** Distinguish received, saved, needs input and failed. Show “Saved” only after commit. Keep failed text in reach with a safe retry. Show an action beside each relevant line instead of relying on an expiring banner, color or a swipe.
- **Clarify quantities in place from Step 2.** “Bought two cartons for 300” offers **300 total**, **300 each · 600 total** or **Cancel**. Store the quantity, unit, quoted amount, currency, choice of total or each, and target revision so a restart cannot change the question. Before Step 2 use manual review for quantities. A bare number requires an active, visibly targeted reply. Never guess from the last open question after a restart or another purchase.
- **Correct without losing context.** Preview old and new amounts and the effect on the total. Ask which purchase if multiple match. Editing appends a revision. Undo voids the selected purchase. Discard closes a pending question. Permanent erasure has separate privacy requirements.
- **Make answers inspectable.** Show the date range, currency, named items and contributions on demand. Label partial answers. Preserve each chat answer as it was when asked. Offer current spending for the same date range in a separate sheet. A question asked about today on Monday still covers Monday when reopened on Tuesday. The Today summary moves to Tuesday. Only claim what has been recorded.
- **Design for actual phones.** Support Dynamic Type, VoiceOver, sufficient contrast, 44-point touch targets and one-handed use with the keyboard open. Announce saved amounts and unresolved cards without stealing focus. Honor Reduce Motion. Hide sensitive content in app-switcher snapshots.

## Where correctness starts

The old Evermind experiment returned 340 for onions and carrots even though both purchases were present. The current SQL returns 620 when supplied both keys. It also correctly returns 340 if a caller silently drops carrots. A swapped pair of prices still totals 620. Test the entire journey from the sentence to each displayed line.

1. **Capture once.** Save the exact input, stable send ID, currency preference, number format, local clock context and any explicit reply target. Keep interpretation outside the write transaction. Never silently reprocess completed messages after a model update.
2. **Account for each clause.** Interpret an ordered list of purchases, questions, corrections, exclusions and uncertainties. One turn may include more than one action. “Milk 220. What did I spend today?” saves the purchase once before reading. If a mixed turn cannot be safely separated, show the unresolved text without silently dropping it.
3. **Check the relationships.** Retain each item’s source range and bind it to its own amount, date, currency and role. A price quote, subtotal, change, quantity and payment are different. Highlight the text when review is needed. Repeated equal amounts require distinct evidence. Only derive values from recorded operands and explicit rules.
4. **Save or ask.** Use one validated command path for typed shorthand, edits, later model suggestions and future OCR. Check identity, authorization, arithmetic and current revision. Never let a model execute SQL. Commit independent clear items once and keep other items recoverable. Close permanent rejections without a write to spending. Retry temporary failures.
5. **Read a precise scope.** Require an explicit choice between all purchases and a nonempty named selection. Track unresolved mentions separately. An empty resolution must never become “all”. Obtain subtotals, source revisions and gaps in one snapshot. Use exact arithmetic per currency. A missing amount is unknown. If an entry is both pending and missing a confirmed match, show a single explanation. An unrelated pending item should not block a complete named answer.

## Build order and exit conditions

| Step | Deliverable | Ready to move on when |
| --- | --- | --- |
| 1A · Native storage | Create native v1 directly with payment headers and lines. Use a Swift actor over system SQLite and manual Add, Edit, Undo and the one-time currency choice in a SwiftUI QA target. | Verify native writes, force-quit and reopen, file protection and lock recovery. Test a synthetic v1 → v2 upgrade and forced rollback. Keep the 16 prototype tests passing. |
| 1B · Exact answers | Use explicit item and day controls, live totals, gaps and tappable source entries. | Onions 340 and carrots 280 give 620. Exclude unrelated amounts, show each source, separate currencies, and retest after changing a purchase date. Cover all 16 prototype scenarios against native v1 by this point. |
| 1C · Conversation | One composer, shorthand, targeted pending cards, editable recovery and the first integrated on-device interpretation trial. | Complete the five interactions through restart using shorthand. Evaluate the natural sentences separately. Verify cancellation, retry and a late reply. |
| 2 · Interpretation | Expand paid-purchase understanding, corrections, quantity choices, weight and volume preferences, stale actions, source ranges and cross-conversation recall. | Demonstrate the conversational cases in [Acceptance](Acceptance.md) on a supported iPhone. Show safe, recoverable behavior without a model. |
| 3 · Personal use | Verify accessibility, currency and date settings, migrations, file protection, recovery, export and erasure. | Lock and failure drills, restore to an empty store and deletion checks pass on an isolated phone before using real data. |
| 4 · Grocery payments and identity | Activate multiple lines per payment, merchants, fees, discounts, unit-price comparisons, user-confirmed aliases and categories. | Every basket reconciles through edits. Merchant and item questions count each relevant amount once. Alias changes are reversible. |
| 5 · Receipts | On-device Apple Vision OCR feeding the same review and write path. | Attaching a matching receipt leaves spending unchanged. Uncertain totals, tax, change and duplicates get review. |

**Keep the product conversational.** The 1A and 1B controls isolate failures and become the manual fallback. Run a small read-only interpretation trial on synthetic phrases alongside 1A so poor language understanding surfaces early. The experiment must have no write access. Step 1C is the first product review. Watch someone record three purchases, leave and return to a pending card, then fix a mistake without coaching. If they cannot tell what counted or what needs attention, improve the screen before adding features.

**Why separate the tests.** The [earlier synthetic Mac study](https://github.com/osamaashahi/evermind/blob/97e677e5d6199abaa800b6bda906b24383e245dd1f95ee7a1ad21a9acee93b38/Docs/Grounded-Understanding-Results.md) recorded 0 of 36 complete multi-chat histories with generation both enabled and disabled. The run with generation missed a harmonica case purchase worth 390 and reported two local filter events. These results justify testing model failures. They cannot isolate one cause or predict accuracy on this smaller iPhone task.

## Scope by milestone

**Steps 1B–1C · Inspectable answers.** Show the interpreted scope beside the answer. If “milk and bread” becomes only “milk”, let the person restore the missing item in the separate live spending view. Treat this as a recovery aid. A visible label never excuses a silent omission.

**Step 4 · Learn without rewriting history.** When a user corrects a repeated label, offer a separate, reversible “Remember this name” action. One price correction must never become a permanent default or evidence that a future purchase happened. Show which items a live answer groups together. Recompute it when a mapping changes.

**Step 4 · Identity.** A conversation identifies the source. The personal ledger defines the default query scope. Exact names stay distinct until the user confirms a match. Aliases preserve the original word. A broader category can include red onions without treating every onion as red. Milk powder must stay separate from milk. Do not infer identity from the same price, merchant or spelling similarity alone.

**Saved chat answers.** Save the confirmed totals, cited revisions, original scope and gaps together. Asking again creates a separate answer. Manual spending and the Today header remain live. See [Storage](Storage.md#native-v6-saved-answers).

**Step 4 · Baskets.** A message can describe several purchases. A receipt can describe one payment with several lines. Only group entries when the evidence supports grouping. For “Paid 1,500 at Metro, milk 250, eggs 420, bread 180, rest snacks”, record 650 as a derived remainder. With a fixed payment, changing eggs to 450 makes snacks 620. Without “rest snacks”, keep the difference unallocated. If eggs change to 1,200, the known lines total 1,630. Block the edit and retain the original 1,500 payment. Ask the person to check the amount, any discount and the payment total. A suggestion of 1,630 leaves nothing for snacks. Never silently change the payment or create a negative snack line. Show what a line removal would do before applying it. Preserve exact quantities and paid amounts. Round unit prices for display only.

**Privacy.** Use a separate QA identifier and synthetic data. Keep raw text and amounts out of analytics, logs and crash messages. Exclude the live database from routine backups and explain device-loss risk. Plan a user-controlled encrypted export and a verified restore using platform security APIs. Explain that copies already exported remain under the owner’s control. Demonstrate recovery before trusting the app with a personal ledger. Test erasing an item from a shared message without silently destroying sibling purchases or retaining the erased text in indexes, answers or exports.

**Engineering.** Create a separate native store in 1A. Use the prototype as a reference for behavior. Give each payment and its line stable identities from the first save. Retain operand and price-basis fields for Step 2. Defer the basket editor and multi-line allocation rules to Step 4. Test migrations before accepting personal data. Use SwiftUI, a small in-house Swift core and system SQLite. File protection and accessible controls start in the first build. Use the same SwiftUI views for Codex Cloud Mobile Preview and the native target. Preview with explicitly labelled synthetic fixtures on a supported machine. Check typing, card selection, accessibility layout and error states there. Only a native run can verify actual SQLite persistence, file protection, system model behavior and camera access. Benchmark before adding indexes, embeddings or a new module. Model context size, speed and safe memory use are measured per device.

## Later exploration · Who paid and whose expense it was

This is a design proposal for a future release. V12 keeps the personal ledger unchanged. A report that another person paid still requires separate treatment and cannot become the user's payment.

Give each confirmed participant a stable local ID and a display name. Model the payer as a role on a payment revision. Keep the merchant separate. A participant can pay for someone else or contribute only part of a bill. Allow an unresolved name until the user confirms identity. Two people called Sam may be different people. Never infer a contact match from a name or assume that an unknown payer is the user.

For a future shared expense, link two independent sets of amounts to the same payment revision. Contributions say who actually paid the merchant. Allocations say whose expense each part was. Record the currency and exact minor units and preserve the source for every amount. Each fully specified set must reconcile to the bill total. Keep unknown shares unresolved, with no automatic equal split. Store later repayments as linked transfers so they can settle a balance without creating another purchase.

| Message | Paid by me at purchase | My share | Balance |
| --- | ---: | ---: | --- |
| “Sam paid 60 for dinner.” | 0 | Unknown | Unknown |
| “Sam paid 60 for dinner. My share was 20 and I owe Sam.” | 0 | 20 | I owe Sam 20 |
| “I paid Sam back the 20 for that dinner.” | Unchanged | Unchanged | Settled after confirmation of the link |
| “I paid 60 for dinner. Sam owes me 20 and the rest was mine.” | 60 | 40 | Sam owes me 20 |

Keep the current personal spending view stable through migration. Label future views clearly as payments, allocated expenses or outstanding balances. A gift may have a beneficiary without creating debt. Require explicit evidence before recording a debt, a repayment link or a name merge. Test partial repayments, multiple payers, conflicting currencies, corrections, deletion and replay without double counting. A later change to the payment must flag any existing settlements that need review.

## Proposed next product milestone

[Build a confirmation-first pilot](ConfirmedPilot.md) after V13. Start with fictional data, then verify privacy, recovery and on-device correctness before accepting personal expenses. Model proposals require confirmation. Keep feedback local by default. The optional research program described there is a future decision. The current app sends no evaluation messages.

## How we decide what to improve

On each candidate, separate wrong writes, missed purchases, wrong item-to-price links, unnecessary clarifications, incorrect totals and missing sources. Count complete conversations as well as single turns. Compare latency and correction effort on the same device and fixtures. A faster flow that posts money by mistake fails the safety checks. An app that asks about every ordinary purchase fails the usability checks.

Set aside new, unseen conversations for every release. Include varied English wording, literal item names, different number formats, rounding, typo corrections, repeated items and interruptions. A known example becomes a regression test once examined. Only aggregate results from compatible runs.

Hold inventory, reminders, bills, open-ended personal memory and any general assistant features outside this release. Revisit them only after the central expense workflow is dependable.
