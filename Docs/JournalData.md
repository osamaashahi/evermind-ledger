# Journal data and recovery

Use fictional purchases while verifying the build. In **Sumrise menu → Settings → Journal data**, choose the operation you need.

**Before updating**, keep a backup from the previous version if you may need to return to it. The first launch upgrades the journal to schema 7. Older builds cannot open an upgraded journal or restore its new backups.

| Operation | What it does |
| --- | --- |
| Create encrypted backup | Captures journal data, currency choices, messages, pending items, edit history, saved answers and selected chat. Unsent drafts and appearance settings are excluded. |
| Restore journal | Opens a trusted backup using its own key. Only an empty journal can receive a backup. Even an undone purchase or dismissed message counts as history. There is no merge or automatic overwrite. |
| Export expenses as CSV | Saves current posted purchases with date, item, quantity, currency and exact decimal amount. This is a readable spreadsheet file. Anyone with access can read it. |
| Erase journal | Requires typing ERASE and confirming. Clears journal history, chats, drafts, pending items, preferences stored in the ledger and saved answers. The display theme stays on the phone. |

## Transfer to another iPhone

1. Create an encrypted backup. Select the complete recovery key and save it separately in a password manager. Each backup uses a fresh key. Sumrise has no key recovery service.
2. Confirm that the key is saved. Tap **Save encrypted backup** and pick a Files destination you control. Retain the original journal until the copy is verified.
3. On an empty installation, choose the backup, enter its matching key and tap **Restore journal**. Existing unsent text clears. Interrupted predictions return to review.
4. Compare currencies, totals, pending prices, edits, original sources and earlier answers with the original phone. Finish a pending item and relaunch. Keep the old backup until the results match.

Backups use CryptoKit AES-GCM with a random 256-bit key. The file header identifies the format and is authenticated. Sumrise reads schema 6 and 7 backups and writes schema 7, with a limit of 32 MiB of unencrypted journal payload. Restores bind values to local tables inside one SQLite transaction. They never run SQL supplied by the file. A failed validation rolls the transaction back. Device backup exclusion still applies to the live database. Copies saved through Files follow the chosen destination’s storage policy.

## Undo and erasure

**Remove expense** removes a purchase from spending and keeps the historical record. Tap **Undo** while the removal confirmation is visible to restore the same payment, including its original date, quantity and currency. **Undo** after a new save reverses the entries in that confirmation together. If an entry has changed, the reversal stops and all entries remain as they were.

**Erase permanently** in the details of an active purchase removes its receipts, earlier versions, linked price reply and saved questions about that item or dependent on its values. A shared message loses its original text. Its other purchases and pending items keep their own details. A saved answer with unrelated operands keeps its original total. Returning to Daybook clears unsent drafts.

Erasure acts on the local journal. It cannot retract previous exports, remove independent mentions in unrelated chats or promise forensic removal from flash storage. Remove copies you no longer need from their destinations. The app uses SQLite secure deletion and requests a truncated write-ahead log after erasure. A failed cleanup is reported separately.

## Verification still needed on an isolated iPhone

- Use the same development team and identifier to test upgrading an existing QA install. Check lock and unlock during a save, memory pressure, the app switcher privacy cover and offline use.
- Exercise both Files pickers, cancellation, low storage, a wrong key, a truncated file and transfer to an empty second installation. Verify populated restore refusal before any destructive test.
- Use the fictional message “Milk 200, Bread 100, Tea ?”. Save a question, edit Milk and erase it. Check Bread remains 100, Tea is still pending and a new backup restores those two items. Check old copies separately.
- Test VoiceOver and large text in the entry editor, currency confirmation, recovery key, restore and erase dialogs. Run the [Daybook walkthrough](Daybook.md) and [acceptance cases](Acceptance.md).
- Treat merchant allocation, shared payments, categories, receipt scanning and broader natural-language coverage as future work in the [roadmap](Plan.md). They are outside the current single-expense journal.
