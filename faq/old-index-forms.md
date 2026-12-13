# `index.json` has had five forms; the server reads the four old ones and keeps them

Today's `index.json` is the typed form, a JSON **array** `["AlbumInfo", {…}]` / `["ListingInfo",
{…}]` (since `9e512ca`, 2021-09-19; `7fd23ee` for folders). Every older form is a JSON **object**,
so `ResourceCache.Loader#readDirIndex` peeks at the first token: an array goes to the typed reader
exactly as before, an object to `LegacySidecar` (issue #336). The field names below are those of
the readers of their day (`git show <commit>:<path>`), not of today's model.

| Form | Written | Fields |
|---|---|---|
| 0 | VAlbum 1, 2016 (not in this history) | `images`: `[{name, lastModified, dim{width,height}, orientation, dateTaken, crop}]` |
| 1 | by hand, 2020-08 – 2021-09 (`bf3db6e`, `65162bc`, `027aa4a`) | `title`, `sub-title`, `index-picture` (a name at `65162bc`, later `{image, scale, tx, ty}`) |
| 2 | a plain `AlbumInfo`, 2021-09-18 (`3045d44` – `9e9c3e7`) | `title`, `subTitle`, `indexPicture`, `depth`, and `images: [{…}]` (`3045d44`), `images: [["ImageInfo"\|"ImageGroup", {…}]]` (`fb6e193`) or `parts: [["ImagePart"\|"ImageGroup", {…}]]` (`6719167`) |
| 3 | a plain `FolderInfo` (`3045d44` – `7fd23ee^`) | `name`, `title`, `subTitle`, `indexPicture` `{image, scale, tx, ty}` |

- **The form is decided by the fields present.** `images`/`parts` make an album: form 0 if an image
  has a field only VAlbum 1 has (`lastModified`, `dim`, `orientation`, `dateTaken`, `crop`), form 2
  if one has a field only 2021 had, or if the images are typed lists. Otherwise `sub-title` /
  `index-picture` make form 1, `name` / `subTitle` / `indexPicture` form 3 (with `depth` form 2); a
  `title` alone reads alike in both. Fields of two forms in one object refuse the file.
- **Form 0 keeps only the order.** Its numbers are a cache of the file (and the recording time is
  read differently since #183): the images are stored without a size, so the loader takes kind,
  size and date from the analysis (`BrokenParts#adopt`). An `orientation` other than `NORMAL` and a
  non-null `crop` are left out: whether VAlbum 1 stored the file's own EXIF orientation or a turn of
  its author, and the unit of its crop, are not known.
- **Form 2 keeps what that day's model said** of each image (kind, date, size, rating, comment, the
  groups); `depth` and the neighbour links are navigation and dropped silently.
- **Forms 1 and 3** are an album in a folder of photographs, and a folder's title in a folder of
  folders (the rule of a folder without a sidecar: an empty analysis record). There the picture
  can only name a child (`ListingInfo.index`), so `Child/a.jpg` becomes `Child`; the subtitle, the
  photograph and its framing are left out.
- What the old file does not say is what a folder without a sidecar says (title from the name).
  Every value left out, and every field the form does not know, is logged at WARNING; each upgrade
  read once per folder at INFO with the form.
- **Reading writes nothing.** The first save of the folder (`ImageServlet#storeSidecar` →
  `ResourceCache#replaceSidecar`) hard-links the old file as `index.json.old`
  (`index.json.old.<lastModified>` where taken) and renames the new one over `index.json`
  atomically, so a failed save leaves the old file in place; without hard links it renames, as
  every save does. The server never deletes `index.json.old`.
- Still refused (#254): broken JSON, an object with none of these fields (with the typed reader's
  own message), a known field of the wrong type. The old readers' coercions hold: a number reads as
  a string, a string holding a number as a number.
