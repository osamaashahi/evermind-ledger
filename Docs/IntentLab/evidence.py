"""Build a self-contained offline comparison of V6 and V6B."""
import argparse
import base64
import gzip
from pathlib import Path

from v4 import LAB, ROOT, compact, load, load_v6


def render(root=ROOT):
    directory = root / "Intelligence/V6"
    hashes = load(root / "Intelligence/Results/v6_evaluation.json")["v6Hashes"]
    labels = load(directory / "recipe.json")["labels"]
    recipe = load_v6(directory, hashes, labels)
    if recipe["intent"]["weights"][:2] != [0, 0]:
        raise ValueError("This lab requires a V6 blend with zero weight on both earlier models")
    evidence = load(directory / "evidence.json")
    config = evidence["config"]
    if (evidence["labels"] != ["ready"] or not 0 <= config["weight"] <= 1
            or not 0 < config["cutoff"] <= 1):
        raise ValueError("Unsupported V6B readiness model")

    data = compact(dict(recipe=recipe, evidence=evidence)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "evidence.html.in").read_text(encoding="utf-8")
    for script in ("classifier", "independent_classifier", "v5_specialist", "v6_classifier"):
        html = html.replace(f"@@{script}@@", (LAB / f"{script}.js").read_text(encoding="utf-8"))
    return html.replace("@@MODELS@@", payload)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New .html file")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html":
        parser.error("Choose an .html output path")
    try:
        html = render()
        with args.output.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(html)
    except FileNotFoundError as error:
        parser.error(f"Missing {error.filename}")
    except FileExistsError:
        parser.error(f"{args.output} already exists. Choose a new output file.")
    except (ValueError, KeyError) as error:
        parser.error(f"Check the models and evaluation results. {error}")
    print(f"Open {args.output} in a recent browser with JavaScript enabled.")
