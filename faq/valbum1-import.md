# Importing the first VAlbum: the rotation rule, and why `index.xml` is renamed

`import-valbum1` (#339, `Valbum1Import`) turns the `index.xml` of the first VAlbum into `index.json` once.

**The rotation.** The old `transform rotate` is the *whole* clockwise turn of the stored pixels: the old
program set it from the EXIF orientation and added the user's quarter turns; it never turned by EXIF
itself. Today's analysis already shows a photo upright by its EXIF orientation, so the stored orientation
is the old rotation *minus* the EXIF rotation, in quarter turns (`Valbum1Import.storedOrientation`).

- The two senses of the `Orientation` constants differ (see `Crops`): as an EXIF code `ROT_L` (6) turns a
  quarter *clockwise*; as the stored orientation (the app's transform) `ROT_R` does. The rule counts the
  EXIF code out with `Orientations.rotL`, turns the old total with `rotR` and turns the EXIF part back with
  `rotL`. A table of one's own gets one of the two senses wrong.
- EXIF 6 with `rotate="90"` stores `IDENTITY`; with `rotate="180"`, `ROT_R`.
- Negative angles are real: the old program computed `(rotate + angle) % 360` in Java.
- A mirrored EXIF orientation, a video, a HEIC and a turn that is no quarter are ignored and reported: the
  old rule says nothing about them. A region on a picture whose rotation is ignored is ignored too, since its
  pixels are those of the rotated picture.

**The region** is in pixels of the rotated picture, which is the picture shown today (file upright, stored
orientation applied), so it becomes a crop by dividing by the shown width and height and clamping.

**Built as a new album.** The album is built by the loader's own path for a folder without a sidecar
(`ResourceCache#lookup`, no background) on a scratch folder of symbolic links outside the library: the
loader would otherwise read the `index.json` that is being replaced and write `.vacache/` into the library,
also in a dry run. The XMP face names of a photo are not taken over here (`Analysis.NONE`): that import
writes the people register.

**Why `index.xml` is renamed** to `index.xml.imported` (content untouched) after `index.json` is written:
a second run must find nothing to do, or it would replace what was edited in VAlbum 2 since. A run killed
before the rename imports that album again on the next run, keeping the first result as
`index.json.before-import.1`; nothing is ever written over.
