# Journal performance checks

The most expensive Swift operations in this sample were loading a snapshot and building suggestions after the ledger changed. Looking up a prefix in the resulting index took under 1 ms at the median. Timeline search still scans all entries. Check list typing and the first redraw after saving on a physical iPhone.

These measurements come from a shared Linux x86-64 host with Swift 6.0.3, SwiftPM Debug and synthetic data. CPU load varied across runs. Differences between columns are too small or too noisy to infer a speedup from extra labels. No iPhone latency, battery or memory budget has been verified.

## Journal with 10,000 purchases

| Operation | 5 labels | 1,004 labels |
| --- | ---: | ---: |
| Read a full SQLite snapshot | 157 ms | 136 ms |
| Group and sort days in `Daybook` | 49 ms | 38 ms |
| Build `JournalSuggestions` | 161 ms | 151 ms |
| Look up the composer prefix `mi` | 0.013 ms | 0.83 ms |
| Search the timeline for `milk` (4,000 rows including milk powder) | 73 ms | 68 ms |
| Parse a question with `ConversationParser.lookup` | 0.92 ms | 0.72 ms |
| Read its spending report (2,000 exact milk purchases) | 77 ms | 53 ms |
| Read the smaller recall fixture report (429 purchases) | 26 ms | 22 ms |

A temporary timing harness used the seed from `EvermindTests/RecallScaleTests.swift`. Each run reopened a fresh database with 5,000 USD and 5,000 EUR purchases over 28 dates in February 2026. For the second run, each coffee label was replaced by “coffee number N” with N equal to the zero-based row index divided by five (integer division), modulo 1,000. Both runs checked the 429-row totals against the test fixture.

The question was “How much did I spend on milk in February?” on March 1, 2026, using the en_US number format. Both reports were complete. The timeline also returned partial matches as expected. Each cell shows the median of seven consecutive measurements after one warm-up, using monotonic elapsed time. Prefix times are per lookup in batches of 500. Timings exclude seed creation, SwiftUI rendering and interaction. This fixture has no chat history, pending prices or edit chains. The existing test checks correctness and sets no timing threshold.

## Backup verification

The five-label fixture produced 9,558,634 bytes of unencrypted JSON via `LedgerStore.archive()`. Three fresh processes each loaded those bytes and called `LedgerStore.verifyArchive`. Each verified 10,000 expenses and zero pending entries. Median verification time was 11.53 seconds (range 11.43–12.85), measured after the file read. Whole-process peak RSS from Linux `getrusage` ranged from 79.5 to 79.8 MiB. A separate process that only read the file peaked at 25.8 MiB.

These runs include JSON decoding, an isolated in-memory SQLite restore and source checks. They exclude archive creation, CryptoKit decryption, SwiftUI and any resident model. Measure the complete encrypted flow on iPhone, including a file near the 32 MiB limit, before setting a memory budget.

## Offline V13 suggestions

| Runtime | First use | Warm p50 | Warm p95 | Peak process RSS |
| --- | ---: | ---: | ---: | ---: |
| Swift bridge, JavaScriptCoreGTK 4.1, JIT disabled | 3,182 ms including load | 129 ms | 171 ms | 295 MiB |
| Node 24.22.3 parity script | 3,621 ms load + 70 ms prediction | 15 ms | 22 ms | 328 MiB |

The Swift probe used a fresh `V13Runtime` with the build flags from `Scripts/check-v13-runtime.sh`. It timed the first call to `predict` and 22 further calls on the same runtime with “Just spent 4.75 on a latte.” All returned a ready prediction. The separate `python3 -BS Scripts/check-v13.py` run matched all 23 frozen messages and reference scores. Its warm timings cover 22 varied messages. First use starts with an unloaded model and may benefit from OS file caching. Peak RSS covers the whole test process. The two engines and workloads differ, and parity measures agreement with frozen outputs only.

## Device follow-up

Use a Release build and fictional data on a physical iPhone. Profile the first save after launch, typing in both search fields, opening a large answer and the first suggestion after unloading V13. Record main-thread stalls, peak memory, memory after unload and cold versus warm latency in Instruments. Verify that manual entry remains usable while the model is loading.
