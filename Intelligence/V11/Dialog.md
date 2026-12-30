# Changelog conversations in V11

The V11D entries in train.csv, dev.csv and public.csv are continuous English excerpts from [Changelog Media’s published transcripts](https://github.com/thechangelog/transcripts/tree/44a0e16c5919d332e05de481919fbfca90a2c90b). The original recordings are conversations. Preserve this distinction from independently typed expense messages. Speakers describe a mix of business and personal costs. We have no way to verify the payments or how transcripts were produced.

## Credit and reuse

Copyright Changelog Media LLC. The [publisher’s notice](https://github.com/thechangelog/transcripts/blob/44a0e16c5919d332e05de481919fbfca90a2c90b/README.md#license--copyright) and [license](https://github.com/thechangelog/transcripts/blob/44a0e16c5919d332e05de481919fbfca90a2c90b/LICENSE) apply. These excerpts and adaptations are shared under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The collection excludes the separately credited bigtent directory and the news directory. Keep the [credits](credits.csv), speaker names, publisher notice, original and revision links, change notices and license with the excerpts. Preserve attribution and share-alike conditions on adaptations. No endorsement is implied.

The author field records the transcript speaker label. The author URL points to the publisher. The post URL identifies a line in a specific revision. Start and end are zero-based, half-open character offsets on that line, including any Markdown. We kept the wording, selected contiguous passages and added IDs and provisional AI labels. Empty date and editor fields mean unrecorded. Never use the credit fields as predictors.

## Selection and limitations

We searched for prices and English payment expressions, then chose short first-person reports and near misses such as questions, commercial prices, rates, planned purchases and payments by someone else. No model predictions drove selection. We retained one partition per speaker group and per episode. The group key is the SHA-256 digest of the literal prefix `thechangelog/transcripts:` followed by the case-folded speaker name. The first eight hex digits interpreted as an integer modulo 100 select train below 65, development at 65 through 79, and public test otherwise. We removed selections that would have put one episode into multiple splits. Different names may refer to the same person. Hosts recur frequently and the two most frequent speakers account for 45 excerpts.

| Split | Excerpts | Speaker groups | Episodes | Expense events | Explicit personal amount | Eligible |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Train | 108 | 46 | 84 | 36 | 9 | 6 |
| Development | 21 | 15 | 20 | 4 | 3 | 2 |
| Public test | 22 | 16 | 20 | 12 | 5 | 1 |

This pool is useful primarily for checking false proposals and handling speech. A single eligible test purchase cannot support a dependable recall estimate.

## Verification

The offline check validates the attribution fields, text digests and speaker and episode boundaries. The optional snapshot check also reconstructs every passage and speaker label. Run from the repository root.

~~~sh
python3 -BS Intelligence/V11/verify_dialog.py
tmp=$(mktemp -d)
revision=44a0e16c5919d332e05de481919fbfca90a2c90b
curl --fail --location "https://codeload.github.com/thechangelog/transcripts/tar.gz/$revision" -o "$tmp/dialog.tar.gz"
tar -xzf "$tmp/dialog.tar.gz" -C "$tmp" --strip-components=1
python3 -BS Intelligence/V11/verify_dialog.py --sources "$tmp"
~~~
