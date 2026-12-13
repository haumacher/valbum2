# Re-reading writes three things, and a video's size is one of them

A part a sidecar lists is never analysed again (#78). "Fotodetails erneut einlesen"
(`?action=reanalyze`, `Reanalysis`) reads the headers of every listed file once more and writes
only: a camera or location the part lacks (#161), a date the reading before #183 stored, and the
width and height of a video (#334). Nothing else of a part is ever touched; an album that gains
nothing is not written.

- **A video's size.** The rotation of a video's track was understood in steps (#189, #192, #255);
  a video described before its step stores its raster's size, so a portrait recording stands in a
  landscape tile with black bars while its poster is upright. Re-reading replaces width and height
  where the part is `VIDEO`/`QUICKTIME`, its stored `orientation` is `IDENTITY` (a video its author
  turned keeps its size), and the file says another, positive size. The poster is not made again.
- **Not a photograph's size.** A photograph's size has been read with its EXIF orientation applied
  since 2021, so no build stored a wrong one to correct; a size that differs is left alone.
- So every listed video is read on a run, also one that lacks nothing; a second run reads them all
  again and writes nothing. A part counts once in `filled`, however much it gained.
