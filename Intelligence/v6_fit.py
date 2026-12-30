"""Fit V6 components using only the training partitions."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory

from train import packed, publish
from v5_base import train_independent, train_lexical
from v6_data import V6, intent_rows, training
from v6_model import MODEL, NB, fit

LEXICAL = V6 / "lexical.json"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arm", choices=("heads", "lexical", "multiview"))
    parser.add_argument("--source", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.arm == "multiview":
        if not args.source:
            parser.error("Pass the reviewed independent trainer directory in --source")
        with TemporaryDirectory() as tmp:
            path = train_independent(args.source, intent_rows(), Path(tmp), 3)
            publish(NB, path.read_text(encoding="utf-8"), args.check)
        return
    if args.arm == "lexical":
        path, model = LEXICAL, train_lexical(intent_rows())
    else:
        path, model = MODEL, fit(training())
    print(args.arm, len(model["weights"]), "features")
    publish(path, packed(model) + "\n", args.check)


if __name__ == "__main__":
    main()
