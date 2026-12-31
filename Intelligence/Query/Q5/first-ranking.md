# Q5 development leaderboard

Selection and regression have equal weight. Rank minimizes the sum of their error rates, counting each wrong answer twice and adding one penalty for each dropped scope and unsupported answer. Ties favor fewer wrong answers, more correct turns, then earlier fits. Feedback steers augmentation only. These are development results.

| Rank | Candidate | Training turns | Feedback exact | Selection exact | Selection precision | Selection recall | Regression exact | Regression precision | Regression recall | Wrong¹ | Scope losses¹ | Cost |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | control | – | 126/160 | 104/160 | 73.81% | 54.87% | 409/413 | 99.38% | 98.77% | 24 | 6 | 0.57078 |
| 2 | r2-softmax | 5991 | 137/160 | 100/160 | 76.32% | 51.33% | 398/413 | 97.48% | 95.38% | 26 | 4 | 0.59944 |
| 3 | r3-softmax | 7864 | 137/160 | 100/160 | 76.32% | 51.33% | 398/413 | 97.48% | 95.38% | 26 | 4 | 0.59944 |
| 4 | r1-softmax | 4116 | 135/160 | 100/160 | 76.32% | 51.33% | 397/413 | 96.87% | 95.08% | 28 | 6 | 0.61920 |
| 5 | r1-experts | 4116 | 134/160 | 100/160 | 75.32% | 51.33% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.62061 |
| 6 | guard | – | 120/160 | 98/160 | 74.67% | 49.56% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.63311 |
| 7 | r0-perceptron | 2211 | 131/160 | 98/160 | 74.67% | 49.56% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.63311 |
| 8 | r0-softmax | 2211 | 131/160 | 98/160 | 74.67% | 49.56% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.63311 |
| 9 | r0-margin | 2211 | 131/160 | 98/160 | 74.67% | 49.56% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.63311 |
| 10 | r0-experts | 2211 | 131/160 | 98/160 | 74.67% | 49.56% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.63311 |
| 11 | r1-margin | 4116 | 135/160 | 98/160 | 74.67% | 49.56% | 398/413 | 97.18% | 95.38% | 28 | 6 | 0.63311 |
| 12 | r2-perceptron | 5991 | 136/160 | 98/160 | 74.67% | 49.56% | 395/413 | 96.24% | 94.46% | 31 | 6 | 0.64764 |
| 13 | r3-perceptron | 7864 | 137/160 | 99/160 | 74.67% | 49.56% | 389/413 | 95.86% | 92.62% | 32 | 6 | 0.65209 |
| 14 | r3-margin | 7864 | 137/160 | 98/160 | 75.68% | 49.56% | 390/413 | 96.18% | 92.92% | 30 | 6 | 0.65350 |
| 15 | r2-margin | 5991 | 136/160 | 98/160 | 75.68% | 49.56% | 390/413 | 95.87% | 92.92% | 31 | 6 | 0.65592 |
| 16 | r1-perceptron | 4116 | 135/160 | 97/160 | 75.34% | 48.67% | 391/413 | 96.19% | 93.23% | 30 | 7 | 0.66357 |
| 17 | r2-experts | 5991 | 136/160 | 97/160 | 75.00% | 47.79% | 392/413 | 96.51% | 93.54% | 29 | 9 | 0.66498 |
| 18 | r3-experts | 7864 | 136/160 | 97/160 | 75.00% | 47.79% | 391/413 | 96.19% | 93.23% | 30 | 9 | 0.66982 |

¹ Selection and regression combined. The control is frozen Q4. The guard uses Q5 proposals without a trained reranker.

Selected fit **r2-softmax**. Best route including controls **control**. Stop reason **budget**.

## Failure-driven allocation

Each round adds whole generated conversations to the previous training pool. The first pass uses the seed pool alone. Later allocations use only feedback errors from the best fit so far. The manifest records rejected overlaps, search settings, training coverage, all errors and hashes.

| New round | Source | Failure family | Missed | Unsupported | Operation | Items | Dates | Dropped | New chats |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | r0-perceptron | period | 2 | 0 | 1 | 0 | 1 | 1 | 73 |
| 1 | r0-perceptron | withdraw | 0 | 0 | 1 | 2 | 0 | 0 | 64 |
| 1 | r0-perceptron | operation | 3 | 0 | 0 | 0 | 0 | 0 | 37 |
| 1 | r0-perceptron | compare | 2 | 0 | 0 | 2 | 1 | 0 | 82 |
| 1 | r0-perceptron | items | 0 | 0 | 0 | 3 | 0 | 0 | 64 |
| 1 | r0-perceptron | unsupported | 1 | 1 | 0 | 0 | 0 | 0 | 46 |
| 1 | r0-perceptron | followup | 5 | 0 | 1 | 0 | 0 | 0 | 73 |
| 1 | r0-perceptron | reset | 0 | 1 | 1 | 1 | 0 | 0 | 73 |
| 2 | r1-softmax | period | 2 | 0 | 1 | 0 | 1 | 1 | 85 |
| 2 | r1-softmax | withdraw | 0 | 0 | 1 | 1 | 0 | 0 | 54 |
| 2 | r1-softmax | operation | 3 | 0 | 0 | 0 | 0 | 0 | 43 |
| 2 | r1-softmax | compare | 2 | 0 | 0 | 2 | 1 | 0 | 96 |
| 2 | r1-softmax | items | 0 | 0 | 0 | 0 | 0 | 0 | 11 |
| 2 | r1-softmax | unsupported | 1 | 1 | 0 | 0 | 0 | 0 | 53 |
| 2 | r1-softmax | followup | 5 | 0 | 1 | 0 | 0 | 0 | 85 |
| 2 | r1-softmax | reset | 0 | 1 | 1 | 1 | 0 | 0 | 85 |
| 3 | r2-softmax | period | 0 | 0 | 1 | 1 | 0 | 0 | 57 |
| 3 | r2-softmax | withdraw | 0 | 0 | 1 | 1 | 0 | 0 | 57 |
| 3 | r2-softmax | operation | 3 | 0 | 0 | 0 | 0 | 0 | 46 |
| 3 | r2-softmax | compare | 2 | 0 | 0 | 2 | 1 | 0 | 102 |
| 3 | r2-softmax | items | 0 | 0 | 0 | 0 | 0 | 0 | 12 |
| 3 | r2-softmax | unsupported | 1 | 1 | 0 | 0 | 0 | 0 | 57 |
| 3 | r2-softmax | followup | 5 | 0 | 1 | 0 | 0 | 0 | 91 |
| 3 | r2-softmax | reset | 0 | 1 | 1 | 1 | 0 | 0 | 90 |
