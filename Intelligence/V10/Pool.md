# Public training and evaluation passages with V10P identifiers

Keep the V10P rows in train.csv, dev.csv and public.csv together with their entries in [credits.csv](credits.csv). Every passage is a contiguous selection from public user writing. The pool has 497 passages from 471 author groups, comprising 235 questions, 135 answers and 127 comments. Text was selected, normalized and labeled by AI. The authors did not submit examples to Evermind. The source dates support likely human authorship. No one independently verified identities, the transactions, or the accuracy of labels.

## Sources

| Community | Passages | Archived public data |
| --- | ---: | --- |
| Bicycles | 309 | [CSV archive](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data/bicycles) |
| Interpersonal Skills | 87 | [XML archive](https://github.com/VVeiLiao/StackExchange_Analysis_Project/tree/fc4f191096f98b3c9b999af17d45209000e77013/project/data/interpersonal.stackexchange.com) |
| Lifehacks | 80 | [CSV archive](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data/lifehacks) |
| Beer, Wine & Spirits | 13 | [CSV archive](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data/beer) |
| Bitcoin | 8 | [XML archive](https://github.com/JoonasSa/StackExchangeNetworkAnalysis/tree/6ad2434d24c0a77b58232d5d0462f4b5349c2dff/data/bitcoin) |

Posts and recorded edits predate 2021. We searched for English purchase language and prices, including product sizes, durations, identifiers, incomplete purchases, rates, plans and quotes. We selected short passages without reference to classifier scores. The eight selections from Bitcoin concern ordinary costs, computer equipment or elapsed time. Trading and payment instructions were excluded. The three CSV communities also appeared in V9. The selection excluded previously credited V9 author groups and source posts. Multiple profiles, shared threads and editors can still connect messages. The emphasis on cycling equipment and missing prices means performance on this pool cannot predict everyday app accuracy.

## Credit and licensing

The contributors retain their rights. The excerpts and adaptations are shared under the licenses in their credit rows, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) for 379 passages and [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) for 118. Preserve author, post and license links, relevant titles, revision history links when available, and modification notices. Observe share-alike terms on adaptations. No endorsement is implied. The CSV archives supply license metadata. The two older XML archives lack a per-record license column. We assigned CC BY-SA 3.0 according to [Stack Exchange’s licensing dates](https://stackoverflow.com/help/licensing), retaining only XML content created within that period with no later edits recorded. Comments have a link to the original thread and no separate public revision history.

AI added IDs, intent, transaction, field and number-role annotations. The verifier removes HTML from the source body, decodes remaining entities and collapses whitespace. Start and end refer to zero-based, half-open Unicode character offsets into that normalized body. Attribution links and exact wording can identify contributors. Keep credit metadata out of the models.

## Verification

Use Python 3.12 at the repository root. The first check works offline. The optional second check downloads the original pinned archives and reconstructs the retained passages. Keep the raw files outside the project. They contain unrelated user data and are unnecessary for training.

~~~sh
python3 -BS Intelligence/V10/verify_pool.py

tmp=$(mktemp -d)
mkdir -p "$tmp/v9/pool" "$tmp/v10/pool"
base=https://raw.githubusercontent.com
csv="$base/AntoniKedzierski/StackExchange-Analysis-Python/58a5a3e430716f72098d86e49ce549c739627e3f/data"
ips="$base/VVeiLiao/StackExchange_Analysis_Project/fc4f191096f98b3c9b999af17d45209000e77013/project/data/interpersonal.stackexchange.com"
btc="$base/JoonasSa/StackExchangeNetworkAnalysis/6ad2434d24c0a77b58232d5d0462f4b5349c2dff/data/bitcoin"
for table in Posts Users Comments
do
  for site in beer bicycles lifehacks
  do
    curl --fail --location "$csv/$site/$table.csv" -o "$tmp/v9/pool/data_${site}_${table}.csv"
  done
  curl --fail --location "$ips/$table.xml" -o "$tmp/v10/pool/project_data_interpersonal.stackexchange.com_${table}.xml"
  curl --fail --location "$btc/$table.xml" -o "$tmp/v10/pool/data_bitcoin_${table}.xml"
done
python3 -BS Intelligence/V10/verify_pool.py --sources "$tmp"
~~~
