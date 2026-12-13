# The folder finder answers from memory — what keeps it current

`FolderFinder` (the picker's search, `?type=folders`, and the suggestion of a move, `&near=`) keeps
every folder's description in memory. Once `ImageServlet#startIndexing()` ran (`FolderFinder#start`),
a query reads only that memory: it never stamps the library, so opening "Move to…" does not wake a
sleeping disk when nothing changed (#329).

- **What invalidates:** everything that reaches `ResourceCache` — `invalidate` (folder and the one
  above), `invalidateTree` (the same, and every known folder below compared by its modification
  times *in the writer's thread*, since a created album may land in a year folder below the folder
  the writer names), `recorded` (the background's analysis record and every event of
  `LibraryWatch`), and a sidecar a lookup found changed behind the cache's back. The finder hears
  them through `ResourceCache.Changes`; a server write that bypasses the cache's invalidation is
  invisible to the finder until the next background walk.
- **Background walk:** compares the folder, `index.json` and analysis-record times of every folder
  and reads the spans of the albums. It starts with the server, then at most once a minute
  (`REFRESH_MILLIS`, start to start), and only when a query arrives — never inside a query.
- **During the first walk** a query reads what the walk has not reached yet itself; it waits for
  nothing and answers in full.
- **Lost updates:** a folder read while a change is told (`_changes` moved on) is kept marked stale,
  so the next query reads it again.
- **Without a background** (tests, offline tools) nobody tells the finder anything, so every query
  compares the times itself, as before — mirroring how `ResourceCache` records on the request then
  (`analysis-record.md`). A test of the production behaviour calls `folderFinder().start(base)` and
  counts disk access with a `FolderFinder.Disk` (`TestFolderFinderFreshness`).
