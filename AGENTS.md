# Evermind Ledger checkpoints

Run `bash Scripts/check-conversation.sh` locally in the cloud workspace before each app checkpoint. Use Swift 6 with system SQLite and zlib headers, Python 3.12 and Node.js 22 or newer. Use `--full` for the extended portable suite when changing storage, money, interpretation or test infrastructure.

Push requested checkpoints without waiting for a Mac build. Xcode and iPhone Simulator jobs run on pull requests and manual dispatch. A Swift syntax check alone does not verify the UI.

The current pilot uses local English parsing, explicit confirmation and fictional expenses. Keep the Apple model in the evaluation target. V13 can propose editable drafts only. Run `bash Scripts/check-v13-runtime.sh` on macOS or Linux with system JavaScriptCoreGTK 4.1 headers when changing inference or suggestion policy.

## Sumrise design canvas

Keep the offline [flow canvas](Docs/Canvas/README.md) current in the same change as any added, changed or removed app screen. Update the relevant example in `Docs/Canvas/src/` and the order in `flows.json`. Place design options beside the corresponding screen and label them separately from the current flow. Use fictional data only.

Inspect the changed flow in Paper and Ink at 1:1. Check the actual interaction and the surrounding screens before rebuilding. Run `python3 Docs/Canvas/src/build.py` and include the source, `screen-sources.json` and `Sumrise-Canvas.html` in the checkpoint. The fingerprint check flags UI changes for human review. Regenerating the fingerprints alone cannot verify visual parity. For code-only refactoring with no visual change, review the affected frames and refresh the manifest.
