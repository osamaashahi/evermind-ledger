"""Bundle the V7 and V8 predictors into one self-contained, offline comparison."""
import argparse
import base64
import gzip
from pathlib import Path

import extraction
from v4 import LAB, ROOT, compact, load


def models(root):
    earlier = extraction.models(root)
    directory = root / "Intelligence/V8"
    recipe = load(directory / "recipe.json")
    verifier = load(directory / "verifier.json")
    reasons = load(directory / "reasons.json")
    candidates = load(directory / "candidates.json")
    ranker = load(directory / "ranker.json")
    if (recipe["labels"] != earlier["model"]["labels"] or verifier["labels"] != recipe["labels"]
            or verifier["outcomes"] != ["none", "review", "eligible"]
            or reasons["labels"] != extraction.REASONS
            or recipe["intent"]["method"] not in ("log", "linear")
            or not 0 <= recipe["fields"]["joint"] <= 1 or recipe["fields"]["context"] < 0
            or not 0 <= recipe["ready"]["confidence"] <= 1
            or not ranker["weights"] or not ranker["vocab"]
            or any(not candidates[k]["weights"] for k in extraction.FIELDS)):
        raise ValueError("Unsupported V8 recipe or model")
    for key, width in (("intent", 2), ("event", 3), ("ready", 4)):
        weights = recipe[key]["weights"]
        if (len(weights) != width or min(weights) < 0 or sum(weights) != 1
                or not 0 < recipe[key]["cutoff"] <= 1):
            raise ValueError(f"Invalid V8 {key} settings")
    for head, extra in ((verifier, 3), (reasons, 0)):
        width = len(head["labels"]) + extra
        if not head["weights"] or any(len(w) != width for w in head["weights"].values()):
            raise ValueError("Invalid V8 classifier weights")
    return dict(base=earlier["base"], v7=earlier["model"],
                v8=dict(recipe, verifier=verifier, reasons=reasons, candidates=candidates, ranker=ranker))


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "selection.html.in").read_text(encoding="utf-8")
    for script in ("classifier", "independent_classifier", "v5_specialist", "v6_classifier",
                   "v7_classifier", "v8_classifier"):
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
