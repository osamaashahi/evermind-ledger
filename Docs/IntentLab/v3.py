"""Build the offline V2 and V3 comparison from the frozen research outputs."""
import argparse
import json
from pathlib import Path

LAB = Path(__file__).resolve().parent
ROOT = LAB.parents[1]
ARMS = ("v2", "public", "combined")
GROUPS = ("fresh", "heldout", "banking", "language", "answers", "sentences",
          "hardware", "previous", "public", "regression")
FIELDS = ("cutoff", "captured", "missed", "false", "held")


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def compact(value):
    # Text features in the vocabulary can contain arbitrary characters.
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":")).replace("<", r"\u003c")


def summarize(measurements, models):
    """Keep aggregate counts only. In particular, omit the evaluation row IDs."""
    result = {}
    for name in GROUPS:
        group = result[name] = {}
        totals = set()
        for arm in ARMS:
            run = measurements[name][arm]
            if models[arm]["cutoff"] != run["cutoff"]:
                raise ValueError(f"{name} / {arm} has a stale cutoff")
            values = group[arm] = {k: run[k] for k in (*FIELDS, "abstain")}
            if "correct" in run:
                values["correct"] = run["correct"]
            if arm != "v2":
                control = run["atV2Cutoff"]
                if control["cutoff"] != models["v2"]["cutoff"]:
                    raise ValueError(f"{name} / {arm} has a stale control")
                values["fixed"] = {k: control[k] for k in FIELDS}
                values["changes"] = {
                    kind: {action: len(changes[action]) for action in ("corrected", "regressed")}
                    for kind, changes in run["comparedWithV2"].items()
                }
            for counts in (values, values.get("fixed", values)):
                totals.add((counts["captured"] + counts["missed"], counts["held"] + counts["false"]))
        if len(totals) != 1 or (0, 0) in totals:
            raise ValueError(f"Unmatched sample sizes for {name}")
    return result


def render(root=ROOT):
    research = root / "Intelligence"
    results = research / "Results"
    paths = {"v2": root / "EvermindTests/IntentResearch/Assets/IntentV2.json"}
    paths.update({arm: research / "V3" / f"{arm}.json" for arm in ARMS[1:]})
    models = {arm: load(path) for arm, path in paths.items()}
    validation = load(results / "v3_validation.json")
    training = {k: validation[k] for k in ("development", "publicPurchases", "syntheticMessages")}
    training["base"] = validation["public"]["training"] - training["publicPurchases"]
    if validation["combined"]["training"] != validation["public"]["training"] + training["syntheticMessages"]:
        raise ValueError("The reported training counts disagree")
    for arm, model in models.items():
        if (model["features"] != "mixed" or model["labels"] != models["v2"]["labels"]
                or model["labels"][0] != "purchase" or len(model["labels"]) != 10):
            raise ValueError(f"Incompatible {arm} weights")
        if arm != "v2":
            stats = validation[arm]
            candidate = stats["candidates"][stats["selected"]]
            if (candidate["route"]["cutoff"] != model["cutoff"]
                    or stats["features"] != len(model["weights"])):
                raise ValueError(f"Rebuild {arm} and its validation report together")
    metrics = summarize(load(results / "v3_evaluation.json"), models)
    template = (LAB / "v3.html.in").read_text(encoding="utf-8")
    for key, filename in (("STYLE", "v3.css"), ("CLASSIFIER", "classifier.js"), ("VIEW", "v3.js")):
        template = template.replace(f"@@{key}@@", (LAB / filename).read_text(encoding="utf-8"))
    return template.replace("@@TRAINING@@", compact(training)).replace(
        "@@METRICS@@", compact(metrics)).replace("@@MODELS@@", compact(models))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New .html file")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html":
        parser.error("Choose an .html output path")
    try:
        html = render()
    except FileNotFoundError as error:
        parser.error(f"Missing {error.filename}. Run v3_train.py and v3_evaluate.py first.")
    with args.output.open("x", encoding="utf-8", newline="\n") as stream:
        stream.write(html)
    print(f"Open {args.output} in a browser with JavaScript enabled.")
