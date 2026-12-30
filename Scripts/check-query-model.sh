#!/usr/bin/env bash
# Refit and replay without updating the frozen artifacts in Intelligence/Query.
set -euo pipefail
cd "$(dirname "$0")/.."
lab=Intelligence/Query
out=.build/query
bash Scripts/query-model.sh fit "$out/refit.json"
cmp "$out/refit.json" "$lab/weights.json"
bash Scripts/query-model.sh smoke "$out/refit.json"
cmp "$out/smoke.tsv" "$lab/validation.tsv"
bash Scripts/query-model.sh compare "$out/refit.json"
cmp "$out/results.tsv" "$lab/results.tsv"
python3 -BS "$lab/report.py"
echo "Q1 weights, validation and all seven evaluation sets reproduced."
