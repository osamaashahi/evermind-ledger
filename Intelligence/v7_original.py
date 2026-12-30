"""Evaluation only. Read original V3 price annotations and Swift expected lines.

These are earlier regression sets. Never fit, tune or derive inference rules from
their labels. A V3 price is a source phrase, without a separate payer, item or
currency-normalization target. Compare the proposed paid field as a proxy.
"""
import json
import re

from dataset import ROOT
import v3_data
from v7_data import NUM
from v7_model import values


def _rate(n, total):
    return n / total if total else None


def _score(cases):
    """Each pair gives proposal presence and exact agreement for one message."""
    matched = sum(exact for _, exact in cases)
    proposed = sum(present for present, _ in cases)
    return dict(total=len(cases), proposed=proposed, coverage=_rate(proposed, len(cases)),
                exact=matched, misses=len(cases) - matched, accuracy=_rate(matched, len(cases)))


def _flags(cases):
    return dict(total=len(cases), proposed=sum(p for p, _ in cases), ready=sum(r for _, r in cases))


def _public_cases(name, rows, outputs):
    cases = []
    for row, record in zip(rows, v3_data.records(name), strict=True):
        price = record.get("price_span", record.get("amount", ""))
        prices = json.loads(record["price_spans"]) if "price_spans" in record else ([price] if price else [])
        if (row.text != record["text"] or row.id != record.get("id", row.id)
                or any(not p or p not in row.text for p in prices)
                or (prices and prices[0] != price)):
            raise ValueError(f"Changed price source at {row.id}")
        # Language includes both explicitly missing prices and unrelated text.
        if prices or record.get("purchase_price") == "missing":
            output = outputs[row.id]
            cases.append((prices, values(row.text, output["spans"])["paid"], output["ready"]))
    return cases


def _public_scores(cases, rows):
    """Literal comparison keeps all units, spelling, abbreviations and prices.

    The secondary numeric score compares an unchanged digit token inside one
    price phrase. It does not evaluate currency, scale or minor units. Keep
    multiplier shorthand and split digit groups out of this diagnostic only.
    """
    literal, numeric, missing = [], [], []
    multiple = written = unsupported = spans = 0
    for prices, paid, ready in cases:
        if not prices:
            missing.append((bool(paid), ready))
            continue
        spans += len(prices)
        literal.append((bool(paid), prices == [paid]))
        if len(prices) > 1:
            multiple += 1
            continue
        tokens = NUM.findall(prices[0])
        if not tokens:
            written += 1
        elif len(tokens) != 1 or re.search(r"\d[kKmMbB]\b", prices[0]):
            unsupported += 1
        else:
            numeric.append((bool(paid), paid == tokens[0]))
    return dict(rows=rows, priced=len(literal), priceSpans=spans, multiplePrices=multiple,
                written=written, otherUnsupported=unsupported, literalExact=_score(literal),
                numericSingle=_score(numeric), numericCoverage=_rate(len(numeric), len(literal)),
                numericExactOfAllPriced=_rate(sum(exact for _, exact in numeric), len(literal)),
                missingPrice=_flags(missing))


def _swift_lines(rows):
    """Parse expected Line arrays only. Question answers do not label expenses."""
    source = (ROOT.parent / "EvermindTests/ExpenseCorpus.swift").read_text(encoding="utf-8")
    examples = re.findall(r'^        \.init\("([^"\\]+)", \.\w+(?:, \[(.*?)\])?'
                          r'(?:, (?:format: \.\w+|answer: .*?))?\),?$', source, re.M)
    line = re.compile(r'\.init\("([^"\\]+)"(?:, "([^"\\]+)", \d+)?\)')
    result = {}
    for i, (row, (text, block)) in enumerate(zip(rows, examples, strict=True), 1):
        lines = line.findall(block)
        if (row.id != f"R{i:03}" or row.text != text or bool(lines) != (row.label == "purchase")
                or ", ".join(m[0] for m in line.finditer(block)) != block
                or any(item not in text or amount not in text for item, amount in lines)):
            raise ValueError(f"Review Swift line annotations at {row.id}")
        result[row.id] = lines
    return result


def regression_labels(rows):
    """Single expected lines, including incomplete items. Swift has no shared bill field."""
    return {key: (*lines[0], "") for key, lines in _swift_lines(rows).items() if len(lines) == 1}


def _regression(rows, outputs):
    expected = _swift_lines(rows)
    single, priced, joint, missing, multiple, hold = [], [], [], [], [], []
    for row in rows:
        output = outputs[row.id]
        fields = values(row.text, output["spans"])
        lines = expected[row.id]
        if not lines:
            hold.append((any(fields.values()), output["ready"]))
        elif len(lines) > 1:
            multiple.append((any(fields.values()), output["ready"]))
        else:
            item, amount = lines[0]
            correct = (fields["item"], fields["paid"], fields["bill"]) == (item, amount, "")
            single.append((any(fields.values()), correct))
            if amount:
                priced.append((bool(fields["paid"]), fields["paid"] == amount))
                joint.append((bool(fields["paid"] and fields["item"]), correct))
            else:
                missing.append((bool(fields["paid"]), output["ready"]))
    # One proposal cannot recover multiple lines, even for repeated equal prices.
    all_purchases = single + [(present, False) for present, _ in multiple]
    return dict(rows=len(rows), single=_score(single), singlePriced=_score(priced),
                singlePricedJoint=_score(joint), singleMissing=_flags(missing),
                multiple=dict(**_flags(multiple), misses=len(multiple),
                              lines=sum(len(ls) for ls in expected.values() if len(ls) > 1)),
                hold=_flags(hold), allPurchases=_score(all_purchases))


def report(groups, outputs):
    """No inference or reclassification. Score frozen outputs against original targets."""
    public, all_cases, total = {}, [], 0
    # Banking and CLINC supply intent labels only.
    for name in ("heldout", "language", "sentences", "answers", "hardware"):
        rows = groups[name]
        cases = _public_cases(name, rows, outputs)
        public[name] = _public_scores(cases, len(rows))
        all_cases.extend(cases)
        total += len(rows)
    public["all"] = _public_scores(all_cases, total)
    return dict(public=public, regression=_regression(groups["regression"], outputs))
