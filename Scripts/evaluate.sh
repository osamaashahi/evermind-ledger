#!/usr/bin/env bash
# Run the order experiment in its own process before any other model calls.
set -euo pipefail
cd "$(dirname "$0")/.."

case "$*" in
    "") live=yes ;;
    --controls) live=no ;;
    *) echo "Usage: bash Scripts/evaluate.sh [--controls]" >&2; exit 2 ;;
esac

export EVERMIND_RUN_EVALUATION=1
report="Evermind-evaluation-$(date -u +%Y%m%dT%H%M%SZ)-$$.txt"
echo "Saving synthetic results in $report"
{
    echo "Evermind evaluation v2"
    echo "UTC $(date -u +%FT%TZ)"
    echo "System $(uname -srm)"
    if command -v sw_vers >/dev/null; then sw_vers; fi
    echo "Revision $(git rev-parse --short HEAD 2>/dev/null || echo archive)"
    swift --version
} > "$report"

run_trial() {
    local name="$1" test="$2" expected="$3"
    echo "Running $test"
    if ! EVERMIND_EVALUATION_REPORT="$PWD/$report" swift test --filter "$test"; then
        echo "Failed $name test. Partial report in $report." >&2
        return 1
    fi
    # A filtered test can exit successfully even if it was skipped. Verify the
    # section and its distinct case IDs before announcing a successful export.
    if ! awk -v name="$name" -v expected="$expected" '
        $0 == "BEGIN EVERMIND " name { inside = 1; starts++; next }
        $0 == "END EVERMIND " name { inside = 0; ends++; next }
        inside && /^\[[0-9]+\] / { if (seen[$1]++) duplicate = 1; rows++; next }
        inside { print }
        END { if (starts != 1 || ends != 1 || inside || duplicate || rows != expected) exit 1 }
    ' "$report"; then
        echo "Skipped or incomplete $name trial. Expected $expected cases. Partial report in $report." >&2
        return 1
    fi
}

if [[ "$live" = yes ]]; then
    run_trial coffee CoffeeOrderTests.testCoffeeOrderLive 37
fi
run_trial offline LedgerEvaluationTests.testOfflineLedger 144
run_trial supplied LedgerEvaluationTests.testSuppliedLedger 144
if [[ "$live" = no ]]; then
    echo "Both control reports saved in $report"
    exit 0
fi
run_trial raw RawEvaluationTests.testRawExtractorLive 144
run_trial live LedgerEvaluationTests.testFullLedgerLive 144
run_trial single RawEvaluationTests.testSingleItemLive 126
echo "All six reports saved in $report"
