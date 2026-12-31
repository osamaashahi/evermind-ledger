# Q3 query evaluation

The routes are the app (current), Q1 alone (learned), Q1 hybrid (hybrid), Q2 (verified) and Q3 (joint). Exact turns include appropriate clarifications. Correct answers and recall use answerable questions as the denominator. Precision uses all answers given.

## Human-written single-turn questions

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Public | current | 89/150 (59.3%) | 40/57 | 48.2% | 70.2% | 43 | 10 | 49/93 | — | 89/150 |
| Public | learned | 79/150 (52.7%) | 51/57 | 43.2% | 89.5% | 67 | 4 | 28/93 | — | 79/150 |
| Public | hybrid | 80/150 (53.3%) | 50/57 | 42.0% | 87.7% | 69 | 1 | 30/93 | — | 80/150 |
| Public | verified | 89/150 (59.3%) | 52/57 | 46.4% | 91.2% | 60 | 1 | 37/93 | — | 89/150 |
| Public | joint | 139/150 (92.7%) | 51/57 | 86.4% | 89.5% | 8 | 3 | 88/93 | — | 139/150 |

## New synthetic conversations

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Novel | current | 88/180 (48.9%) | 69/156 | 81.2% | 44.2% | 16 | 75 | 19/24 | 50/120 | 11/60 |
| Novel | learned | 137/180 (76.1%) | 124/156 | 77.5% | 79.5% | 36 | 7 | 13/24 | 87/120 | 30/60 |
| Novel | hybrid | 123/180 (68.3%) | 108/156 | 76.1% | 69.2% | 34 | 23 | 15/24 | 75/120 | 26/60 |
| Novel | verified | 133/180 (73.9%) | 115/156 | 81.0% | 73.7% | 27 | 20 | 18/24 | 84/120 | 33/60 |
| Novel | joint | 136/180 (75.6%) | 118/156 | 82.5% | 75.6% | 25 | 19 | 18/24 | 86/120 | 33/60 |

## Earlier synthetic datasets

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Development | current | 249/249 (100.0%) | 223/223 | 100.0% | 100.0% | 0 | 0 | 26/26 | 185/185 | 64/64 |
| Development | learned | 223/249 (89.6%) | 202/223 | 91.8% | 90.6% | 18 | 8 | 21/26 | 164/185 | 43/64 |
| Development | hybrid | 246/249 (98.8%) | 221/223 | 99.5% | 99.1% | 1 | 2 | 25/26 | 182/185 | 62/64 |
| Development | verified | 241/249 (96.8%) | 216/223 | 98.2% | 96.9% | 4 | 4 | 25/26 | 179/185 | 56/64 |
| Development | joint | 243/249 (97.6%) | 217/223 | 98.6% | 97.3% | 3 | 3 | 26/26 | 180/185 | 59/64 |
| Holdout | current | 156/160 (97.5%) | 140/144 | 100.0% | 97.2% | 0 | 4 | 16/16 | 78/80 | 78/80 |
| Holdout | learned | 152/160 (95.0%) | 138/144 | 95.8% | 95.8% | 6 | 2 | 14/16 | 77/80 | 73/80 |
| Holdout | hybrid | 154/160 (96.2%) | 140/144 | 98.6% | 97.2% | 2 | 4 | 14/16 | 78/80 | 76/80 |
| Holdout | verified | 160/160 (100.0%) | 144/144 | 100.0% | 100.0% | 0 | 0 | 16/16 | 80/80 | 80/80 |
| Holdout | joint | 158/160 (98.8%) | 142/144 | 100.0% | 98.6% | 0 | 2 | 16/16 | 78/80 | 79/80 |
| Fresh | current | 120/120 (100.0%) | 108/108 | 100.0% | 100.0% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | learned | 111/120 (92.5%) | 101/108 | 94.4% | 93.5% | 6 | 3 | 10/12 | 73/80 | 32/40 |
| Fresh | hybrid | 118/120 (98.3%) | 108/108 | 98.2% | 100.0% | 2 | 0 | 10/12 | 78/80 | 38/40 |
| Fresh | verified | 120/120 (100.0%) | 108/108 | 100.0% | 100.0% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | joint | 119/120 (99.2%) | 107/108 | 99.1% | 99.1% | 1 | 0 | 12/12 | 79/80 | 39/40 |
| Unfamiliar | current | 96/100 (96.0%) | 86/90 | 100.0% | 95.6% | 0 | 4 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | learned | 92/100 (92.0%) | 83/90 | 91.2% | 92.2% | 8 | 0 | 9/10 | 47/50 | 43/50 |
| Unfamiliar | hybrid | 100/100 (100.0%) | 90/90 | 100.0% | 100.0% | 0 | 0 | 10/10 | 50/50 | 50/50 |
| Unfamiliar | verified | 96/100 (96.0%) | 87/90 | 96.7% | 96.7% | 3 | 1 | 9/10 | 48/50 | 47/50 |
| Unfamiliar | joint | 95/100 (95.0%) | 86/90 | 96.6% | 95.6% | 3 | 2 | 9/10 | 48/50 | 47/50 |
| Legacy | current | 19/19 (100.0%) | 16/16 | 100.0% | 100.0% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | learned | 12/19 (63.2%) | 9/16 | 64.3% | 56.2% | 5 | 2 | 3/3 | — | 12/19 |
| Legacy | hybrid | 19/19 (100.0%) | 16/16 | 100.0% | 100.0% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | verified | 19/19 (100.0%) | 16/16 | 100.0% | 100.0% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | joint | 19/19 (100.0%) | 16/16 | 100.0% | 100.0% | 0 | 0 | 3/3 | — | 19/19 |
| Locked | current | 86/120 (71.7%) | 75/107 | 84.3% | 70.1% | 14 | 20 | 11/13 | 39/60 | 36/60 |
| Locked | learned | 109/120 (90.8%) | 96/107 | 93.2% | 89.7% | 7 | 4 | 13/13 | 56/60 | 51/60 |
| Locked | hybrid | 113/120 (94.2%) | 101/107 | 96.2% | 94.4% | 4 | 3 | 12/13 | 55/60 | 55/60 |
| Locked | verified | 111/120 (92.5%) | 98/107 | 96.1% | 91.6% | 4 | 5 | 13/13 | 57/60 | 54/60 |
| Locked | joint | 108/120 (90.0%) | 95/107 | 96.0% | 88.8% | 4 | 8 | 13/13 | 55/60 | 51/60 |
| Blind | current | 152/180 (84.4%) | 132/159 | 89.8% | 83.0% | 15 | 13 | 20/21 | 100/120 | 42/60 |
| Blind | learned | 176/180 (97.8%) | 156/159 | 98.1% | 98.1% | 3 | 1 | 20/21 | 116/120 | 56/60 |
| Blind | hybrid | 175/180 (97.2%) | 156/159 | 96.9% | 98.1% | 5 | 0 | 19/21 | 115/120 | 55/60 |
| Blind | verified | 178/180 (98.9%) | 158/159 | 98.8% | 99.4% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | joint | 178/180 (98.9%) | 158/159 | 98.8% | 99.4% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Independent | current | 113/180 (62.8%) | 93/156 | 80.9% | 59.6% | 22 | 44 | 20/24 | 67/120 | 23/60 |
| Independent | learned | 161/180 (89.4%) | 145/156 | 91.2% | 92.9% | 14 | 5 | 16/24 | 104/120 | 46/60 |
| Independent | hybrid | 153/180 (85.0%) | 136/156 | 87.7% | 87.2% | 19 | 8 | 17/24 | 97/120 | 42/60 |
| Independent | verified | 159/180 (88.3%) | 140/156 | 90.9% | 89.7% | 14 | 7 | 19/24 | 103/120 | 46/60 |
| Independent | joint | 159/180 (88.3%) | 140/156 | 90.9% | 89.7% | 14 | 7 | 19/24 | 103/120 | 46/60 |

## Totals across fixtures

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Previous eight | current | 991/1128 (87.9%) | 873/1003 | 94.5% | 87.0% | 51 | 85 | 118/125 | 597/695 | 350/433 |
| Previous eight | learned | 1036/1128 (91.8%) | 930/1003 | 93.3% | 92.7% | 67 | 25 | 106/125 | 637/695 | 356/433 |
| Previous eight | hybrid | 1078/1128 (95.6%) | 968/1003 | 96.7% | 96.5% | 33 | 17 | 110/125 | 655/695 | 397/433 |
| Previous eight | verified | 1084/1128 (96.1%) | 967/1003 | 97.3% | 96.4% | 27 | 17 | 117/125 | 665/695 | 400/433 |
| Previous eight | joint | 1079/1128 (95.7%) | 961/1003 | 97.3% | 95.8% | 27 | 22 | 118/125 | 661/695 | 398/433 |
| All synthetic | current | 1079/1308 (82.5%) | 942/1159 | 93.4% | 81.3% | 67 | 160 | 137/149 | 647/815 | 361/493 |
| All synthetic | learned | 1173/1308 (89.7%) | 1054/1159 | 91.1% | 90.9% | 103 | 32 | 119/149 | 724/815 | 386/493 |
| All synthetic | hybrid | 1201/1308 (91.8%) | 1076/1159 | 94.1% | 92.8% | 67 | 40 | 125/149 | 730/815 | 423/493 |
| All synthetic | verified | 1217/1308 (93.0%) | 1082/1159 | 95.2% | 93.4% | 54 | 37 | 135/149 | 749/815 | 433/493 |
| All synthetic | joint | 1215/1308 (92.9%) | 1079/1159 | 95.4% | 93.1% | 52 | 41 | 136/149 | 747/815 | 431/493 |
| Combined | current | 1168/1458 (80.1%) | 982/1216 | 89.9% | 80.8% | 110 | 170 | 186/242 | 647/815 | 450/643 |
| Combined | learned | 1252/1458 (85.9%) | 1105/1216 | 86.7% | 90.9% | 170 | 36 | 147/242 | 724/815 | 465/643 |
| Combined | hybrid | 1281/1458 (87.9%) | 1126/1216 | 89.2% | 92.6% | 136 | 41 | 155/242 | 730/815 | 503/643 |
| Combined | verified | 1306/1458 (89.6%) | 1134/1216 | 90.9% | 93.3% | 114 | 38 | 172/242 | 749/815 | 522/643 |
| Combined | joint | 1354/1458 (92.9%) | 1130/1216 | 95.0% | 92.9% | 60 | 44 | 224/242 | 747/815 | 570/643 |

## Q3 compared with Q2 on the same conversations

Intervals use 10,000 paired bootstrap draws of whole conversations within each dataset. Changes are in percentage points.

| Dataset | Gained | Lost | Exact-turn change | Paired 95% interval |
| --- | ---: | ---: | ---: | ---: |
| Development | 3 | 1 | +0.8 pp | -0.8 to +2.4 pp |
| Holdout | 0 | 2 | -1.2 pp | -3.9 to +0.0 pp |
| Fresh | 0 | 1 | -0.8 pp | -2.5 to +0.0 pp |
| Unfamiliar | 1 | 2 | -1.0 pp | -6.0 to +3.0 pp |
| Legacy | 0 | 0 | +0.0 pp | +0.0 to +0.0 pp |
| Locked | 0 | 3 | -2.5 pp | -5.8 to +0.0 pp |
| Blind | 0 | 0 | +0.0 pp | +0.0 to +0.0 pp |
| Independent | 1 | 1 | +0.0 pp | -1.7 to +1.7 pp |
| Novel | 6 | 3 | +1.7 pp | -2.2 to +5.6 pp |
| Public | 51 | 1 | +33.3 pp | +26.0 to +41.3 pp |

## Incorrect answers by cause

Operation errors take precedence over item and date errors. Each incorrect answer appears once.

| Dataset | Route | Unsupported | Wrong operation | Items only | Dates only | Items and dates |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Public | current | 36 | 2 | 5 | 0 | 0 |
| Public | learned | 65 | 2 | 0 | 0 | 0 |
| Public | hybrid | 63 | 3 | 3 | 0 | 0 |
| Public | verified | 56 | 3 | 1 | 0 | 0 |
| Public | joint | 5 | 2 | 1 | 0 | 0 |
| Novel | current | 4 | 2 | 8 | 1 | 1 |
| Novel | learned | 11 | 13 | 4 | 8 | 0 |
| Novel | hybrid | 9 | 8 | 11 | 6 | 0 |
| Novel | verified | 6 | 9 | 6 | 6 | 0 |
| Novel | joint | 6 | 6 | 7 | 5 | 1 |
| Previous eight | current | 6 | 0 | 38 | 2 | 5 |
| Previous eight | learned | 19 | 30 | 10 | 6 | 2 |
| Previous eight | hybrid | 15 | 2 | 12 | 0 | 4 |
| Previous eight | verified | 8 | 5 | 9 | 4 | 1 |
| Previous eight | joint | 7 | 4 | 9 | 4 | 3 |
| All synthetic | current | 10 | 2 | 46 | 3 | 6 |
| All synthetic | learned | 30 | 43 | 14 | 14 | 2 |
| All synthetic | hybrid | 24 | 10 | 23 | 6 | 4 |
| All synthetic | verified | 14 | 14 | 15 | 10 | 1 |
| All synthetic | joint | 13 | 10 | 16 | 9 | 4 |
| Combined | current | 46 | 4 | 51 | 3 | 6 |
| Combined | learned | 95 | 45 | 14 | 14 | 2 |
| Combined | hybrid | 87 | 13 | 26 | 6 | 4 |
| Combined | verified | 70 | 17 | 16 | 10 | 1 |
| Combined | joint | 18 | 12 | 17 | 9 | 4 |

## Public questions by annotation

Each route shows exact turns. The answerable column counts questions that need a financial answer.

| Group | Answerable | current | learned | hybrid | verified | joint |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| account | 0 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 |
| compare | 1 | 0/1 | 1/1 | 1/1 | 1/1 | 1/1 |
| future-period | 0 | 2/2 | 0/2 | 0/2 | 1/2 | 1/2 |
| income-or-budget | 0 | 4/4 | 4/4 | 4/4 | 4/4 | 4/4 |
| list | 2 | 1/2 | 1/2 | 1/2 | 1/2 | 1/2 |
| merchant | 0 | 7/8 | 2/8 | 6/8 | 5/8 | 6/8 |
| relative-baseline | 0 | 21/22 | 1/22 | 7/22 | 7/22 | 22/22 |
| statement | 0 | 0/5 | 2/5 | 4/5 | 4/5 | 5/5 |
| time-of-day | 0 | 2/3 | 2/3 | 2/3 | 2/3 | 2/3 |
| total | 54 | 39/54 | 49/54 | 48/54 | 50/54 | 49/54 |
| unclear-request | 0 | 2/3 | 2/3 | 1/3 | 2/3 | 2/3 |
| unit-or-rate | 0 | 1/1 | 1/1 | 1/1 | 1/1 | 1/1 |
| unspecified-window | 0 | 8/43 | 12/43 | 3/43 | 9/43 | 43/43 |

## Public questions by earlier V2 intent use

Each route shows exact turns. The answerable column counts questions that need a financial answer.

| Group | Answerable | current | learned | hybrid | verified | joint |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Earlier intent test | 13 | 18/29 | 18/29 | 21/29 | 19/29 | 26/29 |
| Earlier intent train | 43 | 59/92 | 52/92 | 50/92 | 58/92 | 86/92 |
| No prior intent match | 1 | 12/29 | 9/29 | 9/29 | 12/29 | 27/29 |

## Novel turns without repeated wording

Exclude turns matching one of the previous eight sets after case and punctuation normalization. Keep preceding turns in the conversation history.

- current scored 88/180
- learned scored 137/180
- hybrid scored 123/180
- verified scored 133/180
- joint scored 136/180
