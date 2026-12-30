#!/usr/bin/env bash
# The experiment builds against the app's actual Swift sources without
# bundling the research model, training data or test hooks into the app.
set -euo pipefail
cd "$(dirname "$0")/.."
out=.build/query
mkdir -p "$out"
python3 -BS Intelligence/Query/prepare.py > "$out/split.json"
cmp "$out/split.json" Intelligence/Query/split.json
args=(-swift-version 5 -O -whole-module-optimization -parse-as-library -I System/EvermindInflate)
if [[ $(uname -s) == Linux ]]; then args+=(-I System/SQLite3); fi
ledger=(Evermind/Core/*.swift Evermind/Storage/*.swift)
# Swift can leave the modification date unchanged on byte-identical
# outputs. Track successful builds so a replay can reuse its object file.
rebuild=false
for file in "${ledger[@]}" "$0"; do
    if [[ "$file" -nt "$out/ledger.o" ]]; then rebuild=true; fi
done
if [[ $rebuild == true || ! -e "$out/QueryLedger.swiftmodule" ]]; then
    swiftc "${args[@]}" -emit-module -emit-object -module-name QueryLedger -enable-testing \
        -emit-module-path "$out/QueryLedger.swiftmodule" "${ledger[@]}" -o "$out/ledger.o"
    touch "$out/ledger.o"
fi
for file in "$out/ledger.o" Intelligence/Query/*.swift; do
    if [[ "$file" -nt "$out/q1" ]]; then
        swiftc "${args[@]}" -I "$out" "$out/ledger.o" Intelligence/Query/*.swift -o "$out/q1"
        break
    fi
done
"$out/q1" "$@"
