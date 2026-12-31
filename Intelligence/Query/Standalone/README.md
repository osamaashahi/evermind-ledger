# Standalone spending questions

This candidate uses only the opening request of each of the 3,756 synthetic training chats in the verified Q4 partition. No follow-up or journal data was used. One target was absent from the search, leaving 3,755 training examples. The Q4 feature space and policy were retained. The model averages three 16-epoch fits with seeds 9301, 7289 and 5617. Each prediction starts with empty history and no pending request.

Run `bash Scripts/query-standalone.sh check` at this research checkpoint to reproduce weights and scores, or use `fit` to assess changes. Outputs go into `.build/query/standalone`. The scoring code verifies no normalized training opener matches any evaluation opener. Reproduction depends on the app parser at the time of training because Q4 uses its proposed interpretation as a feature.

| Route before parser fixes | Exact of 743 | Wrong answers | Answerable requests missed |
| --- | ---: | ---: | ---: |
| App | 614 | 62 | 58 |
| Q4 with empty history | 691 | 22 | 30 |
| Standalone candidate | 686 | 21 | 36 |

The 12 existing regression sets contribute one question per chat, including unsupported requests. These sets have been examined before. Exact includes correct clarifications and requires the operation, ordered scopes and absolute dates to match. This measures interpretation, not mixed purchase routing, arithmetic or typical user accuracy. The 143 validation openers and 36 additional synthetic questions are reported separately in [results](results.tsv). On those 36 questions, the app got 31 and both research models got 33. The standalone model misinterpreted “Which one was cheapest yesterday?” without any prior subject. It answered nine requests incorrectly among the 50 Challenge openers, compared with four in the app.

Keep the candidate offline. It gives up six answerable requests to prevent one wrong answer relative to Q4, and neither meets the reliability target. Continue with Q4 as a control. Prioritize explicit requests for multiple items, limits on payment methods, ambiguous dates and missing names. Test unfamiliar item vocabularies on fresh, independently labeled questions before considering promotion. The app continues to use Swift for questions and V13 only for purchase drafts.

## Refit after the question parser changes

The first experiment and its frozen app baseline are available at commit `986d825`. The checked-in weights and results in this revision are a second fit with the revised app parser. The input text and labels stayed fixed. Q4 uses the parser as evidence, so even a frozen matrix can produce different answers.

| Route after parser fixes | Exact of 743 | Wrong answers | Answerable requests missed |
| --- | ---: | ---: | ---: |
| App | 650 | 26 | 58 |
| Q4 with empty history | 690 | 23 | 30 |
| Standalone candidate | 685 | 22 | 36 |

Of the 36 additional exact app results, 33 came from the public set, one from Recovery and two from Challenge. The app and refitted candidate each got 36/36 on the additional synthetic questions and Q4 got 35/36. These 36 questions helped guide the parser changes. Treat them as regression tests. On the Challenge openers the candidate still makes more mistakes than the app. No research model has been enabled in the app.
