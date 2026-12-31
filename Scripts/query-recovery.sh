#!/usr/bin/env bash
# Train and replay Q4 offline, with the same app sources and frozen Q1–Q3 controls.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-}
case "$mode" in
    fit|validate|compare|check) ;;
    *) echo 'Usage: bash Scripts/query-recovery.sh fit|validate|compare|check' >&2; exit 2 ;;
esac
lab=Intelligence/Query/Q4
out=.build/query/q4
runner=.build/query/q1
weights="$lab/weights.json"
bash Scripts/query-joint.sh validate
mkdir -p "$out"
python3 -BS "$lab/HumanVerify.py"
python3 -BS "$lab/split.py" > "$out/split.json"
cmp "$out/split.json" "$lab/split.json"
if [[ $mode == fit || $mode == check ]]; then
    weights="$out/weights.json"
    "$runner" q4-fit "$weights" | tee "$out/training.log"
    tail -n 3 "$out/training.log" > "$out/validation.tsv"
    if [[ $mode == fit ]]; then
        "$runner" q4-smoke "$weights"
        exit 0
    fi
    cmp "$weights" "$lab/weights.json"
    cmp "$out/validation.tsv" "$lab/validation.tsv"
elif [[ $mode == validate ]]; then
    "$runner" q4-validate "$weights"
    exit 0
fi
"$runner" q4-compare "$weights"
python3 -BS "$lab/compare.py" | tee "$out/metrics.md"
if [[ $mode == check ]]; then
    for name in results.tsv metrics.md coverage.tsv human-results.tsv; do
        cmp "$out/$name" "$lab/$name"
    done
    echo "Q4 fit, validation, replay, candidate audit and separate banking diagnostic reproduced."
fi
