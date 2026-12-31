#!/usr/bin/env bash
# Use only local assets, the Swift toolchain and the Python standard library.
set -euo pipefail
cd "$(dirname "$0")/.."
lab=Intelligence/Query/Q3
out=.build/query/q3
mode=${1:-}
case "$mode" in
    fit|compare|check|validate) ;;
    *) echo "Usage: bash Scripts/query-joint.sh fit|validate|compare|check" >&2; exit 2 ;;
esac
# Builds the command and verifies its Q1 and Q2 source partitions.
bash Scripts/query-verifier.sh validate
mkdir -p "$out"
python3 -BS "$lab/verify_public.py"
python3 -BS "$lab/split.py" > "$out/split.json"
cmp "$out/split.json" "$lab/split.json"
runner=.build/query/q1
weights="$lab/weights.json"
if [[ $mode == fit || $mode == check ]]; then
    weights="$out/weights.json"
    "$runner" q3-fit "$weights" | tee "$out/training.log"
    tail -n 4 "$out/training.log" > "$out/validation.tsv"
    if [[ $mode == fit ]]; then exit 0; fi
    cmp "$weights" "$lab/weights.json"
    cmp "$out/validation.tsv" "$lab/validation.tsv"
fi
if [[ $mode == validate ]]; then
    "$runner" q3-validate "$weights"
    exit 0
fi
"$runner" q3-compare "$weights"
python3 -BS "$lab/compare.py" | tee "$out/metrics.md"
if [[ $mode == check ]]; then
    # Exploratory decision-only controls run after the locked comparisons.
    "$runner" q3-study "$weights"
    head -n 9 "$out/previous-coverage.tsv" | cmp - Intelligence/Query/Q2/coverage.tsv
    for name in results.tsv metrics.md previous-coverage.tsv coverage.tsv ablations.tsv; do
        cmp "$out/$name" "$lab/$name"
    done
    echo "Q3, all paired results and both coverage analyses reproduced."
fi
