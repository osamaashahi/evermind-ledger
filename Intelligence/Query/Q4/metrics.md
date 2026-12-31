# Q4 conversational recovery evaluation

The routes are the app (current), Q1 alone (learned), Q1 hybrid (hybrid), Q2 (verified), Q3 (joint), the Q3 scorer alone (raw) or with unsupported checks (guardedRaw), and Q4 without (forget) or with (recover) pending memory. Each builds its own history.

Exact turns include correct clarifications. Precision divides correct answers by all answers given. Recall divides them by answerable requests. Missed counts supported requests deferred. Follow-ups count exact turns after each opening. Pooled rates weight each turn equally. The separate human dialogue study is excluded.

## New synthetic recovery chats

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Recovery | current | 70/200 (35.00%) | 22/149 | 55.00% | 14.77% | 18 | 111 | 48/51 | 24/150 | 0/50 |
| Recovery | learned | 90/200 (45.00%) | 65/149 | 52.85% | 43.62% | 58 | 52 | 25/51 | 60/150 | 3/50 |
| Recovery | hybrid | 75/200 (37.50%) | 44/149 | 46.81% | 29.53% | 50 | 75 | 31/51 | 39/150 | 3/50 |
| Recovery | verified | 87/200 (43.50%) | 53/149 | 54.64% | 35.57% | 44 | 69 | 34/51 | 50/150 | 5/50 |
| Recovery | joint | 94/200 (47.00%) | 53/149 | 62.35% | 35.57% | 32 | 74 | 41/51 | 52/150 | 4/50 |
| Recovery | raw | 101/200 (50.50%) | 54/149 | 61.36% | 36.24% | 34 | 65 | 47/51 | 53/150 | 6/50 |
| Recovery | guardedRaw | 99/200 (49.50%) | 51/149 | 60.71% | 34.23% | 33 | 68 | 48/51 | 51/150 | 5/50 |
| Recovery | forget | 97/200 (48.50%) | 50/149 | 67.57% | 33.56% | 24 | 79 | 47/51 | 48/150 | 8/50 |
| Recovery | recover | 131/200 (65.50%) | 84/149 | 80.00% | 56.38% | 21 | 48 | 47/51 | 82/150 | 21/50 |

## Recovery after a required clarification

The same 38 pairs from r01–r38 are scored for every route. A correct repair requires an exact answer on the second turn of the pair. Both correct also requires explicit clarification on the preceding turn. The final four columns split exact repairs by type. See [the protocol](Recovery.md).

| Route | Clarified first | Exact repair | Both correct | Wrong repair answer | Deferred repair | Time | Filter withdrawal | Operation | Comparison |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| current | 35/38 | 0/38 | 0/38 | 2 | 36 | 0/16 | 0/12 | 0/6 | 0/4 |
| learned | 17/38 | 13/38 | 0/38 | 7 | 18 | 9/16 | 0/12 | 1/6 | 3/4 |
| hybrid | 21/38 | 7/38 | 0/38 | 7 | 24 | 4/16 | 0/12 | 0/6 | 3/4 |
| verified | 23/38 | 8/38 | 0/38 | 6 | 24 | 6/16 | 0/12 | 0/6 | 2/4 |
| joint | 30/38 | 6/38 | 0/38 | 5 | 27 | 5/16 | 0/12 | 0/6 | 1/4 |
| raw | 34/38 | 3/38 | 0/38 | 10 | 25 | 3/16 | 0/12 | 0/6 | 0/4 |
| guardedRaw | 35/38 | 2/38 | 0/38 | 10 | 26 | 2/16 | 0/12 | 0/6 | 0/4 |
| forget | 35/38 | 1/38 | 0/38 | 6 | 31 | 1/16 | 0/12 | 0/6 | 0/4 |
| recover | 35/38 | 15/38 | 14/38 | 4 | 19 | 5/16 | 7/12 | 2/6 | 1/4 |

## Recovery without repeated wording

Omit three turns matching a previous test after normalization. Retain them in chat history. Other Recovery scores use the full fixture.

| Route | Exact turns | Correct answers | Precision | Recall |
| --- | ---: | ---: | ---: | ---: |
| current | 68/197 (34.52%) | 21/147 | 53.85% | 14.29% |
| learned | 88/197 (44.67%) | 64/147 | 52.46% | 43.54% |
| hybrid | 73/197 (37.06%) | 43/147 | 46.24% | 29.25% |
| verified | 85/197 (43.15%) | 52/147 | 54.17% | 35.37% |
| joint | 92/197 (46.70%) | 52/147 | 61.90% | 35.37% |
| raw | 99/197 (50.25%) | 53/147 | 60.92% | 36.05% |
| guardedRaw | 97/197 (49.24%) | 50/147 | 60.24% | 34.01% |
| forget | 95/197 (48.22%) | 49/147 | 67.12% | 33.33% |
| recover | 128/197 (64.97%) | 82/147 | 79.61% | 55.78% |

## Public human-written single-turn questions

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
| Holdout | current | 156/160 (97.50%) | 140/144 | 100.00% | 97.22% | 0 | 4 | 16/16 | 78/80 | 78/80 |
| Holdout | learned | 152/160 (95.00%) | 138/144 | 95.83% | 95.83% | 6 | 2 | 14/16 | 77/80 | 73/80 |
| Holdout | hybrid | 154/160 (96.25%) | 140/144 | 98.59% | 97.22% | 2 | 4 | 14/16 | 78/80 | 76/80 |
| Holdout | verified | 160/160 (100.00%) | 144/144 | 100.00% | 100.00% | 0 | 0 | 16/16 | 80/80 | 80/80 |
| Holdout | joint | 158/160 (98.75%) | 142/144 | 100.00% | 98.61% | 0 | 2 | 16/16 | 78/80 | 79/80 |
| Holdout | raw | 160/160 (100.00%) | 144/144 | 100.00% | 100.00% | 0 | 0 | 16/16 | 80/80 | 80/80 |
| Holdout | guardedRaw | 158/160 (98.75%) | 142/144 | 100.00% | 98.61% | 0 | 2 | 16/16 | 78/80 | 79/80 |
| Holdout | forget | 152/160 (95.00%) | 137/144 | 99.28% | 95.14% | 1 | 7 | 15/16 | 75/80 | 76/80 |
| Holdout | recover | 154/160 (96.25%) | 139/144 | 98.58% | 96.53% | 2 | 4 | 15/16 | 77/80 | 76/80 |
| Fresh | current | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | learned | 111/120 (92.50%) | 101/108 | 94.39% | 93.52% | 6 | 3 | 10/12 | 73/80 | 32/40 |
| Fresh | hybrid | 118/120 (98.33%) | 108/108 | 98.18% | 100.00% | 2 | 0 | 10/12 | 78/80 | 38/40 |
| Fresh | verified | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | joint | 119/120 (99.17%) | 107/108 | 99.07% | 99.07% | 1 | 0 | 12/12 | 79/80 | 39/40 |
| Fresh | raw | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | guardedRaw | 120/120 (100.00%) | 108/108 | 100.00% | 100.00% | 0 | 0 | 12/12 | 80/80 | 40/40 |
| Fresh | forget | 116/120 (96.67%) | 104/108 | 98.11% | 96.30% | 2 | 2 | 12/12 | 77/80 | 38/40 |
| Fresh | recover | 117/120 (97.50%) | 105/108 | 98.13% | 97.22% | 2 | 1 | 12/12 | 78/80 | 38/40 |
| Unfamiliar | current | 96/100 (96.00%) | 86/90 | 100.00% | 95.56% | 0 | 4 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | learned | 92/100 (92.00%) | 83/90 | 91.21% | 92.22% | 8 | 0 | 9/10 | 47/50 | 43/50 |
| Unfamiliar | hybrid | 100/100 (100.00%) | 90/90 | 100.00% | 100.00% | 0 | 0 | 10/10 | 50/50 | 50/50 |
| Unfamiliar | verified | 96/100 (96.00%) | 87/90 | 96.67% | 96.67% | 3 | 1 | 9/10 | 48/50 | 47/50 |
| Unfamiliar | joint | 95/100 (95.00%) | 86/90 | 96.63% | 95.56% | 3 | 2 | 9/10 | 48/50 | 47/50 |
| Unfamiliar | raw | 96/100 (96.00%) | 86/90 | 97.73% | 95.56% | 2 | 2 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | guardedRaw | 96/100 (96.00%) | 86/90 | 97.73% | 95.56% | 2 | 2 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | forget | 96/100 (96.00%) | 86/90 | 100.00% | 95.56% | 0 | 4 | 10/10 | 48/50 | 48/50 |
| Unfamiliar | recover | 95/100 (95.00%) | 85/90 | 100.00% | 94.44% | 0 | 5 | 10/10 | 47/50 | 47/50 |
| Legacy | current | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | learned | 12/19 (63.16%) | 9/16 | 64.29% | 56.25% | 5 | 2 | 3/3 | — | 12/19 |
| Legacy | hybrid | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | verified | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | joint | 19/19 (100.00%) | 16/16 | 100.00% | 100.00% | 0 | 0 | 3/3 | — | 19/19 |
| Legacy | raw | 15/19 (78.95%) | 12/16 | 85.71% | 75.00% | 2 | 2 | 3/3 | — | 15/19 |
| Legacy | guardedRaw | 15/19 (78.95%) | 12/16 | 85.71% | 75.00% | 2 | 2 | 3/3 | — | 15/19 |
| Legacy | forget | 16/19 (84.21%) | 13/16 | 92.86% | 81.25% | 1 | 2 | 3/3 | — | 16/19 |
| Legacy | recover | 16/19 (84.21%) | 13/16 | 92.86% | 81.25% | 1 | 2 | 3/3 | — | 16/19 |
| Locked | current | 86/120 (71.67%) | 75/107 | 84.27% | 70.09% | 14 | 20 | 11/13 | 39/60 | 36/60 |
| Locked | learned | 109/120 (90.83%) | 96/107 | 93.20% | 89.72% | 7 | 4 | 13/13 | 56/60 | 51/60 |
| Locked | hybrid | 113/120 (94.17%) | 101/107 | 96.19% | 94.39% | 4 | 3 | 12/13 | 55/60 | 55/60 |
| Locked | verified | 111/120 (92.50%) | 98/107 | 96.08% | 91.59% | 4 | 5 | 13/13 | 57/60 | 54/60 |
| Locked | joint | 108/120 (90.00%) | 95/107 | 95.96% | 88.79% | 4 | 8 | 13/13 | 55/60 | 51/60 |
| Locked | raw | 112/120 (93.33%) | 99/107 | 98.02% | 92.52% | 2 | 6 | 13/13 | 56/60 | 54/60 |
| Locked | guardedRaw | 110/120 (91.67%) | 97/107 | 97.98% | 90.65% | 2 | 8 | 13/13 | 54/60 | 52/60 |
| Locked | forget | 108/120 (90.00%) | 95/107 | 98.96% | 88.79% | 1 | 11 | 13/13 | 54/60 | 52/60 |
| Locked | recover | 109/120 (90.83%) | 96/107 | 100.00% | 89.72% | 0 | 11 | 13/13 | 55/60 | 51/60 |
| Blind | current | 152/180 (84.44%) | 132/159 | 89.80% | 83.02% | 15 | 13 | 20/21 | 100/120 | 42/60 |
| Blind | learned | 176/180 (97.78%) | 156/159 | 98.11% | 98.11% | 3 | 1 | 20/21 | 116/120 | 56/60 |
| Blind | hybrid | 175/180 (97.22%) | 156/159 | 96.89% | 98.11% | 5 | 0 | 19/21 | 115/120 | 55/60 |
| Blind | verified | 178/180 (98.89%) | 158/159 | 98.75% | 99.37% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | joint | 178/180 (98.89%) | 158/159 | 98.75% | 99.37% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | raw | 175/180 (97.22%) | 155/159 | 98.73% | 97.48% | 2 | 3 | 20/21 | 117/120 | 56/60 |
| Blind | guardedRaw | 175/180 (97.22%) | 155/159 | 98.73% | 97.48% | 2 | 3 | 20/21 | 117/120 | 56/60 |
| Blind | forget | 178/180 (98.89%) | 158/159 | 98.75% | 99.37% | 2 | 0 | 20/21 | 118/120 | 58/60 |
| Blind | recover | 177/180 (98.33%) | 157/159 | 98.74% | 98.74% | 2 | 1 | 20/21 | 117/120 | 57/60 |
| Independent | current | 113/180 (62.78%) | 93/156 | 80.87% | 59.62% | 22 | 44 | 20/24 | 67/120 | 23/60 |
| Independent | learned | 161/180 (89.44%) | 145/156 | 91.19% | 92.95% | 14 | 5 | 16/24 | 104/120 | 46/60 |
| Independent | hybrid | 153/180 (85.00%) | 136/156 | 87.74% | 87.18% | 19 | 8 | 17/24 | 97/120 | 42/60 |
| Independent | verified | 159/180 (88.33%) | 140/156 | 90.91% | 89.74% | 14 | 7 | 19/24 | 103/120 | 46/60 |
| Independent | joint | 159/180 (88.33%) | 140/156 | 90.91% | 89.74% | 14 | 7 | 19/24 | 103/120 | 46/60 |
| Independent | raw | 167/180 (92.78%) | 145/156 | 94.16% | 92.95% | 9 | 4 | 22/24 | 110/120 | 52/60 |
| Independent | guardedRaw | 163/180 (90.56%) | 141/156 | 94.00% | 90.38% | 9 | 8 | 22/24 | 106/120 | 49/60 |
| Independent | forget | 166/180 (92.22%) | 144/156 | 95.36% | 92.31% | 7 | 7 | 22/24 | 107/120 | 51/60 |
| Independent | recover | 165/180 (91.67%) | 143/156 | 95.33% | 91.67% | 7 | 8 | 22/24 | 106/120 | 51/60 |
| Novel | current | 88/180 (48.89%) | 69/156 | 81.18% | 44.23% | 16 | 75 | 19/24 | 50/120 | 11/60 |
| Novel | learned | 137/180 (76.11%) | 124/156 | 77.50% | 79.49% | 36 | 7 | 13/24 | 87/120 | 30/60 |
| Novel | hybrid | 123/180 (68.33%) | 108/156 | 76.06% | 69.23% | 34 | 23 | 15/24 | 75/120 | 26/60 |
| Novel | verified | 133/180 (73.89%) | 115/156 | 80.99% | 73.72% | 27 | 20 | 18/24 | 84/120 | 33/60 |
| Novel | joint | 136/180 (75.56%) | 118/156 | 82.52% | 75.64% | 25 | 19 | 18/24 | 86/120 | 33/60 |
| Novel | raw | 140/180 (77.78%) | 117/156 | 87.97% | 75.00% | 16 | 24 | 23/24 | 91/120 | 40/60 |
| Novel | guardedRaw | 137/180 (76.11%) | 114/156 | 87.69% | 73.08% | 16 | 27 | 23/24 | 88/120 | 38/60 |
| Novel | forget | 139/180 (77.22%) | 116/156 | 88.55% | 74.36% | 15 | 26 | 23/24 | 92/120 | 38/60 |
| Novel | recover | 147/180 (81.67%) | 124/156 | 88.57% | 79.49% | 16 | 17 | 23/24 | 100/120 | 38/60 |

## Totals across fixtures

| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | Correct clarifications | Follow-ups | Perfect chats |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Previous ten | current | 1168/1458 (80.11%) | 982/1216 | 89.93% | 80.76% | 110 | 170 | 186/242 | 647/815 | 450/643 |
| Previous ten | learned | 1252/1458 (85.87%) | 1105/1216 | 86.67% | 90.87% | 170 | 36 | 147/242 | 724/815 | 465/643 |
| Previous ten | hybrid | 1281/1458 (87.86%) | 1126/1216 | 89.22% | 92.60% | 136 | 41 | 155/242 | 730/815 | 503/643 |
| Previous ten | verified | 1306/1458 (89.57%) | 1134/1216 | 90.87% | 93.26% | 114 | 38 | 172/242 | 749/815 | 522/643 |
| Previous ten | joint | 1354/1458 (92.87%) | 1130/1216 | 94.96% | 92.93% | 60 | 44 | 224/242 | 747/815 | 570/643 |
| Previous ten | raw | 1355/1458 (92.94%) | 1137/1216 | 95.23% | 93.50% | 57 | 46 | 218/242 | 763/815 | 570/643 |
| Previous ten | guardedRaw | 1354/1458 (92.87%) | 1124/1216 | 96.15% | 92.43% | 45 | 59 | 230/242 | 751/815 | 573/643 |
| Previous ten | forget | 1352/1458 (92.73%) | 1120/1216 | 96.72% | 92.11% | 38 | 68 | 232/242 | 749/815 | 575/643 |
| Previous ten | recover | 1360/1458 (93.28%) | 1129/1216 | 96.50% | 92.85% | 41 | 57 | 231/242 | 757/815 | 571/643 |
| All eleven | current | 1238/1658 (74.67%) | 1004/1365 | 88.69% | 73.55% | 128 | 281 | 234/293 | 671/965 | 450/693 |
| All eleven | learned | 1342/1658 (80.94%) | 1170/1365 | 83.69% | 85.71% | 228 | 88 | 172/293 | 784/965 | 468/693 |
| All eleven | hybrid | 1356/1658 (81.79%) | 1170/1365 | 86.28% | 85.71% | 186 | 116 | 186/293 | 769/965 | 506/693 |
| All eleven | verified | 1393/1658 (84.02%) | 1187/1365 | 88.25% | 86.96% | 158 | 107 | 206/293 | 799/965 | 527/693 |
| All eleven | joint | 1448/1658 (87.33%) | 1183/1365 | 92.78% | 86.67% | 92 | 118 | 265/293 | 799/965 | 574/693 |
| All eleven | raw | 1456/1658 (87.82%) | 1191/1365 | 92.90% | 87.25% | 91 | 111 | 265/293 | 816/965 | 576/693 |
| All eleven | guardedRaw | 1453/1658 (87.64%) | 1175/1365 | 93.77% | 86.08% | 78 | 127 | 278/293 | 802/965 | 578/693 |
| All eleven | forget | 1449/1658 (87.39%) | 1170/1365 | 94.97% | 85.71% | 62 | 147 | 279/293 | 797/965 | 583/693 |
| All eleven | recover | 1491/1658 (89.93%) | 1213/1365 | 95.14% | 88.86% | 62 | 105 | 278/293 | 839/965 | 592/693 |

## Q4 on the same conversations

Gains and losses count exact turns relative to each named reference. Changes are in percentage points. The intervals use 10,000 paired bootstrap draws of whole chats within each set.

| Dataset | Reference | Gained | Lost | Exact-turn change | Paired 95% interval |
| --- | --- | ---: | ---: | ---: | ---: |
| Development | joint | 0 | 4 | -1.6 pp | -3.6 to +0.0 pp |
| Holdout | joint | 0 | 4 | -2.5 pp | -5.8 to +0.0 pp |
| Fresh | joint | 0 | 2 | -1.7 pp | -5.0 to +0.0 pp |
| Unfamiliar | joint | 1 | 1 | +0.0 pp | -3.0 to +3.0 pp |
| Legacy | joint | 0 | 3 | -15.8 pp | -31.6 to +0.0 pp |
| Locked | joint | 2 | 1 | +0.8 pp | -1.7 to +3.3 pp |
| Blind | joint | 0 | 1 | -0.6 pp | -1.7 to +0.0 pp |
| Independent | joint | 10 | 4 | +3.3 pp | -1.7 to +8.9 pp |
| Novel | joint | 17 | 6 | +6.1 pp | +0.6 to +11.7 pp |
| Novel | forget | 8 | 0 | +4.4 pp | +1.1 to +8.3 pp |
| Public | joint | 3 | 1 | +1.3 pp | -1.3 to +4.0 pp |
| Recovery | joint | 46 | 9 | +18.5 pp | +9.0 to +28.0 pp |
| Recovery | forget | 35 | 1 | +17.0 pp | +9.0 to +25.5 pp |

## Q4 answerable requests by candidate availability

An absent selection could not be chosen given that route's prior predictions. An earlier error may change this set. Declines and misrankings here count only cases where the correct selection was available.

| Dataset | Route | Answerable | Correct | Absent | Absent after earlier error | Declined | Misranked |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Development | forget | 223 | 215 | 1 | 1 | 4 | 3 |
| Holdout | forget | 144 | 137 | 4 | 4 | 3 | 0 |
| Fresh | forget | 108 | 104 | 2 | 2 | 1 | 1 |
| Unfamiliar | forget | 90 | 86 | 2 | 2 | 2 | 0 |
| Legacy | forget | 16 | 13 | 0 | 0 | 2 | 1 |
| Locked | forget | 107 | 95 | 3 | 3 | 9 | 0 |
| Blind | forget | 159 | 158 | 0 | 0 | 0 | 1 |
| Independent | forget | 156 | 144 | 3 | 3 | 5 | 4 |
| Novel | forget | 156 | 116 | 21 | 17 | 14 | 5 |
| Public | forget | 57 | 52 | 0 | 0 | 4 | 1 |
| Recovery | forget | 149 | 50 | 96 | 59 | 1 | 2 |
| Development | recover | 223 | 215 | 0 | 0 | 4 | 4 |
| Holdout | recover | 144 | 139 | 1 | 1 | 3 | 1 |
| Fresh | recover | 108 | 105 | 0 | 0 | 1 | 2 |
| Unfamiliar | recover | 90 | 85 | 0 | 0 | 5 | 0 |
| Legacy | recover | 16 | 13 | 0 | 0 | 2 | 1 |
| Locked | recover | 107 | 96 | 0 | 0 | 11 | 0 |
| Blind | recover | 159 | 157 | 0 | 0 | 1 | 1 |
| Independent | recover | 156 | 143 | 3 | 3 | 6 | 4 |
| Novel | recover | 156 | 124 | 7 | 3 | 15 | 10 |
| Public | recover | 57 | 52 | 0 | 0 | 4 | 1 |
| Recovery | recover | 149 | 84 | 44 | 38 | 17 | 4 |

## Separate human banking dialogue diagnostic

These 50 pairs from [MultiDoGO](Human.md) contain 100 unsupported requests. Each approach runs in memory with its own previous decisions. The app column uses its parser only. The source agent responses are omitted. Precision and recall on answerable requests are undefined.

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

## Wrong answers by cause

Each wrong answer appears once. Unsupported requests take precedence, followed by wrong operations and incorrect item or date selection.

| Dataset | Route | Unsupported | Wrong operation | Items only | Dates only | Items and dates |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Recovery | current | 2 | 4 | 9 | 0 | 3 |
| Recovery | learned | 26 | 18 | 4 | 3 | 7 |
| Recovery | hybrid | 20 | 8 | 15 | 1 | 6 |
| Recovery | verified | 17 | 13 | 5 | 3 | 6 |
| Recovery | joint | 10 | 7 | 8 | 2 | 5 |
| Recovery | raw | 4 | 10 | 13 | 1 | 6 |
| Recovery | guardedRaw | 3 | 10 | 13 | 1 | 6 |
| Recovery | forget | 4 | 3 | 9 | 0 | 8 |
| Recovery | recover | 4 | 3 | 8 | 3 | 3 |
| Novel | current | 4 | 2 | 8 | 1 | 1 |
| Novel | learned | 11 | 13 | 4 | 8 | 0 |
| Novel | hybrid | 9 | 8 | 11 | 6 | 0 |
| Novel | verified | 6 | 9 | 6 | 6 | 0 |
| Novel | joint | 6 | 6 | 7 | 5 | 1 |
| Novel | raw | 1 | 7 | 4 | 4 | 0 |
| Novel | guardedRaw | 1 | 7 | 4 | 4 | 0 |
| Novel | forget | 1 | 5 | 2 | 5 | 2 |
| Novel | recover | 1 | 7 | 5 | 2 | 1 |
| Public | current | 36 | 2 | 5 | 0 | 0 |
| Public | learned | 65 | 2 | 0 | 0 | 0 |
| Public | hybrid | 63 | 3 | 3 | 0 | 0 |
| Public | verified | 56 | 3 | 1 | 0 | 0 |
| Public | joint | 5 | 2 | 1 | 0 | 0 |
| Public | raw | 18 | 2 | 0 | 0 | 0 |
| Public | guardedRaw | 6 | 2 | 0 | 0 | 0 |
| Public | forget | 4 | 1 | 0 | 0 | 0 |
| Public | recover | 4 | 1 | 0 | 0 | 0 |
| Previous ten | current | 46 | 4 | 51 | 3 | 6 |
| Previous ten | learned | 95 | 45 | 14 | 14 | 2 |
| Previous ten | hybrid | 87 | 13 | 26 | 6 | 4 |
| Previous ten | verified | 70 | 17 | 16 | 10 | 1 |
| Previous ten | joint | 18 | 12 | 17 | 9 | 4 |
| Previous ten | raw | 24 | 13 | 10 | 8 | 2 |
| Previous ten | guardedRaw | 12 | 13 | 10 | 8 | 2 |
| Previous ten | forget | 10 | 10 | 4 | 10 | 4 |
| Previous ten | recover | 11 | 15 | 7 | 5 | 3 |
| All eleven | current | 48 | 8 | 60 | 3 | 9 |
| All eleven | learned | 121 | 63 | 18 | 17 | 9 |
| All eleven | hybrid | 107 | 21 | 41 | 7 | 10 |
| All eleven | verified | 87 | 30 | 21 | 13 | 7 |
| All eleven | joint | 28 | 19 | 25 | 11 | 9 |
| All eleven | raw | 28 | 23 | 23 | 9 | 8 |
| All eleven | guardedRaw | 15 | 23 | 23 | 9 | 8 |
| All eleven | forget | 14 | 13 | 13 | 10 | 12 |
| All eleven | recover | 15 | 18 | 15 | 8 | 6 |
