"""Explore isolated synthetic messages from stdin. No persistence or ledger access."""
import json
import sys

from model import LABELS, decision, scores
from train import MODEL


def main():
    model = json.loads(MODEL.read_text(encoding="utf-8"))
    if sys.stdin.isatty():
        print("Enter fictional English messages, one per line. Ctrl-D to finish.")
    for line in sys.stdin:
        if not line.strip():
            continue
        if len(line.encode("utf-8")) > 1025:
            print("Input too long for this experiment")
            continue
        vector = scores(model, line.strip())
        ranked = sorted(zip(LABELS, vector), key=lambda pair: -pair[1])
        print("Shadow decision", decision(vector, model["cutoff"]))
        print("Top scores", "  ".join(f"{key}={value:.6f}" for key, value in ranked[:3]))


if __name__ == "__main__":
    main()
