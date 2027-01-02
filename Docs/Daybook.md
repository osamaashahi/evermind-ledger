# Sumrise for iPhone

Daybook starts in Daily. Choose **By category** below the ridge to group the current period in place. Switch back with **Entries** in Daily, **By day** in Weekly or Monthly, or **By month** in Yearly. The header and ridge stay in place. Expand a category for purchases and a shortcut to Trends. Shares use confirmed spending within each currency. With confirmed spending, a 132 pt etched ring in the Soft palette appears above each currency’s full category list by default. Follow a line to see the category and its amount. Tap a segment, label or row to lift that segment and show the purchases. Tap again to collapse. The ring button hides or restores the chart without closing the open row. The choice lasts while browsing periods in the current session. Tap the Sundial to choose Daily, Weekly, Monthly or Yearly. The selected period also updates **Settings → Daybook view**. Use the top arrows or swipe the total to move one period. Tap the date to open the calendar.

The Graphite ridge follows committed purchases. The crest uses square-root scaling to keep small payments visible beside large ones, and empty future dates have no mountain. Pending prices count as entries only. A period with multiple currencies shows separate totals and a flat timeline so amounts in different currencies are never ranked together.

- **Daily** shows seven consecutive days. Drag the ridge or weekday labels to select a day. In **Entries**, a dotted line links each item to its amount. The Price book rate sits below the amount, opposite the quantity and shop. A muted Edited label marks corrections. A dozen eggs priced at 360 shows 30 per piece. Entries without a price or quantity omit the rate. Recording times remain in All expenses.
- **Weekly** compares four week ranges using the device’s first weekday. A week spanning two months shows both months above the day numbers, such as **DEC–JAN** above **27–2**. Tap a range to see its days.
- **Monthly** shows the days in a month. Scroll the month names to switch months.
- **Yearly** shows twelve months. In Monthly and Yearly, drag the ridge to see an amount. Release to clear the preview. Tap a point to open its day or month.

Moving the preview marker leaves draft dates alone. Focus the input to see the expense date when browsing a previous day or a longer period. An existing draft keeps its original date until you explicitly move it. Try changing the period with Reduce Motion enabled.

Tap the total, including the smaller one after scrolling, to open **All expenses** for the selected day, calendar week, month or year. Weekly shows all seven dates even when the week is still in progress. Ongoing months and years run through today. The list starts with all categories and a blank search. Pending entries are marked separately and excluded from the amount. Returning to Daybook preserves the selected view and leaves your menu search intact.

Open **Trends** from the menu for weekly, monthly and yearly comparisons. Use **••• → All expenses** to search by item, shop, brand or variety and apply date, item or category filters. **View expenses** on an answer opens this list with the corresponding scope.

The pending count beside the grouping controls on Daybook is for the selected period. **Pending** covers all dates. Tap an unpriced row to enter its price inline or choose **Edit details**. Items needing a currency or review keep their separate confirmation steps.

## Ink and Paper

Daybook starts in **System** unless you have already chosen an appearance. Switch between **Ink**, **Paper** and **System** under **Settings → Appearance**. Check the scene without dismissing Settings. With the iPhone in Light mode, choose Ink and then System. Expect Paper. In Dark mode, switch from Paper to System and expect Ink. With System selected, switch the iPhone appearance while Settings is open and verify the scene updates. The Daybook uses a sun in Paper and an approximate local-noon moon phase in Ink. Weekly uses the last day of the week and Yearly the last day of the selected month, capped at today. The small ridge marker and the Sundial share the same date.

The Sundial is always visible. Tap the sun or moon to open the period picker and tap an option to select it. Tap the dial again or outside the picker to dismiss it. Alternatively, hold the dial and slide up for shorter periods or down for longer ones. The dial grows in place as the scale unfolds. It returns to the header on release or dismissal. Slide slowly across a boundary and back. The selection ring and needle travel along the arc together, and the amount and date range preview the highlighted period. Small finger movements near a boundary should leave the selection steady. Release to select it. The selected date and grouping stay the same. Check the transition in both themes and with Reduce Motion enabled.

The app bundles its illustrations and typefaces. Journal headings and amounts use EB Garamond. Dates use Evermind Mono, a renamed subset of IBM Plex Mono. Both licenses are included in the JournalFonts folder. An iOS unit test checks font registration and the aspect ratios of the two landscape images.

## Face ID and Touch ID

Under **Settings → Privacy**, **Require Face ID** or **Require Touch ID** starts off. Enabling it requires a successful biometric match. On launch and after returning from the background, iOS asks you to authenticate before the journal opens. Your iPhone passcode is the fallback for unlocking or turning off protection. Only iOS handles biometrics. The switch controls access to this app on this device.

On each supported iPhone type, cancel setup and check the switch stays off. Enable it, leave Sumrise while viewing an expense and reopen. Cancel authentication and check the journal stays hidden. Tap **Unlock Sumrise** to retry. Repeat after a cold launch. Cancel turning the switch off, then authenticate to turn it off and verify it stays off after relaunch. During an ordinary app switch, drafts and forms stay in memory behind authentication. A device lock that removes data protection access, a terminated process or a relaunch clears unsaved work. The erase confirmation must never survive a trip to the background.

## Regional defaults

Before the first save, the zero total and **Settings → Default currency** show the iPhone region’s currency when available. Use **Choose currency** to override it. A first entry with an explicit code requires a choice. A conflicting currency leaves the input editable. To switch later, use **Settings → Change currency**. A region change never converts past payments or replaces the journal currency.

Date and time labels follow device preferences. “This week” and “last week” follow the calendar’s first weekday. The strip always shows seven consecutive days. Try Saturday, Sunday and Monday as week starts and compare results with “last 7 days”. Weekend queries use the regional weekend.

Quantity examples follow the measurement setting. Try **1 lb** and **16 oz** for the same item at the same total. They should show the same price per pound. Metric quantities stay metric. A bare count still means pieces.

## Run the source project

On the Home Screen, look for **Sumrise** with an orange sunrise behind a cream receipt and two green pockets. The Xcode project, scheme, QA bundle identifier and storage keys keep their original names so an update can open existing test journals.

Use a Mac with Xcode 26 or newer. Open **Evermind.xcodeproj**, select the **Evermind** scheme and pick an iPhone Simulator running iOS 17 or later. Choose **Product → Run**. To use a physical iPhone, select the same Personal Team for both **Evermind** and **SumriseWidget** under Signing & Capabilities. Keep the existing app bundle identifier to upgrade in place. The widget identifier must be the app identifier followed by .widget. Choose **Product → Test** for the iOS test targets.

**Use fictional expenses.** This development build uses a local QA database excluded from device backups. Deleting an expense also erases its history. **Settings → Journal data** contains only guarded erasure. There is no backup, restore, merge or export. The English parser and optional expense suggestions run locally. Tap the circular up arrow inside the field to submit. Verify saved item names and dates, and check the purchases behind an answer.

This release uses schema 9. Older builds may not open an upgraded journal.

## Home Screen widget

Run Sumrise once. Long press the Home Screen, choose **Edit → Add Widget**, and search for **Sumrise**. Tap the small Sundial widget anywhere to open a new expense. On the medium widget, tap the mountain for today’s entries or choose **Expense** or **Ask** below it. Opening today leaves the saved Daybook preference intact. In the Lock Screen editor, add the circular Sumrise **+** shortcut to start an expense after unlocking. Check both system appearances and try each link with the app closed and with app lock enabled. Check tinted appearance, the medium widget background and a link opened during an unsaved edit. Opening a link must never submit a draft or interrupt an open sheet. The widget only shows the date, artwork and shortcuts. All spending and questions stay inside the app. It uses no App Groups, iCloud or network service.

## Repeat quantities and item totals

When you add a familiar purchase without a quantity, saving proceeds without interruption. In the form choose **Use last quantity** to reuse an earlier measurement. An earlier amount is never applied automatically. An old electricity count in pieces does not become a kWh suggestion.

“How much have I been spending on eggs?” includes known varieties such as desi eggs. Price comparisons still require matching products.

## Trends

Open **Sumrise menu → Trends**. Monthly opens first. Choose **Weekly**, **Monthly** or **Yearly**, then tap the date to select one of the six most recent periods. Choose a category or item to see its breakdown. The comparison uses one currency. Tap the filter to change currency or find a specific item. Open the receipts to check the underlying purchases.

Weekly labels always span seven days, starting on the device’s first weekday. An ongoing week compares through the same weekday last week. Monthly and Yearly compare through the same calendar date, using the last common date for a shorter month. Earlier periods compare in full. The first figure shows the total for the comparison dates. Tap it for receipts, including the full selected period when a shorter baseline limits the comparison.

**Pace** shows cumulative confirmed spending for an ongoing period with payments on both sides and at least two points. Drag across the lines to compare days within a week or month, or months within a year. Release to return to the latest amount. Individual bills use the previous billing payment month because the payment date can move. A missing bill is shown as missing. Only comparable quantities can explain an increase through usage and average cost. For example, a PKR 450 bill for 45 kWh and a PKR 1,000 bill for 100 kWh both average PKR 10 per kWh. Fees and taxes may be included. Repeated bills, missing quantities or incompatible units limit the comparison.

A large payment with no match in the comparison period may be highlighted. It remains part of the total, category, pace and receipts. Choose a category and then a measured item to see **Price book**, its quantities, unit cost and price effects. **How calculated** explains the split.

## Shops, brands and varieties

In **New expense** or **Expense details**, tap **More details**. Both fields are optional. Enter a store, branch or brand under **Shop/Brand**. Use **Variety** for a product type such as “Free-range” or “Whole”. Existing values stay in their original fields. Prices are still grouped by item and variety, then compared across shops or brands. A pending item has both fields under **Edit details**. Shop names stay in the journal and use no location permissions. Search by item, shop, brand or variety in **All expenses**.

Try “1 L Milk (Whole) 250 at West Market” and “1 L Milk (Whole) 260 at Fresh Mart”. Open the Whole milk expense and choose **Price book** to compare the latest price per litre at each shop. Prices use the recorded date and currency. A different variety, such as “Skim”, has its own history. Untagged purchases are grouped separately. Ask “Is 1 L Milk (Whole) for 240 cheaper?” for a comparison with the last matching purchase.

**Previous purchase** shows the last matching receipt before the one you opened. When both include compatible quantities, the difference compares prices per unit. Without a quantity, open **Purchases** to see matching receipts and their totals.

Tap **Trends** in Expense details to see that item and variety for the purchase month. For entries outside the six-month window, **Recent trends** opens the current month.

Add a quantity to compare unit prices. For a shop name with digits or a more complex label, use the optional fields in the form.

## Categories and edit history

Sumrise assigns a category from the item name on this iPhone. The same rules work for older journals and new purchases. Unknown names and conflicting matches go to **Other**. Tap a saved expense, choose the category beside the purchase date and save to correct that purchase. **Automatic** returns to the suggested category. The original text, amount and other purchases with the same name stay intact.

Use **All expenses → All categories** with any date range, or ask “How much did I spend on groceries today?” Choosing an individual item replaces the category filter. If a purchase is literally named “Car”, ask about “car category” for the wider group. Questions can compare two categories. When a list mixes category and item names, request one at a time.

Water tankers and water bills belong to **Utilities**. Bottled water belongs to **Groceries**, and water equipment such as a pump or filter belongs to **Household**.

Enter “Electricity 17320” and add quantity “433” in the expense editor. Check for **433 kWh** at **40 per kWh**, with total 17,320. Older explicit “433 pcs” amounts stay as recorded. Replace the quantity with “433 kWh” to correct one. Unrelated counts such as six oranges still use pieces.

Daybook shows **Edited** when a saved value was changed or cleared. Adding a missing quantity, Shop/Brand or variety alone leaves the row unmarked. Changing the displayed category counts as a correction. Once a correction has been made, the label stays with that expense.

Open **Entry history** for a timeline of this expense. Each update lists the fields that changed. **Details added** marks a save that only filled empty fields. **Original entry** shows the captured input. Prices per unit compare the same item and variety in compatible units and the same currency.

## Test everyday tasks

Check the app switcher with locking on and off, including when a chooser or an alert is showing. No financial details should be visible. Repeat the checks with VoiceOver. Try updating yesterday’s purchase to today before noon. Change time zones and check that saved calendar dates stay the same.

The **Ledger checks** GitHub workflow accepts an empty test name for all suites. Select `periods` for the calendar, appearance, Trends and category filters, `screens` for the simplified screens and `qa` for the full core checks, unsigned iOS build, iOS unit tests and five simulator scenarios covering entry, spacing, lock, widget URLs, categories and electricity. Select `flows` for seven further simulator scenarios covering recovery, deletion, pending items, filtering and Ask. Select `journal` for device and unit checks plus six simulator scenarios for intent, the weekday dial, deletion, compact layout and keyboard behavior. A single test method name also works. See the [10,000-purchase and offline model measurements](JournalPerformance.md) for device profiling follow-up.

- With a currency set, enter “6 oranges for 170”. Expect one expense for 170 with quantity 6 pcs. A whole number like 6 in a Quantity field also means pieces. Use a unit for measurements like 1.5 kg.
- Type “Milk” and tap the arrow. The pending row should add nothing to the total. “Milk, Bread 150” should record only 150. Undo that mixed save and verify the earlier Milk row remains. Familiar names work alone. For an unfamiliar name, confirm **Save as pending** in the details sheet or tap **+** and leave the amount blank.
- Try “Milk 2 L 410” and “2 L milk 410”. Both should give 410 for 2 L. Try “Milk x 2”, “Coffee March 2026” and “Ali sent 500”. None should add spending without confirmation.
- Start a known item name in the composer or form. Suggestions fill names only. Move an expense to a different date and use **View day**. Leave a receipt hidden under the keyboard for ten seconds and check that Undo expires (allow twenty seconds with VoiceOver).
- Create two milk items without prices, one 1 L and one 2 L. Send a number, select the 2 L row and cancel. Verify the number remains in the composer. Select the row again, expand its details and correct the date, name or quantity. Saving should affect only that item.
- Type “Bought 6 oranges for 170”, press Return, add “Tea 25” and tap the arrow. Expect 195. On a US keyboard, “Milk 0,500” should stay editable with an explanation. Try “Milk 0.500” with German number formatting. An existing draft keeps the number format from when typing began.
- Open a draft that needs details. **Close** keeps the submitted note in Pending. Reopen it and use **Delete draft** to remove it permanently. Close without saving leaves the original submitted text intact and discards edits made only in the form.
- Paste a list with a purchase on each line. Check the saved and pending counts. Use **Pending** to add missing amounts. With currency set and several unpriced items, **Save & next** advances to another item. **Save price** closes the sheet.
- Start typing, tap a date or menu button once and check that only the keyboard closes. The next tap should work. Dragging the journal should lower the keyboard interactively.
- Drag left over the seven weekdays. The current total and entries should change together before you lift your finger. Drag right to return toward today. Check haptic ticks on a physical iPhone with system haptics enabled. Tapping a date should still work.
- Swipe right on the landscape for the previous day. Type a draft, dismiss the keyboard and return to today. Check the date is hidden. Tap the input again and verify the original day appears. Use **Move to Today** to change it explicitly. A question about today always refers to the actual date.
- In **All expenses**, search for an item. Only matching paid amounts contribute to each currency total. Open and close a result, clear the search and check the previous list position.
- In Daybook, All expenses, search results or Pending, swipe a row partway left and tap **Delete**. The etched bin should slide into view against a soft accent tint. Only the row contents should move. Check that the row border and surrounding list stay put. A full swipe deletes immediately. A short swipe alone leaves the row and total unchanged. Long-pressing a row also offers deletion. Verify deletion is permanent, including edits and linked records, and that other items in the same purchase list remain.

## Try a first day

Start with a fresh test ledger, English (US) number formatting and a currency with two decimal places.

1. In the Daybook input bar, enter “Bought 2L milk for 410 and bread for 150”. Tap the up arrow. On an iPhone set to the US region, the first save should use USD automatically. After saving, Daybook should show 560. The milk row should show 2 L.
2. Ask “How much did I pay for milk last time?” Look for 410 and 205 per litre. Tap the linked row to check the source. Return to Daybook.
3. In the Daybook input bar, enter “Is 1.5 L of milk for 300 cheaper?” The new rate is 200 per litre, 5 less. Close without saving. Spending should still be 560.
4. Repeat the comparison and tap **Save purchase** once. Spending should reach 860. Open **Milk → Price history** to check both prices. Ask “Is milk getting more expensive?” The newer purchase should be cheaper. Ask for the last price again. Check the new purchase appears.
5. Tap **+** for a new expense. Enter Rice and 500 g. Leave the amount blank and save as pending. Relaunch the app. Spending should still be 860. Add a price of 120 to the pending row. Expect 980 total and a rice price of 240 per kg.
6. Tap the rice row and change its quantity to 1 kg. Expect 980 total and 120 per kg. Check the original and edited quantities in the entry history. Choose **Delete expense** and verify a total of 860 after relaunch.

## Standalone lookups

Use the normal input bar for a purchase or a question. “Coffee 25” records a purchase. “How much did I spend on coffee?” opens an answer. “Coffee today” asks you to choose **Search spending** or **Add expense** before anything is recorded. Cancel should keep your words. Tap **Ask** to force read-only lookup or hold it for examples. On a result, use the pencil to edit the question in Ask mode. Try “How much did I spend on coffee today?” followed by a new lookup for “How much did I spend today?” The second result must cover all items. Typing “Tea 150” in Ask must leave the ledger untouched. **Edit question** returns the exact text in Ask mode. Tap the **Ask ×** control to leave Ask. A shelf offer typed in Ask shows only a comparison. The regular composer also offers a deliberate save. The journal has no history of new questions. Older conversations remain in the data for compatibility.

Use the Daybook input bar for purchases. A fully parsed list saves in one action with the journal currency or the regional default. Missing prices go to Pending. A number by itself requires a specific target. An ambiguous entry and a model suggestion require explicit input. No model output can directly write a purchase.

## Checks before a wider trial

- Enter “Dragon fruit” as a new item and cancel the editor. Open the row in **Pending**. Check that the item is filled in and enter only the total.
- Open a measured expense. Check **Price book** for comparable prices, **Trends** for the item’s monthly spending and **Entry history** for the original receipt and its revisions.
- Select a day in the calendar and check that it opens immediately. Enter an expense on an earlier day, check that day’s total and return to today. Ask “How much did I spend today?” while browsing an earlier day and verify the date.
- Save an unpriced item, then long-press its row and delete it. Confirm that it leaves Pending and spending is unchanged.
- Verify System, Warm paper and Dark ink. In each theme, check the sun or moon stays round and clear of the date and amount. Try a small iPhone, large accessibility text and VoiceOver. Check that the keyboard leaves the focused field and save action reachable.
- Install over an earlier QA build with the same team and identifier. Confirm that the existing spending history, appearance and currency selection are intact. Relaunch and verify original amounts, pending items and price history. Changing the default currency must leave previous purchases and calculations in their own currency.
- On a physical iPhone, verify the privacy cover in the app switcher, lock and unlock the device, and check protected file access and recovery. A Simulator alone cannot verify those protections.
