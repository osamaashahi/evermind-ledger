#!/usr/bin/env bash
# Run the actual Swift bridge, local ledger and frozen model together.
set -euo pipefail
cd "$(dirname "$0")/.."
args=()
case "$(uname -s)" in
  Darwin) ;;
  Linux)
    if [[ -z ${V13_JSC_INCLUDE:-} || -z ${V13_JSC_LIB:-} ]]; then
      if ! pkg-config --exists javascriptcoregtk-4.1; then
        echo "Install system JavaScriptCoreGTK 4.1 development headers for the Linux bridge tests." >&2
        exit 1
      fi
      V13_JSC_INCLUDE="$(pkg-config --variable=includedir javascriptcoregtk-4.1)/webkitgtk-4.1"
      V13_JSC_LIB="$(pkg-config --variable=libdir javascriptcoregtk-4.1)"
    fi
    export LD_LIBRARY_PATH="$V13_JSC_LIB${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    export JSC_useJIT=false
    # Isolate this build so a subsequent portable run still covers unavailability.
    module="$PWD/System/JavaScriptCoreGTK"
    if [[ -f "$V13_JSC_INCLUDE/module.modulemap" ]]; then module="$V13_JSC_INCLUDE"; fi
    args+=(--scratch-path .build/v13-jsc -Xswiftc -I -Xswiftc "$module"
           -Xswiftc -Xcc -Xswiftc "-I$V13_JSC_INCLUDE" -Xlinker "-L$V13_JSC_LIB")
    ;;
  *) echo "Use macOS or Linux for JavaScriptCore tests." >&2; exit 1 ;;
esac
log=$(mktemp)
trap 'rm -f "$log"' EXIT
swift test "${args[@]}" --filter 'V13RuntimeTests|LedgerEvaluationTests.testV13|testConfirmationFirstConversation|testNoExpenseDraftOnPreviouslyLabeledNonPurchases' 2>&1 | tee "$log"
grep -q 'testBundledModelThroughConfirmationAndCurrency.*passed' "$log"
grep '^Confirmation pilot messages=144 ' "$log"
grep '^V13 confirmation messages=144 ' "$log"
grep '^V13 nonPurchases=' "$log"
