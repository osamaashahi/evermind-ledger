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
    echo "Evermind evaluation v1"
    echo "UTC $(date -u +%FT%TZ)"
    echo "System $(uname -srm)"
    if command -v sw_vers >/dev/null; then sw_vers; fi
    echo "Revision $(git rev-parse --short HEAD 2>/dev/null || echo archive)"
    swift --version
} > "$report"

run_trial() {
    local name="$1" test="$2"
    echo "Running $test"
    if ! swift test --filter "$test" 2>&1 |
        awk -v report="$report" -v name="$name" '
            $0 == "BEGIN EVERMIND " name { inside = 1 }
            inside { print >> report }
            !inside || $0 !~ /^\[/ { print }
            $0 == "END EVERMIND " name { inside = 0; complete = 1 }
            END { if (!complete || inside) exit 1 }
        '; then
        echo "No successful $name run. Check the failure or skip above. Partial report in $report." >&2
        return 1
    fi
}

if [[ "$live" = yes ]]; then
    run_trial coffee CoffeeOrderTests.testCoffeeOrderLive
fi
run_trial offline LedgerEvaluationTests.testOfflineLedger
run_trial supplied LedgerEvaluationTests.testSuppliedLedger
if [[ "$live" = no ]]; then
    echo "Both control reports saved in $report"
    exit 0
fi
run_trial raw RawEvaluationTests.testRawExtractorLive
run_trial live LedgerEvaluationTests.testFullLedgerLive
run_trial single RawEvaluationTests.testSingleItemLive
echo "All six reports saved in $report"
