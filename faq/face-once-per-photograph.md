# In one photograph every person is at most once

The faces of a photograph are judged together (#342), never face by face. The one entry point is
`Recognition.Match.assign(undecided, taken)`: the embeddings of a photograph's undecided faces and
the persons confirmed on its other faces (merges resolved). A confirmed person is never suggested
nor a candidate there; the most similar (face, person) pair that passes threshold and margin is
assigned first, and every other face is judged again without the persons already taken, so a loser
may get its next person. Candidates (#340) are shared out the same way: a person is a candidate of
one face of the photograph only, its suggestion first. For a single face and nobody confirmed
`assign` answers exactly `personOf` and `candidatesOf`.

Where it applies: the suggestions and candidates of an album answer (`FaceIndex.suggest`), the
search (#341, through `assign`), and the groups of the persons editor — `Clustering.cluster` never
joins two groups that hold faces of one photograph (the photograph is the file's hash in the
`FaceCache`); a cache grouped before #342 is grouped again by the next walk.

A decision overrides the rule: a confirmed, rejected or ignored face is never changed by it, and
naming the same person on two faces of one photograph by hand (a mirror, a collage) stays possible.
A rejected face takes no part in the sharing — it takes nobody from an undecided face — and is
guessed without the person it was rejected for and without the persons confirmed in the photograph.
An ignored face (`NOT_A_FACE`) is not answered at all and blocks nobody.
