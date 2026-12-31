# Q5 development leaderboard

Selection and regression have equal weight. Rank minimizes the sum of their error rates, counting each wrong answer twice and adding one penalty for each dropped scope and unsupported answer. Ties favor fewer wrong answers, more correct turns, then earlier fits. Feedback steers augmentation only. These are development results.

| Rank | Candidate | Training turns | Feedback exact | Selection exact | Selection precision | Selection recall | Regression exact | Regression precision | Regression recall | Wrong¹ | Scope losses¹ | Cost |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | r0-perceptron | 2211 | 143/160 | 102/160 | 76.92% | 53.10% | 408/413 | 99.38% | 98.46% | 20 | 6 | 0.56070 |
| 2 | r0-softmax | 2211 | 143/160 | 102/160 | 76.92% | 53.10% | 408/413 | 99.38% | 98.46% | 20 | 6 | 0.56070 |
| 3 | r0-margin | 2211 | 143/160 | 102/160 | 76.92% | 53.10% | 408/413 | 99.38% | 98.46% | 20 | 6 | 0.56070 |
| 4 | r0-experts | 2211 | 143/160 | 102/160 | 76.92% | 53.10% | 408/413 | 99.38% | 98.46% | 20 | 6 | 0.56070 |
| 5 | r1-softmax | 4199 | 150/160 | 102/160 | 76.92% | 53.10% | 408/413 | 99.38% | 98.46% | 20 | 6 | 0.56070 |
| 6 | r1-margin | 4199 | 146/160 | 102/160 | 76.92% | 53.10% | 408/413 | 99.38% | 98.46% | 20 | 6 | 0.56070 |
| 7 | r2-perceptron | 6195 | 153/160 | 102/160 | 76.92% | 53.10% | 407/413 | 99.07% | 98.15% | 21 | 6 | 0.56554 |
| 8 | r1-perceptron | 4199 | 147/160 | 103/160 | 77.92% | 53.10% | 401/413 | 98.43% | 96.31% | 22 | 6 | 0.56616 |
| 9 | r2-margin | 6195 | 152/160 | 102/160 | 76.92% | 53.10% | 406/413 | 98.76% | 97.85% | 22 | 6 | 0.57038 |
| 10 | control | – | 126/160 | 104/160 | 73.81% | 54.87% | 409/413 | 99.38% | 98.77% | 24 | 6 | 0.57078 |
| 11 | guard | – | 133/160 | 102/160 | 76.92% | 53.10% | 407/413 | 98.46% | 98.15% | 23 | 9 | 0.57765 |
| 12 | r2-experts | 6195 | 150/160 | 102/160 | 75.95% | 53.10% | 408/413 | 99.38% | 98.46% | 21 | 8 | 0.57945 |
| 13 | r2-softmax | 6195 | 152/160 | 102/160 | 76.92% | 53.10% | 405/413 | 98.45% | 97.54% | 23 | 9 | 0.58249 |
| 14 | r1-experts | 4199 | 147/160 | 101/160 | 75.64% | 52.21% | 408/413 | 99.38% | 98.46% | 21 | 8 | 0.58570 |

¹ Selection and regression combined. The control is frozen Q4. The guard uses Q5 proposals without a trained reranker.

Selected fit **r0-perceptron**. Best route including controls **r0-perceptron**. Stop reason **plateau**.

## Failure-driven allocation

Each round adds whole generated conversations to the previous training pool. The first pass uses the seed pool alone. Later allocations use only feedback errors from the best fit so far. The manifest records rejected overlaps, search settings, training coverage, all errors and hashes.

| New round | Source | Failure family | Missed | Unsupported | Operation | Items | Dates | Dropped | New chats |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | r0-perceptron | period | 2 | 0 | 0 | 0 | 1 | 1 | 88 |
| 1 | r0-perceptron | withdraw | 0 | 0 | 0 | 2 | 0 | 0 | 73 |
| 1 | r0-perceptron | operation | 2 | 0 | 0 | 0 | 1 | 1 | 88 |
| 1 | r0-perceptron | compare | 0 | 0 | 0 | 0 | 0 | 0 | 15 |
| 1 | r0-perceptron | items | 0 | 0 | 0 | 3 | 0 | 0 | 102 |
| 1 | r0-perceptron | unsupported | 0 | 0 | 0 | 0 | 0 | 0 | 15 |
| 1 | r0-perceptron | followup | 5 | 0 | 1 | 0 | 0 | 0 | 116 |
| 1 | r0-perceptron | reset | 0 | 0 | 0 | 0 | 0 | 0 | 15 |
| 2 | r0-perceptron | period | 2 | 0 | 0 | 0 | 1 | 1 | 88 |
| 2 | r0-perceptron | withdraw | 0 | 0 | 0 | 2 | 0 | 0 | 73 |
| 2 | r0-perceptron | operation | 2 | 0 | 0 | 0 | 1 | 1 | 88 |
| 2 | r0-perceptron | compare | 0 | 0 | 0 | 0 | 0 | 0 | 15 |
| 2 | r0-perceptron | items | 0 | 0 | 0 | 3 | 0 | 0 | 102 |
| 2 | r0-perceptron | unsupported | 0 | 0 | 0 | 0 | 0 | 0 | 15 |
| 2 | r0-perceptron | followup | 5 | 0 | 1 | 0 | 0 | 0 | 116 |
| 2 | r0-perceptron | reset | 0 | 0 | 0 | 0 | 0 | 0 | 15 |
