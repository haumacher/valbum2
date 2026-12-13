# A photo's text is indexed twice: once with its album's title, once its own words alone

The text search (#332) must tell a word that matches the photo itself (its description, a label, a
place name) from one that matches only the title or subtitle of the album it lies in: typing "Rom"
answered all 1000 photos of the album "Rom". Lucene cannot say which part of one text a term came
from, so `SearchIndex` writes each photo's words into two sets of fields, each analysed the same
three ways (`TextAnalysis`): the whole text (`text`, `en`, `de`) and the photo's own words alone
(`own`, `own_en`, `own_de`).

- **When the own fields are asked.** Only where the text stands alone — the query's root is a
  `SearchText`, or a `SearchAnd` all of whose members are. Then one word of all its texts at least
  must match the own fields; the other words may match through the album. Decided once per query
  (`SearchIndex.standingAlone`, applied in `Evaluation.evalQuery`), never inside the tree: beside a
  person, a date, a `SearchNot`, … the text narrows by the whole text as before, and a `SearchNot`
  of a text excludes by the album's title too. The AI search does not use these fields.
- **An index of an earlier build is upgraded in the background.** Its documents lack the own
  fields. The meta key `search_text` (`SearchIndex.TEXT_VERSION`) is missing there, so on open every
  album's `folder_stamp` is set to `-1` and the key written; the background's start-up walk then
  reads every album again, and since `text_hash` covers both texts, every photo's text is written
  anew. No migration step, no rebuild of H2. **Until the walk reached an album, its photos are not
  found by a text standing alone** (they have no own words yet); beside another criterion they are.
- **An older build run on the index again** writes documents without the own fields and does not
  know the key; the photos it rewrote stay unfound by a text alone until their album changes. Bump
  `TEXT_VERSION` whenever what is indexed of a photo changes again.
