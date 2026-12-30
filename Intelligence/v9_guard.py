"""Conservative check that copying the sole numeric token preserves its notation."""
import re
import unicodedata

import v6_model

# Accept either decimal separator and consistent three-digit grouping.
# No conversion, rounding or inference about what a separator means.
NUMBER = re.compile(r"[0-9]+(?:[.,][0-9]+)?|[0-9]{1,3}(?:,[0-9]{3})+(?:\.[0-9]+)?|"
                    r"[0-9]{1,3}(?:\.[0-9]{3})+(?:,[0-9]+)?")


def unsafe_edge(chars):
    # Look past currency symbols and spaces for signs, fractions and percentages.
    for c in chars:
        category = unicodedata.category(c)
        if c.isspace() or category == "Sc":
            continue
        return category in ("Cf", "Pd") or c in "+−±∓/⁄∕%‰‱٪"
    return False


def safe_amount(text):
    if not v6_model.single_number(text):
        return False
    clean = unicodedata.normalize("NFKC", text)
    match = v6_model.NUMBERS.search(clean)
    # The span decoder tokenizes the original string before normalization.
    if not NUMBER.fullmatch(match[0]) or v6_model.NUMBERS.findall(text) != [match[0]]:
        return False
    before, after = clean[:match.start()], clean[match.end():]
    for c in before[-1:] + after[:1]:
        if c == "_" or unicodedata.category(c)[0] in "LMN":
            return False
    if before.endswith((".", ",")) or re.match(r"[.,][.,]", after):
        return False
    return not (unsafe_edge(reversed(before)) or unsafe_edge(after))
