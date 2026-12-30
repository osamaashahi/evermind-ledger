# V3 research data and reuse

See the [experiment protocol](../../Docs/IntentV3.md). All intent labels, purchase price spans and source selections here are AI-reviewed suggestions. Public provenance does not verify that a person typed the sentence or actually paid the amount. Do not represent these rows as submissions by Evermind users. Independent annotation is still needed before relying on the scores.

## Evaluation archives

Keep these files, licenses, author credits and original links together. The files contain selected English text with new identifiers, labels, source references and formatting. No endorsement is implied.

- **language.csv** freezes the earlier 800-sentence public diagnostic. It includes 754 [Tatoeba](https://tatoeba.org/en/downloads) English sentences from [ManyThings](https://www.manythings.org/anki/) bilingual snapshots under [CC BY 2.0 France](https://creativecommons.org/licenses/by/2.0/fr/). Every original credit is included. The other 46 are English read-aloud prompts from [Mozilla Common Voice](https://github.com/common-voice/common-voice/blob/a15d5c520200d0369cd9f5adf17fcbb4e54847b7/server/data/en/sentence-collector.txt) under [CC0](Common-Voice-CC0.txt). The English text is unchanged. Of 400 purchases, 52 have prices. The CK account appears on 429 rows. This set was inspected before V3.
- **sentences.csv** contains 35 further Tatoeba sentences from the 2022 detailed English snapshot. Each sentence has original text, an explicit price span and contributor credit. Follow [Tatoeba attribution terms](https://github.com/Tatoeba/tatoeba2/blob/0f5ef70a7aa1169e888a6f474d03cf3d2a36f74c/resources/locales/en/terms-of-use.html#L128). The same writer may also occur in the 800. Both sets are evaluation only.
- **answers.csv** contains 38 short Stack Exchange excerpts, mainly about travel. Punctuation and some currency marks were removed upstream. The amount is the literal surviving span. [Original links, credits, transformations and share-alike terms](STACKEXCHANGE.md) accompany the data. Reuse the excerpts under CC BY-SA 3.0. Never infer the original currency.
- **hardware.csv** includes seven English first-person statements in public documentation, six under CC0 and one under CC BY-SA 4.0. Each row includes the pinned project and license, credit and changes. Retain share-alike for the applicable excerpt.
- **banking.csv** selects 117 nonpurchase messages from [NLU++](https://github.com/PolyAI-LDN/task-specific-datasets/tree/57ec275d8078af65b7731c2a98be812d844a6d6b/nlupp) by [Casanueva, Vulić, Spithourakis and Budzianowski (2022)](https://arxiv.org/abs/2204.13021), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). We retained text and upstream intent names and added a provisional mapping. Fold and zero-based index identify the original example. This set checks mistaken referrals and cannot measure recall.

Observe the [CLINC150 license](../V2/ATTRIBUTION.md) with the original V2 inputs and derived artifacts.
