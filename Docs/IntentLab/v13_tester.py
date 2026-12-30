"""Build an offline V13 transaction tester with frozen V9 to V12 alternatives."""
import argparse
import base64
import gzip
from math import isfinite
from pathlib import Path

import neural
import v12_tester
from v4 import LAB, ROOT, compact, load


def models(root):
    earlier = v12_tester.models(root)
    directory = root / "Intelligence/V13"
    model = load(directory / "recipe.json")["hybrid13"]
    ready = model["ready"]
    joint = load(directory / "joint.json")
    old = earlier["hybrid12"]
    if (any(model.get(k, old[k]) != old[k] for k in ("intent", "event"))
            or ready["model"] != "full" or ready["gated"] or not 0 < ready["cutoff"] <= 1
            or any(not 0 <= ready[k] <= 1 for k in ("weight", "evidence"))):
        raise ValueError("Unsupported V13 recipe")
    for key in ("gate", "span"):
        if not joint[key] or not all(isfinite(v) for v in joint[key].values()):
            raise ValueError(f"Invalid joint weights for {key}")
    return dict(earlier, hybrid13=dict(intent=old["intent"], event=old["event"], ready=ready,
                                       gate=joint["gate"], span=joint["span"]))


def expose_evidence(source):
    """Expose intermediate V12 inputs in this build only. Run the networks once."""
    changes = (
        ("return {eligible, ranking}", "return {eligible, ranking, signals}"),
        ("let eligible = 0", "let eligible = 0, signals"),
        ("eligible = verification.eligible", "eligible = verification.eligible\n      signals = verification.signals"),
        ("return {v9, v10, hybrid11, hybrid12}", "return {v9, v10, hybrid11, hybrid12, evidence, pairs, signals}"),
    )
    for old, new in changes:
        if source.count(old) != 1:
            raise ValueError("V12 intermediate interface changed")
        source = source.replace(old, new)
    return source


def render(root=ROOT):
    data = compact(models(root)).encode("utf-8")
    payload = base64.b64encode(gzip.compress(data, compresslevel=6, mtime=0)).decode("ascii")
    html = (LAB / "v13_tester.html.in").read_text(encoding="utf-8")
    for script in (*neural.SCRIPTS, "v10_classifier", "v11_classifier", "v12_classifier", "v13_classifier"):
        source = (LAB / f"{script}.js").read_text(encoding="utf-8")
        if script == "v12_classifier":
            source = expose_evidence(source)
        html = html.replace(f"@@{script}@@", source)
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
