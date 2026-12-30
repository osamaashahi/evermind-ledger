# Evermind V8 transaction selection

**Keep automatic entry disabled.** V8 improved complete transaction proposals on both new samples, but missed the 98–99% target. On 420 new synthetic messages, 111 of 124 proposals were correct. On 127 public travel excerpts, 19 of 29 were correct. V8 issued one more bad proposal on the latter than V7.

[Interactive report and offline tester instructions](../Intelligence/V8/README.md) · [Scores](../Intelligence/Results/v8_evaluation.json) · [Error IDs](../Intelligence/Results/v8_diagnostics.json) · [Travel source and limitations](../Intelligence/V8/ARCHIVE.md) · [Protocol](#protocol-before-training) · [Freeze](https://github.com/osamaashahi/evermind-ledger/commit/f3e0a3a)

## Exact transaction proposals

A correct proposal requires a message eligible for verification and exact agreement on item, personal payment and shared total. A wrong payload counts as one false proposal and one miss. Correct holds only increase accuracy. This experiment cannot write money to a ledger.

| Sample | Model | Exact / proposed | Eligible | Precision | Recall | F1 | Accuracy |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Blind synthetic | V7 | 107 / 122 | 116 | 87.7% | 92.2% | 89.9% | 95.5% |
| Blind synthetic | V8 | 111 / 124 | 116 | 89.5% | 95.7% | 92.5% | 96.4% |
| Public travel | V7 | 16 / 25 | 36 | 64.0% | 44.4% | 52.5% | 81.1% |
| Public travel | V8 | 19 / 29 | 36 | 65.5% | 52.8% | 58.5% | 81.9% |

**The target requires fewer bad proposals.** On 116 eligible synthetic transactions, 98% recall requires 114 correct proposals, with at most two errors for 98% precision at that count. V8 needs three more correct and 11 fewer incorrect proposals. On 36 eligible public transactions, even one miss puts recall below 98%. With only 36 cases, perfect observed recall would still be weak evidence for release.

Approximate Wilson 95% intervals for V8 are 82.9–93.8% precision and 90.3–98.1% recall on the synthetic sample, and 47.3–80.1% precision and 37.0–68.0% recall on the public excerpts. These are descriptive intervals. The messages are purposively selected, and related examples can violate independence. The archive comprises 127 separately credited Travel Stack Exchange posts from 2017–21, likely human-written. Both sets were labeled by AI. The results do not establish accuracy for people using a conversational ledger. Keep the two samples separate.

### Failure analysis

On the synthetic set, V8 correctly held 294 messages and incorrectly proposed ten ineligible transactions. Those ten included two denials, two unresolved statements, a refund, a missing item, a unit rate and three explicitly shared expenses. The remaining three bad proposals were item mismatches on eligible purchases. One omitted the service in “bike tune up.” Two retained extra qualifiers in “used table” and “replacement earbuds.” The strict score counts all three. V8 also held two eligible messages. Compared with V7, it recovered five eligible cases and lost one. It fixed four false referrals and introduced four others.

On public travel passages, V8 made six ineligible proposals and four item errors, and held 13 eligible payments. It confused a currency abbreviation with an item, chose a ticket machine over the ticket, and sometimes flagged individual payments as shared. Only two of the 13 missed payments had all fields correct before the final decision. Loosening the eligibility cutoff alone cannot restore the rest.

The correct item appeared among V8's candidates on 116/116 eligible synthetic messages and 32/36 public ones. The first choice before reranking was correct on 110 and 26 respectively. Even perfect selection from the current candidates would limit public recall to 88.9%. This diagnostic was computed after freezing and did not change any prediction.

## What improved and what regressed

Each cell shows precision / recall / accuracy. These are end-to-end results including upstream errors. Correct absence contributes to field accuracy. Only 16 synthetic and three public messages had stated group totals.

| V8 task | Blind synthetic | Public travel |
| --- | ---: | ---: |
| Expense recognition | 94.0% / 99.5% / 96.4% | 91.7% / 89.5% / 87.4% |
| Eligibility | 91.9% / 98.3% / 97.1% | 79.3% / 63.9% / 85.0% |
| Item | 92.6% / 97.6% / 95.7% | 61.7% / 61.0% / 66.9% |
| Personal payment | 92.6% / 99.4% / 96.9% | 79.7% / 78.5% / 81.1% |
| Group total | 87.5% / 87.5% / 99.3% | 12.5% / 33.3% / 92.9% |
| Expense and all fields | 89.3% / 94.6% / 93.8% | 51.2% / 50.0% / 60.6% |
| Expense, fields and reason | 87.6% / 92.8% / 92.9% | 45.2% / 44.2% / 56.7% |
| Exact proposal | 89.5% / 95.7% / 96.4% | 65.5% / 52.8% / 81.9% |

V8 recognized 220/221 personal expenses in the synthetic set and recovered 162/163 exact personal amounts. It also output 13 incorrect or unsupported amounts compared with 11 for V7. The group total became a personal payment once in each new set. In a separate browser check, “My share of the $89 pizza order was $22.” reversed the two values. It asked for clarification. The failure is in the model and also appears in Python.

### Which components earned their place

The development sweep chose the V6 expense score at 0.48 and a logarithmic blend of 75% V6 and 25% new intent scores. Field selection combines 75% joint ranker and 25% first-stage candidate evidence. The reason prior received zero weight for selecting spans. It still informs the clarification text. Eligibility uses the new verifier's eligible score discounted by uncertainty about the weaker of the item and personal price, with a development-selected cutoff of 0.08. This is an uncalibrated operating point. It does not express an acceptable financial risk.

| Fixed comparison | Synthetic exact / bad | Public exact / bad |
| --- | ---: | ---: |
| Full V8 | 111 / 13 | 19 / 10 |
| Disable joint reranking | 109 / 16 | 20 / 10 |
| Use V7 expense gate | 111 / 14 | 20 / 10 |
| Use V7 eligibility score on the V8 fields | 110 / 11 | 18 / 7 |

Joint selection improved the synthetic score but lost one correct public proposal. The V8 verifier added one correct transaction on each new sample at the cost of two or three extra bad proposals. Each change holds the other settings fixed. These small counts provide weak evidence for choosing a release candidate. The original V7 and V8 release points were preserved.

## Comparison across generations

Each cell below shows purchase routing precision / recall / binary accuracy under the model's original threshold. The ten-way top-label accuracy on the new synthetic sample rose from 82.6% to 83.3%, with macro F1 rising from 81.7% to 83.0%. V6B changes only readiness. V7 and V8 are the only models with native transaction fields.

| Version | Blind synthetic | Public travel | Prior 5,046 test messages |
| --- | ---: | ---: | ---: |
| V1 | 82.4% / 52.0% / 72.1% | 86.8% / 43.4% / 62.2% | 88.6% / 55.4% / 79.3% |
| V2 | 87.5% / 67.2% / 80.0% | 91.7% / 57.9% / 71.7% | 89.3% / 77.9% / 87.4% |
| V3 public | 85.6% / 66.2% / 78.8% | 85.2% / 60.5% / 70.1% | 89.2% / 78.1% / 87.5% |
| V3 combined | 87.3% / 76.3% / 83.6% | 88.6% / 51.3% / 66.9% | 89.6% / 83.6% / 89.6% |
| V4 | 87.4% / 76.8% / 83.8% | 89.4% / 55.3% / 69.3% | 90.8% / 84.7% / 90.4% |
| V4B | 87.9% / 76.8% / 84.0% | 89.5% / 67.1% / 75.6% | 91.9% / 86.0% / 91.4% |
| Independent | 87.9% / 77.3% / 84.3% | 86.2% / 65.8% / 73.2% | 89.1% / 87.7% / 90.8% |
| V5 retrain | 88.6% / 74.7% / 83.6% | 90.6% / 63.2% / 74.0% | 93.5% / 83.0% / 90.9% |
| V5 | 89.1% / 78.3% / 85.2% | 88.5% / 60.5% / 71.7% | 93.8% / 86.3% / 92.3% |
| V6 | 87.8% / 83.3% / 86.7% | 88.7% / 72.4% / 78.0% | 93.8% / 91.5% / 94.2% |
| V6B | 87.8% / 83.3% / 86.7% | 88.7% / 72.4% / 78.0% | 93.8% / 91.5% / 94.2% |
| V7 | 87.8% / 83.8% / 86.9% | 88.9% / 73.7% / 78.7% | 93.1% / 92.6% / 94.3% |
| V8 | 86.7% / 85.4% / 86.9% | 86.3% / 82.9% / 81.9% | 93.0% / 93.6% / 94.6% |

The replay covers 5,593 unique test messages across 18 groups plus 2,118 development examples. Six subset views and six aggregates overlap the underlying data. The 468 intent cells cover all 13 variants on 36 views. Separate exports include 144 recognition and readiness comparisons and 444 extraction, controlled and component results. Controlled rows apply V8 extraction and verification behind each classifier's purchase route. They measure the effect of changing only that routing decision.

### Earlier extraction tests

| Earlier sample | V7 exact / bad proposals | V8 exact / bad proposals |
| --- | ---: | ---: |
| V6 blind, 104 eligible | 78 / 19 | 81 / 24 |
| V6B blind, 112 eligible | 91 / 24 | 92 / 18 |
| V7 blind, 109 eligible | 89 / 19 | 91 / 14 |

Across the 2,004 earlier positive examples with annotations, the correct expense with all fields improved from 1,465 to 1,551. Earlier public numeric prices improved from 183/208 to 187/208, while literal price strings including currency marks fell from 130/279 to 129/279. Three explicitly unpriced public messages produced amounts. In the 144 Swift fixtures, both models recovered all 51 single priced item and amount pairs and 52/69 complete purchases. The 16 multi-line transactions still count as misses. V8 marked three multi-line transactions and nine of 75 holds eligible.

## Recommendation

Keep V8 for research. Prioritize a new source of independently written conversational expense reports with human-reviewed item boundaries and payer roles. Include nonpayments, uncertainty, service descriptions, currency abbreviations and competing merchants. Label explicit personal shares separately from unknown shares. Require a second reviewer for ambiguous examples and retain hard failures in the benchmark. Evaluate a broader candidate generator and a conservative verifier on a new author-disjoint set before revisiting automatic entry.

## Protocol before training

**Primary outcome** is an exact proposal on new blind English expense messages. The target is 98% for each of precision, recall, accuracy and F1, with 99% as a stretch goal. A proposal requires a personal expense with one identified item or service, one exact personal numeric total and eligibility for verification. A wrong proposal loses credit on both precision and recall. Keep abstentions, empty fields, held positives and false referrals in the denominators. Report separately how well the system detects a payment, chooses a reason, finds the exact source fields, and decides eligibility. Preserve V7's definitions, including the restriction to one payment. Compare original intent, eligible decisions, extracted fields, and earlier public and Swift fixtures only where the corresponding labels exist. No ledger writes.

### Design and partitioning

Train a joint selector over candidate items and amount roles, including the option to leave any field empty. Test whether learned evidence about boundaries and context improves on V7's first choice. Train a separate verifier that can distinguish somebody else's purchase, non-payments and reports needing clarification from a reviewable expense. Use English training examples with competing entities, uncertainty, mixed actions and personal versus group payments. All output fields must point back to the current input. No vendor, commodity, country or currency lookup rules. Use in-house code and the Python standard library.

Start from frozen V7. Reserve the new blind examples before fitting the final candidate. Check IDs, canonical strings, token signatures and masked numbers against prior inputs. Keep development, blind and earlier tests outside all training, including vocabulary building. Fit second-stage models using independent or out-of-fold candidates so the training labels of the same examples cannot leak into the ranker via first-stage scores. Select operating points only on development data. Count upstream errors in downstream decisions. Use the largest shortfall from 98% across precision, recall and accuracy as the principal selection criterion, followed by total shortfall. Include strict proposal quality when selecting verification settings. No post-test threshold changes.

### Interpretation

Freeze the model, recipe and scoring rules in Git before blind evaluation. Replay the earlier operating points and include V7 as the first native field baseline. Include paired gains and losses, component comparisons at fixed settings, and the original development views, reporting overlap. Evaluate separately on any usable new human-authored source. A public historical corpus is a domain shift check. Neither AI-authored messages nor archival fragments establish accuracy on prospective Evermind users. Keep all failures and document missing supervision.
