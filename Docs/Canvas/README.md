# Sumrise screen flows

Open [Sumrise-Canvas.html](Sumrise-Canvas.html) in a modern browser. It works offline with the included sample data. Building from source also creates **Sumrise-Trends-Compact.html**, which compares the three revised concepts at the same drawing size.

## Inspect

- **Canvas** shows the frames in each task. Drag horizontally or use the arrows. **Map** shows a shorter index of the same flows.
- Click a screen to inspect it. Select **1:1** for the full 390 × 844 CSS pixel layout, or switch back to fit. Compare opens two screens with independent selectors. On narrow phones swipe across the frame labels to see the second screen.
- Press / to search, + or − to zoom the canvas, 0 to fit, and Esc to go back. In inspection use the previous and next controls or arrow keys while the toolbar has focus.
- **Prototype** identifies existing interactive HTML. **App reference** identifies static HTML studies based on the Swift views on sumrise-journal-qa. These references illustrate the main user states and are approximate. They are not device captures. **Design option** identifies proposed changes. Screens can recur in multiple flows.
- The journal and Trends share a fictional 18 December 2026 comparison. Tap the sun or moon to switch views. In the **Sundial** flow, hold the dial and swipe vertically to preview a period, then release to select it. The original sun or moon expands into the picker and returns to the header on release or dismissal. The marker and needle follow the arc together as the total changes. Reverse direction slowly to check the selection stays steady near a boundary. The date opens the calendar. Tap the total for **All expenses** in the selected period. Check that the amount matches, then use the back button to return to the same view. Open **••• → All expenses** for the full journal. Select **By category** under the ridge and expand a category. Switch back to Entries, By day or By month to restore the chronological list. In **Expense gestures**, compare the previous day with the focused input, then swipe an expense to reveal Delete. A full swipe removes the sample entry. Edits and deletions are temporary within each frame. Native authentication, persistence and model behaviour are outside this prototype.

In **Daybook → Entries · unit prices**, a light rule separates purchases. The 18 px item name and 19 px amount share a dotted line, with 13 px details and unit prices below. Check the faded Edited label on Rice and the single-line Pocket money payment. Change Milk from 920 to 960 to see the rate change from 230 to 240 per litre. Adding a price of 360 for a dozen eggs shows 30 per piece. The other Daybook frames use the shared journal.

In **By category**, the 132 pt Soft Etched ring and full category list appear by default. Tap a segment, label or category row to lift its segment and show purchases. The label stays in place and its line follows the marker. Reduced Motion makes the change immediate. Tap again to collapse. Use the ring button on the right to hide or restore the chart without changing the open row. The adjacent **Rings** flows retain Relief and selected-only designs for comparison.

To export the interactive comparison alongside the canvas, run `python3 Docs/Canvas/src/build.py --ring-gallery /tmp/rings.html` from the repository root. Add `--etched-sizes` to compare Soft (132 pt) and Ash (116 pt) with the earlier 158 pt ring at the 390 pt reference width. The gallery uses the same fictional December data, styles and chart rendering code. Each row shows four complete Daybook screens, with Etched and Relief side by side in Paper and Ink. Use **Selected only** or **Full list** to jump between rows. Select a category in any screen to compare it across all eight. Use **1:1** to inspect the original phone size. Only Soft Etched with the full list is in the app.

In **Trends**, the Weekly, Monthly and Yearly switch shares the Daybook grouping control. Category rows carry illustrations. Select Groceries to see item rows without icons, or open **By category → Weekly items**. Drag across Pace to inspect cumulative spending and tap the total to check receipts. The separate **Category summary** option preserves the early concept and uses illustrative annual figures. In **Widgets**, tap the Sundial, mountain, Expense, Ask or circular plus to preview each destination. Inspect the adjacent frames for the corresponding app screens.

In the **Expense details** reference, use the Price book, Trends and Entry history links to open the corresponding frames. **Expense history** compares additions and corrections.

**All expenses → Optional notes** is a design option. Save the fictional pocket money note and search for “Aisha” in the sample list. The note is searchable, and its text appears only when you open the expense. This experiment lives only in the canvas.

**Category trends** uses Twin peaks by default. The mountain button beside the period switch hides or restores the chart. The app remembers this preference independently of the Daybook ring. Tap the left total to change the selected period or the right total to change the comparison. The period through today is compared with a complete earlier period, including in item drill-downs. The main Pace view retains matched dates. The canvas includes chart-off, period picker, previous January, week and year examples. Daybook drill-downs use the journal’s December data, while the dedicated comparison frames use the January sample.

The four graph examples show a shared item ledger. Twin peaks uses proportional summit heights. Sunrise compares the areas of two engraved half suns. Both use orange for higher spending, green for lower spending and neutral ink for a tie. Running totals stops at the example date. In Star chart, each star marks the largest daily amount (monthly in Yearly). Drag either line to inspect a date or use the arrow keys. Both rows use the same vertical scale. Tap the right-hand period to choose an earlier full week, month or year. Previous period follows date navigation. A custom comparison stays fixed until you reach that period or change interval. The earlier Side by side, Item mix, History and Price check studies are adjacent in the canvas. Export the interactive comparison with `python3 Docs/Canvas/src/build.py --category-gallery /tmp/category-trends.html`. The comparison uses fictional purchases through 2 or 13 January 2027, with weeks starting Sunday. Change the category, interval or date on any screen to update all four. The app’s existing Pace comparison is unchanged.

## Add an option during review

Click **+** beside the screen title. Name the new screen and choose a PNG, JPEG, WebP or an existing built-in screen. Pick an alternative or a next step. The new screen appears immediately to the right. Use the × on an addition to remove it. Screenshots retain their original colours in both themes.

Use **Save HTML** to download a standalone copy with your arrangement, images and theme. Opening this copy restores the additions. New frames remain local to the current tab until saved. The downloaded file includes any imported images, so use fictional data for files intended for sharing.

## Source workflow

Run `python3 src/build.py` from this directory. Python 3.10 or newer is recommended. The build reads local assets, including the delete icon from the app’s asset catalog, and writes the two offline HTML documents. No package install or web server is needed.

Commit the reviewed source, `screen-sources.json` and `Sumrise-Canvas.html` together. Verify with `python3 src/build.py --check`. The source fingerprints flag changes to SwiftUI files, category artwork and related calculations. Review the affected flows and edit their HTML before rebuilding. The check cannot judge visual fidelity. A saved browser copy is independent of a build from source. Save it separately to avoid overwriting your review.

- `src/flows.json` defines the order, the action for each flow and its list of screens. A screen uses `["key", "title"]`, optionally followed by `"reference"` or `"option"`. Reuse a key anywhere in this list.
- To add a static screen, add a key to `screens` in `src/reference.html` and place that key beside the original in `src/flows.json` with type `"reference"`.
- For interactive variants, see `documentFor` in `src/canvas.js`, which selects the initial state of a self-contained journal or Trends frame. Update the relevant state and add the new key to the flow. `src/build.py` aligns the comparison dates and shared purchases.
- `src/compact.css` adjusts the Trends type hierarchy, row height, spacing and icon sizes. `src/trends.js` includes the fixture and the additional grocery illustrations. `src/journal.html` carries the embedded typefaces and original category illustrations. Both font licenses are included in the build.
- The canvas shell and inspection controls live in `src/shell.html`, `src/canvas.css` and `src/canvas.js`.

Check the changed row in Ink and Paper, at 1:1 and on a narrow screen. Compare against Daybook and confirm that the category totals still match before committing a change.
