"""Build the offline Evermind V4 comparison from frozen models and aggregate results."""
import argparse
import hashlib
import json
from pathlib import Path

LAB = Path(__file__).resolve().parent
ROOT = LAB.parents[1]
PATHS = {
    "v2": "EvermindTests/IntentResearch/Assets/IntentV2.json",
    "public": "Intelligence/V3/public.json",
    "combined": "Intelligence/V3/combined.json",
    "v4": "Intelligence/V4/model.json",
    "v4b": "Intelligence/V4/model-b.json",
}
GROUPS = ("blind", "followup", "fresh", "heldout", "banking", "language", "answers", "sentences",
          "hardware", "previous", "public", "regression")
SUBGROUPS = ("challenge", "mobile", "everyday", "pairs")
PRICES = ("language_stated", "language_missing")
COUNTS = ("captured", "false", "missed", "held", "abstain")


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def compact(value):
    # Do not let a vocabulary entry close the inline script element.
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":")).replace("<", r"\u003c")


def summarize(report, models):
    """Embed only the measurements used in the lab. Never copy row IDs or examples."""
    result = {}
    sections = [("aggregate", ("oldFixed",)), ("groups", GROUPS), ("subgroups", SUBGROUPS + PRICES)]
    if "independent" in models:
        sections.append(("development", ("original", "extra")))
    for section, keys in sections:
        for key in keys:
            group = result[key] = {}
            sizes = set()
            for arm, model in models.items():
                run = report[section][key][arm]
                if run["cutoff"] != model["cutoff"]:
                    raise ValueError(f"{key} / {arm} has a stale cutoff")
                fields = (*COUNTS, "correct") if "correct" in run else COUNTS
                values = group[arm] = {name: run[name] for name in fields}
                purchases = values["captured"] + values["missed"]
                others = values["false"] + values["held"]
                sizes.add((purchases, others, "correct" in run))
                if (any(type(v) is not int or v < 0 for v in values.values())
                        or not purchases + others or values["abstain"] > purchases + others
                        or values.get("correct", 0) > purchases + others):
                    raise ValueError(f"Invalid counts for {key} / {arm}")
            if len(sizes) != 1:
                raise ValueError(f"Unmatched sample sizes or labels for {key}")
    for arm in models:
        for name in COUNTS:
            if sum(result[key][arm][name] for key in GROUPS if key not in ("blind", "followup")) != result["oldFixed"][arm][name]:
                raise ValueError(f"Groups do not match oldFixed / {arm} / {name}")
            if sum(result[key][arm][name] for key in SUBGROUPS) != result["previous"][arm][name]:
                raise ValueError(f"Subgroups do not match previous / {arm} / {name}")
    return result


def render(root=ROOT, independent_weights=None):
    models = {arm: load(root / path) for arm, path in PATHS.items()}
    labels = models["v2"]["labels"]
    for arm, model in models.items():
        if (model["labels"] != labels or len(labels) != 10 or labels[0] != "purchase"
                or model["features"] != "mixed" or model.get("common") or not 0 <= model["cutoff"] <= 1):
            raise ValueError(f"Incompatible {arm} labels or purchase threshold")
    report_name = "independent_evaluation" if independent_weights else "v4b_evaluation"
    report = load(root / f"Intelligence/Results/{report_name}.json")
    if independent_weights:
        raw = independent_weights.read_bytes()
        if hashlib.sha256(raw).hexdigest() != report["modelSha256"]:
            raise ValueError("Expected the original independent model_weights.json")
        independent = json.loads(raw)
        if independent["labels"] != labels or independent["other_threshold"] != 0.5:
            raise ValueError("Incompatible independent labels or thresholds")
        models["independent"] = dict(independent, cutoff=independent["purchase_threshold"])
    metrics = summarize(report, models)
    html = (LAB / "v4.html.in").read_text(encoding="utf-8")
    for key, path in (("STYLE", "v4.css"), ("CLASSIFIER", "classifier.js"), ("VIEW", "v4.js")):
        html = html.replace(f"@@{key}@@", (LAB / path).read_text(encoding="utf-8"))
    extra = (LAB / "independent_classifier.js").read_text(encoding="utf-8") if independent_weights else ""
    html = html.replace("@@EXTRA_CLASSIFIER@@", extra).replace("@@REPORT@@", report_name)
    html = html.replace("@@STUDY@@", "Independent comparison" if independent_weights else "Version 4")
    return html.replace("@@METRICS@@", compact(metrics)).replace("@@MODELS@@", compact(models))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New .html file")
    parser.add_argument("--independent-weights", type=Path, help="frozen model_weights.json from the submission")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html":
        parser.error("Choose an .html output path")
    try:
        html = render(independent_weights=args.independent_weights)
        with args.output.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(html)
    except FileNotFoundError as error:
        parser.error(f"Missing {error.filename}")
    except FileExistsError:
        parser.error(f"{args.output} already exists. Choose a new output file.")
    except (ValueError, KeyError) as error:
        parser.error(f"Check the models and evaluation results. {error}")
    print(f"Open {args.output} in a browser with JavaScript enabled.")
