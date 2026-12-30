"""Build candidate generators on training-only folds for the second stage."""
import argparse
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from train import packed
from v7_data import training
from v7_spans import fit
from v8_data import FOLDS, fold


def build(f):
    rows = [r for r in training() if r.event and fold(r) != f]
    return fit(rows)


def prepare(directory, jobs):
    directory.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(jobs) as pool:
        for f, model in enumerate(pool.map(build, range(FOLDS))):
            print("Fitted fold", f, model["item"]["examples"], flush=True)
            (directory / f"fold{f}.json").write_text(packed(model), encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--jobs", type=int, default=3)
    args = parser.parse_args()
    prepare(args.directory, args.jobs)
