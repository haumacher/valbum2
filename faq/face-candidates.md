# Face candidates are guesses, the suggestion is a claim

`FaceInfo.candidates` (#340) are the two named persons a face is most similar to, with **no**
threshold and **no** margin: they exist so that the app can offer "Anna?" as a one-tap answer. The
suggestion (`person` on an `UNDECIDED` face, #127) keeps its strict rule (`Recognition.threshold()`
and `margin()`) and is always the first candidate. Only the suggestion is shown as a chip over the
face in the viewer and grouped as suggested in the persons editor; a candidate below the rule is
offered in a face's sheet, a group header and a face's menu, never as a question over the face.

Both are derived per answer in `FaceIndex.suggest` and never stored (`ImagePart.faces` is cleared
before a sidecar is written). A `REJECTED` face gets candidates without the rejected person; a
`CONFIRMED` face gets none. Within one photograph a person is at most once, see
`face-once-per-photograph.md`. The wire type is `repeated FaceCandidate`, not `repeated string`, because
of the Dart generator (see `generated-model.md`). No similarity reaches the app: a tie between the
guesses of a group is broken by how many faces guess the person at all.
