"""Invented examples for V9 amount eligibility, independent of evaluation data."""
import json
from pathlib import Path
import shutil
import subprocess
import unittest

import v6_model
from v9_guard import safe_amount

ORDINARY = (
    "Lamp $27", "I bought a mug for 5.", "Tea 2.50", "Paid 3,60 for juice",
    "Movie £11, including tax", "Delivery 0.90€", "Bike 1,250.95", "Bike 1.250,95",
    "Bike 1,250", "Frame 1.250", "Van 1,250,000.50", "Van 1.250.000,50",
    "🌼 Flowers 8.95", "Spent €\u00a010.45 on food.", "Coffee ($4.10)", "Bag 42 USD",
)
UNSAFE = (
    "Tea $.50", "Tea ,50", "Paid 12..50 for food", "Juice 12,3,4", "Oil 4.5.67",
    "Bus 12,,", "Juice 1.2,03", "Paid − $9 for cake", "Refund -$7", "Film + £ 4",
    "Bus 8€−", "Bus ¥-6", "Spent 7k on tools", "Paid 4M for a car", "Paid 1e3 for a car",
    "Tax 4 %", "Tax 4€%", "Fee %4", "Tip 5‰", "Tax 4％", "Tax 4٪", "Tip 5‱",
    "Soup 1/2", "Soup 1½", "Soup ½", "Tax 8⁄", "Parking 90/day", "Fare /$5",
    "Tea 5\u200bk", "Tea 5²", "Tea 5\u0301", "Soda 5_00", "Coffee 4 and cake 8",
)
# These valid-looking formats are intentionally withheld. The source tokenizer
# cannot establish a complete unambiguous price for them under the V9 contract.
CONSERVATIVE = (
    "Spare part USD42", "Rice 8EUR", "Shoes ７５", "Tickets 1,20,000",
    "Shoes ٧٥", "Coffee,4", "Skates - 75", "Tea 2...",
)


class AmountGuardTests(unittest.TestCase):
    def test_source_notation(self):
        for text in ORDINARY + UNSAFE + CONSERVATIVE:
            with self.subTest(text=text):
                self.assertEqual(safe_amount(text), text in ORDINARY)
                if safe_amount(text):
                    self.assertTrue(v6_model.single_number(text))

    @unittest.skipUnless(shutil.which("node"), "Node is optional for browser parity")
    def test_browser_parity(self):
        lab = Path(__file__).resolve().parents[1] / "Docs" / "IntentLab"
        scripts = [(lab / file).read_text(encoding="utf8")
                   for file in ("v6_classifier.js", "v9_guard.js")]
        scripts.append("const cases = JSON.parse(require('fs').readFileSync(0, 'utf8'));")
        scripts.append("process.stdout.write(JSON.stringify(cases.map(safeAmount)))")
        cases = ORDINARY + UNSAFE + CONSERVATIVE
        data = subprocess.check_output(["node", "-e", "\n".join(scripts)],
                                       input=json.dumps(cases).encode())
        self.assertEqual(json.loads(data), [safe_amount(text) for text in cases])
