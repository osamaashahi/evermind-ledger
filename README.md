# Evermind Ledger

An iPhone expense ledger for people who would rather type “Milk 220, tea 150” than fill in a form. After the first priced entry, ask once which currency to use. From then on, clear purchases should save immediately. Uncertain purchases should get a short question. Every total should open into the entries behind it.

**Status** · This repository contains an in-house SQLite prototype and 16 synthetic storage tests. The planned iPhone app starts with its own v1 schema for payments and lines. The native schema, migration tests and app are still at the design stage.

## Repository

Use the separate [osamaashahi/evermind-ledger](https://github.com/osamaashahi/evermind-ledger) project. All paths below are relative to its root. The earlier `osamaashahi/evermind` repository supplies historical evidence only. Do not import its app, personal data, lab, or test targets.

## Start here

| Document | Use it for |
| --- | --- |
| [Product and build plan](Docs/Plan.md) | V5.2 decisions, first conversation, design priorities and delivery order |
| [Acceptance playbook](Docs/Acceptance.md) | Exact inputs, expected effects, negative cases and release checks |
| [Storage contract](Docs/Storage.md) | SQL calls, transaction boundaries, evidence, corrections and integration risks |

Step 1A verifies manual storage on iPhone. Step 1B verifies exact reads. Step 1C brings those pieces together in the first conversational workflow. Shorthand like “Atta 1400, Matcha 650” should work without a model or a preloaded grocery list. Free-form interpretation has its own evaluation.

## Run the prototype storage checks

From this directory, run `python3 -B -m unittest discover -s Tests -v`. Use Python with SQLite 3.38 or newer, strict tables and built-in JSON functions. Each test uses a disposable local store. No installation or network access is required.

The largest case reopens 10,000 synthetic purchases across 31 conversations and checks each matched source and both currency totals against an independent calculation. The suite supplies item keys. Its named currencies and time zones are synthetic test data only. Test language understanding, the Swift caller and the iPhone experience separately.

## Project boundaries

- Use English for the interface and conversation in the first release. Preserve item names as entered. Device number formats and confirmed preferences work independently of language. No regional defaults are hard-coded.
- Confirm a suggested currency after the first priced purchase and use it for that entry and subsequent purchases. From Step 2, ask for preferred units separately when weight or volume first appears. Preserve explicit units.
- Use SwiftUI, a small Swift core and Apple's system SQLite. Evermind owns the memory, verification, calculations and retrieval code. The text release uses only Apple's optional on-device model for generative interpretation. No external packages, remote inference or app-managed model downloads.
- Start with a single personal ledger. Keep testing isolated from the previous Evermind app. Use synthetic data until protection, erasure and recovery have been verified.
- Treat receipts as another source for a payment. A scan must never double the amount already recorded. Defer general personal memory, bills, inventory and alerts.
