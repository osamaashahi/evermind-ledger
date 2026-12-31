#!/usr/bin/env bash
# Rebuild the verified synthetic partitions. Never overwrite tracked weights.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  fit|check) ;;
  *) echo 'Usage: bash Scripts/query-standalone.sh fit|check' >&2; exit 2 ;;
esac
bash Scripts/query-recovery.sh validate
lab=Intelligence/Query/Standalone
out=.build/query/standalone
mkdir -p "$out"
.build/query/q1 standalone-fit
.build/query/q1 standalone-score
if [[ $1 == check ]]; then
    cmp "$out/weights.json" "$lab/weights.json"
    cmp "$out/results.tsv" "$lab/results.tsv"
fi
awk 'NR>7 {n[$2]+=$3; exact[$2]+=$4; wrong[$2]+=$5; missed[$2]+=$9}
     END {for (i in n) print i, n[i], "openers", exact[i], "exact", wrong[i], "wrong", missed[i], "missed"}' "$out/results.tsv"
