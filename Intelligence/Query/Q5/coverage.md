# Frozen Q5 candidate audit

This analysis was added after the model freeze. Replaying the selected model with its own history must reproduce each SQLite turn's recorded operation and match flags. The untrained control uses the first legal option and a separate history. Gains and losses count changes in exactness relative to that control.

| Dataset | Untrained exact | Trained exact | Gains | Losses | Missing first | Missing later | Declined | Misranked | Unsupported answered |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Previous eleven | 1458/1658 | 1464/1658 | 6 | 0 | 90 | 67 | 11 | 11 | 15 |
| All twelve | 1612/1858 | 1617/1858 | 6 | 1 | 104 | 83 | 15 | 17 | 22 |
| Development | 236/249 | 236/249 | 0 | 0 | 8 | 1 | 1 | 1 | 2 |
| Holdout | 152/160 | 152/160 | 0 | 0 | 4 | 2 | 0 | 1 | 1 |
| Fresh | 113/120 | 113/120 | 0 | 0 | 5 | 2 | 0 | 0 | 0 |
| Unfamiliar | 89/100 | 89/100 | 0 | 0 | 7 | 4 | 0 | 0 | 0 |
| Legacy | 17/19 | 17/19 | 0 | 0 | 1 | 0 | 1 | 0 | 0 |
| Locked | 106/120 | 107/120 | 1 | 0 | 10 | 3 | 0 | 0 | 0 |
| Blind | 175/180 | 175/180 | 0 | 0 | 4 | 0 | 0 | 0 | 1 |
| Independent | 158/180 | 160/180 | 2 | 0 | 8 | 7 | 0 | 3 | 2 |
| Novel | 142/180 | 143/180 | 1 | 0 | 17 | 9 | 5 | 5 | 1 |
| Public | 141/150 | 141/150 | 0 | 0 | 4 | 0 | 1 | 0 | 4 |
| Recovery | 129/200 | 131/200 | 2 | 0 | 22 | 39 | 3 | 1 | 4 |
| Challenge | 154/200 | 153/200 | 0 | 1 | 14 | 16 | 4 | 6 | 7 |

The last five columns partition all errors. Missing means the correct frame was absent from the final legal set, including guard rejections. First means the conversation was correct until then. Later means an earlier error occurred in that conversation, without attributing causality. Declined and misranked count cases where the required answer was available. Unsupported answered counts requests that needed clarification.
