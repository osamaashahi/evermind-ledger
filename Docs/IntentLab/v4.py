"""Build the offline Evermind V4, V5 or V6 comparison from frozen models and aggregate results."""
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
V6_COMPONENTS = ["v4b", "retrained", "lexical6", "multiview6", "heads"]


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def compact(value):
    # Do not let a vocabulary entry close the inline script element.
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":")).replace("<", r"\u003c")


def load_v6(directory, hashes, labels):
    components = {}
    for name in ("multiview", "lexical", "heads", "recipe"):
        path = directory / (name + ".json")
        raw = path.read_bytes()
        if hashlib.sha256(raw).hexdigest() != hashes[path.name]:
            raise ValueError(f"V6 {path.name} does not match the evaluation")
        components[name] = json.loads(raw)
        if components[name]["labels"] != labels:
            raise ValueError(f"Incompatible V6 {name} labels")
    recipe = components.pop("recipe")
    intent = recipe["intent"]
    weights = intent["weights"]
    if (recipe["components"] != V6_COMPONENTS or intent["method"] not in ("log", "linear")
            or len(weights) != len(V6_COMPONENTS) or min(weights) < 0 or sum(weights) != 1
            or any(not 0 < recipe[key]["cutoff"] <= 1 for key in ("intent", "event", "ready"))
            or components["lexical"]["features"] != "mixed" or components["lexical"].get("common")
            or components["multiview"]["other_threshold"] != 0.5):
        raise ValueError("Unsupported V6 recipe or model")
    return dict(recipe, cutoff=intent["cutoff"], **components)


def layer_counts(report, metrics, model):
    layers = {}
    for key in ("blind6", "layeredDev"):
        group = layers[key] = {}
        total = sum(metrics[key]["v6"][field] for field in COUNTS[:4])
        for task in ("event", "ready"):
            run = report["layers"][key][task]
            counts = group[task] = {field: run[field] for field in COUNTS[:4]}
            if (run["cutoff"] != model[task]["cutoff"] or sum(counts.values()) != total
                    or any(type(v) is not int or v < 0 for v in counts.values())):
                raise ValueError(f"Invalid counts or cutoff for {key} / {task}")
        for field in ("false", "missed"):
            if group["ready"]["captured"] + group["ready"][field] > group["event"]["captured"] + group["event"][field]:
                raise ValueError(f"Readiness exceeds recognized purchases for {key}")
    return layers


def summarize(report, models):
    """Embed only the measurements used in the lab. Never copy row IDs or examples."""
    result = {}
    sections = [("aggregate", ("oldFixed",)), ("groups", GROUPS), ("subgroups", SUBGROUPS + PRICES)]
    if "independent" in models:
        sections.append(("development", ("original", "extra")))
    if "v5" in models:
        sections.extend((("aggregate", ("priorAll", "priorIntents")), ("groups", ("unseen",)),
                         ("development", ("validation",))))
    if "v6" in models:
        sections.extend((("aggregate", ("priorV6",)), ("groups", ("blind6",)),
                         ("development", ("layeredDev",))))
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
            if "v5" in models and sum(result[key][arm][name] for key in GROUPS) != result["priorAll"][arm][name]:
                raise ValueError(f"Groups do not match priorAll / {arm} / {name}")
            if "v6" in models and result["priorAll"][arm][name] + result["unseen"][arm][name] != result["priorV6"][arm][name]:
                raise ValueError(f"Groups do not match priorV6 / {arm} / {name}")
            if sum(result[key][arm][name] for key in SUBGROUPS) != result["previous"][arm][name]:
                raise ValueError(f"Subgroups do not match previous / {arm} / {name}")
    if "v6" in models:
        result["layers"] = layer_counts(report, result, models["v6"])
    return result


def render(root=ROOT, independent_weights=None, v5=False, v6=False):
    v5 = v5 or v6
    models = {arm: load(root / path) for arm, path in PATHS.items()}
    if v5:
        if not independent_weights:
            raise ValueError("V5 and V6 require --independent-weights")
        first = load(root / "EvermindTests/IntentResearch/Assets/IntentModel.json")
        models = {"v1": first, **models}
    labels = models["v2"]["labels"]
    for arm, model in models.items():
        if (model["labels"] != labels or len(labels) != 10 or labels[0] != "purchase"
                or model["features"] != "mixed" or model.get("common") or not 0 <= model["cutoff"] <= 1):
            raise ValueError(f"Incompatible {arm} labels or purchase threshold")
    report_name = "independent_evaluation" if independent_weights else "v4b_evaluation"
    if v5:
        report_name = "v6_evaluation" if v6 else "v5_evaluation"
    report = load(root / f"Intelligence/Results/{report_name}.json")
    if independent_weights:
        raw = independent_weights.read_bytes()
        if hashlib.sha256(raw).hexdigest() != report["modelSha256"]:
            raise ValueError("Expected the original independent model_weights.json")
        independent = json.loads(raw)
        if independent["labels"] != labels or independent["other_threshold"] != 0.5:
            raise ValueError("Incompatible independent labels or thresholds")
        models["independent"] = dict(independent, cutoff=independent["purchase_threshold"])
    if v5:
        directory = root / "Intelligence/V5"
        retrained_raw = (directory / "retrained.json").read_bytes()
        specialist_raw = (directory / "expanded.json").read_bytes()
        recipe_raw = (directory / "recipe.json").read_bytes()
        if (hashlib.sha256(retrained_raw).hexdigest() != report["retrainedSha256"]
                or hashlib.sha256(specialist_raw).hexdigest() != report["specialistSha256"]
                or hashlib.sha256(recipe_raw).hexdigest() != report["recipeSha256"]):
            raise ValueError("V5 classifier weights do not match the evaluation")
        retrained = json.loads(retrained_raw)
        recipe = json.loads(recipe_raw)
        specialist = json.loads(specialist_raw)
        if retrained["labels"] != labels or retrained["other_threshold"] != 0.5:
            raise ValueError("Incompatible retrained labels or thresholds")
        if (recipe["labels"] != labels or recipe["method"] != "log" or recipe["mode"] != "reduce"
                or recipe["expert"] != "expanded" or specialist["labels"][0] != "purchase"
                or not set(specialist["labels"]) <= set(labels)):
            raise ValueError("Unsupported V5 recipe or specialist")
        models["retrained"] = dict(retrained, cutoff=retrained["purchase_threshold"])
        models["v5"] = dict(recipe, weights=specialist)
    if v6:
        models["v6"] = load_v6(root / "Intelligence/V6", report["v6Hashes"], labels)
    metrics = summarize(report, models)
    html = (LAB / "v4.html.in").read_text(encoding="utf-8")
    for key, path in (("STYLE", "v4.css"), ("CLASSIFIER", "classifier.js"), ("VIEW", "v4.js")):
        html = html.replace(f"@@{key}@@", (LAB / path).read_text(encoding="utf-8"))
    extra = (LAB / "independent_classifier.js").read_text(encoding="utf-8") if independent_weights else ""
    if v5:
        extra += "\n" + (LAB / "v5_specialist.js").read_text(encoding="utf-8")
        version = 6 if v6 else 5
        html = html.replace("Docs/IntentV4.md", f"Docs/IntentV{version}.md").replace("@@STUDY@@", f"Version {version}")
    if v6:
        extra += "\n" + (LAB / "v6_classifier.js").read_text(encoding="utf-8")
    html = html.replace("@@EXTRA_CLASSIFIER@@", extra).replace("@@REPORT@@", report_name)
    html = html.replace("@@STUDY@@", "Independent comparison" if independent_weights else "Version 4")
    return html.replace("@@METRICS@@", compact(metrics)).replace("@@MODELS@@", compact(models))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New .html file")
    parser.add_argument("--independent-weights", type=Path, help="frozen model_weights.json from the submission")
    versions = parser.add_mutually_exclusive_group()
    versions.add_argument("--v5", action="store_true", help="include V1, the retrained model and V5")
    versions.add_argument("--v6", action="store_true", help="include all V5 models and V6 with both additional decisions")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html":
        parser.error("Choose an .html output path")
    try:
        html = render(independent_weights=args.independent_weights, v5=args.v5, v6=args.v6)
        with args.output.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(html)
    except FileNotFoundError as error:
        parser.error(f"Missing {error.filename}")
    except FileExistsError:
        parser.error(f"{args.output} already exists. Choose a new output file.")
    except (ValueError, KeyError) as error:
        parser.error(f"Check the models and evaluation results. {error}")
    print(f"Open {args.output} in a browser with JavaScript enabled.")
