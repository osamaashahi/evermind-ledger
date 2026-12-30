# Seasoned Advice conversations in V13

The V13F examples are 192 short English passages from [Seasoned Advice](https://cooking.stackexchange.com/), drawn from 135 posts and 57 comments created between May 2011 and September 2022. The forum context and dates suggest human writing. The archive lacks revision dates, so later edits may be present. Authorship, reported transactions and amounts have no independent verification. Provisional labels were assigned by AI. No contributor submitted these examples to Evermind.

| Split | Site profiles | Passages | Reported expenses | Explicit personal amounts | Eligible purchases |
| --- | ---: | ---: | ---: | ---: | ---: |
| Training | 102 | 119 | 63 | 29 | 15 |
| Development | 30 | 40 | 16 | 9 | 5 |
| Public test | 30 | 33 | 15 | 8 | 4 |
| Combined | 162 | 192 | 94 | 46 | 24 |

## Selection and limitations

We screened 188,974 archived contributions for price language, first-person spending and potentially confusing numbers. We selected contiguous passages, including food and equipment purchases, approximate prices, serving rates, weights, advertisements and statements about another person's purchase. This targets errors such as treating the weight of a bag of groceries as the amount paid. Ten expenses with missing prices include quantities or other numerical detail. The filtering terms are used only to find source material.

The [upstream preparation code](https://github.com/NickiSchicki/Data_Network_Effects_MA_Abgabe/blob/cad9cf00332c2d314e91c0820a01f231856a014c/experiments_v4/llm/prepare.py) stripped HTML and code blocks, decoded entities and collapsed whitespace. Each retained message is an exact substring of the resulting document. Offsets are zero-based Unicode positions, with the end excluded. Some selections cover only a clause or omit surrounding messages, which can remove information relevant to a purchase or its interpretation.

Each source document contributed at most one example and a profile contributed at most four. We grouped by site profile URL using the V9 fallback for missing network account IDs. The same 65/15/20 partition rule keeps every profile within one split. Identifiers refer to positions in the candidate pool. Neither IDs nor credit metadata are text features. We checked earlier message IDs and normalized wording, token and masked-number signatures. Aliases, cross-site accounts, related threads and editors can overlap. These topic-selected forum examples cannot estimate everyday app performance. On this source's four eligible test cases a single match changes recall by 25 percentage points.

## Attribution and licenses

Preserve the [credit file](forum_credits.csv), all source links, modification notices and license information with these excerpts and derived labels. Contributors retain their rights. No endorsement is implied. The [pinned document archive](https://github.com/NickiSchicki/Data_Network_Effects_MA_Abgabe/tree/cad9cf00332c2d314e91c0820a01f231856a014c/experiments_v4/data/prepared/llm/cooking.stackexchange.com) provides site-specific profile IDs in place of names and omits titles, editor IDs, revision dates and license fields. Credits therefore link to the original profile and post or comment and include revision-history links for posts. A [second snapshot](https://github.com/zhangty96/StackExchangeTag/blob/9fa8446f46044303a496c7f074fe44a70948deee/Data/cooking.csv) supplied 20 question titles where both the source ID and complete normalized document matched. A blank title means none was available with that verification.

The license at creation is inferred from [Stack Exchange's licensing schedule](https://stackoverflow.com/help/licensing). Of these passages, 135 originated under [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) and 57 under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). None was posted on a transition date. Later revisions of older posts can carry 4.0. Consult the linked histories for individual revisions. The adapted passages and annotations are shared under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), preserving upstream attribution and applicable share-alike terms.

## Verification

The offline audit verifies each text digest, assignment, source link, license at creation and credit record. The optional reconstruction also checks both snapshot digests, re-extracts the original strings and profile IDs, and checks title matches. It uses a small standard-library decoder specific to the pinned Parquet file. The snapshots include unrelated public writing. Keep them outside the repository.

~~~sh
python3 -BS Intelligence/V13/verify_forum.py
tmp=$(mktemp -d)
base=https://raw.githubusercontent.com/NickiSchicki/Data_Network_Effects_MA_Abgabe/cad9cf00332c2d314e91c0820a01f231856a014c
curl --fail --location "$base/experiments_v4/data/prepared/llm/cooking.stackexchange.com/documents.parquet" -o "$tmp/documents.parquet"
base=https://raw.githubusercontent.com/zhangty96/StackExchangeTag/9fa8446f46044303a496c7f074fe44a70948deee
curl --fail --location "$base/Data/cooking.csv" -o "$tmp/cooking.csv"
python3 -BS Intelligence/V13/verify_forum.py --snapshot "$tmp"
~~~
