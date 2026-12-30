"""Bundle the V6 and V7 predictors into a single offline extraction lab."""
import argparse
import base64
import gzip
from pathlib import Path

from v4 import LAB, ROOT, compact, load, load_v6

REASONS = ["clear", "missing_item", "missing_price", "estimate", "share", "rate", "mixed"]
FIELDS = ["item", "paid", "bill"]


def models(root):
    directory = root / "Intelligence/V7"
    recipe = load(directory / "recipe.json")
    hashes = load(root / "Intelligence/Results/v6_evaluation.json")["v6Hashes"]
    base = load_v6(root / "Intelligence/V6", hashes, recipe["labels"])
    if base["intent"]["weights"][:2] != [0, 0]:
        raise ValueError("Expected zero V6 weight on the two omitted classifiers")

    heads = load(directory / "heads.json")
    reasons = load(directory / "reasons.json")
    spans = load(directory / "spans.json")
    cutoffs = recipe.pop("spans")
    if (heads["labels"] != recipe["labels"] or reasons["labels"] != REASONS
            or recipe["intent"]["method"] not in ("log", "linear")
            or not 0 <= recipe["event"]["weight"] <= 1
            or any(not 0 < recipe[k]["cutoff"] <= 1 for k in ("intent", "event", "ready"))
            or any(not 0 < cutoffs[k] <= 1 or not spans[k]["weights"] for k in FIELDS)):
        raise ValueError("Unsupported V7 recipe or model")
    for key, width in (("intent", 2), ("ready", 3)):
        weights = recipe[key]["weights"]
        if len(weights) != width or min(weights) < 0 or sum(weights) != 1:
            raise ValueError(f"Invalid V7 {key} weights")
    return dict(base=base, model=dict(recipe, heads=heads, reasons=reasons, spans=spans, cutoffs=cutoffs))


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "extraction.html.in").read_text(encoding="utf-8")
    for script in ("classifier", "independent_classifier", "v5_specialist", "v6_classifier", "v7_classifier"):
        html = html.replace(f"@@{script}@@", (LAB / f"{script}.js").read_text(encoding="utf-8"))
    return html.replace("@@MODELS@@", payload)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New .html file")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html":
        parser.error("Choose an .html output path")
    try:
        page = render()
        with args.output.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(page)
    except FileNotFoundError as error:
        parser.error(f"Missing {error.filename}")
    except FileExistsError:
        parser.error(f"{args.output} already exists. Choose a new output file.")
    except (ValueError, KeyError) as error:
        parser.error(f"Check the models and recipe. {error}")
    print(f"Open {args.output} in a recent browser with JavaScript enabled.")
