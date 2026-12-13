# Which album creation files by date upwards

A placement rule (#48) files a new album only when it is created in the very folder carrying the
rule; a year folder carries none. The folder picker ("New album" in Move to… and Add as reference…)
opens wherever the album nearest in time lies, so it sends `PUT …?file=date` (#330): the server
walks from the folder asked for (included) up to the first folder with a rule where the caller may
create an album, and files it there by that rule (`ImageServlet#filingFolder`). The walk never
leaves the request's root (the space root, or the folder a share link opens), never starts in the
inbox, and finding nothing creates where asked. An album without a date is never walked. "Create
album" in a folder's own menu sends no `file=date`: the user stands in the folder they mean.
