# Evermind Intelligence V5

## Protocol before fitting

The user target is 98–99% precision, recall and accuracy. Report the three separately. Measure both binary purchase routing accuracy and ten-way top-label accuracy where labels permit. Precision measures what fraction of purchase referrals are valid. Recall measures what fraction of purchases are referred, including purchases without a stated price. An abstained purchase is a miss. No classifier writes money.

1. Compare V1, V2, V3 public, V3 combined, V4, V4B and the original independent classifier at frozen thresholds. Preserve all ten earlier groups, both prior blind tests, all six existing subsets and both development sets. Report the 2,708 historical cases once and show the two later samples separately. Do not count subgroup or development rows in the test totals.
2. Retrain the submitted three-seed architecture on exactly the 12,332 V4B examples. Use its original 0.5831 operating point for this data-only control. Compare with V4B on the same data using five grouped folds. Keep seed families, related training pairs, number-masked duplicates and public publishing accounts together. Refit all vocabulary and weights inside each fold. Do not select thresholds from the held-out test groups.
3. Investigate an additional specialist trained on ambiguous items, amounts and other payers. Evaluate learned combinations with the two base models. Use only training and development for selection. Compare with unchanged V4B and the retrained independent architecture. Retain any failed comparison. Use no answer lists, region checks, transaction rules or third-party libraries.
4. Reserve a new mixed test from an isolated writer before selection. Reserve extra development text from a separate writer. Both are AI-written, from the same model family, and cannot establish performance on human messages. Reject exact or normalized overlaps. Freeze the final model and threshold in Git before scoring old tests or inspecting new blind predictions.
5. For selection, require at least the V4B true purchase count on each development set and the original 80-of-85 floor. Seek the fewest total false referrals, then more purchases, then higher ten-label accuracy. If no candidate clears the floors report that and minimize the total shortfall first. Also show whether the stronger recall of the original independent classifier was retained.
6. The historical improvement check is at least 25% fewer false referrals than V4B with no loss of purchase count, at most 72 false referrals and at least 954 purchases. Also compare with the strongest historical recall of 988. A stricter check requires no drop on any purchase-bearing group. Report paired gains and losses and the exact two-sided paired test on negatives. The historical results informed the research question. Only the new blind set is fresh for V5. A small p-value on the old examples alone cannot establish usefulness in deployment.

Keep the app, storage and accounting verification unchanged. Save code, weights, data lineage and research results as checkpoints. Keep the supplied third-party ZIP and its original programs outside Git.

### Specialist and test isolation

The two base classifiers use identical inputs. The additional specialist will train on hard negatives and real purchase labels from the training partition, plus separately authored synthetic contrasts. Its extra examples make it a test of the whole procedure. It is excluded from the matched two-model comparison. Test its effect against a blend with no specialist, including on development. Learn from word order, item context and the positions of number spans without looking up merchants, products or answers. No features use row identifiers.

A new writer supplied 480 test messages. Three collided with existing messages after normalization. The 477 retained inputs contain 192 purchases and 285 negatives. A different writer supplied 420 development messages of which 412 were kept. Both writers worked independently from the repository. Screen overlaps with case and punctuation ignored, with model tokens after numeric masking, and with both number masking and punctuation removal.

### Development amendment before V5 evaluation

Of 38 blends using the first specialist, the best eligible model without it caught 320 of 354 development purchases with 37 false referrals. The best with it caught 318 with 39 false referrals. Error review on development showed persistent ambiguity over quantities and rates, mixed actions and the speaker’s share. All test outcomes remain closed for V5.

Run one additional specialist experiment with the same five classes and features, adding original AI-written pairs on price basis, mixed actions, payer and settlement language. Check all new pairs for overlap first. Besides the original conditional pooling, test a limited alternative that only downweights purchase when the specialist favors another explanation. Keep all initial candidates, the original objective, the three recall floors, both base models and every evaluation partition unchanged. This is the final selection round. Report the no-specialist and specialist results even when rejected.
