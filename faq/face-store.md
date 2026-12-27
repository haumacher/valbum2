# The face store keeps every suggestion, and puts it right when something changes

Where the faces are (#341): the detections in each album's `FaceCache` (`faces.json`, a cache), the
decisions in its `index.json` (the truth), and per space in `.valbum/index/` the **face store**
(`FaceStore`): a row per face in H2 (`faces`: box, decision, numbers, and its **match**, the person
`Recognition.judge` suggests) and the numbers once more in a flat Lucene folder (`faces/`,
`FaceVectors`). The search finds a person by the match as by a confirmation; the album answer reads
the match as its suggestion. Nothing of it goes to a sidecar; a space without faces keeps nothing.

- **Pay when something changes.** An album read (walk, listing, decision, move) replaces its rows
  and judges its photographs at once, in the request. A prototype that comes or goes (a face
  confirmed, taken back, renamed, an album with confirmed faces moved or deleted) changes only the
  faces whose cosine to it reaches `threshold − margin`: below that it can neither win nor spoil
  the margin of the winner. One exact comparison with every vector (12 ms at 100 000 faces) finds
  them, and their photographs are judged again behind the request; a prototype that went also
  re-judges the photographs matched as its person. Nothing is missed, so nothing heals later.
- **What judges everything again**: a merge or separation of persons, another threshold or margin,
  another face model (the stamp `face_rules`), and work a stop or a kill left undone (the token
  `face_pending`, written in the very transaction of the change that hands the work over, so a kill
  leaves both or neither).
- **No HNSW graph.** The question is never "the nearest ten" but "every face within this cosine":
  the graph cost 27 of 36 s of the first fill and missed faces. The vectors are Lucene's own format
  told to build no graph (`Lucene99HnswVectorsFormat` with a threshold never reached) under the
  default codec's name, so they read back without a format of ours in the SPI files.
- **A request never waits for the background**, nor touches Lucene: batches are judged outside every
  lock and written in one short transaction; a batch an album write overtook is judged again. The
  store's thread is never interrupted (an interrupt closes the channel Lucene writes through).
- **A reader waits for a naming, never for everything** (`awaitCurrent`, at most 2 s): a search or
  an album answer issued after a naming returned sees it. While everything is judged again the
  search answers the old matches at once; the album answer judges its album itself meanwhile, as it
  does where the 2 s were not enough. So a needless pass over everything is a defect: a new space
  records its rule before the first face is stored, not in the background (#351).
- **A marker promises the vectors.** An album that counts as not read (`face_albums.faces` null)
  loses vectors and marker, but keeps its rows; read again unchanged, it must be fed again whole.
  The marker alone would keep every later naming from reaching it (#351).
- **A listing never writes** faces or prototypes: its album is the caller's, cut down for a member
  who sees less. Where it differs from the store the album is read again from its files.
- **The album answer from the store** needs the album held current: the stamp of its three files
  the one its rows were read at. Which photographs were looked at (a photograph without a face
  included) and their EXIF turn are in the store too (`face_photos`, migration step 4 — a step of
  its own, since an index that recorded step 3 never creates a table added to it), so a current
  album is answered from the store alone, restart or not. Otherwise, and where the album's decisions
  differ from its sidecar (names imported from a file not yet written), it is judged from its caches
  as before. It judges nothing: the candidates are answered only where asked for
  (`face-candidates.md`).
- **The persons the options offer** are read off the caller's visible rows: few rows are joined to
  their faces, many asked person by person (`SearchIndex.JOIN_ROWS`); the other way round each costs
  10 times as much.
