The old forms of `index.json`, issue #336; read by `TestLegacySidecar`, with tiny JPEGs the test
generates.

- `form0-reported.json`: the file of VAlbum 1 (2016) as reported, file names replaced.
- `form0.json`: the same form, in an order other than the names', with an image that is gone, an
  orientation other than `NORMAL` and a crop.
- `form1-name.json`, `form1.json`: album properties as `AlbumProperties#readProperty` read them at
  `65162bc` (the index picture a name) and from `027aa4a` to `3011c9f` (a `ThumbnailInfo`).
- `form2-3045d44.json`, `form2-fb6e193.json`, `form2-6719167.json`: a whole album as a plain object,
  as `AlbumInfo.readAlbumInfo` read it at `3045d44` (plain images), `fb6e193` (typed parts in
  `images`, a group) and `6719167` to `9e9c3e7` (typed parts in `parts`).
- `form3.json`, `form3-folders.json`: a folder's entry as `FolderInfo.readFolderInfo` read it (model
  of `3045d44` to `7fd23ee^`).
