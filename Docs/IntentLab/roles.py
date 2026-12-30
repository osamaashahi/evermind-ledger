"""Bundle the V9 and V10 predictors into one offline message tester."""
import argparse
import base64
import gzip
from pathlib import Path

import neural
from v4 import LAB, ROOT, compact, load

# Order of the eight logits in Intelligence/v10_data.py and V10/network.cpp.
ROLES = ["paid", "bill", "quantity", "time", "identifier", "rate", "estimate", "other"]


def models(root):
    earlier = neural.models(root)
    directory = root / "Intelligence/V10"
    recipe = load(directory / "recipe.json")["v10"]
    vocab = load(directory / "vocabulary.json")
    if (recipe["labels"] != earlier["v9"]["labels"]
            or recipe["intent"]["method"] not in ("log", "linear")
            or not 0 <= recipe["event"]["prior"] <= 1
            or not 0 <= recipe["ready"]["confidence"] <= 1
            or any(not 0 <= recipe["fields"][k] <= 1 for k in ("item", "amount"))
            or not 0 <= recipe["fields"]["role"] <= 2
            or any(not 0 < recipe[k]["cutoff"] <= 1 for k in ("intent", "event", "ready"))):
        raise ValueError("Unsupported V10 recipe")
    for head, width in (("intent", 2), ("ready", 4)):
        weights = recipe[head]["weights"]
        if len(weights) != width or min(weights) < 0 or abs(sum(weights) - 1) > 1e-9:
            raise ValueError(f"Invalid V10 {head} weights")
    if (sorted(vocab.values()) != list(range(len(vocab)))
            or any(f"type:{i}" not in vocab for i in range(4))):
        raise ValueError("Invalid V10 vocabulary")

    # Three width-40 convolutions, pooled and local outputs, then embeddings.
    width = 40
    count = 3 * (3 * width + 1) * width + (2 * width + 1) * 32 + (width + 1) * 13 + len(vocab) * width
    networks = []
    for seed in (1009, 1021):
        weights = (directory / f"neural_{seed}.bin").read_bytes()
        if len(weights) != count * 4:
            raise ValueError(f"Unexpected V10 parameter count for seed {seed}")
        networks.append(base64.b64encode(weights).decode("ascii"))
    return dict(earlier, v10=dict(recipe, vocab=vocab, networks=networks, roles=ROLES))


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "roles.html.in").read_text(encoding="utf-8")
    for script in (*neural.SCRIPTS, "v10_classifier"):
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
