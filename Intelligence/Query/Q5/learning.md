# Q5 training objectives

All four learners use the same Swift candidate sets. Three fit one sparse linear scorer each. The fourth uses a hard gate to select one of three independent sparse scorers. Every fit starts from zero and shuffles with the same seed. There are six passes over the training data. No development examples enter the optimizer.

The score of a candidate is the sum of its feature weights. The first candidate also receives a fixed bonus, called `prior` in the model. This is the guarded default. Earlier candidates win ties. These scores rank alternatives within one turn and have no probability interpretation.

| Learner | Update | Regularization |
| --- | --- | --- |
| Perceptron | Correct a wrong choice by adding the gold feature vector and subtracting the winner, divided by their squared distance | Average every post-update iterate, including steps with no update |
| Margin | Passive-aggressive learning against the strongest alternate candidate with a unit margin | Cap the update coefficient at 0.1 and average all iterates |
| Experts | Select a specialist for the entire turn and fit a separate margin model for each group | Apply the same cap as Margin and average within each group |
| Softmax | Maximize the conditional log likelihood over all candidates with diagonal AdaGrad | Decay weights by 5% between epochs |

The experts model carries `"experts": true` in its JSON. Before removing common terms, inspect all candidate vectors for a turn. If any contains the exact feature `role.pending`, use the weight prefix `pending/`. Otherwise, if any contains `role.paired`, use `paired/`. All remaining turns use `plain/`. The selected prefix applies to every feature of every candidate, including the default. Missing weights contribute zero. Each group has its own vocabulary, shuffle and averaging clock. A group with no examples therefore falls back to the guarded default. The other three learners use unprefixed weights.

For binary features the squared distance is the number of differing features. The sparse average counts each update once for every iterate in which it persists. Features shared by every candidate cancel out and are skipped. A missing gold candidate is a search failure. A single legal candidate with a matching label is a forced decision. Both count in the audit and neither contributes an update.

The initial bonus varies with each learner's score scale. The next round reuses the incumbent's relative trust multiplier for its learner and tests one smaller, one larger and one unchanged multiplier across the other three learners. The relative perturbation begins at 60% and shrinks with the square root of the round index. Trust is bounded between 0.25 and 2.5. This is a small adaptive search. Each round changes training data and shuffle order too, so differences between rounds cannot be attributed to one intervention alone.

From the repository root, run `python3 -BS Intelligence/Query/Q5/test_learn.py` for synthetic tests of indexing, exclusion, ranking, reproducibility, invalid inputs, gate precedence, specialist independence and hyperparameter adaptation.
