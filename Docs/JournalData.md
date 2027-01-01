# Journal data and recovery

Use fictional purchases while verifying the build. In **Sumrise menu → Settings → Journal data**, choose the operation you need.

**Before updating**, keep a backup from the previous version if you may need to return to it. The first launch upgrades the journal to schema 9. Older builds cannot open an upgraded journal or restore its new backups.

| Operation | What it does |
| --- | --- |
| Create encrypted backup | Captures journal data, currency choices, messages, pending items, edit history, saved answers and selected chat. Unsent drafts and appearance settings are excluded. |
| Verify backup | Opens the selected file with its key and checks it in an isolated, in-memory journal. Shows the expense and pending counts. Your current journal stays untouched. |
| Merge backup | After verification, adds only missing expenses and compatible pending entries. Keeps local edits, settings and saved answers. |
| Restore journal | Available after verification on an empty installation. A saved currency or older records can make Merge backup available instead, even when the list looks empty. |
| Export expenses as CSV | Saves current posted purchases with date, item, quantity, shop, variety, currency, exact decimal amount and category. This is a readable spreadsheet file. Anyone with access can read it. |
| Erase journal | Requires typing ERASE and confirming. Clears journal history, chats, drafts, pending items, preferences stored in the ledger and saved answers. The display theme and app lock preference stay on the phone. The latest backup status clears. |

## Add missing entries to your journal

In **Settings → Journal data**, choose your saved file and verify it with its matching recovery key. Verification opens a result sheet and leaves the journal untouched. Review the proposed expense and pending counts, duplicates and conflicts. Tap **Merge backup** only if you want those additions. If everything is already present, the button stays visible and disabled. If you close the sheet, reopen the result without selecting the file again. You never need to erase your journal to merge.

- Each purchase has a permanent ID. Two distinct purchases can look identical. Both are preserved. An existing ID keeps its current version, even if the backup has a later edit.
- Missing entries include any previously deleted purchases still in the backup. Importing them can bring them back, including their edit history.
- Merging keeps your selected currency and existing answers. Answers from the backup stay in the file. Incompatible pending entries are skipped. Finish currency setup and check the file again if needed.
- If the journal changes while you review the counts, refresh the preview. All additions commit together. A failed merge leaves the original journal in place.

## Transfer to another iPhone

1. Create an encrypted backup. Tap **Copy** next to the recovery key and paste it into a password manager. This copy stays on this iPhone for up to one minute. You can switch to your password manager and come back. Save the key before leaving Journal data or locking the phone. Each new backup uses a fresh key. Save the eight-character file ID beside the key. This ID helps tell same-day exports apart and cannot unlock the file. Sumrise has no key recovery service.
2. Confirm that the key is saved. Tap **Save encrypted backup** and pick a Files destination you control. Retain the original journal until the copy is verified. Canceling the picker leaves the previous export status unchanged.
3. Under **Verify and import**, tap **Choose backup…**. Check the selected filename. Enter the matching recovery key and tap **Verify backup**. If the exact same export is still open, tap **Verify with the key shown above**. Checking leaves your current journal unchanged. Compare the counts with your journal. **Last export** shows when Files accepted the latest encrypted export on this device. **Verified** updates only when you check that same file. A prior check cannot confirm the file is still present. Verifying the matching backup or tapping **Clear key and finish** clears the displayed key and any remaining Sumrise copy from the clipboard. Later clipboard contents stay untouched.
4. On an empty installation, choose the backup, enter its matching key and tap **Verify backup**. Review the counts and tap **Restore journal**. Existing unsent text clears. Interrupted predictions return to review.
5. Compare currencies, totals, pending prices, edits, original sources and earlier answers with the original phone. Finish a pending item and relaunch. Keep the old backup until the results match.

Backups use CryptoKit AES-GCM with a random 256-bit key. The file header identifies the format and is authenticated. Sumrise reads schema 6, 7, 8 and 9 backups and writes schema 9, with a limit of 32 MiB of unencrypted journal payload. Restores bind values to local tables inside one SQLite transaction. They never run SQL supplied by the file. Verification checks dates, names, search keys, pending amounts, the original currency binding and currency continuity across edits. A failed validation rolls the transaction back. Device backup exclusion still applies to the live database. Copies saved through Files follow the chosen destination’s storage policy.

## When verification stops

Keep the original file and recovery key. Each new export has a different key, even when older files have identical dates in their names. The last-export match is based on the complete encrypted file. The short file ID is only a label.

- **Key format** checks for the full 44-character key. Copy it directly from your saved record. The importer tolerates a missing final padding sign, line wrapping and invisible text direction markers.
- **This key couldn’t open this file** means authentication failed. Confirm the exact export and saved key. If available, try another intact copy of that file. A different export needs its own key.
- **The key worked** means the file opened but the journal did not pass validation. Keep the file. Report the app version and the message, without sharing your key or backup.

## When the journal cannot open

Keep Sumrise installed. Unlock the device, check available storage and retry. Open **Recovery help** to check an existing backup without opening the local journal. After verification, use a second device with an empty journal to restore. Keep the original until you have compared both copies. Exported files require their own recovery keys. App lock protects access to the app and cannot replace a lost recovery key.

## Deleting an expense

Choose **Delete expense** in the editor or swipe left on a row and tap **Delete**. A full swipe deletes immediately. Deleting permanently removes the purchase, receipts, edits, linked price reply and saved answers that depend on it. A shared message loses its original text. Its other purchases and pending items keep their own details. Unrelated saved answers keep their original totals. There is no recently deleted list.

**Undo** appears briefly after a new save. It deletes just the entries from that save together, including any pending items. If an entry has changed, the entire operation stops. There is no Undo after deletion.

Erasure acts on the local journal. It cannot retract previous exports, remove independent mentions in unrelated chats or promise forensic removal from flash storage. Remove copies you no longer need from their destinations. The app uses SQLite secure deletion and requests a truncated write-ahead log after erasure. A failed cleanup is reported separately.

## Verification still needed on an isolated iPhone

- Use the same development team and identifier to test upgrading an existing QA install. Check lock and unlock during a save, memory pressure, the app switcher privacy cover and offline use.
- Exercise both Files pickers, cancellation, low storage, a wrong key, a truncated file and transfer to an empty second installation. With app lock on, switch briefly to a password manager and check that the same recovery key is still visible after authenticating. Check that a copied key expires, that a more recent unrelated copy remains untouched and that Files cancellation preserves the original export date. During an erase prompt, return from the background and verify that the destructive confirmation has cleared. Verify populated restore refusal before any destructive test.
- Use the fictional message “Milk 200, Bread 100, Tea ?”. Ask about spending, edit Milk and erase it. Check Bread remains 100, Tea is still pending and a new backup restores those two items. Check old copies separately. Only older journals contain saved questions.
- Test VoiceOver and large text in the entry editor, currency confirmation, recovery key, restore and erase dialogs. Run the [Daybook walkthrough](Daybook.md) and [acceptance cases](Acceptance.md).
- Treat merchant allocation, shared payments, categories, receipt scanning and broader natural-language coverage as future work in the [roadmap](Plan.md). They are outside the current single-expense journal.
