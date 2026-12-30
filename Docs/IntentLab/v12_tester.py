"""Build an offline V12 transaction tester with frozen V9 to V11 alternatives."""
import argparse
import base64
import gzip
from math import isfinite
from pathlib import Path

import joint
import neural
from v4 import LAB, ROOT, compact, load


def models(root):
    earlier = joint.models(root)
    directory = root / "Intelligence/V12"
    model = load(directory / "recipe.json")["hybrid12"]
    ready = model["ready"]
    check = load(directory / "verifier.json")
    old = earlier["hybrid11"]
    if (any(model.get(k, old[k]) != old[k] for k in ("intent", "event", "fields"))
            or ready["checker"] != "full" or not 0 < ready["cutoff"] <= 1
            or any(not 0 <= ready[k] <= 1 for k in ("weight", "prior"))):
        raise ValueError("Unsupported V12 recipe")
    for key in ("gate", "rank"):
        if not check[key] or not all(isfinite(v) for v in check[key].values()):
            raise ValueError(f"Invalid verifier weights for {key}")
    return dict(earlier, hybrid12=dict(intent=old["intent"], event=old["event"], ready=ready,
                                       gate=check["gate"], rank=check["rank"]))


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "v12_tester.html.in").read_text(encoding="utf-8")
    for script in (*neural.SCRIPTS, "v10_classifier", "v11_classifier", "v12_classifier"):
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
