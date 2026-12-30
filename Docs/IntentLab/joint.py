"""Bundle a private, offline tester for the V9, V10 and V11 hybrid models."""
import argparse
import base64
import gzip
from math import isfinite
from pathlib import Path

import neural
import roles
from v4 import LAB, ROOT, compact, load


def models(root):
    earlier = roles.models(root)
    directory = root / "Intelligence/V11"
    recipe = load(directory / "recipe.json")["hybrid11"]
    vocab = load(directory / "vocabulary.json")
    verifier = load(directory / "verifier.json")["weights"]
    mixture = recipe["intent"]["weights"]
    if (recipe["labels"] != earlier["v10"]["labels"]
            or recipe["intent"]["method"] not in ("log", "linear")
            or len(mixture) != 2 or min(mixture) < 0 or abs(sum(mixture) - 1) > 1e-9
            or not 0 <= recipe["event"]["prior"] <= 1
            or any(not 0 <= recipe["ready"][k] <= 1 for k in ("aux", "prior", "checker"))
            or any(not 0 <= recipe["fields"][k] <= 1 for k in ("item", "amount"))
            or not 0 <= recipe["fields"]["role"] <= 2
            or any(not 0 < recipe[k]["cutoff"] <= 1 for k in ("intent", "event", "ready"))):
        raise ValueError("Unsupported V11 recipe")
    if (sorted(vocab.values()) != list(range(len(vocab)))
            or any(f"type:{i}" not in vocab for i in range(4))
            or not verifier or not all(isfinite(x) for x in verifier.values())):
        raise ValueError("Invalid V11 vocabulary or verifier")
    width = 40
    count = 3 * (3 * width + 1) * width + (2 * width + 1) * 35 + (width + 1) * 25 + len(vocab) * width
    networks = []
    for seed in (1103, 1123):
        weights = (directory / f"neural_{seed}.bin").read_bytes()
        if len(weights) != count * 4:
            raise ValueError(f"Unexpected V11 parameter count for seed {seed}")
        networks.append(base64.b64encode(weights).decode("ascii"))
    return dict(earlier, hybrid11=dict(recipe, vocab=vocab, networks=networks, verifier=verifier))


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "joint.html.in").read_text(encoding="utf-8")
    for script in (*neural.SCRIPTS, "v10_classifier", "v11_classifier"):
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
