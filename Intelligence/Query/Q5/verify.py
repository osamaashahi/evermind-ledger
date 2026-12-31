"""Verify the selected fit and its development rollouts before benchmark access."""
import json
from pathlib import Path
import tempfile

from pipeline import Data, HERE, OUT, digest, evaluate, rank, report


def verify():
    run = json.loads((HERE / "training.json").read_text(encoding="utf-8"))
    fits = [r for r in run["ranked"] if "fit" in r]
    if sorted(run["ranked"], key=rank) != run["ranked"] or fits[0]["name"] != run["selected"]:
        raise ValueError("Frozen selection order changed")
    winner = fits[0]
    if digest(HERE / "weights.json") != winner["sha256"] or digest(HERE.parent / "Q4/weights.json") != run["advisor"]:
        raise ValueError("Model or Q4 advisor differs from frozen selection")
    if (HERE / "ranking.md").read_text(encoding="utf-8") != report(run):
        raise ValueError("Ranking does not match training manifest")
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        directory = Path(tmp)
        data = Data(directory)
        for batch in run["data"]["rounds"]:
            data.augment(batch["index"], batch["counts"], batch["seed"])
            data.manifest["rounds"][-1]["source"] = batch["source"]
        if data.manifest != run["data"]:
            raise ValueError("Q5 data or benchmark hash changed")
        replay = evaluate(directory, winner["name"], HERE / "weights.json")
        if any(v != winner[k] for k, v in replay.items()):
            raise ValueError("Development predictions changed")
    print(f"Verified Q5 {winner['name']}, development scores and data fingerprints")


if __name__ == "__main__":
    verify()
