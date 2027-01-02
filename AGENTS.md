# Evermind Ledger checkpoints

Run `bash Scripts/check-conversation.sh` locally in the cloud workspace before each app checkpoint. Use Swift 6 with system SQLite and zlib headers, Python 3.12 and Node.js 22 or newer. Use `--full` for the extended portable suite when changing storage, money, interpretation or test infrastructure.

Push requested checkpoints without waiting for a Mac build. Xcode and iPhone Simulator jobs run on pull requests and manual dispatch. A Swift syntax check alone does not verify the UI.

The current pilot uses local English parsing, explicit confirmation and fictional expenses. Keep the Apple model in the evaluation target. V13 can propose editable drafts only. Run `bash Scripts/check-v13-runtime.sh` on macOS or Linux with system JavaScriptCoreGTK 4.1 headers when changing inference or suggestion policy.

## Sumrise design canvas

Review the offline [flow canvas](Docs/Canvas/README.md) with **every change**. Update the canvas in the same commit for every user-visible change, including gestures, focus and keyboard states, sheets, animations, accessibility, copy, empty states, artwork and navigation. Add adjacent frames for interactions that are hard to discover in a static preview. Remove obsolete frames when a flow changes. Update the relevant example in `Docs/Canvas/src/` and the order in `flows.json`. Place design options beside the corresponding screen and label them separately from the current flow. Use fictional data only.

Run `python3 Docs/Canvas/src/build.py` and include the source, `screen-sources.json` and `Sumrise-Canvas.html` in the checkpoint. Inspect the rebuilt flow in Paper and Ink at 1:1. Check the interaction and surrounding screens, then run `python3 Docs/Canvas/src/build.py --check` before every checkpoint. The fingerprint check flags UI changes for human review. Regenerating the fingerprints alone cannot verify visual parity. For code-only refactoring with no visual change, review the affected frames and refresh the manifest.
