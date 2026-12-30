# Stack Exchange conversations in V11

The V11P subset contains 560 English excerpts from 527 author groups. It covers 269 questions, 166 answers and 125 comments. The most recent included post was created in August 2021. The dates and forum context support likely human authorship, but we cannot verify the identities, authorship or reported purchases. The labels are AI judgments. The separate [V11D transcript collection](Dialog.md) uses other sources and credits.

## What the examples measure

| Split | Author groups | Messages | Reported expenses | Explicit personal amounts | Eligible for a proposal |
| --- | ---: | ---: | ---: | ---: | ---: |
| Training | 326 | 346 | 149 | 38 | 27 |
| Development | 86 | 90 | 48 | 16 | 7 |
| Public test | 115 | 124 | 64 | 17 | 11 |
| Total | 527 | 560 | 261 | 71 | 45 |

We searched public posts for first-person expense language, amounts, rates, bookings, purchase descriptions and nearby alternatives such as plans or quotes. We reviewed the text before model evaluation and retained contiguous sentences or clauses. Some excerpts isolate one purchase from a longer account containing other numbers. The retained passage determines the label. A personal amount can be present without a recordable item. An event can be a purchase with a missing price. The sample includes amounts quoted in different formats, quantities, product identifiers, travel durations and prices paid by others.

This is a purposive selection of public writing. All 45 eligible purchases came from Travel or Bicycles. Only eleven eligible test messages make recall very sensitive to each label. The sample cannot establish typical accuracy on conversational app entries. Meaning can also depend on omitted context, especially for responses and pronouns. Preserve the primary labels when comparing later revisits.

## Source snapshots

| Content | Rows | Pinned public archive |
| --- | ---: | --- |
| Travel questions and answers | 235 | [Compressed CSV](https://github.com/kowalskihubert/R_data_exploration/tree/f8b196efb51187fe5980304946651c8d085f07dd/data) |
| Travel comments | 60 | [Travel XML](https://github.com/kavyasrinet/stack-searcher/tree/523a2501b0b9779a6424e031f71f38f608ff7b32/code/Stack-searcher/dataset_sample/travel.stackexchange.com) |
| Coffee | 103 | [Coffee XML](https://github.com/tomkerkhove/analyzing-stackexchange-with-azure-data-lake/tree/96d59ac28cb0a3aaa750cf019cfa0be353430feb/samples/coffee.stackexchange.com) |
| Bicycles | 156 | [CSV](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data/bicycles) |
| Lifehacks | 3 | [CSV](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data/lifehacks) |
| Beer, Wine & Spirits | 3 | [CSV](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data/beer) |

Earlier datasets used some of the same communities and snapshots. We removed previously credited author profiles and posts, V9 and V10 account groups and normalized duplicates. We checked earlier Travel profiles against the Travel user table when constructing the pool. Each new passage comes from a distinct post in its community. For comments we reserve the post they answer. The V9 partition uses a hash of the network account ID, falling back to the profile URL when absent. Linked threads, editors, other profiles for the same person or similar sentences might still recur across splits. The V11P IDs sort by text SHA-256. The credits and IDs are excluded from features.

## Credit and reuse

Retain [credits.csv](credits.csv) with the V11P passages in [train.csv](train.csv), [dev.csv](dev.csv) and [public.csv](public.csv). The authors retain their rights. Excerpts and adaptations are distributed under the individual credit rows’ licenses, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) for 467 and [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) for 93. Preserve attribution, titles where supplied for 3.0, source and license links, modification notices, available revision links and share-alike conditions. No endorsement is implied. Public credits may identify authors. The CSV snapshots specify licenses. The two XML archives predate the switch to 4.0 and lack per-post license fields. For them we used [Stack Exchange’s licensing dates](https://stackoverflow.com/help/licensing). Comments link to their threads and have no separate revision links.

The credit offsets are zero-based, half-open Unicode character positions after HTML removal, entity decoding and whitespace normalization. The optional source check reconstructs each passage and its attribution. It cannot verify label quality. Run from the repository root. Keep the raw archives outside the repository. They include unrelated public profile data.

~~~sh
python3 -BS Intelligence/V11/verify_pool.py
python3 -BS Intelligence/v11_data.py

tmp=$(mktemp -d)
mkdir -p "$tmp/v9/pool" "$tmp/v11/sources"
base=https://raw.githubusercontent.com
csv="$base/AntoniKedzierski/StackExchange-Analysis-Python/58a5a3e430716f72098d86e49ce549c739627e3f/data"
travel="$base/kavyasrinet/stack-searcher/523a2501b0b9779a6424e031f71f38f608ff7b32/code/Stack-searcher/dataset_sample/travel.stackexchange.com"
coffee="$base/tomkerkhove/analyzing-stackexchange-with-azure-data-lake/96d59ac28cb0a3aaa750cf019cfa0be353430feb/samples/coffee.stackexchange.com"
posts="$base/kowalskihubert/R_data_exploration/f8b196efb51187fe5980304946651c8d085f07dd/data"
for table in Posts Comments Users
do
  for site in beer bicycles lifehacks
  do
    curl --fail --location "$csv/$site/$table.csv" -o "$tmp/v9/pool/data_${site}_$table.csv"
  done
  curl --fail --location "$travel/$table.xml" -o "$tmp/v11/sources/code_Stack-searcher_dataset_sample_travel.stackexchange.com_$table.xml"
  curl --fail --location "$coffee/$table.xml" -o "$tmp/v11/sources/samples_coffee.stackexchange.com_$table.xml"
done
for table in Posts Users
do
  curl --fail --location "$posts/$table.csv.gz" -o "$tmp/v11/sources/data_$table.csv.gz"
done
python3 -BS Intelligence/V11/verify_pool.py --sources "$tmp"
~~~
