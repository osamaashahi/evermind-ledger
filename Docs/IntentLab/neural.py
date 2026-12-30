"""Bundle V8 and V9 into an offline comparison with no input data or training code."""
import argparse
import base64
import gzip
from pathlib import Path

import selection
from v4 import LAB, ROOT, compact, load

SCRIPTS = ("classifier", "independent_classifier", "v5_specialist", "v6_classifier",
           "v7_classifier", "v8_classifier", "v9_guard", "v9_classifier")


def models(root):
    earlier = selection.models(root)
    directory = root / "Intelligence/V9"
    recipe = load(directory / "recipe.json")["v9"]
    vocab = load(directory / "vocabulary.json")
    check = load(directory / "check.json")
    if (recipe["labels"] != earlier["v8"]["labels"]
            or recipe["intent"]["method"] not in ("log", "linear")
            or not 0 <= recipe["event"]["prior"] <= 1
            or not 0 <= recipe["ready"]["confidence"] <= 1
            or any(not 0 <= recipe["fields"][k] <= 1 for k in ("item", "amount"))
            or any(not 0 < recipe[k]["cutoff"] <= 1 for k in ("intent", "event", "ready"))):
        raise ValueError("Unsupported V9 recipe")
    for head, width in (("intent", 2), ("ready", 4)):
        weights = recipe[head]["weights"]
        if len(weights) != width or min(weights) < 0 or abs(sum(weights) - 1) > 1e-9:
            raise ValueError(f"Invalid V9 {head} weights")
    if (not vocab or sorted(vocab.values()) != list(range(len(vocab)))
            or any(f"type:{i}" not in vocab for i in range(4))
            or not check["weights"] or any(len(row) != 1 for row in check["weights"].values())):
        raise ValueError("Invalid V9 vocabulary or verifier")

    # Match V9/network.cpp. The network has two 40-wide convolutions,
    # sentence and token classifiers, and one embedding per feature.
    width = 40
    parameters = 2 * (3 * width + 1) * width + (2 * width + 1) * 24 + (width + 1) * 5 + len(vocab) * width
    networks = []
    for seed in (907, 947):
        weights = (directory / f"neural_{seed}.bin").read_bytes()
        if len(weights) != parameters * 4:
            raise ValueError(f"Unexpected V9 parameter count for seed {seed}")
        networks.append(base64.b64encode(weights).decode("ascii"))
    return dict(earlier, v9=dict(recipe, vocab=vocab, check=check, networks=networks))


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "neural.html.in").read_text(encoding="utf-8")
    for script in SCRIPTS:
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
