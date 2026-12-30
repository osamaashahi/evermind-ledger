# CLINC150 attribution

The two files `clinc_train.csv` and `clinc_test.csv` include 241 selected English messages from [An Evaluation Dataset for Intent Classification and Out-of-Scope Prediction](https://aclanthology.org/D19-1131/) by Stefan Larson, Anish Mahendran, Joseph J. Peper, Christopher Clarke, Andrew Lee, Parker Hill, Jonathan K. Kummerfeld, Kevin Leach, Michael A. Laurenzano, Lingjia Tang and Jason Mars (2019). Credit to Clinc and the authors. The authors describe [crowdsourcing via scenarios and paraphrasing](https://github.com/clinc/oos-eval#faqs).

- [Repository and original data](https://github.com/clinc/oos-eval/blob/828f8093932c8fe6ca7936c3d2e52903b1c523de/data/data_full.json)
- [Original license](https://github.com/clinc/oos-eval/blob/828f8093932c8fe6ca7936c3d2e52903b1c523de/LICENSE) · [Creative Commons Attribution 3.0 Unported](https://creativecommons.org/licenses/by/3.0/)
- Source SHA-256 `36923c3705a59e08fe9c3883d8bc2dd966ef93e22cb78ac41171782a698d56e0`

Evermind selected and reorganized rows, changed the file format, added row identifiers and mapped labels. Message text is unchanged. The integer after H or J is the zero-based index in the upstream train or test array respectively. This makes every row traceable without retaining the rest of the dataset. No endorsement is implied. Retain this notice with the extracts and V2 artifacts.

| Original intent | Evermind label | Train | Test |
| --- | --- | ---: | ---: |
| spending_history | question | 92 | 29 |
| card_declined | denial | 20 | 17 |
| pay_bill | plan | 13 | 11 |
| transfer, income, order_status | other | 31 | 28 |

The mappings cover selected messages only. Unpaid bills represent intent to pay. Card-decline queries imply nonpayment. Income, transfers and package tracking are outside expense logging. These annotations received AI review only. The test set is a separate diagnostic for false referrals. It contains no completed purchases and may share speakers or wording patterns with training. It must never inflate the main blind evaluation.
