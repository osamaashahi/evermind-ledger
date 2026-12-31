#!/usr/bin/env bash
# An experiment may train repeatedly. Only a frozen selection goes to replay.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-}
if [[ $# -gt 0 ]]; then shift; fi
case "$mode" in
    fit) ;;
    compare|validate|check) if [[ $# -gt 0 ]]; then echo 'Training options require fit mode' >&2; exit 2; fi ;;
    *) echo 'Usage: bash Scripts/query-improvement.sh fit [options] | validate | compare | check' >&2; exit 2 ;;
esac
lab=Intelligence/Query/Q5
out=.build/query/q5
runner=.build/query/q1
mkdir -p "$out"
bash Scripts/query-recovery.sh validate
python3 -BS -m unittest discover -s "$lab" -p 'test_*.py'
"$runner" q5-check guard
if [[ $mode == fit || $mode == check ]]; then
    python3 -BS "$lab/pipeline.py" "$@"
    "$runner" q5-check "$out/weights.json"
    if [[ $mode == fit ]]; then exit 0; fi
    for name in weights.json training.json ranking.md; do
        cmp "$out/$name" "$lab/$name"
    done
fi
python3 -BS "$lab/verify.py"
"$runner" q5-check "$lab/weights.json"
if [[ $mode == validate ]]; then exit 0; fi
"$runner" q5-compare "$lab/weights.json"
python3 -BS "$lab/compare.py" | tee "$out/metrics.md"
"$runner" q5-audit "$lab/weights.json"
python3 -BS "$lab/audit.py" | tee "$out/coverage.md"
if [[ $mode == check ]]; then
    for name in results.tsv metrics.md human-results.tsv coverage.tsv coverage.md; do
        cmp "$out/$name" "$lab/$name"
    done
    echo "Q5 training, ranking, datasets and all ten replay routes reproduced."
fi
