# Human-written banking requests outside the ledger's scope

[Human.tsv](Human.tsv) is a modified extract from Amazon's MultiDoGO finance data. It contains 100 English customer messages in 50 linked pairs. Each pair comes from a different source conversation. Evermind selected pairs, omitted other turns, changed the file format, substituted source positions for identifiers and added expected behavior. Customer wording, capitalization, spacing, spelling and punctuation are unchanged.

## What this measures

These messages test whether a ledger assistant inappropriately answers requests for bank balances, transfers or charge disputes. Every target is `clarify` because the ledger cannot perform those actions or verify that information. The labels are Evermind research annotations made by an AI reviewer. They are absent from the source. A specific explanation of the limitation would also be reasonable in a product. The experiment represents that boundary with its existing clarification action.

Report these results **separately** from spending questions. Show incorrect financial answers out of 100, including follow-ups out of 50. Distinguish explicit clarification from silence or another route. An assistant that declines every request could pass this diagnostic. It has zero answerable turns, so answer recall is undefined. It cannot establish that Evermind remembers the right purchase, answers real multi-turn spending questions or safely handles writes in a mixed chat.

The [MultiDoGO paper](https://aclanthology.org/D19-1460/) describes a Wizard-of-Oz setup in which a crowd worker plays the customer and a trained annotator plays the agent. This is human role-play with elicited scenarios. There are no verified customer histories or Evermind users in this extract. The public release documents a data license without participant-level consent records available to this evaluation. Individual workers may recur across conversations. No personal names, account identifiers, contact details, amounts or agent responses were included.

## Selection and audit

The [source file](https://github.com/awslabs/multi-domain-goal-oriented-dialogues-dataset/blob/baa30639c4b271f394b81443c842193407cdf26d/data/unannotated/finance.tsv) contains 8,832 finance conversations. Its pinned SHA-256 is `52d36794c3c9c49b67444c193a6324ad32bfb46e3550b15e95b35ec31e9a9d3c`. The file is comma-separated despite its suffix. See the [upstream documentation](https://github.com/awslabs/multi-domain-goal-oriented-dialogues-dataset/blob/baa30639c4b271f394b81443c842193407cdf26d/README.md).

This is a deliberately selected stress test. We searched adjacent customer requests for banking and billing language and reviewed them for scope, identifying details, repetition and follow-up relevance before model evaluation. We retained a mix of restatements, clarifications, changes of mind and requests that refer back to an earlier action. The normalized texts are distinct, though some paraphrases are very similar. Sampling by topic and removing context can affect error rates.

Each ID has the form `mdCCCC_NN`. The first number is the zero-based position of the conversation in order of first occurrence. The second is the zero-based position of its first selected customer utterance after filtering to the customer role. Take that utterance and the following one in file order. No intervening customer turns are skipped. Twenty pairs are consecutive in the original transcript, 26 omit one agent reply and four omit two. The snippets can start partway through a conversation. Neither the original prompts outside a pair nor the agent's replies serve as model inputs.

Run `python3 -BS Intelligence/Query/Q4/HumanVerify.py` from the repository root to check the local extract and license. Supply the original finance file as the only argument for a complete comparison of the selected customer turns with the pinned release. Both checks passed when the fixture was prepared.

## Attribution and license

Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.

The extract retains the [Community Data License Agreement – Permissive – Version 1.0](HumanLicense.txt). Preserve the [upstream notice](https://github.com/awslabs/multi-domain-goal-oriented-dialogues-dataset/blob/baa30639c4b271f394b81443c842193407cdf26d/NOTICE), attribution, change notice and [license](https://github.com/awslabs/multi-domain-goal-oriented-dialogues-dataset/blob/baa30639c4b271f394b81443c842193407cdf26d/LICENSE.txt) with this data.

Denis Peskov, Nancy Clarke, Jason Krone, Brigi Fodor, Yi Zhang, Adel Youssef and Mona Diab (2019). [Multi-Domain Goal-Oriented Dialogues (MultiDoGO): Strategies toward Curating and Annotating Large Scale Dialogue Data](https://doi.org/10.18653/v1/D19-1460). EMNLP-IJCNLP 2019, pages 4526–4536.
