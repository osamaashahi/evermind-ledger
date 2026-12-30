# Evermind · English writing study

This kit contains 80 AI-authored fictional situations and blank forms. It contains no human responses. No one has been contacted or paid. The script works locally and sends nothing.

**Copy this folder outside Git before filling in anything.** The source repository is public. Keep participant text, payment information, completed forms and consent records off GitHub. Give participants only their individual handouts.

## Suggested pilot

Use the [Prolific open-ended response workflow](https://github.com/prolific-oss/AI-Task-Builder-Free-Text-Collection) or a contracted research panel for original writing. Check current platform terms for your intended use before launching. A possible first pilot recruits 80 different writers for up to ten messages each. Allocate 40 writers to training, ten to development and 30 to a final held-out test, split evenly across C and D. Assign people only where their consent permits. Replace withdrawals with new writers, never by moving test responses into training. The aim is up to 400 training messages, 100 for development and 300 blind messages, including around 150 blind purchases. The effective sample is smaller because each writer and card contributes several messages.

Start with this collection as a pilot. For a production estimate use more unseen scenarios and authors. Obtain genuinely free-form fictional entries from opt-in testers who never saw the cards, so that agreement on the cards is measured separately from natural usage.

The eight decks include separate prices for several purchases, a single total for several units, unpaid estimates, rates, refunds and payments by someone else. Keep these outcomes separate when analyzing misses. Some cards omit a price deliberately. A model can identify the purchase intent and still need a follow-up about the amount.

## Prepare the study

1. Fill the bracketed organizer fields in `participant/Instructions.md`. Leave `[WRITER_CODE]` for the script. Set a fair rate, partial-payment terms, secure return method, withdrawal window and short, enforceable retention period. Check the terms against local consent, pay and privacy obligations.
2. Decide the split **before** collecting text. For a blind comparison of existing models, reserve all eight decks for testing. For a mixed pilot, use A, B, E and F for training (ten writers each), G and H for development (five each) and C and D for blind evaluation (15 each). Keep every writer and scenario in one split, including later variants. Avoid repeat enrollment. Each deck has five purchase cards and five others. Each of AB, CD, EF and GH covers all ten intents.
3. Run these commands here with Python 3.9 or newer. Substitute the assigned deck letter on the second line.

```sh
python3 packet.py check
python3 packet.py prepare C
```

The second command creates a unique `private/W….md` form with shuffled cards, small price variations and five suggestions per input method. Keep a private copy of the assigned facts. The key lists base prices. Only the handout goes to that writer. To work manually, use the deck IDs in `private/Key.csv`, copy the matching fragments from `participant/Cards.csv` in random order and add a random code, input suggestions and response spaces to the form.

## Collect and review

1. Obtain one explicit permission choice before any writing. Record the code and choice in `private/Permissions.csv` and retain the checked form. Only TRAIN permits training or development. TEST permits scoring fixed models only. Exclude missing, conflicting, declined or incompatible permissions. Pay according to the stated terms regardless of permission, model accuracy or wording.
2. Keep study records encrypted and access restricted. Store compensation records separately. Remove identifying submissions, copied prompts and AI-generated text. Honor withdrawals across copies, labels and exports using the writer code. Wait until the withdrawal window closes before model use. Delete linked records on schedule.
3. Copy accepted text verbatim into `private/Responses.csv`. Assign fresh random message IDs. Import CSV fields as plain text with formula execution disabled. Give each of two reviewers only `review/Guide.md` and a separate `review/Review.csv` populated with shuffled IDs and exact wording. Hide writers, scenarios, split, key, predictions and the other review. Preserve both independent decisions. A third reader resolves disagreements from the wording alone in a separate final copy. The key describes prompt intent. Actual messages can differ.
4. Have a separate custodian remove cross-split duplicates, including case, punctuation and number variants. Lock labels and model settings before blind scoring. Keep blind text away from developers. Report author counts, exclusions, reviewer agreement, typed and dictated counts, missed purchases, false referrals and exact verified outcomes separately. A balanced pilot cannot estimate real-world prevalence.

## Compare frozen models on a private test cohort

A custodian can run the optional scorer from an Evermind checkout. Create a separate private test-only copy of this packet outside the repository. Include only responses permitted for blind scoring. Ensure the training and development records are separate. Preserve the two reviews, then save adjudicated rows using the same columns in `review/Final.csv`. IDs and wording must match the accepted `private/Responses.csv` exactly. In `private/Permissions.csv` use `active`, `test`, `TRAIN` or `TEST`, the form version and assigned deck. Enter consent, withdrawal and deletion dates as YYYY-MM-DD. Use a conservative last withdrawal day in the custodian's time zone.

From the checkout, substitute the private folder path.

~~~sh
python3 -B -S Docs/Study/score.py /path/to/private-test-cohort
~~~

Scoring requires the withdrawal day to have passed and the deletion day to be in the future. It prints only counts and aggregate metrics, including a second analysis excluding messages that repeat training or development wording after normalization. No responses are saved or uploaded by the scorer. It relies on the custodian for consent, withdrawals, split integrity, two independent reviews and label quality. Keep even aggregate results private until disclosure risk has been checked.

Use the [sample recruitment listing](Recruitment.md) as a draft. The organizer is responsible for private distribution and filling in missing details. This repository does not host a survey.
