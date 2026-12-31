#!/usr/bin/env bash
# Offline A/B replay uses the same app sources, payments and history checks as Q1.
set -euo pipefail
cd "$(dirname "$0")/.."
lab=Intelligence/Query/Q2
out=.build/query/q2
mode=${1:-}
case "$mode" in
  fit|compare|check|validate) ;;
  *) echo "Usage: bash Scripts/query-verifier.sh fit|validate|compare|check" >&2; exit 2 ;;
esac
# Also materializes and verifies the exact original Q1 splits.
bash Scripts/query-model.sh validate
mkdir -p "$out"
python3 -BS "$lab/partition.py" > "$out/split.json"
cmp "$out/split.json" "$lab/split.json"
runner=.build/query/q1
weights="$lab/weights.json"
if [[ $mode == fit || $mode == check ]]; then
    "$runner" q2-folds
    weights="$out/weights.json"
    "$runner" q2-fit "$weights" | tee "$out/training.log"
    if [[ $mode == fit ]]; then exit 0; fi
    cmp "$weights" "$lab/weights.json"
fi
if [[ $mode == validate ]]; then
    "$runner" q2-validate "$weights"
    exit 0
fi
"$runner" q2-compare "$weights"
"$runner" q2-audit "$weights"
python3 -BS "$lab/compare.py" | tee "$out/metrics.md"
if [[ $mode == check ]]; then
    cmp "$out/results.tsv" "$lab/results.tsv"
    cmp "$out/coverage.tsv" "$lab/coverage.tsv"
    cmp "$out/metrics.md" "$lab/metrics.md"
    echo "Q2 weights and replay reproduced."
fi
