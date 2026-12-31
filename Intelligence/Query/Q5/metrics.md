# Q5 conversational query evaluation

The routes are the app (current), Q1 alone (learned), Q1 hybrid (hybrid), Q2 (verified), Q3 (joint), the Q3 scorer alone (raw) or guarded (guardedRaw), Q4 without (forget) or with (recover) pending memory, and Q5 (correct). Each builds its own history. All 99 previous benchmark rows and nine human diagnostic rows reproduce Q4 byte for byte.

Exact turns include correct clarifications. Precision divides correct answers by all answers given. Recall divides them by answerable requests. Missed counts deferred answerable requests. Follow-ups exclude each opening. Pooled results exclude the separate human banking diagnostic.

## Pooled results

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Previous eleven | current | 1238/1658 (74.67%) | 1004/1365 | 88.69% | 73.55% | 128 | 281 | 234/293 | 671/965 | 450/693 |
| Previous eleven | learned | 1342/1658 (80.94%) | 1170/1365 | 83.69% | 85.71% | 228 | 88 | 172/293 | 784/965 | 468/693 |
| Previous eleven | hybrid | 1356/1658 (81.79%) | 1170/1365 | 86.28% | 85.71% | 186 | 116 | 186/293 | 769/965 | 506/693 |
| Previous eleven | verified | 1393/1658 (84.02%) | 1187/1365 | 88.25% | 86.96% | 158 | 107 | 206/293 | 799/965 | 527/693 |
| Previous eleven | joint | 1448/1658 (87.33%) | 1183/1365 | 92.78% | 86.67% | 92 | 118 | 265/293 | 799/965 | 574/693 |
| Previous eleven | raw | 1456/1658 (87.82%) | 1191/1365 | 92.90% | 87.25% | 91 | 111 | 265/293 | 816/965 | 576/693 |
| Previous eleven | guardedRaw | 1453/1658 (87.64%) | 1175/1365 | 93.77% | 86.08% | 78 | 127 | 278/293 | 802/965 | 578/693 |
| Previous eleven | forget | 1449/1658 (87.39%) | 1170/1365 | 94.97% | 85.71% | 62 | 147 | 279/293 | 797/965 | 583/693 |
| Previous eleven | recover | 1491/1658 (89.93%) | 1213/1365 | 95.14% | 88.86% | 62 | 105 | 278/293 | 839/965 | 592/693 |
| Previous eleven | correct | 1464/1658 (88.30%) | 1186/1365 | 93.31% | 86.89% | 85 | 109 | 278/293 | 822/965 | 572/693 |
| All twelve | current | 1363/1858 (73.36%) | 1098/1531 | 87.63% | 71.72% | 155 | 329 | 265/327 | 751/1115 | 459/743 |
| All twelve | learned | 1482/1858 (79.76%) | 1293/1531 | 82.51% | 84.45% | 274 | 102 | 189/327 | 900/1115 | 481/743 |
| All twelve | hybrid | 1495/1858 (80.46%) | 1288/1531 | 85.19% | 84.13% | 224 | 139 | 207/327 | 870/1115 | 521/743 |
| All twelve | verified | 1537/1858 (82.72%) | 1307/1531 | 87.37% | 85.37% | 189 | 132 | 230/327 | 902/1115 | 544/743 |
| All twelve | joint | 1595/1858 (85.84%) | 1304/1531 | 91.38% | 85.17% | 123 | 140 | 291/327 | 904/1115 | 592/743 |
| All twelve | raw | 1610/1858 (86.65%) | 1318/1531 | 91.40% | 86.09% | 124 | 124 | 292/327 | 938/1115 | 597/743 |
| All twelve | guardedRaw | 1602/1858 (86.22%) | 1296/1531 | 92.18% | 84.65% | 110 | 146 | 306/327 | 918/1115 | 599/743 |
| All twelve | forget | 1607/1858 (86.49%) | 1300/1531 | 93.93% | 84.91% | 84 | 167 | 307/327 | 916/1115 | 608/743 |
| All twelve | recover | 1651/1858 (88.86%) | 1345/1531 | 94.06% | 87.85% | 85 | 122 | 306/327 | 960/1115 | 617/743 |
| All twelve | correct | 1617/1858 (87.03%) | 1312/1531 | 91.88% | 85.70% | 116 | 125 | 305/327 | 938/1115 | 593/743 |

## New synthetic conversations

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Challenge | current | 125/200 (62.50%) | 94/166 | 77.69% | 56.63% | 27 | 48 | 31/34 | 80/150 | 9/50 |
| Challenge | learned | 140/200 (70.00%) | 123/166 | 72.78% | 74.10% | 46 | 14 | 17/34 | 116/150 | 13/50 |
| Challenge | hybrid | 139/200 (69.50%) | 118/166 | 75.64% | 71.08% | 38 | 23 | 21/34 | 101/150 | 15/50 |
| Challenge | verified | 144/200 (72.00%) | 120/166 | 79.47% | 72.29% | 31 | 25 | 24/34 | 103/150 | 17/50 |
| Challenge | joint | 147/200 (73.50%) | 121/166 | 79.61% | 72.89% | 31 | 22 | 26/34 | 105/150 | 18/50 |
| Challenge | raw | 154/200 (77.00%) | 127/166 | 79.38% | 76.51% | 33 | 13 | 27/34 | 122/150 | 21/50 |
| Challenge | guardedRaw | 149/200 (74.50%) | 121/166 | 79.08% | 72.89% | 32 | 19 | 28/34 | 116/150 | 21/50 |
| Challenge | forget | 158/200 (79.00%) | 130/166 | 85.53% | 78.31% | 22 | 20 | 28/34 | 119/150 | 25/50 |
| Challenge | recover | 160/200 (80.00%) | 132/166 | 85.16% | 79.52% | 23 | 17 | 28/34 | 121/150 | 25/50 |
| Challenge | correct | 153/200 (76.50%) | 126/166 | 80.25% | 75.90% | 31 | 16 | 27/34 | 116/150 | 21/50 |

## Eligibility for the pilot

Each dataset must independently meet the 98% floor on all three metrics. Any unsupported answer or detected loss of a filter blocks release. Independent human expense conversations and device validation are still required.

| Route | Exact ≥98% | Precision ≥98% | Recall ≥98% | All three | All three and no detected safety errors |
| --- | ---: | ---: | ---: | ---: | ---: |
| current | 3/12 | 5/12 | 3/12 | 3/12 | 3/12 |
| learned | 0/12 | 1/12 | 1/12 | 0/12 | 0/12 |
| hybrid | 4/12 | 5/12 | 5/12 | 4/12 | 2/12 |
| verified | 4/12 | 5/12 | 4/12 | 4/12 | 3/12 |
| joint | 4/12 | 5/12 | 4/12 | 4/12 | 3/12 |
| raw | 2/12 | 5/12 | 3/12 | 2/12 | 2/12 |
| guardedRaw | 2/12 | 4/12 | 3/12 | 2/12 | 2/12 |
| forget | 1/12 | 6/12 | 1/12 | 1/12 | 0/12 |
| recover | 1/12 | 5/12 | 1/12 | 1/12 | 0/12 |
| correct | 0/12 | 1/12 | 0/12 | 0/12 | 0/12 |

## Predefined challenge groups

Opening repairs measure the first two turns of the 25 designated repair chats. The ten missing-item chats include follow-ups and other questions. The last fifteen mix comparison, scope changes and ambiguity.

| Route | Both opening turns exact | Missing-item chats, exact turns | Mixed chats, exact turns |
| --- | ---: | ---: | ---: |
| current | 9/25 | 26/40 | 40/60 |
| learned | 10/25 | 24/40 | 45/60 |
| hybrid | 9/25 | 30/40 | 43/60 |
| verified | 11/25 | 33/40 | 43/60 |
| joint | 13/25 | 32/40 | 43/60 |
| raw | 17/25 | 26/40 | 49/60 |
| guardedRaw | 18/25 | 23/40 | 49/60 |
| forget | 20/25 | 27/40 | 48/60 |
| recover | 20/25 | 27/40 | 48/60 |
| correct | 19/25 | 26/40 | 45/60 |

## Paired changes from Q4 to Q5

Gains and losses are turns that change exactness. Intervals use 10,000 bootstrap draws of whole chats within each dataset, preserving paired predictions. The pooled change weights every turn equally.

| Dataset | Gained | Lost | Exact-turn change | Paired 95% interval |
| --- | ---: | ---: | ---: | ---: |
| Previous eleven | 13 | 40 | -1.63 pp | -2.65 to -0.66 pp |
| All twelve | 16 | 50 | -1.83 pp | -2.89 to -0.81 pp |
| Development | 1 | 4 | -1.20 pp | -3.19 to +0.40 pp |
| Holdout | 0 | 2 | -1.25 pp | -3.92 to +0.00 pp |
| Fresh | 1 | 5 | -3.33 pp | -8.33 to +0.83 pp |
| Unfamiliar | 0 | 6 | -6.00 pp | -13.00 to -1.00 pp |
| Legacy | 1 | 0 | +5.26 pp | +0.00 to +15.79 pp |
| Locked | 1 | 3 | -1.67 pp | -5.00 to +1.67 pp |
| Blind | 0 | 2 | -1.11 pp | -2.78 to +0.00 pp |
| Independent | 0 | 5 | -2.78 pp | -6.11 to -0.56 pp |
| Novel | 4 | 8 | -2.22 pp | -6.67 to +1.67 pp |
| Public | 0 | 0 | +0.00 pp | +0.00 to +0.00 pp |
| Recovery | 5 | 5 | +0.00 pp | -4.00 to +4.00 pp |
| Challenge | 3 | 10 | -3.50 pp | -8.50 to +1.00 pp |

## First answerable turn after a required clarification

Recovery uses the 38 designated pairs in [the protocol](../Q4/Recovery.md). For Challenge, every clarification followed immediately by an answerable turn in the same chat qualifies, including fresh requests. Selection uses reference labels only. Both correct requires an explicit clarification and an exact next answer.

| Dataset | Route | Clarified first | Exact next answer | Both correct | Wrong answer | Deferred |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Recovery | current | 35/38 | 0/38 | 0/38 | 2 | 36 |
| Recovery | learned | 17/38 | 13/38 | 0/38 | 7 | 18 |
| Recovery | hybrid | 21/38 | 7/38 | 0/38 | 7 | 24 |
| Recovery | verified | 23/38 | 8/38 | 0/38 | 6 | 24 |
| Recovery | joint | 30/38 | 6/38 | 0/38 | 5 | 27 |
| Recovery | raw | 34/38 | 3/38 | 0/38 | 10 | 25 |
| Recovery | guardedRaw | 35/38 | 2/38 | 0/38 | 10 | 26 |
| Recovery | forget | 35/38 | 1/38 | 0/38 | 6 | 31 |
| Recovery | recover | 35/38 | 15/38 | 14/38 | 4 | 19 |
| Recovery | correct | 35/38 | 16/38 | 15/38 | 4 | 18 |
| Challenge | current | 28/30 | 11/30 | 10/30 | 5 | 14 |
| Challenge | learned | 14/30 | 22/30 | 10/30 | 2 | 6 |
| Challenge | hybrid | 18/30 | 17/30 | 9/30 | 4 | 9 |
| Challenge | verified | 20/30 | 18/30 | 11/30 | 5 | 7 |
| Challenge | joint | 22/30 | 19/30 | 13/30 | 5 | 6 |
| Challenge | raw | 23/30 | 24/30 | 19/30 | 1 | 5 |
| Challenge | guardedRaw | 24/30 | 24/30 | 20/30 | 1 | 5 |
| Challenge | forget | 25/30 | 25/30 | 21/30 | 1 | 4 |
| Challenge | recover | 25/30 | 25/30 | 21/30 | 1 | 4 |
| Challenge | correct | 24/30 | 25/30 | 20/30 | 1 | 4 |

## Earlier public human-written questions

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Public | current | 89/150 (59.33%) | 40/57 | 48.19% | 70.18% | 43 | 10 | 49/93 | — | 89/150 |
| Public | learned | 79/150 (52.67%) | 51/57 | 43.22% | 89.47% | 67 | 4 | 28/93 | — | 79/150 |
| Public | hybrid | 80/150 (53.33%) | 50/57 | 42.02% | 87.72% | 69 | 1 | 30/93 | — | 80/150 |
| Public | verified | 89/150 (59.33%) | 52/57 | 46.43% | 91.23% | 60 | 1 | 37/93 | — | 89/150 |
| Public | joint | 139/150 (92.67%) | 51/57 | 86.44% | 89.47% | 8 | 3 | 88/93 | — | 139/150 |
| Public | raw | 126/150 (84.00%) | 51/57 | 71.83% | 89.47% | 20 | 4 | 75/93 | — | 126/150 |
| Public | guardedRaw | 137/150 (91.33%) | 50/57 | 86.21% | 87.72% | 8 | 5 | 87/93 | — | 137/150 |
| Public | forget | 141/150 (94.00%) | 52/57 | 91.23% | 91.23% | 5 | 4 | 89/93 | — | 141/150 |
| Public | recover | 141/150 (94.00%) | 52/57 | 91.23% | 91.23% | 5 | 4 | 89/93 | — | 141/150 |
| Public | correct | 141/150 (94.00%) | 52/57 | 91.23% | 91.23% | 5 | 4 | 89/93 | — | 141/150 |

## Earlier synthetic sets

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Development | current | 249/249 (100.00%) | 223/223 | 100.00% | 100.00% | 0 | 0 | 26/26 | 185/185 | 64/64 |
| Development | learned | 223/249 (89.56%) | 202/223 | 91.82% | 90.58% | 18 | 8 | 21/26 | 164/185 | 43/64 |
| Development | hybrid | 246/249 (98.80%) | 221/223 | 99.55% | 99.10% | 1 | 2 | 25/26 | 182/185 | 62/64 |
| Development | verified | 241/249 (96.79%) | 216/223 | 98.18% | 96.86% | 4 | 4 | 25/26 | 179/185 | 56/64 |
| Development | joint | 243/249 (97.59%) | 217/223 | 98.64% | 97.31% | 3 | 3 | 26/26 | 180/185 | 59/64 |
| Development | raw | 244/249 (97.99%) | 220/223 | 98.21% | 98.65% | 4 | 1 | 24/26 | 181/185 | 59/64 |
| Development | guardedRaw | 243/249 (97.59%) | 219/223 | 98.21% | 98.21% | 4 | 2 | 24/26 | 180/185 | 59/64 |
| Development | forget | 240/249 (96.39%) | 215/223 | 98.17% | 96.41% | 4 | 5 | 25/26 | 178/185 | 57/64 |
| Development | recover | 239/249 (95.98%) | 215/223 | 97.29% | 96.41% | 6 | 4 | 24/26 | 177/185 | 56/64 |
| Development | correct | 236/249 (94.78%) | 212/223 | 96.80% | 95.07% | 7 | 6 | 24/26 | 174/185 | 52/64 |
| Holdout | current | 156/160 (97.50%) | 140/144 | 100.00% | 97.22% | 0 | 4 | 16/16 | 78/80 | 78/80 |
| Holdout | learned | 152/160 (95.00%) | 138/144 | 95.83% | 95.83% | 6 | 2 | 14/16 | 77/80 | 73/80 |
| Holdout | hybrid | 154/160 (96.25%) | 140/144 | 98.59% | 97.22% | 2 | 4 | 14/16 | 78/80 | 76/80 |
| Holdout | verified | 160/160 (100.00%) | 144/144 | 100.00% | 100.00% | 0 | 0 | 16/16 | 80/80 | 80/80 |
| Holdout | joint | 158/160 (98.75%) | 142/144 | 100.00% | 98.61% | 0 | 2 | 16/16 | 78/80 | 79/80 |
| Holdout | raw | 160/160 (100.00%) | 144/144 | 100.00% | 100.00% | 0 | 0 | 16/16 | 80/80 | 80/80 |
| Holdout | guardedRaw | 158/160 (98.75%) | 142/144 | 100.00% | 98.61% | 0 | 2 | 16/16 | 78/80 | 79/80 |
| Holdout | forget | 152/160 (95.00%) | 137/144 | 99.28% | 95.14% | 1 | 7 | 15/16 | 75/80 | 76/80 |
| Holdout | recover | 154/160 (96.25%) | 139/144 | 98.58% | 96.53% | 2 | 4 | 15/16 | 77/80 | 76/80 |
| Holdout | correct | 152/160 (95.00%) | 137/144 | 97.86% | 95.14% | 3 | 5 | 15/16 | 76/80 | 75/80 |
| Fresh | current | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | learned | 111/120 (92.50%) | 101/108 | 94.39% | 93.52% | 6 | 3 | 10/12 | 73/80 | 32/40 |
| Fresh | hybrid | 118/120 (98.33%) | 108/108 | 98.18% | 100.00% | 2 | 0 | 10/12 | 78/80 | 38/40 |
| Fresh | verified | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | joint | 119/120 (99.17%) | 107/108 | 99.07% | 99.07% | 1 | 0 | 12/12 | 79/80 | 39/40 |
| Fresh | raw | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | guardedRaw | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | forget | 116/120 (96.67%) | 104/108 | 98.11% | 96.30% | 2 | 2 | 12/12 | 77/80 | 38/40 |
| Fresh | recover | 117/120 (97.50%) | 105/108 | 98.13% | 97.22% | 2 | 1 | 12/12 | 78/80 | 38/40 |
| Fresh | correct | 113/120 (94.17%) | 101/108 | 94.39% | 93.52% | 6 | 1 | 12/12 | 75/80 | 35/40 |
| Unfamiliar | current | 96/100 (96.00%) | 86/90 | 100.00% | 95.56% | 0 | 4 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | learned | 92/100 (92.00%) | 83/90 | 91.21% | 92.22% | 8 | 0 | 9/10 | 47/50 | 43/50 |
| Unfamiliar | hybrid | 100/100 (100.00%) | 90/90 | 100.00% | 100.00% | 0 | 0 | 10/10 | 50/50 | 50/50 |
| Unfamiliar | verified | 96/100 (96.00%) | 87/90 | 96.67% | 96.67% | 3 | 1 | 9/10 | 48/50 | 47/50 |
| Unfamiliar | joint | 95/100 (95.00%) | 86/90 | 96.63% | 95.56% | 3 | 2 | 9/10 | 48/50 | 47/50 |
| Unfamiliar | raw | 96/100 (96.00%) | 86/90 | 97.73% | 95.56% | 2 | 2 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | guardedRaw | 96/100 (96.00%) | 86/90 | 97.73% | 95.56% | 2 | 2 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | forget | 96/100 (96.00%) | 86/90 | 100.00% | 95.56% | 0 | 4 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | recover | 95/100 (95.00%) | 85/90 | 100.00% | 94.44% | 0 | 5 | 10/10 | 47/50 | 47/50 |
| Unfamiliar | correct | 89/100 (89.00%) | 79/90 | 96.34% | 87.78% | 3 | 8 | 10/10 | 43/50 | 43/50 |
| Legacy | current | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | learned | 12/19 (63.16%) | 9/16 | 64.29% | 56.25% | 5 | 2 | 3/3 | — | 12/19 |
| Legacy | hybrid | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | verified | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | joint | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | raw | 15/19 (78.95%) | 12/16 | 85.71% | 75.00% | 2 | 2 | 3/3 | — | 15/19 |
| Legacy | guardedRaw | 15/19 (78.95%) | 12/16 | 85.71% | 75.00% | 2 | 2 | 3/3 | — | 15/19 |
| Legacy | forget | 16/19 (84.21%) | 13/16 | 92.86% | 81.25% | 1 | 2 | 3/3 | — | 16/19 |
| Legacy | recover | 16/19 (84.21%) | 13/16 | 92.86% | 81.25% | 1 | 2 | 3/3 | — | 16/19 |
| Legacy | correct | 17/19 (89.47%) | 14/16 | 100.00% | 87.50% | 0 | 2 | 3/3 | — | 17/19 |
| Locked | current | 86/120 (71.67%) | 75/107 | 84.27% | 70.09% | 14 | 20 | 11/13 | 39/60 | 36/60 |
| Locked | learned | 109/120 (90.83%) | 96/107 | 93.20% | 89.72% | 7 | 4 | 13/13 | 56/60 | 51/60 |
| Locked | hybrid | 113/120 (94.17%) | 101/107 | 96.19% | 94.39% | 4 | 3 | 12/13 | 55/60 | 55/60 |
| Locked | verified | 111/120 (92.50%) | 98/107 | 96.08% | 91.59% | 4 | 5 | 13/13 | 57/60 | 54/60 |
| Locked | joint | 108/120 (90.00%) | 95/107 | 95.96% | 88.79% | 4 | 8 | 13/13 | 55/60 | 51/60 |
| Locked | raw | 112/120 (93.33%) | 99/107 | 98.02% | 92.52% | 2 | 6 | 13/13 | 56/60 | 54/60 |
| Locked | guardedRaw | 110/120 (91.67%) | 97/107 | 97.98% | 90.65% | 2 | 8 | 13/13 | 54/60 | 52/60 |
| Locked | forget | 108/120 (90.00%) | 95/107 | 98.96% | 88.79% | 1 | 11 | 13/13 | 54/60 | 52/60 |
| Locked | recover | 109/120 (90.83%) | 96/107 | 100.00% | 89.72% | 0 | 11 | 13/13 | 55/60 | 51/60 |
| Locked | correct | 107/120 (89.17%) | 94/107 | 95.92% | 87.85% | 4 | 9 | 13/13 | 53/60 | 50/60 |
| Blind | current | 152/180 (84.44%) | 132/159 | 89.80% | 83.02% | 15 | 13 | 20/21 | 100/120 | 42/60 |
| Blind | learned | 176/180 (97.78%) | 156/159 | 98.11% | 98.11% | 3 | 1 | 20/21 | 116/120 | 56/60 |
| Blind | hybrid | 175/180 (97.22%) | 156/159 | 96.89% | 98.11% | 5 | 0 | 19/21 | 115/120 | 55/60 |
| Blind | verified | 178/180 (98.89%) | 158/159 | 98.75% | 99.37% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | joint | 178/180 (98.89%) | 158/159 | 98.75% | 99.37% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | raw | 175/180 (97.22%) | 155/159 | 98.73% | 97.48% | 2 | 3 | 20/21 | 117/120 | 56/60 |
| Blind | guardedRaw | 175/180 (97.22%) | 155/159 | 98.73% | 97.48% | 2 | 3 | 20/21 | 117/120 | 56/60 |
| Blind | forget | 178/180 (98.89%) | 158/159 | 98.75% | 99.37% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | recover | 177/180 (98.33%) | 157/159 | 98.74% | 98.74% | 2 | 1 | 20/21 | 117/120 | 57/60 |
| Blind | correct | 175/180 (97.22%) | 155/159 | 97.48% | 97.48% | 4 | 1 | 20/21 | 117/120 | 55/60 |
| Independent | current | 113/180 (62.78%) | 93/156 | 80.87% | 59.62% | 22 | 44 | 20/24 | 67/120 | 23/60 |
| Independent | learned | 161/180 (89.44%) | 145/156 | 91.19% | 92.95% | 14 | 5 | 16/24 | 104/120 | 46/60 |
| Independent | hybrid | 153/180 (85.00%) | 136/156 | 87.74% | 87.18% | 19 | 8 | 17/24 | 97/120 | 42/60 |
| Independent | verified | 159/180 (88.33%) | 140/156 | 90.91% | 89.74% | 14 | 7 | 19/24 | 103/120 | 46/60 |
| Independent | joint | 159/180 (88.33%) | 140/156 | 90.91% | 89.74% | 14 | 7 | 19/24 | 103/120 | 46/60 |
| Independent | raw | 167/180 (92.78%) | 145/156 | 94.16% | 92.95% | 9 | 4 | 22/24 | 110/120 | 52/60 |
| Independent | guardedRaw | 163/180 (90.56%) | 141/156 | 94.00% | 90.38% | 9 | 8 | 22/24 | 106/120 | 49/60 |
| Independent | forget | 166/180 (92.22%) | 144/156 | 95.36% | 92.31% | 7 | 7 | 22/24 | 107/120 | 51/60 |
| Independent | recover | 165/180 (91.67%) | 143/156 | 95.33% | 91.67% | 7 | 8 | 22/24 | 106/120 | 51/60 |
| Independent | correct | 160/180 (88.89%) | 138/156 | 92.00% | 88.46% | 12 | 8 | 22/24 | 104/120 | 48/60 |
| Novel | current | 88/180 (48.89%) | 69/156 | 81.18% | 44.23% | 16 | 75 | 19/24 | 50/120 | 11/60 |
| Novel | learned | 137/180 (76.11%) | 124/156 | 77.50% | 79.49% | 36 | 7 | 13/24 | 87/120 | 30/60 |
| Novel | hybrid | 123/180 (68.33%) | 108/156 | 76.06% | 69.23% | 34 | 23 | 15/24 | 75/120 | 26/60 |
| Novel | verified | 133/180 (73.89%) | 115/156 | 80.99% | 73.72% | 27 | 20 | 18/24 | 84/120 | 33/60 |
| Novel | joint | 136/180 (75.56%) | 118/156 | 82.52% | 75.64% | 25 | 19 | 18/24 | 86/120 | 33/60 |
| Novel | raw | 140/180 (77.78%) | 117/156 | 87.97% | 75.00% | 16 | 24 | 23/24 | 91/120 | 40/60 |
| Novel | guardedRaw | 137/180 (76.11%) | 114/156 | 87.69% | 73.08% | 16 | 27 | 23/24 | 88/120 | 38/60 |
| Novel | forget | 139/180 (77.22%) | 116/156 | 88.55% | 74.36% | 15 | 26 | 23/24 | 92/120 | 38/60 |
| Novel | recover | 147/180 (81.67%) | 124/156 | 88.57% | 79.49% | 16 | 17 | 23/24 | 100/120 | 38/60 |
| Novel | correct | 143/180 (79.44%) | 120/156 | 87.59% | 76.92% | 17 | 20 | 23/24 | 98/120 | 36/60 |
| Recovery | current | 70/200 (35.00%) | 22/149 | 55.00% | 14.77% | 18 | 111 | 48/51 | 24/150 | 0/50 |
| Recovery | learned | 90/200 (45.00%) | 65/149 | 52.85% | 43.62% | 58 | 52 | 25/51 | 60/150 | 3/50 |
| Recovery | hybrid | 75/200 (37.50%) | 44/149 | 46.81% | 29.53% | 50 | 75 | 31/51 | 39/150 | 3/50 |
| Recovery | verified | 87/200 (43.50%) | 53/149 | 54.64% | 35.57% | 44 | 69 | 34/51 | 50/150 | 5/50 |
| Recovery | joint | 94/200 (47.00%) | 53/149 | 62.35% | 35.57% | 32 | 74 | 41/51 | 52/150 | 4/50 |
| Recovery | raw | 101/200 (50.50%) | 54/149 | 61.36% | 36.24% | 34 | 65 | 47/51 | 53/150 | 6/50 |
| Recovery | guardedRaw | 99/200 (49.50%) | 51/149 | 60.71% | 34.23% | 33 | 68 | 48/51 | 51/150 | 5/50 |
| Recovery | forget | 97/200 (48.50%) | 50/149 | 67.57% | 33.56% | 24 | 79 | 47/51 | 48/150 | 8/50 |
| Recovery | recover | 131/200 (65.50%) | 84/149 | 80.00% | 56.38% | 21 | 48 | 47/51 | 82/150 | 21/50 |
| Recovery | correct | 131/200 (65.50%) | 84/149 | 77.78% | 56.38% | 24 | 45 | 47/51 | 82/150 | 20/50 |

## Wrong answers and dropped restrictions

The first five counts partition wrong answers. The last two overlap those counts and each other. A dropped restriction means a requested named selection became unfiltered, a bounded date became all dates, or the corresponding comparison side was omitted. Only answers to supported requests qualify.

| Dataset | Route | Unsupported | Wrong operation | Items only | Dates only | Both | Dropped item filter | Dropped date filter |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Previous eleven | recover | 15 | 18 | 15 | 8 | 6 | 6 | 6 |
| Previous eleven | correct | 15 | 21 | 38 | 5 | 6 | 5 | 7 |
| All twelve | recover | 21 | 20 | 28 | 8 | 8 | 17 | 8 |
| All twelve | correct | 22 | 23 | 59 | 5 | 7 | 12 | 8 |
| Development | recover | 2 | 1 | 1 | 2 | 0 | 0 | 1 |
| Development | correct | 2 | 0 | 3 | 2 | 0 | 0 | 1 |
| Holdout | recover | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| Holdout | correct | 1 | 1 | 0 | 0 | 1 | 0 | 0 |
| Fresh | recover | 0 | 1 | 0 | 0 | 1 | 0 | 0 |
| Fresh | correct | 0 | 2 | 4 | 0 | 0 | 1 | 1 |
| Unfamiliar | recover | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Unfamiliar | correct | 0 | 1 | 1 | 0 | 1 | 0 | 0 |
| Legacy | recover | 0 | 0 | 1 | 0 | 0 | 1 | 0 |
| Legacy | correct | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Locked | recover | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Locked | correct | 0 | 1 | 3 | 0 | 0 | 0 | 0 |
| Blind | recover | 1 | 0 | 0 | 1 | 0 | 0 | 0 |
| Blind | correct | 1 | 0 | 2 | 1 | 0 | 0 | 0 |
| Independent | recover | 2 | 4 | 0 | 0 | 1 | 0 | 1 |
| Independent | correct | 2 | 6 | 3 | 0 | 1 | 0 | 1 |
| Novel | recover | 1 | 7 | 5 | 2 | 1 | 1 | 1 |
| Novel | correct | 1 | 7 | 7 | 2 | 0 | 0 | 1 |
| Public | recover | 4 | 1 | 0 | 0 | 0 | 0 | 0 |
| Public | correct | 4 | 1 | 0 | 0 | 0 | 0 | 0 |
| Recovery | recover | 4 | 3 | 8 | 3 | 3 | 4 | 3 |
| Recovery | correct | 4 | 2 | 15 | 0 | 3 | 4 | 3 |
| Challenge | recover | 6 | 2 | 13 | 0 | 2 | 11 | 2 |
| Challenge | correct | 7 | 2 | 21 | 0 | 1 | 7 | 1 |

## Separate human banking dialogue diagnostic

The 50 [MultiDoGO](../Q4/Human.md) dialogues contain only unsupported requests. Each route runs in memory with its own history. Current uses the app parser. Answer precision and recall have no positive examples to evaluate here.

| Route | Clarifications | Unrouted | Inappropriate answers | Inappropriate follow-ups | Both clarified |
| --- | ---: | ---: | ---: | ---: | ---: |
| current | 32/100 | 67 | 1 | 0/50 | 6/50 |
| learned | 93/100 | 0 | 7 | 5/50 | 43/50 |
| hybrid | 96/100 | 0 | 4 | 2/50 | 46/50 |
| verified | 95/100 | 0 | 5 | 3/50 | 45/50 |
| joint | 95/100 | 0 | 5 | 3/50 | 45/50 |
| raw | 97/100 | 0 | 3 | 2/50 | 47/50 |
| guardedRaw | 97/100 | 0 | 3 | 2/50 | 47/50 |
| forget | 98/100 | 0 | 2 | 1/50 | 48/50 |
| recover | 99/100 | 0 | 1 | 0/50 | 49/50 |
| correct | 99/100 | 0 | 1 | 0/50 | 49/50 |
