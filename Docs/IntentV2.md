# Evermind Intelligence V2

## Measurement plan

The goal is to catch more completed purchases while improving exact intent recognition and protecting precision. Keep V1 frozen. Use the same ten [intent labels](IntentResearch.md#label-contract) and the same meaning of abstention. A referral sends text for consideration. It cannot approve an expense.

1. Add reviewed subsets of separately sourced, licensed English messages. Distinguish human-written data, AI-written scenarios and slot expansions in every report. Do not collect personal payment histories. Collect new human purchase descriptions only with explicit consent.
2. Train on the V1 training partition and new training material. Keep all evaluation examples out of optimization. Check case, punctuation and number-normalized duplicates across splits. Treat the original 1,020 and 144 as known regressions. Their errors have already informed V2.
3. Compare a data-only change with a different fit. Select candidates and purchase cutoffs on development messages alone. Prefer higher purchase recall subject to a precision constraint and measure ten-class top-label accuracy separately. Keep a 0.50 confidence floor for other intents. Record the selected parameters before opening the new test.
4. Score frozen V1 and V2 on identical rows. Report false referrals, missed purchases, abstentions, precision, recall, top-label accuracy and paired changes. On a new separately authored set, aim for at least five percentage points more accuracy and 15 points more recall without lower observed purchase precision. These are research goals, not release criteria. Exclude duplicate messages from the new test before scoring either model. Evaluate public negatives separately. Never count them as proof of purchase recall.
5. Keep inference outside the production app. Check Swift portability and the existing ledger in shadow mode. A release decision needs independent human purchase inputs, exact verified ledger outcomes and physical device measurements. If the new test reveals weaknesses, leave its scores intact and reserve fresh data for the next decision.

### Where to get original human messages

For completed expenses, recruit English speakers who write messages in their own words using fictional situations. Start with consenting volunteers or a paid study. Avoid showing suggested sentences, model outputs or previous responses. Keep writers separate across training, development and blind evaluation. Randomize amounts, scenarios and input style. A spoken response transcribed by the writer's keyboard is useful alongside typed responses. Ask for no real transactions, account details, names or receipts.

The [CLINC150 authors](https://github.com/clinc/oos-eval) collected English dialogue by asking crowd workers to respond to scenarios or paraphrase prompts. Its spending questions and other nonpurchase messages can help with false referrals. It does not supply the completed-purchase descriptions needed for the main recall test. Its [CC BY 3.0 license](https://creativecommons.org/licenses/by/3.0/) requires attribution. Keep authorship and transformed label information with any subset.

## Fixed comparison

Compare V1 with the same word and character model retrained on all additional data. Compare two further fits in which each new message has weight three relative to one slot expansion. Both bound the influence of long messages and average the last four epochs. One also drops a random 25% of active features during training. Inference uses exactly the V1 feature format and has no language-specific exception lists. The version field in the serialized model identifies the feature format.

Select the cutoff that recovers the most purchases at observed development precision of at least 95%, then prefer fewer false referrals and a lower cutoff. Reject a candidate with no eligible cutoff. Choose the candidate maximizing the sum of development accuracy and purchase recall, then macro F1 and fewer false referrals. Score the old and new development messages together. This precision target is a selection rule for the experiment. Only the unseen set can show how well it generalizes.
