# VAlbum2 — Direction and roadmap

*Adopted 2026-09-05. This document records where the project is going and why. The GitHub issue
tracker holds the concrete work queue; each roadmap item below names the issues that implement it.
Reversals of a decision recorded here are made by editing this file in the same commit.*

## Where we came from

VAlbum started as a Java server rendering HTML pages, became a Java server hosting a GWT single-page
app, and most recently gained a Flutter app that talks to the same JSON protocol. Three front-end
generations now coexist in one repository. The GWT client is feature-complete but web-only; the
Flutter app runs on web, Android, iOS and desktop but only covers browsing, album creation and
upload — its edit mode is a stub.

## Where we are going

**VAlbum is a photo library that lives on your own hardware and is used through one app on every
device you own.** The server owns the files; the app owns the experience.

1. **One server, API only.** The Java server scans the album folder tree, serves the protocol
   (JSON), originals, thumbnails and previews, accepts uploads, and persists edits in sidecar files.
   It renders no HTML and ships no JavaScript of its own. It hosts the Flutter web build as static
   files at `/`, so a browser is still a first-class client.
2. **One client, everywhere.** The Flutter app is the only front end: web, Android, iOS, Linux,
   Windows, macOS. On mobile it becomes the reason the project exists — photos taken on the phone
   flow into the library without cables or cloud services.
3. **One protocol.** `model.proto` remains the single source of truth; the msgbuf generator emits
   the Java and the Dart model. The JSON on the wire and the `index.json` sidecar format are the
   contract; old albums must always load.
4. **The album layout is the heart.** The row layout algorithm — landscape images in rows, portrait
   images paired with stacked "double landscape" rows, panoramas full-width, all scaled to fill the
   page width — is what makes an album look like an album. `valbum_ui/lib/album_layout.dart` is now
   the **canonical** implementation; the Java `AlbumLayout` has been retired. The golden fixtures in
   `valbum_ui/test/fixtures/layout/`, generated from the Java implementation before it was deleted,
   are the **contract**: `album_layout_golden_test.dart` replays them, and where an implementation
   and a fixture disagree, the implementation is wrong.

Consequences we accept:

- **The GWT client and everything that exists only for it is deleted**: `image-server-client`,
  `util-gwt`, the HTML index page, the Bulma/Font Awesome webjars, and `util-xml` if nothing else
  needs it. This is the cleanup, and it comes first.
- **Java is no longer pinned to 1.8.** GWT 2.9 was the only reason. After the cleanup the server
  moves to a current LTS (21), and the msgbuf output must follow.
- **The Flutter app must reach GWT parity before any new feature ships.** Nothing the album
  author can do today may become impossible tomorrow.

## Phase 0 — Cleanup: server becomes an API, the repository becomes one product

*Issues #9 (GWT removal, gates the rest), #10 (static hosting), #11 (Java 21), #12 (layout goldens),
#13 (docs), #14 (CI), #15 (Flutter tests).*

Goal: `mvn install` builds a slim server jar with no GWT compile step; `flutter build web` output is
served by that jar at `/`; the tree contains only what the product needs.

- ✅ Remove `image-server-client`, `util-gwt` and the GWT plugin configuration; remove `serveIndex`,
  `Page.java`, the webjar dependencies and `util-xml` (if it is then unused). (#9)
- ✅ Serve the Flutter web build from the server root; the API stays at `/data`. The Flutter app
  derives the server URL from its own origin on the web (settings screen elsewhere: Phase 2). (#10)
- ✅ Raise the Java source/target to 21. (#11)
- ✅ Generate golden layout fixtures from the Java `AlbumLayout` (a set of image dimension lists at
  several page widths with the resulting row structure), check them in, make `album_layout.dart`
  pass them, then remove the Java layout package. *(Done: 88 fixtures in
  `valbum_ui/test/fixtures/layout/`; the Java layout package is gone.)*
- ✅ Rewrite `README.md` for the new shape (server + app), keep `CONTRIBUTING.md` honest, update
  `CLAUDE.md` and the `build-verify` skill, add a `.gitignore`, drop the Eclipse `.project`/`.settings`.
- ✅ Add continuous integration (GitHub Actions) running both toolchains' gates. (#14)
- ✅ Replace the Flutter starter template test with real widget tests using an injected HTTP client. (#15)

## Phase 1 — Feature parity: everything the GWT app can do, the Flutter app can do

*Issues #16 (sidecar save), #17 (rating filter), #18 (tile editing), #19 (groups), #20 (headings),
#21 (image view), #22 (video), #23 (listing tiles), #24 (deep links). Phases 2–4 are filed when
Phase 1 is done.*

The GWT client's capabilities, which defined "done" for this phase — all rows landed on 2026-09-05:

| Area | GWT capability | Flutter today |
|---|---|---|
| Listing | Folder tiles with index picture (scale/translate crop), title, subtitle; up/home navigation | ✅ #23 |
| Album | Title/subtitle, layout rows, headings between rows, min-rating filter (`+`/`-`), resize re-layout | ✅ #17 (filter), headings render |
| Editing | Edit mode with save to `index.json`; album title/subtitle editor | ✅ #16 |
| Image tile | Rotate left/right, flip; rating -2..2; comment editor; create heading; select (click, ctrl, shift-range); group selected images with a representative | ✅ #18, #19 |
| Heading | Edit text; delete | ✅ #18, #20 |
| Image view | Fit to screen; wheel zoom, drag pan, click for 1:1; prev/next; keyboard (arrows, Home, End); swipe gestures; comment display; navigation honours the rating filter | ✅ #21 |
| Groups | Group shown by its representative; "alternatives" detail view listing all members; navigation within a group | ✅ #19 |
| Video | Inline HTML5 playback (mp4, mov) | ✅ #22 (server range requests: #26) |
| URLs | Deep links per album/image/group via `#` paths; back/forward; scroll position memory | ✅ #24 |

Parity is delivered as one package per table row, each with widget tests. The rating filter, the
group model and the sidecar round-trip are shared mechanisms, so they land first.

## Phase 2 — The mobile promise: photos flow into the library

*Issues #27 (server settings screen, first), #28 (authentication), #29 (idempotent uploads),
#30 (camera-roll sync, needs #27–#29), #31 (offline cache). Filed 2026-09-05 when Phase 2 started.*

- ✅ Server settings screen (URL, credentials) replacing the hardcoded host; connection test. (#27; credentials with #28)
- ✅ Camera-roll sync: the app watches the device's photo library and uploads new items to a chosen
  inbox album, in the background where the platform allows, with progress and retry. Uploads are
  idempotent (content hash), so a retried upload never duplicates. (#30; server side #29: the
  server hashes every upload, answers `present` for known content, caches hashes in a per-folder
  `.hashes.json` sidecar, offers a pre-check, and never replaces an existing original) *(Done in
  the foreground: the sync runs at app start, on every library change, every 15 minutes while the
  app is open and on demand, with back-off retries and a status section in the settings. Background
  execution while the app is closed landed with #32: a `workmanager` periodic task, Android's
  fifteen-minute minimum with the constraints "network connected" and "battery not low", iOS via
  `BGAppRefresh`; the background isolate rebuilds settings, client and engine from the persisted
  store, runs one sync with the same refusals and records what it did for the settings section.)*
- ✅ Authentication: a per-device token issued by the server; the API refuses anonymous writes.
  Read access stays open for a home network and is switchable. (#28) *(Done: `--auth
  off|writes|all`, default `writes`; a device is paired with `POST <data>/?action=pair` against the
  `--pairing-secret`, the token hash is kept in `<basepath>/.valbum/devices.json` (since #45: `users.json`); a refusal is a
  401 with an `ErrorInfo` body the app shows.)*
- ✅ Offline: the app caches listings and thumbnails so the library browses without the server. (#31)
  *(Done: network first, cache only when the server cannot be reached; a bounded LRU file cache off
  the web; an offline banner with the copy's stamp; one visible refusal for changes while offline.)*

## Phase 3 — Users, groups and sharing: one library for a family

*Issues #45 (users and sign-in, gates the rest), #46 (privacy levels), #47 (move images and albums),
#48 (album date and placement rules), #49 (groups and grants), #50 (link entries), #51 (share
links), #52 (invitations and guests), #53 (uploader attribution), #54 (per-user inbox), #55
(management screens). Filed 2026-09-06.*

Goal: a family shares one server. Each member takes their own photos, files them in private albums
or adds them to the shared album of a joint event, and sees everything they may see in one tree
arranged the way they like. Guests without albums of their own contribute photos to an event they
were part of. A share link opens an album to anyone, within the limits the author sets.

The model, decided 2026-09-06 (issue bodies carry the design notes):

- **A user is the principal; devices belong to users.** Signing in on a device issues the device
  token exactly as pairing does today. The first user is the admin; everyone else comes in through
  an invitation. There is no open self-registration — a hosting platform with open sign-up is a
  different product and stays one flag away.
- **Exactly one space per user.** Every member owns exactly one top-level folder under the base
  folder, and that folder is their root. Nothing else exists from their point of view. Turning an
  existing single-user library into a space is one explicit, rename-only migration, never a
  silent start-up step.
- **Sharing is one mechanism: the grant.** A grant says who (a user, a named group, a share-link
  token, or the anonymous caller) may do what (view, download, contribute, edit) on which subtree.
  Rights are enforced on every endpoint; a path is not a permission.
- **A shared album appears in the recipient's own tree** as a link entry pointing at the owner's
  folder, placed where the recipient wants it. Access is checked against the grant on the target,
  never against the link. While browsing, the URL is the viewer's path; share links use the
  owner's path; the server resolves both.
- **Albums get a date and folders get a placement rule.** The date comes from the sidecar, else
  the folder name, else the earliest image. A folder rule ("by year") places whatever lands in it —
  a created album, a shared album's link, a moved album — into the year folder, so nobody files a
  shared album by hand. The rule places, it does not police.
- **The privacy level becomes effective.** Public, members, private — enforced on listings and on
  the image endpoints, editable on the tile, and the limit a share link is cut to.
- **Moving is a rename.** Images and albums move between folders by renaming files; pixel content
  is never touched. The inbox of the camera-roll sync is an album in the own space, emptied by
  moving; guests have no space and no sync.

## Phase 4 — The server grows up

- Sync API: "changes since" per folder using modification stamps so the app refreshes cheaply.
- Preview pipeline: multiple thumbnail sizes, WebP, video poster frames and a streamable preview
  rendition; previews generated ahead of time, never on the request path for large albums.
- Metadata: EXIF date/GPS extraction into the protocol; a date timeline and a map view in the app.
- Multi-library: several base folders served by one server.

## Phase 5 — Distribution

- ~~Raspberry Pi install recipe for the server~~ — done: a Debian package (`valbum`, arm64/amd64/armhf)
  from an APT repository on GitHub Pages, systemd unit, `/etc/default/valbum`.
- ~~Release automation from tags~~ — done: `valbum-<x.y.z>` builds the packages and a signed Android APK,
  publishes the GitHub Release and rebuilds the APT site.
- Docker image for the server (from the same platform jar).
- Store builds for Android and iOS; desktop bundles.

## Phase 6 — Spaces: the multi-user model reshaped

*Decided 2026-09-15 by the author; issues #82–#85 filed the same day and delivered 2026-09-16
(follow-up: #86, the first admin of a space must have a name). Supersedes the Phase 3 model of
grants, groups, links and guests, which is retired: its endpoints answer 410 for one release.*

Goal: a server hosts one or several **spaces**. A space is a mandator: it has its own users, its
own albums and its own share links, and nothing crosses its boundary — no shared user, no move,
no link, no grant into another space. Within a space every user holds one permission for every
album; who may see what is decided by two independent axes and one flag, not by a tree of grants.

The model:

- **Two server modes.** *Single-space*: the base folder is the one space, the layout of an
  un-migrated library today. *Multi-space*: every folder directly under the base folder that
  carries a `.valbum/space.json` is a space; a space is created on disk by hand, never by the
  server. The space is the first path segment of the app base a person types
  (`https://host/valbum/<space>/`); single-space mode keeps today's addresses.
- **Users belong to exactly one space** and live in the space's own `.valbum/users.json` with
  their devices. One person in two spaces is two accounts; we assume that does not happen.
- **Permission = role × clearance + share flag.** Role ∈ {admin, edit, contribute, view} says what
  a user may do; clearance ∈ {public, non-private, all} says which privacy levels they see; the
  share flag says whether they may create share links. Admin implies edit, full clearance, share
  and the management of the space's users. A user holds the same permission in every album of the
  space. Per-image privacy stays; clearance is what it is compared against.
- **Anonymous access is a property of the space** (`none` or `public images only`), set in
  `space.json`, not a server mode.
- **Bootstrap and invitations.** A space has a nameless admin from the moment it exists, and the
  server prints a single-use seat code for them while they have no device (#89); whoever redeems
  it chooses their own name. Every further user comes in through an invitation issued by an admin,
  carrying the role and clearance the invitee gets. No guest accounts and no pseudo-spaces: a
  guest is a user with view and a low clearance.
- **A share link is not a user.** It is an expiring, restricted view of one album or folder,
  created by a user with the share flag, cut to at most the creator's clearance, optionally
  allowing contribution with attribution to the link. On the web it shows the shared album as the
  top-level entity. Copying a shared album into one's own space is a future extension.
- **Migration is explicit and reported.** An un-migrated library becomes the one space of a
  single-space server; a library migrated per user becomes a multi-space server where each user's
  folder is a space and the user its admin. Grants held into a space by others, groups,
  materialised links, share registries and guest pseudo-spaces cannot be represented and are
  dropped, each named in a start-up report so the admin can re-invite.
- **The endpoints do not change their questions.** Every endpoint keeps asking one method for
  rights and one for clearance; this phase changes what those two methods consult.

## Phase 7 — People: who is in a photo

Design record: issue #123 (2026-09-20). The server detects the faces of every photograph of a space
that opted in (`space.json` `faces: on`, default off), embeds and clusters them per album, and
serves face crops; detection and embeddings are cache in the album's `.vacache`, keyed by the content
hash and the model version, and never leave the server. A confirmed name is a human decision stored
on the `ImagePart` in `index.json` as a normalised box in the raw raster plus a person of the
space-level register (`<space>/.valbum/people.json`); a rejection is a confirmation too. Suggestions
are derived at request time and never auto-confirmed. Naming needs `edit`; faces are answered to
signed-in members only, never to a share link or an anonymous caller. The app's editor is per album
first ("Persons in this album"). Packages in delivery order: #124 (detection, clustering, crops),
#125 (register, confirmed tags, the tagging action), #126 (the face editor), #127 (recognition and
suggestions across the space), #128 (a person linked to a member), #129 (XMP face regions imported).

## Phase 8 — Hosted spaces (draft)

A hosting service on the same server, which the self-hosted server stays independent of. The core
gains general mechanisms: a space created from the app without a restart, quotas, a lifecycle with
trials, and limits on costly work per space. Sign-up, identity (phone or payment) and payment live
in a separate service, and abuse and law (the DSA, GDPR) come first. Open questions in #181.

## Decisions log

- **2026-10-18** — **Albums hold references; a collection is an album (#307, package 1).** Any album may hold references (`ImagePart.ref`, hash-anchored, following moves) beside its own files, placed by recording time; the app no longer knows collections: "Add to album (as reference)…" targets every album the caller may contribute to (never the inbox or a saved search), "Create collection" is gone. A reference's labels and description are the album's own (none: the original's); turn, crop, rating, privacy, time, faces and poster are the original's and written there (#292) — the rating stays the original's because the trash is a rating and a purge deletes files. A reference is no copy: search, duplicates, faces, places, news and bursts know the photo where it lies; downloads include it as if it lay in the album; a link shows it within the link's limits (#282); moving moves the reference, deleting removes it. Stored form: an album holding references and no file is written as `COLLECTION`, which a build before #307 reads unchanged; an album with files and references is written as `ALBUM`, whose references such a build hides and drops on its next write (the replaced sidecar stays as its backup).
- **2026-10-18** — **Deleting an original never leaves references into nothing (#307, package 2).** Throwing a photo into the trash is deleting it, so no reference ever points into the trash: a photo other albums reference — deleted, rated as trash (in its album, a saved search or the inbox), or deleted with its album — moves into the album of its *oldest* reference instead and takes that reference's place (its name, its position, its labels, its description where it has one; rating, privacy, crop, turn, time, place and faces travel as in any move), and every other reference follows by hash with its hint refreshed. Oldest = `PhotoRef.created` (stamped when a reference is made, monotonic per server; `0` for older references, which count as oldest), then album path, then name. An album deleted in the same step is never a receiver; references an album held go with it; only a photo no surviving album references goes into the trash. The move happens whatever the deleter may do in the receiving album (the photo was shown there already) and never lowers privacy. A reference rated as trash is taken out of its album, like its delete. A photo rated as trash cannot be referenced; a reference into the trash an older build left is healed by the purge at the latest (the photo replaces its oldest reference, unrated), never destroyed. `?action=delete-check` / `?action=purge-check` answer what a delete or purge would keep (`MoveOutcome.kept`), the app names those albums before and after; a PUT answers what it kept in `CreateResult.kept`.
- **2026-10-18** — **Identical copies kept as references (#307, package 3).** In "Photos in several albums" an editor picks one copy as the original (the first by default) and keeps any other copy — or all of them in one step — *as a reference* to it: the reference takes the copy's place (in its group too, the cover following), carries the copy's labels (a reference has no label fallback) and its description where it differs from the original's; rating, privacy, crop and faces are the original's from then on. The copy's file is rated as trash in its album and destroyed by the next purge. Per copy the server refuses with a reason: no `edit` on its album, not identical, the original's own album, the inbox or a search, already in the trash, hidden from the caller, and **more private than the original** (replacing it would show the photo to more people; make the original as private first, or choose the other as original). `?action=keep-as-references[-check]` at the space root (`KeepAsReferencesRequest`), answered per copy in a `MoveResult`; the app asks the check first and names the files going into the trash and the refused copies. **Same contents in several files:** a reference resolves to the file at its hint unless that file is in the trash, else to the first file of its contents not in the trash (index order) that is at least as private as the hinted one, and only then into the trash; a reference to a photo that leaves keeps it only when no such other file remains — otherwise it follows that file (hint refreshed). So a trashed copy is never rescued, and references that showed it are pointed at the original before it goes. A file in the trash is no duplicate of one arriving: a move or a rescue lands beside it instead of setting the arrival aside. A file moved or uploaded into an album that references its contents takes the reference's place (name, position, labels, own description) — never two entries for one photo; an upload keeps its own name.

- **2026-10-25** — **One title bar for every page (#308, #309, #310).** The way up is the leading control of every bar in every mode, the title starts beside it; the status symbol and the news bell stand on the start page alone (reversing #305's "on every page" — the author: too many buttons); there is no home button anywhere; an album's search is an entry of its menu, a folder keeps its search icon. Pages on black have a black bar with light text, the settings follow the system's light or dark theme (the app now carries a dark theme).
- **2026-10-25** — **The text search cuts at 0.7 (#302).** Calibrated on the author's library ("cows": only photos above 0.7 showed cows); a space's own `contentThreshold` still wins, a search's slider spans up to 1.

- **2026-10-25** — **A picture is what its bytes say (#312, #313).** The server picks a picture's reader, decoder and served type by its first bytes (`PictureFormat`); the name decides only where they say nothing, and a raw's extension stays decisive for TIFF-type bytes. Files recorded as broken are read again once (analysis version 2). The app keeps choosing by name, so where the platform cannot decode an original the viewer falls back to the display rendition once and remembers it for the session — no protocol change.
- **2026-10-25** — **A remote embedder uses its machine (#311).** The service serves several requests at once on every usable core (`VALBUM_EMBEDDER_PARALLEL`, `/health` reports `parallel`); a server with `VALBUM_EMBEDDER_URL` embeds on a lane of its own beside the photo work, up to that many requests in flight. The managed embedder on the server's own machine keeps its place behind the photo work, one at a time. A pool of sessions was rejected: no gain for 2.7× the memory.

- **2026-10-25** — **A burst is a group the author never made (#314).** The author's redesign: "stacks behave exactly like groups for navigation … stacks are only automatically chosen groups". A burst is an automatic group for the viewer, never stored: a tap opens its best shot, previous/next walk the album's tiles past its other shots, down shows them, the badge only counts. In the alternatives view an editor chooses the picture of a group or a burst outside the edit mode too, saved at once; for a burst that stores it as an `ImageGroup`, which the server then no longer stacks. A long press keeps the bursts folded. The first design (a tap unfolding the burst in place, the edit mode unfolding all) was never confirmed with the author — tile tap and long-press keep their meaning for every new tile feature.
- **2026-10-25** — **The burst cut is a space setting (#315).** `burstThreshold` in `space.json`, 0.5–1, on the space settings page as a message of its own (`BurstThreshold`), so an app that does not know it keeps the space's cut; built-in raised from 0.9 to 0.95 (the author: 0.9 "groups photos that are not the same"; the similarity itself, not the chaining, is the cause).

- **2026-11-06** — **The viewer walks what the grid shows (#316).** The device's stacking switch is a setting read before any album is loaded, so a viewer opened by a link pages as the grid would; grid and viewer take their bursts from one function over the parts the rating floor and the label filter let through — a hidden shot is no shot of the burst, the best shown one is its tile.
- **2026-11-06** — **A background upload on Android is an expedited work (#300).** On the author's Android 15 phone a photo taken with the app closed waited for a battery that was not low, and then Android had cut the app's network (host lookup errno 7). The author rejected retrying a blocked run ("I want my photos uploaded"): every background run now hands the upload to one expedited work with a network constraint, which Android grants the network; the trigger has no battery constraint, the periodic run is a daily catch-up while charging, every run and app start re-registers a lost trigger, a blocked network is named as such, and only a server that is really away is handed over again later. A trigger WorkManager swallows at a cold start needs native code (#319).
- **2026-11-06** — **No timer asks the server while the app is hidden (#317, #318).** The bell, the status monitor, the persons page, the re-ask of pictures not made yet, and on Android the in-app camera-roll sync pause in the background and ask once on resume; the diagnostics carry a line per day.
- **2026-12-13** — **Text search cuts at 0.5, "More like this" at 0.71; the similarity slider stays put while dragged (#320).** In use, 0.7 proved too strict for a text search and 0.3 showed far too much for "More like this"; 0.71 is the author's value from their library. A space stating its own cut in `space.json` keeps it, no migration. The slider of the cut is pinned above the results while it is open (the chips still scroll with them, #248), so a result arriving while it is held no longer replaces it and the drag goes on; the photos still follow 400 ms after it rests.
- **2026-12-13** — **Photo commands in the photo's ⋮, album commands in the album's ⋮ (#322).** One builder for a photo's menu — the ⋮ on the edit and inbox tile, the secondary click on any tile, the viewer's ⋮ — the same entries in the same order for one photo and for several: rating, visibility and turn rows, then the viewer and modes, what is done to the photo, where it goes, what it leads to. Tap and long press keep their meaning (#314); the ⋮ keeps its size on a narrow tile. The viewer rates, sets the visibility, turns, labels, corrects the time, sets the album picture, moves, removes a reference and deletes, written at once into the album the photo lies in (into the buffer of an edit session), a refused write put back; a photo the rating hides or that leaves goes on to the next one. The album's ⋮ holds nothing of the selection; the rating floor and "View as" are rows; Server… and Sign out stay on the start page and folders; About moved into the settings, a link visitor keeps it in the menus.
- **2026-12-13** — **A thumbnail's menu offers what the full view offers (#327).** Outside a mode with a selection — an album in its view mode, a saved search, the search, an entry of the bell — the menu of a tile offers for its one photo what the viewer offers, in the same order and under the same rights, plus Open, Select and Edit: the rows, Zuschneiden…, properties, time, labels, album picture, faces, poster reset, move, remove and delete, written at once into the album the photo lies in by the viewer's own writer (`photo_writer.dart`), the tile showing the change, a refused write put back with the server's reason. One rule in the catalogue: `writesSource` no longer asks for the viewer, only "Use as thumbnail" stays the viewer's (a thumbnail has no player) and "Edit persons" from a tile opens the viewer in that mode. The edit and select modes keep acting on the selection; nothing is written at once on several photos; tap and long press are unchanged (#314).
- **2026-12-13** — **One "Image properties" dialog for the description and the labels, opened reading (#323).** The dialog shows the details, the description, the photo's labels as chips and the note, with Edit for whoever may change the photo (the catalogue's `editsProperties`; never in an inbox, #136; no labels shown to a link visitor); Edit switches the same dialog to editing in place — description, place choice, the album's labels to tick and "New label" (the chips and field of the label dialog, one widget `LabelChoice`) — and the route's barrier follows the state: a tap beside closes the reading dialog, the editing one closes by Cancel, Save or Escape only (#178). The menu entry opens it reading everywhere; the edit tile, the viewer's long press and `e` open it editing. Saving writes description, place choice and labels together through `PhotoWriter.editProperties` — into the buffer in the edit mode or a viewer opened from it, otherwise at once into the album the photo lies in, the labels offered and ticked being those of that album (loaded for a photo of a search) and written as the change against them; a refused write opens the dialog again editing with everything entered. "Label…" stays in the menu for one photo and for several.
- **2026-12-13** — **The keyboard sorts an album; Escape goes one level up everywhere (#325).** In the album's edit mode `R` `L` `F` turn, `+` `-` step the rating between poor and very good (never into the trash), `2` `1` `0` `9` set it without toggling, `Delete` rates as trash after the question, for one photo too (a reference left out) — by the character typed, so on every layout and on the numpad, the page's alone while no field, dialog or control has the focus. They act on the highlighted tile, on the whole selection where that tile is part of one of several, without a highlight on the selection, otherwise on nothing; a photo its rating hides leaves the grid and the selection, the highlight going to the tile taking its place. `+` and `-` keep changing the filter in every other mode. The edit tile's turn buttons follow the same rule, and turning a tile that stands for several photos — a group, a folded burst — turns each member from its own orientation (`turnAll`); in the viewer of one member that member alone. The viewer has the same keys for whoever may change the photo, written through `PhotoWriter.setRating`/`turn` as the menu's rows and going on where the photo is hidden. The group's page walks its tiles with the grid's keys (`Enter` opens, `Space` makes the group's picture). Escape: one late key handler of the focus manager (`EscapeGoesBack`, registered by `WayBackButton` and by a `PageAppBar` with Flutter's implied back button) does what the page's back arrow does once dialogs, menus, focused fields and the page's own modes have had it; a `SelectableArea` no longer swallows an Escape it has nothing to close for. The start page does nothing.
- **2026-12-13** — **The two people a face looks most like, offered as "Anna?"; one "Ignore"; no face counts (#340).** The server answers every face nobody has said who it is `FaceInfo.candidates`: the two named persons it is most similar to, best first, whatever the similarity, never one the face was rejected for, the surviving id of a merge once; empty for a confirmed face and where nobody is named. Derived with the suggestion in `FaceIndex.suggest` from the per-person maxima `Recognition.Match` shares between `personOf` and `candidatesOf` (so #342 can lift both into one assignment per photograph), never stored, never answered through a share link; the suggestion keeps its threshold and margin and is the first candidate. A guess is the name followed by "?", and that is the button that confirms it: the chip over a suggested face in the viewer, the face's sheet (the guesses with the person's face picture where the register has one, "Name person…", "Ignore"; a named face the last two; "Forget the decision" for an ignored face alone), and the one header of every undecided group of the persons editor (the group's two guesses, then "Name person…"; the guesses are the persons first guess of most of its faces). "No face" and "do not want to name" are one entry "Ignore" (`NOT_A_FACE`, no new state), the group "Ignored". The ⋮ of a named group names or ignores this album's faces of that person; the face counts and the headings "Is this …?" / "Who is this?" are gone.
- **2026-12-13** — **"About VAlbum" is back in the menus (after 2.19.0).** The author overruled its move into the settings (#322): it is again the last entry of the ⋮ of the start page and folders, an album, the inbox and the viewer, for a member as for a visitor of a link, and no longer in the settings. For the release notes: "About VAlbum" is in the menu again.
- **2026-12-13** — **A floating "+" on a folder creates an album.** The author's wish, after the upload button of an album: the folder page and the start page carry a floating button that opens "New album", for whoever may change the folder; the menu keeps its entry, and the last row of folders ends above the button. For the release notes: a "+" button on a folder creates a new album.
- **2026-12-13** — **A zoomed photo stays on the page (#344).** In the full view pan, pinch, wheel and tap go through one rule: the photo is never smaller than fitted and never shows an edge inside the page; a pinch back to the fitted size lets the next drag page again. For the release notes: a zoomed photo can no longer be dragged off the screen or shrunk below it.
- **2026-12-14** — **The full view decodes for the screen, from bytes fetched once (#343).** The author's design: decode a photo at the screen's size instead of whole and scaling down, the whole picture only when zooming in, nothing new on the server. The viewer fetches a picture's bytes once through the app's client and keeps them for the shown photo and its two neighbours (about 30 MB compressed against 288 MB of decoded pixels before); every decode — screen-sized, whole, after a resize — reads them. Measured on a 24-megapixel JPEG: natively 152–174 ms whole against 69–81 ms, in Chrome with the first draw 277–376 ms against 170–194 ms. For the release notes: photos open faster in the full view and need far less memory.
- **2026-12-14** — **A face store per space: recognition is kept, not computed when asked (#341, slice 1).** The author rejected the first design ("nothing derived is stored", the recognition computed with every search: 0.4–2.3 s a person, 6.5 s for the persons offered). The rule now: pay when something changes, never when somebody asks. The index of a space holds every detected face with its decision and its match — the person `Match.assign` suggests — and the vectors of all faces in a Lucene folder (`.valbum/index/faces/`), stored flat: measured on 100 000 faces, comparing every vector takes 7–12 ms and misses nothing, while the HNSW graph walk missed up to a quarter of a rare person's faces and cost three quarters of the first fill. A naming is one radius query (threshold − margin) around the new vector and a re-judge of the photographs it returns, behind the request; merges, a changed threshold or margin and another model re-judge everything in the background. After any sequence of changes the store equals a recompute from scratch (tested, no healing pass). Lookup of the most frequent person 7–9 ms, a naming request about 20 ms, its background work 16–43 ms for a rare and 460–620 ms for the most frequent person, first fill 9.4 s. This reverses "the index holds the embeddings of confirmed faces only". The search and the album answer move onto the store in the next slices.
- **2026-12-14** — **The search for a person finds recognised photographs; an album answer judges nothing (#341, slices 2 and 3).** In the search, "the person is in the photograph" means a face confirmed as them or one the server recognises as them — no mark, the same in a saved search and through a link, "not Anna" excludes both, the persons offered include those recognised where the caller may look. The search adds the store's matches to the confirmed photographs and never lets the store take the confirmed side down; it waits for the work a naming handed over (at most 2 s), never for a pass over everything. An album answer carries the stored matches as suggestions and computes nothing (a 5,000-face album 12 ms against 350–378 ms before); the two most similar persons of #340 are answered only where asked for (`candidates=true`: the persons editor on opening, the viewer's face sheet), so an older app shows the suggestion alone. The viewer shows "Anna?" over a recognised face. Measured on 100 000 faces: a person search 0.3–13 ms, the persons offered 7–52 ms. For the release notes: searching for a person now also finds the photos in which they are recognised but not yet confirmed; hovering such a face in the full view shows the name with a question mark; albums with many faces open faster.
- **2026-12-14** — **The device names itself; no name field when signing in (#346).** Nobody edited the "Device name" field, so every device in "My devices" was called the same: the sign-in form and the invitation page lose it with its two strings, and the device sends its own name — a browser "Firefox (Windows)" from its user agent (Chromium's `userAgentData.platform` where the agent names no system, `maxTouchPoints` telling Safari on an iPad from a Mac), the Android app maker and model from `device_info_plus` (BSD-3-Clause; "Samsung SM-G991B", the maker in front unless the model already starts with it), a desktop its host name without the domain; where nothing can be read the generic name of today. One function `thisDeviceName` (`device_name.dart`), read once per run and kept, behind the platform seam; a device with a stored name keeps sending it; names already stored are not touched and the server stores what it is given. For the release notes: signing in no longer asks for a device name; "My devices" shows each device by its browser and system, its model or its computer's name.
- **2026-12-14** — **The sign-in form shows every way to sign in at once (#347).** "Other ways to sign in…" and "This server offers no other way to sign in" are gone with their strings: the form asks its server `?type=auth` by itself at once when it is shown and again when the server changes (it is only ever shown for a server that was settled on, #348), an answer for a server no longer shown dropped, the question neither logged as a problem nor taken as being offline; the ways appear as their buttons below "Sign in" where they appeared before. While asking, where the server offers none and where it cannot be reached, the form is the code field alone, no text and no error; an invitation asks nothing. For the release notes: the sign-in shows the authenticator app, e-mail code, passkey and provider sign-in right away, without "Other ways to sign in…".
- **2026-12-14** — **The settings are a signed-in device's; "Sign in" is the way in, "Settings…" the way there (#348).** Signed in, the menus of the start page, the folders and the inbox offer "Settings…" (formerly "Server…") and "Sign out"; the page is titled "Settings" and has no sign-in form and no sign-out button any more, only the line who the device is signed in as and everything else. Not signed in, the menus offer "Sign in" instead, and every place that opened the settings (`openServerSettings`: the menus, the status page's three buttons, a failed load, which then says "Sign in") opens the sign-in page: in a browser the form alone at the server the page came from, in the app the first screen (`FirstScreen`, the same widget as at start-up, opened as a page) with its field for another server, an invitation link opening its welcome screen on top; signed in there, the device is back on the page it came from. No diagnostics, cache or other settings for somebody not signed in. A browser at a server without authentication (`AuthInfo.mode` "off", asked anonymously only in a browser) offers neither entry; the app keeps "Sign in" as the way to another server. The sign-in-required page and the sign-in page carry their title once, with the form, the bar empty; in the app the sign-in-required page offers "Another server", in a browser nothing more. A device whose token the server refused (it answers `?type=auth` as for an anonymous caller, `ServerSettings.tokenRefused`, never stored) is offered "Sign in" instead of "Settings…", every read refused shows the sign-in-required page with the form, and "Please sign in again" in the settings carries a "Sign in" button; the sign-in replaces the dead token without signing out first. An invitation link or a code link entered in the settings' address field opens the first screen with the link taken, and the stored server and token change only once that join or sign-in completes; a plain address saves as before. Every text naming the page says "Settings"; the strings only the removed parts used are gone. For the release notes: the menu says "Settings…" for a signed-in device and "Sign in" for one that is not; the settings no longer show a sign-in form.
- **2026-12-14** — **A library has one title, its start page's (#345).** The field "Name" leaves the library settings with its two strings, and their summary no longer promises a name. The sign-in mails and authenticator apps say the title somebody gave the top-level folder (`ImageServlet.libraryTitle`, read from the root's own `index.json` whenever a mail or an authenticator setup asks — no cache lookup, which records an unrecorded folder and writes — so an edited title is said by the next mail), else the name `space.json` stores, else the defaults of today; a title that says no more than the folder's name — the one shown where nobody titled it, and the one the server writes into sidecars it creates — counts as none (`ResourceCache.ownTitle`). So that this never lets a name nobody can edit any more answer instead of the title shown, saving a non-empty title for the top-level folder also stores it as the `space.json` name in the same request (`SpaceConfiguration.titled`, written atomically after the sidecar, a failure logged and the title kept; a library without the file gets one, as a settings save writes one); a cleared title leaves the name. `space.json` keeps `name`, written by `create-space --name` / `move-into-space --name`; a settings write with an empty name keeps the stored one (the app sends none, the "The space needs a name." refusal is gone), an older app's name is stored as before and said only while the start page has no title of its own. An authenticator entry made earlier keeps its name; nothing is migrated. For the release notes: the library settings no longer have a "Name"; sign-in e-mails and authenticator apps show the title of your start page.

- **2026-12-27** — **A deleted photo stays deleted (#352).** The author wanted remembering what was deleted as a feature of its own. A library remembers the content of what was purged or moved to its trash (`.valbum/deleted.json`, content hashes alone; the first start takes over what lies in the trash), the check of an upload names it, and the camera-roll sync passes it over. What the library holds always wins, so nothing is ever taken out of the list: a photo uploaded by hand or restored is simply there again. A link's visitor is told nothing of it. For the release notes: the photo sync no longer brings back photos you deleted.
- **2026-12-27** — **The sync keeps its position by the date a photo was added (#350).** On a phone syncing for the first time, photos were left out. For the release notes: the first photo sync of a phone uploads every photo of the chosen albums.
- **2026-12-27** — **Names given while the server reads faces reach every album (#351).** For the release notes: faces named while the server was still reading an album are recognised there, too.
- **2026-12-27** — **Share links (#349):** the picture a messenger shows for a link is turned as in the album.

- **2026-12-28** — 2.21.0 released (tag `valbum-2.21.0` on the commit recording it).
  - **First photo sync of a phone (#350):** every photo of the chosen albums is uploaded; before, a phone with many photos copied onto it left some out. After the update the app goes through each album once more and uploads what is missing.
  - **Deleted photos stay deleted (#352):** the photo sync no longer brings back photos that were deleted from the library, and says how many it skipped. A photo uploaded by hand always arrives.
  - **Share links (#349):** the picture a messenger shows for a link is turned as in the album.
  - **Persons (#351):** names given while the server is still reading an album reach its faces, too.

- **2026-12-14** — 2.20.0 released (tag `valbum-2.20.0` on the commit recording it).
  - **Signing in (#346, #347, #348):** the menu says "Sign in" for a device that is not signed in and "Settings…" for one that is; the settings no longer show a sign-in form. The sign-in shows the authenticator app, e-mail code, passkey and provider sign-in right away and no longer asks for a device name; "My devices" shows each device by its browser and system, its model or its computer's name.
  - **Persons (#341):** searching for a person also finds the photos in which they are recognised but not yet confirmed; such a face shows the name with a question mark in the full view; albums with many faces open faster. After the update the server builds its face store once in the background.
  - **Full view (#343, #344):** photos open faster and need far less memory; a zoomed photo can no longer be dragged off the screen or shrunk below it.
  - **New album:** a "+" button on a folder and on the start page creates a new album.
  - **One title per library (#345):** the library settings no longer have a "Name"; sign-in e-mails and authenticator apps show the title of the start page.
  - **"About VAlbum"** is in the menu again.
  - **Keyboard:** coming back from the full view or a group, the highlight stands on the photo looked at last.
  - **Labels:** an album filtered by a label shows every photo again when that label is taken off its last photo.

- **2026-12-13** — 2.19.0 released (tag `valbum-2.19.0` on the commit recording it).
  - **AI search (#320):** a text search shows photos from a similarity of 0.5 on by default, "More like this" from 0.71; the similarity slider stays above the photos and under your finger while the photos follow it.
  - **Search finds albums (#332):** typing a word into the search shows the albums and folders it names above the photos, and a photo is found when the word is about the photo itself (description, label or place), not just its album's title. A saved search whose only criterion is an album's title therefore shows fewer photos. After the update the server reads the library again in the background; until it has, a text on its own may find fewer photos.
  - **Tidier search page (#333):** the search field is the page's bar with one menu; what you chose stands in a row of its own above the row that adds more; the number found and the grouping share one line above the photos.
  - **Plainer texts (#321):** shorter, plainer texts throughout the app; "Bereich" is now "Bibliothek".
  - **One menu per photo (#322):** the ⋮ on a photo — on the tile while editing, in the full view, or by a right-click — offers everything for that photo or the selection, with buttons for rating, visibility and turning; in the full view you can now rate, turn, label, move and delete. A right-click on a photo offers the same as the full view (#327), Crop… included, and changes the photo at once. The album's ⋮ is shorter; "About VAlbum" is in the settings.
  - **Open where it went (#324):** after moving photos or adding them to an album, the message offers "Open" and shows the album at the first photo that arrived.
  - **Crop (#326):** the corners and edges of the frame around the whole picture can be pulled inwards with the mouse; the cursor shows what a press does.
  - **Description and labels together (#323):** "Image properties" in a photo's menu now shows its description and labels; "Edit" changes both in the same dialog, and you can add a new label there.
  - **New albums in the right year (#330):** an album created with "New album" while moving photos is filed by its own date, into its year folder, wherever the dialog happens to stand.
  - **Folder dialog (#328):** the line under its search field names the folder you are looking at, no longer the album chosen below.
  - **Which album is that picture from (#338):** resting the mouse on the picture of a folder that holds folders names the album the picture comes from.
  - **Faster folder dialog (#329):** "Move to…" lists its folders at once, without waking a sleeping disk.
  - **Old portrait videos (#334):** if an old video filmed upright stands sideways with black bars in the overview, choose "Re-read photo details" in the album's menu.
  - **Albums of early VAlbum versions (#336):** albums whose index file was written by an early VAlbum (back to 2016) open again by themselves; the old file is kept beside the new one as `index.json.old`.
  - **Albums of the first VAlbum (#339):** for a library with albums made by the first VAlbum, `valbum-admin import-valbum1 <folder>` takes over titles, order, descriptions, ratings, privacy, rotations, crops and corrected camera clocks from the old `index.xml` files, once; try it with `--dry-run` first, with the server stopped.
  - **Videos (#335):** the clip that plays under the mouse is turned like the video.
  - **Right-click in the browser (#331):** the app's own menu opens reliably instead of the browser's.
  - **Sorting by keyboard (#325):** while editing an album, R, L and F turn the marked photo or the selection, + and - rate one step better or worse, 2, 1, 0 and 9 give very good, good, unrated and poor, and Delete moves to the trash after a question; the same keys work in the full view. Turning a group turns all of its photos. Escape now goes one level up on every page.
  - **No more grey page (#337):** if a part of the page fails, it says so and offers "Reload"; what went wrong is kept in the diagnostics log for a bug report.
  - **Naming faces (#340):** a face nobody has named offers the two people it looks most like, as "Anna?" — one tap names it, in the full view and for a whole group under "Persons in this album". "Ignore" leaves out a face that is none or that you do not want to name. The face counts are gone.
  - **One guess per person and photo (#342):** the same person is no longer guessed for two faces of one photograph; the face beside gets its next best guess.

- **2026-11-06** — 2.18.0 released (tag `valbum-2.18.0` on the commit recording it).
  - **Photos from a closed app (#300):** a new photo is uploaded by a job Android lets use the network, also on a low battery; the 15-minute check becomes a nightly catch-up while charging.
  - **Bursts (#316):** the viewer opens the burst's shot the grid shows, also under a rating or label filter and when opened by a link.
  - **Quieter in the background (#317, #318):** no requests while the app is hidden; diagnostics entries carry their day.

- **2026-10-25** — 2.17.1 released (tag `valbum-2.17.1` on the commit recording it), a patch for 2.17.0.
  - **Bursts like groups (#314):** a tap shows the best shot, previous/next pass the burst, down shows its shots; the picture of a group or burst is chosen in the alternatives view, a chosen burst becomes a group.
  - **Burst cut (#315):** set per space in the space settings, built-in 0.95 instead of 0.9.

- **2026-10-25** — 2.17.0 released (tag `valbum-2.17.0` on the commit recording it).
  - **Title bars (#308–#310):** the way back always at the left, the title beside it; status and notifications only on the start page, no home button, an album's search in its menu; black bars over photos, the settings following the system's light or dark theme.
  - **Content search (#302):** a text search shows photos from a similarity of 0.7 on by default, and the slider reaches up to 1.
  - **Mislabelled photos (#312, #313):** a JPEG named `.heic` (or a HEIC named `.jpg`) gets its details, preview and display picture; the viewer shows a photo the device cannot decode through the server's rendition.
  - **Faster remote embedder (#311):** an embedder on a machine of its own uses all its cores and works beside the server's previews and videos.
  - **Security:** the embedder's image library Pillow raised to 13.0.0.

- **2026-10-19** — 2.16.0 released (tag `valbum-2.16.0` on the commit recording it).
  - **References in albums (#307):** any album holds references beside its own files; collections are albums without files of their own; deleting a referenced original moves it into the album of its oldest reference, so no reference points into the trash; identical copies can be kept as references to a chosen original.
  - **Status page (#305):** one page for problems (with "seen" and "retry now", unwritable folders by path), running work and the device's diagnostics log, reached from a symbol in every page's top bar; the embedder logs each batch it describes.
  - **Content search tuning (#302, first step):** the similarity of a found photo in its tooltip, a per-search cut on a slider, the space's defaults in the settings; a waiting indicator for the AI search.
  - **Keys in text fields (#306):** a focused text field gets every key ("ß", "+", "-"), page shortcuts never steal them.
  - **Picker prefill:** the search text of the move or upload picker becomes the new album's title and date.

- **2026-10-18** — 2.15.1 released (tag `valbum-2.15.1` on the commit recording it), a patch for 2.15.0.
  - **Camera-roll sync works again (#303):** since #300 every run goes to the WorkManager engine, where photo_manager's `getPermissionState` needs an Activity (`context!!`, an NPE after R8); the background now asks the platform through the app's own `media_location` plugin. Every sync failure writes a diagnostics entry, and the log is a file shared by all engines, so failures of a background run show in the app.
  - **Content search progress (#304):** the catch-up view shows described of total, the embedder's reason and the next retry while it waits, and says "nothing to do" only when nothing waits.

- **2026-10-18** — 2.15.0 released (tag `valbum-2.15.0` on the commit recording it).
  - **Content search (#257):** photos found by what they show, in any language — an AI switch in the search view ranks by similarity, the other chips narrow inside the vector query, saved searches store the text; "More like this" takes a photo as the query (`SearchSimilar`, hash-anchored); bursts in an album stack into one tile, best shot on top; similar photos across albums get an overview beside the duplicates. Vectors live in the space's Lucene index (#264 slice 4), embeddings in each album's `.vacache`. Opt-in per space; the embedder is a package of its own (`valbum-embedder`, `.deb` and image) or the server's child. All thresholds uncalibrated (#302).
  - **Space settings in the app:** an administrator switches faces, content search and the other space options on a settings page instead of editing `space.json`.
  - **Android sync:** a new photo is uploaded about ten seconds after it is taken, the app open or not, and the transfer keeps going with the screen off (MediaStore trigger plus a foreground work); each camera-roll photo is hashed once in its life (#300 awaits the device check); the albums to sync are chosen in a dialog.
  - **Search:** groups by album by default; "Show in album" from a found or collected photo; the viewer's actions follow the photo, not the view it was opened from (#294); choosers wait for their options instead of offering nothing (#288).
  - **Albums and dialogs:** a video's poster is a moment chosen in the viewer; folder tiles show a photo count on hover (a collection counted only then); a saved search keeps a stored cover picture, also on its share card; the move dialog keeps the keyboard up on a phone, selects an album by tap, creates folders at any level; dialogs are compact on a phone and spaced from one place (`DialogSpacing`); grids walk by keyboard (#295).
  - **Rights and writes:** decided in one place (`rightsOf`) and every write guarded alike; a save keeps what the caller was not answered (#296); a share link cannot write into an album it cannot reach.
  - `SpaceIndex.SCHEMA` 3 → 4: the first start rebuilds the index; search fills in as the background re-reads the library, and the bell's read marks start afresh.

- **2026-10-17** — **Content search on another machine (#257):** the embedder service ships as a package of its own, `valbum-embedder` (`.deb` for `amd64`/`arm64`, and an image), so a faster machine in the network can do the image encoding (a Pi 4 needs ~90 s per photo). Push model: the album server calls it (`VALBUM_EMBEDDER_URL`), no worker pulls jobs. Every request carries a key (`VALBUM_EMBEDDER_KEY`, made at installation); without one the service runs open and warns. TLS is recommended, never required (`VALBUM_EMBEDDER_CERT_SHA256` pins a self-signed certificate). The album server's own package keeps running the service as its child on 127.0.0.1.

- **2026-10-14** — 2.14.0 released (tag `valbum-2.14.0` on the commit recording it).
  - **Uploads appear by themselves again (#258):** the background puts uploads first, then what a request was answered "not there yet" for, then the catch-up; the app asks again once per page while something is pending, honouring `Retry-After` — this reverses the "press reload" of #256 for pictures.
  - **An index per space (#264, slices 1–2):** the hash index and the search index live in an embedded H2 database per space, the text in Lucene (prefix and German/English stem matching, labels and places searchable, no mid-word match); nothing is rebuilt after a restart, searches are 3–4× faster (#276), never empty during a rebuild. `VALBUM_INDEX_MEMORY` sizes it. Rebuildable, not part of a backup.
  - **Sharing:** a contact's overview of every link shared with them, with an overview link of its own (#267); "Shares" in Manage — by album or person, revoke, remove or renew recipients, edit a link's options in place (#269); a link never gives more than its maker holds (#282).
  - **New from others (#268):** a bell for uploads by others and moves out of an inbox, read per entry, the entry view paging through just those photos.
  - **Moving photos:** they land by date in the target album (#262); the dialog opens at the album nearest by date (#279), searches the whole space (#261), and an album a move creates takes its cover from the best-rated photo above normal, else the photo the menu was opened on, else the earliest (#273, #277) — an existing album's cover is never touched on adding.
  - **Album covers (#260):** an album that chose none shows its best-rated photo, else its first, with or without a sidecar — starring or editing no longer blanks a tile.
  - **Inbox:** filter by camera, including "unknown camera" (#278); select all from a camera or all without camera data (#274).
  - **App:** "Open in the app" from the web app on Android for any server (#275); a dated folder lists oldest first (#270); back from a photo opened by its address scrolls to it (#272); the video teaser plays once and a click on it opens the viewer (#263, #271); selection visible on black pages (#280); the search's back arrow and leave guard fixed (#259 partly, #265).
  - **Content search, package 1 (#257):** the EmbeddingGemma 2 embedder as a local Python service started on first use; nothing user-visible yet. The `.deb` recommends `python3-venv`.
  - **Background:** the sweep ignores the server's own writes and a copied tree is worked once (#266).

- **2026-10-13** — **Shared with you (#267):** a contact has one overview per space at `<context>/shared/`, authenticated by the contact credential alone: one tile per link they may open — addressed to them, or an open link they opened; not expired, deleted or shut — each shown as that link shows its folder, rights never merged. An album opens at `<context>/shared/<link id>/` as exactly that link (the id beside the credential, never a token: a recipient's token is stored only as a hash), and opening it counts as opening the link. "All shared with you" is in the menu of every contact's link view and in the invitation mail; a contact can also be sent an overview link of their own, a token that identifies them at its first open like a recipient's own link. A member's proof there signs the member in (#233).
- **2026-10-13** — **An index per space (#264):** what features kept "in memory" for search and indexing (the hash index, the search index, face prototypes, pipeline records, and the vectors of #257) moves into one index per space in `.valbum/index/` — **H2** for the structured index (the author's choice from production experience, no comparative spike) and **Lucene** for full-text, facets and the HNSW vector index H2 lacks. It is a rebuildable index, never a truth: sidecars and `.vacache` stay authoritative, a schema change is a rebuild, and the index is not part of a backup (what is expensive to recompute, the embeddings, lives in `.vacache`). A view answers from the index as "temporary truth", the rule of #256: the server's own edits write through, outside changes wait for the background, and privacy is applied to every result as before. This supersedes the "no database" notes of `HashIndex` and `Recognition`, which were about a second truth, and #257's brute-force vectors in memory.
  - **News bell (#268):** uploads by others and moves out of an inbox, grouped per person, album and burst (a new entry after 2 hours of quiet), for members only and only what each may see; read per entry, kept in the space index for 90 days or the latest 200; a rebuild of the index counts everything before it as read. Moves between albums make no entry.
  - **Content search (#257) accepted:** EmbeddingGemma 2 (Apache-2.0) run by a small local Python service shipped with the `.deb` (ONNX inside the JVM deferred), video by its poster only, vectors in the Lucene index of #264; the search view gets a toggle between "AI" search, ordered by similarity, and the conventional search, so the two can be compared on a real library. Hardware requirements are what the author measures on a Raspberry Pi 5; pre-embedding elsewhere and a fallback model are deferred.

- **2026-10-12** — 2.13.0 released (tag `valbum-2.13.0` on the commit recording it).
  - **A request is a pure read (#253, #256):** opening an album reads its `index.json` and the background's record `.vacache/analysis.json` and nothing else — no file listing, no media file opened, no watch, nothing prioritised (the author: "It serves nothing scanning a folder when accessing it"). Discovery, analysis and every preview are background work: the library is watched as a whole, each file is analysed once per size and modification time, its failure included, and its previews are dropped and made again when that changes (equality, so `cp -p` is caught). A preview not made yet answers 202 and is a placeholder; **reversed by #258 (2026-10-13)**: uploads broke under "press reload", so the background now has a fast lane (uploads first, then what a request was answered 202 for, then the catch-up) and the app asks again by itself, once per page and only while something is pending, honouring `Retry-After` — polling, no server push; a folder not yet recorded is an empty album "being prepared". The per-preview `*.source` files are gone; an upgrade regenerates nothing.
  - **Broken files are shown (#252, #253):** a file that cannot be read (a phone recording cut off before its index) is a broken tile with its reason, can be downloaded and deleted, and never fails its album or the listing above it; videos over 4 GiB, which metadata-extractor cannot read even in 2.21.0, are read through FFmpeg for analysis, poster and duplicate matching (#255).
  - **An unreadable `index.json` (#254)** is refused with its reason and never overwritten; search, collections and the other views over many folders skip it.
  - **Catch-up (#251):** a failed folder is retried after a back-off (2 minutes doubling to an hour) and at once on a change the watch reports, so a `chmod` fix needs no restart; the panel lists only failures still outstanding.
  - **App:** text is selectable almost everywhere — titles, dates, names, messages — except on the gesture surfaces (#250); the search opened from an album searches that album, with an "In: …" chip to widen it (#249); the search filters scroll with the results (#248); a tile's caption tooltip sits at its bottom edge (#247).
- **2026-10-11** — 2.12.0 released (tag `valbum-2.12.0` on 2029525).
  - **The search grows up (#242, #243, #244):** the magnifier on an album searches its siblings; the criteria travel in the address, so a reload or a bookmark keeps an unsaved search; any criterion can be excluded ("Anne without Philipp") and the bar asks for all or any of them; "Group by" buckets the result by album, year, month, country, region, town or camera, up to two levels, as presentation only; the result is selectable with download and "Add to collection" from the bar and a right-click menu; the choosers of persons, places and labels get a filter field once a list is long; a search answers its photographs slim (no faces, tags, trimmed places) and the viewer loads the photograph in full when opened; the count of matches is shown; a selection across albums downloads one archive.
  - **Places as captions:** the photo details show the place with the map marker right after it, no coordinates; a photo without a description shows its place as caption, with a map link, switched per album ("Display locations", on by default) and per photo; the album tile shows the caption as a hover tooltip.
  - **Signing out:** "Sign out" in the main menu, the very code of the settings button; "Not you? Switch person" ends the server session of a contact's browser before forgetting it.
  - **Server:** the album cache is sized by a memory budget (`VALBUM_CACHE_MEMORY`, an eighth of the heap by default) and the directory watches by their own bound of 1000 (#245); a second preview size for the starred 2×2 tiles of dense screens (#241); `replace-originals` replaces every library copy of an original (#246); a folder cached as a listing is read again before a file in it is answered (a CI race).
  - **Also:** `valbum_ui/tool/arb_placeholder_order.py` restores the placeholder order the translation plugin flips.
- **2026-10-08** — 2.11.0 released (tag `valbum-2.11.0` on 076e5a5).
  - **One identity (#233):** members sign in on a new browser with an authenticator app, passkeys, a mailed code or Google, as contacts of share links do. A member's proof on any link signs the member in and never creates a contact, and an address belongs to one principal (the author: "one identity, no merge").
  - **Places (#234):** an offline GeoNames gazetteer turns a photo's position into its place, from the country down to a nearby landmark. Places are derived on read, never stored, and named in the viewer's language; the files are fetched per country and refreshed every 90 days.
  - **The library maintains itself:**
    - photos copied in by hand are noticed without a restart, by watches and a minute's sweep of directory times (#235);
    - every album is brought up to date in the background before its first visit: previews, covers, faces, places and all video renditions, newest first, with requests always going first (#236);
    - `replace-originals` finds photos the phone renamed, through an index that lives only for the run (#237).
  - **Arranging:**
    - a device's own upload target, ending after a week by default (#240);
    - starred albums with 2×2 tiles (#239);
    - "Group by…" for headings by day, town or region, also on a selection (#238);
    - saved searches: a search over a folder by persons, dates, places, labels, rating, kind, text and camera, saved as a live album kind that stores only its query (#227, the author's reversal of "never stored") and the picture its tile shows, so that a listing never runs it (#287).
  - **Also:** face suggestions refresh on Save, an opaque label chip, and CI pinned to Maven 3.9.16 through `./mvnw` after GitHub's runners moved to Maven 4 (faq/maven-4.md).
  - **Follow-ups:** #241–#245.
- **2026-10-04** — 2.10.1 released (tag `valbum-2.10.1` on b887597), fixes and polish reported
  against 2.10.0: the share mail greeted the album instead of the recipient (444419f); a link's label
  never reaches its visitor, the welcome card names the album (#229); the code mail names the album, the
  sharer and the server (#232); `mailto:`/`sms:` open in the same window (371a51f); "Photos in several
  albums" returns to its list from the viewer and the alternatives and deletes a copy into its album's
  trash (#228, #231); a downloaded group is its representative alone (#230); the select mode's mark
  toggles one photo (098b5ee).
- **2026-10-03** — 2.10.0 released (tag `valbum-2.10.0` on 6cb332d). **Formats:** HEIC/HEIF (#186,
  decoded with the bundled FFmpeg), AVIF (#193, after the JavaCPP 1.5.9 upgrade #210), JPEG XL (#193,
  JXLatte), WebP/GIF (#190, #207's decode budget), raw photos through their embedded JPEG with a raw and
  its JPEG one photo (#191), .mov/.m4v/.3gp (#189) and camcorder containers (#192); an unsupported file
  is refused alone, never the whole upload. **Sharing:** personal share links (#195: contacts, per-person
  and group links #211, mailed codes #199, Google #200, authenticator app #208, passkeys #204, owner
  screens #203, the app side #201/#202), labeled sub-views (#213), a link deleted is gone (#217), its
  default back to the public photos (#205, the author's correction), uploads through a link stay
  visible to it (#214). **Albums:** photo crop (#212), virtual collections (#221), one inbox per space
  behind an app-bar badge (#226), the duplicate sweep retired (#219) for a read-only overview (#220),
  download of the view with a select mode, streamed (#209). **Also:** About dialog (#187), licence
  AGPL-3.0-or-later, status-bar insets (#188), one members section and a German review (#218), and
  the stale-cache race behind a red CI (77daae6).
- **2026-09-29** — 2.9.1 released (tag `valbum-2.9.1` on 1bcd098), with two fixes reported against
  2.9.0: videos in the browser play from a short-lived signed address (#185; the video element
  cannot send the sign-in), and a pasted `valbum-device://` code link is taken wherever a server or
  a code is typed. CI now skips text-only commits, cancels superseded runs, and builds the container
  only where it can have changed (the author: "feels a little wasteful").
- **2026-09-28 (evening)** — 2.9.0 released (tag `valbum-2.9.0` on 0b7c12f). It is the first release
  with a container image: `hauix/valbum` on Docker Hub and `ghcr.io/haumacher/valbum`, amd64 and
  arm64 under one digest (#174). It is also the first with the app id `de.haumacher.valbum`, which does
  not update a 2.8 app. The day brought:
  - **setup and administration:** `valbum-admin` for the one-time jobs (#180); `create-space` (#175)
    and `move-into-space`, which keeps the old addresses answering (#177); a README for the ordinary
    user first (#179);
  - **server fixes:** NAS litter ignored (#173); faces on headless machines (#182); photo times from
    the zone tag, the GPS time or the space's zone (#183);
  - **app fixes:** the background sync without a window (#169); the browser upload without Dart
    hashing (#170); form dialogs that a stray tap cannot close (#178); error messages that name the
    album (#176) and a diagnostics log of failures only (#184).
- **2026-09-28** — Phase 8 opened as a draft (#181) from the author's idea of a photo hosting
  service: "Allowing to 'try it out' is fine - for limited time, limited space. It must require the
  user to identify itself to prevent abuse." Its first step, creating a space from the app, is useful
  for self-hosting too. Nothing is built before the open questions in #181 are decided.
- **2026-09-28** — The app will be distributed through the **Play Store** (the author). Obtainium was
  tried and rejected, because its "add app" page is not something a family member can work, and the
  server handing out its own APK is set aside. Before the first upload the application id becomes
  **`de.haumacher.valbum`** (Android, Linux; the iOS/macOS bundle id likewise) instead of the Flutter
  template's `de.haumacher.valbum_ui`, because a store can never rename it. Android treats the new id as
  a different app: an installed 2.8.x does not update to it and has to be uninstalled, and the device is
  signed in anew. The reviewer access and the demo space are drafted in their own issue.
- **2026-09-23 (night)** — The second round of the evening, from using the first. The inbox is worked like
  the album's edit mode (#160): the tap has the album's semantics (a plain click replaces — "a simple
  click lets the last clicked image selected" was dangerous), an editor's tile carries the rating
  buttons, and **"Delete" in an inbox is the −2 rating**, hidden and found again on the album's trash
  page; a contributor keeps the move into the trash folder until #159 decides. **0/0 is no position**
  (#161: a camera without a fix writes zeros; the author's "showing 0,0 makes no sense either"), a
  position the GPS directory does not carry is read from XMP, and `?action=reanalyze` fills what the
  albums described before positions existed lack — camera and position, never a stored date — from the
  sidecar as stored; a sample photograph is still wanted to see where that camera puts its position.
  The face detector **looks a second time in the centre** where the preview shows no face (#163, the
  author's design: another scaled-down version of the same size, made from the middle half of the
  source), once per photograph for the existing library. **Downloading exists** (#164): the right was
  enforced and named but the app had no button; the viewer downloads the original and a selection
  downloads as one streamed archive, each name checked as its own original would be. And two things
  the probes and the demo taught: a photograph rated −2 never covers an album, and the preview of a
  picture smaller than the preview box carried black margins into every tile (#165) — "a real album"
  never showed it because a photograph is always taller than 600 px. Decided the same night (#159):
  the trash folder **stays** for the album/folder delete of #109 and for a contributor's delete of their
  own photographs in an inbox — the larger, unrated losses keep their safety net on disk — and only the
  purge of trash-rated photographs deletes. Later the same night: an album's headings carry **two
  levels** and select the images under them (#158, the inbox's structure for stored headings); a face
  region is **moved and resized** in the viewer, as its own `adjust-faces` action because the released
  app's marks send `face: 0` with a box and must never be read as adjustments (#157); and the sample of
  #161 turned out to carry a **GPS block Android had zero-filled** — the camera-roll sync never held
  `ACCESS_MEDIA_LOCATION`, so every photograph it uploaded came redacted (#166, fixed; the uploads so
  far keep their zeros, which #167's repair command replaces from the originals by file name).

- **2026-09-23 (evening)** — Five reports from using 2.7.0, all in one round. **The trash of an album**
  (#152): a photograph rated −2 is answered to editors only from now on (a share link's "every photo"
  means every photo of the album, not its trash), "Show trash" lists them with Restore, and **purge
  deletes from disk** — the author's decision when asked whether purge should move to the trash folder
  instead ("There will be a time you *finally* want to delete"), which amends "the server never deletes
  an original" by exactly one act: an administrator's purge of the photographs rated −2, pinned by a
  test that every other file is untouched. What still goes into `.valbum/trash/` — the album delete of
  #109 and a contributor's inbox delete — is #159's question. An album that receives images is covered by
  the first best-rated one that landed, and never by a trashed one (#153, a probe's finding) — **narrowed by
  #277 (2026-10-13)**: only an album (or collection) created in the dialog of the move is covered, by its
  first best-rated photo above normal, else the photo the move was opened on (#273), else the earliest;
  adding never touches an existing album's cover; the crop of
  an album picture covers the square (#154); the edit-mode tile has a context menu (#156). **Faces**
  (#155): a face is marked by a drag in any direction or by a click, the server looks for it in the
  original and stores what it finds as a detection with its embedding, so a marked face gets a crop, a
  cluster and a suggestion — shown on the box, confirmed by one tap, never written unasked (the Phase 7
  rule held) — and a detected region and a hand-marked one behave alike: Forget keeps the region, Not a
  face removes it from every answer; the name on hover stands outside the box (#162). Also: an inbox is
  answered newest first and runs each day chronologically (the day decided in the app, the device's
  day), its headings left-aligned. Open from the same evening: the inbox takes the album's selection
  semantics, rating buttons and "delete = −2" (#160), 0/0 is no geolocation and existing albums can be
  re-read (#161), a second look for faces in the centre of the picture at the preview's resolution
  (#163), two heading levels in an album (#158), moving and resizing a face region (#157).

- **2026-09-22 (night)** — The round after 2.6.2, for 2.7.0: the viewer gets an **edit-persons mode**
  (#147) — every face marked with its name, a tap decides, a "Mark a face" tool draws a box for a face
  the detector missed, every decision written at once; the one protocol change is a box on the
  tagging request, given in the frame of the shown picture and snapped by the server onto a
  detection or a tag it overlaps, so one face keeps one frame. The person chooser lists the people
  already in the album first, sorts alphabetically, opens in its search field and takes the arrows
  and Enter (#150). Two things learned the hard way: **dirty means "Save would write something"**,
  never "the buffer differs from what was read" (#151 — a deferred group and a taken-back mark live
  in the buffer alone); and the probe written for the orientation fixes found that **the preview
  generator had mirrored about the picture's edge, not its centre**, so a mirrored EXIF orientation
  had been served a blank preview since the generator was written (#143) — the preview and the face
  geometry now share one orientation table, pinned to agree. The viewer test harness can page more
  than once and look at the first frame (#149: a decoded frame never arrives under the fake clock).

- **2026-09-22 (evening)** — 2.6.0 broke the face editor on a real library and the same evening fixed it:
  2.6.1 (#141, #142) and 2.6.2 (#146, #148). Two doctrines came out of it. **A cache entry is bound to
  what it was made from, never to a position in a list** (#141: the face crop is named by the
  photograph's hash and the face's box, and a crop older than the album's face cache is stale, so a
  re-described photograph can never serve another face's crop). **The wire speaks the frame of the
  picture the app shows** (#142: face boxes are stored in the raw raster of the file and answered
  EXIF-upright, before `ImagePart.orientation`; the app never sees the file's own turn and does not
  need to). Also: a person may carry a nickname beside the canonical name, entered as
  `Berta Müller (Tante Berta)` and parsed on the server (#146); the viewer names a confirmed face on
  hover for members only (#145), keeps its browser menu out of the face editor (#144) and pins its
  prefetched neighbours with a live listener because Flutter's 100 MiB image cache can never hold
  three decoded originals (#148). Open: the mirrored EXIF codes find no face (#143), the viewer's
  edit-persons mode (#147) and a harness gap around late prefetches (#149).

- **2026-09-22** — Two follow-ups of Phase 7 from using 2.5.0. The face editor is worked like a file
  manager (#139): a mouse click replaces the selection, ctrl toggles, shift takes the range in display
  order, a finger keeps toggling; the page scrolls while a face is carried; "Name person…", "Defer" and
  "Forget" act on the selection from the app bar and from a right-click menu; a suggestion offers
  "Someone else…"; and the photograph behind a crop opens on a double click, shown large with the box
  marked. And the face pipeline **finds on the preview and describes from the original** (#140): where
  the 600 px preview shows a photograph smaller than it is, a face under 112 px on it is looked up in
  the file by a region decode — box, embedding and the `?type=face` crop at full resolution, never the
  whole raster in memory, a per-face `refined` flag instead of a bumped model stamp so nothing is
  re-detected wholesale. A full-resolution detection was rejected as quadratic in cost for no gain.

- **2026-09-22** — 2.5.0 released (tag `valbum-2.5.0` on 3d5d7df; Debian packages for amd64, arm64 and
  armhf, the signed APK, the APT site), master opened 2.6.0. Phase 7 (People) delivered in one day:
  face detection and clustering per album with crops (#124), the people register and confirmed tags
  (#125), the face editor "Persons in this album" (#126), recognition across the space answered as
  suggestions (#127), a person linked to a member (#128), XMP face regions imported (#129), a decision
  taken back (#138); the inbox tile counts what waits (#137); the whole app speaks the user's language
  (#108, three slices). Recorded deviations from the design record: a face carrying any decision is
  never suggested anybody; the float32 SFace model is bundled and checked in (+34.6 MiB on the .deb).

- **2026-09-21** — Phase 7 (People) opened with #124. Also this day: 2.4.0 released the evening
  before and master opened 2.5.0; a folder of folders has no date (#133) and may be shown by a chosen
  child's picture (#110); a moved-into folder is fetched again (#134); the camera-roll sync falls back
  to the default inbox when its chosen one is renamed away (#132); an inbox is a kind of album with a
  screen of its own, dated order on read, visible to editors and own contributors only, single-image
  delete to the trash (#131, #135, #136); the app speaks the user's language, English the source and
  German the first DeepL translation, the platform locale deciding (#108, two slices of three).

- **2026-09-19** — An invitation is a pending user carrying a code (#89, step two). The author,
  finishing the unification of #89: "When creating an invitation, allow adding a name to have a
  memento to what person you sent this invitation - optional." And, on what an invitation is:
  "Each space can have an unnamed admin user when created. When a seat code is entered for an
  unnamed user, the app can ask the user for a name. This makes inviting a user more easy, because
  the user can name himself." So issuing an invitation **creates the user at once** — nameless,
  deviceless, with the permission the inviter chose — and one ordinary single-use code for them;
  the `/i/<token>/` link *is* that code, and joining is the ordinary pairing that names the user
  and adds their first device. There is no second store, no second redemption path and no second
  kind of token left: **`invitations.json` is retired**, read once at start-up and set aside under
  `.valbum/retired/`, with every live invitation carried over under its own token hash so that a
  link somebody was sent last week keeps working. `?type=invitations` is derived from the users
  and their codes. What follows from "a pending user is a user" is the rest of the design:
  the users list shows the seats still waiting for somebody, withdrawing or expiring an invitation
  removes that seat again while somebody who already joined keeps their account, and removing an
  inviter withdraws what they put in the post. The **recipient memento** is the inviter's own note
  about whom they wrote to; it names the seat until the person chooses a name, stays beside the
  name afterwards — and is never shown to the invitee, because it is a note somebody made to
  themselves.

- **2026-09-19** — The backup code is the missing end, and the sign-in form belongs where the
  refusal is (#91, #92). The author, on the sign-out button: "While it is required, when opening
  an album on a foreign device, it is dangerous, because you normally cannot re-login, because you
  need another device to create a code. So there is still a missing end." And on what closes it:
  "The backup code is fine — but since it must live forever, it should be much longer." So a
  **backup code**: the same record in the same store as every other code (#89), told apart by one
  field, and differing in exactly two values — sixteen characters instead of eight, because it
  is written down and kept, and **no expiry at all**, because the day it is needed is the day
  nobody could foresee. It is exempt from the rule that a code dies with the device that issued
  it, for the plain reason that the device that issued it is precisely the one that will be gone;
  what it rests on instead is that it is one's own, single use, one per user, and withdrawn by
  making a new one. Signing out of one's **last** device now asks first and names the ways back in
  words, and asks even when the device list could not be read, because "probably fine" is no
  answer to a door that locks behind one. And the author, on signing in: "After codes/secrets are
  unified, you should be able to log in simply by entering a code — at least in a browser,
  since the server is already known there." So the browser's "sign-in required" page **is** the
  sign-in form, one widget shared with the server screen; off the web the app opens with one
  screen, one field that takes an address **or** an invitation link, and the scanner beside it;
  and every code that is shown is offered as characters, as a QR code and as the same payload in a
  link one can send.

- **2026-09-19** — The pairing secret and the device code are one mechanism (#89, step one).
  The author's observation: "A pairing secret is more or less a device code that is offered by the
  server for the admin account during startup. The only (?) difference is that the user gives
  himself a name during the first assignment." So there is one thing left: a **code** — a
  single-use secret, ten minutes, that adds one device to one target user. Three issuers, and the
  issuer is all that differs: the server at start-up (the **seat code**, for a space's
  administrator while they have no device), a signed-in device (for its own user, #65), and an
  administrator (the **recovery code**, for anybody who cleared a browser or reinstalled an app).
  Every space has its administrator from the moment its folder does — nameless and without
  devices; the seat is never empty, only unnamed — and redeeming a code for a nameless user
  requires a name, which the app asks for and the person chooses for themselves. That is also what
  makes inviting easy: nobody ever names anybody else. `--pairing-secret` is gone: given, the
  server refuses to start and names `--admin-code <code>`, which fixes the printed code for a demo
  server or for `/etc/default/valbum`; a pairing that still carries `secret` is answered `410`
  naming its replacement, for one release. Losing the last device of a space is recovered by a
  restart, which only somebody with the machine can do — the same trust anchor as before, without
  a standing master key printed into a journal. **This reverses the #86 decision** that a nameless
  administrator can only come from a library written before Phase 6: a nameless administrator
  *without devices* is now the fresh seat of every space, and #86's start-up auto-naming applies
  only to a nameless administrator *with* devices, where nobody would ever be asked. Step two
  (invitations as a pending user carrying a code, with an optional recipient memento) follows.

- **2026-09-16** — Phase 6 delivered (#82–#85). A server hosts one or several spaces, decided at
  start-up by the presence of `space.json`; in multi-space mode the space is the first path segment
  of everything that belongs to it, sessions included, and a root-level session address is refused
  with a sentence saying where such links live. Each space has its own user store, so credentials of
  one space are nothing in another and no permission check knows about spaces. Permission is role ×
  clearance + share flag, stored per user, the same for every path; the rights method no longer looks
  at the path. A share link is its own permission, refused rather than trimmed when it would show
  more than its maker may see, so what it shows is frozen when it is made; removing a user withdraws
  their links. The app reads sessions under a space, offers what the role allows where the server
  answered no rights, lets an admin edit and remove users, and lost the groups and link screens.
  Verified in a real browser on a two-space server: the app under `/valbum/alice/` asks
  `/valbum/alice/data/`, the closed space refuses anonymous callers, the pairing makes the space's
  admin, the album renders. About 250 server tests of the retired mechanisms went with them.

- **2026-09-15 (evening)** — Spaces (Phase 6). The author reshaped the multi-user doctrine: album
  spaces are separated from users and become mandators — disjoint, with their own users, sharing
  nothing and moving nothing across their boundary. A user holds one permission for the whole
  space, expressed on two axes (role: admin, edit, contribute, view; clearance: public,
  non-private, all) plus a share flag, which resolves the tension between "the same permission in
  every album" and per-image privacy. Anonymous access becomes a property of the space. Share
  links stay expiring restricted views without a user. Grants per subtree, groups, links between
  spaces and guest pseudo-spaces of the Phase 3 model are retired with an explicit, reported
  migration. One person in two spaces is assumed not to exist. Also this day: previews decode at
  preview scale and are generated once (#67–#69), video renditions and teasers (#74, #75), the
  device code as a QR code (#66), image-counting upload progress (#70), the heading anchor (#71),
  video dating and playback on Android (#72, #73), sort by date (#76), recording-time adjustment
  (#77), camera selection (#78), the fullscreen description edit (#80).

- **2026-09-13 (night)** — Distribution (Phase 5). The server installs on a Raspberry Pi like any other
  package: `apt install valbum` from an APT repository at <https://haumacher.github.io/valbum2/>, and
  `apt upgrade` is the update path. The package is built inside the Maven build with `jdeb` (pure Java,
  no dpkg tooling on the runner), only when the build is restricted to one JavaCPP platform — the
  unrestricted jar carries 2.3 GB of natives for every platform, the arm64 subset makes an 85 MB package.
  It installs a wrapper, a systemd unit running as the system user `valbum`, and `/etc/default/valbum` as
  the one place to configure (the library folder, port, context path, auth mode); a variable set in the
  environment wins over the file, a missing library folder — a USB disk not yet mounted — is refused and
  retried by systemd rather than served empty. The default library `/var/lib/valbum` is never removed,
  not even on purge: the package obeys the same doctrine as the server, it does not delete photos. The
  release workflow runs on a `valbum-<x.y.z>` tag, sets the pom version from the tag without committing
  it, and treats the GitHub Release assets as the truth: the Pages site is a derived view rebuilt from the
  newest two releases on every run (a Pages site is capped near 1 GB), so nothing is carried between runs
  and `workflow_dispatch` republishes it any time. An APT repository or an APK is never published
  unsigned or debug-signed; a missing secret fails the job with the command that creates the key. The
  Android APK rides the same release, `versionCode` derived from the version so no counter is kept.

- **2026-09-13 (evening)** — Management (#55), app side, and the empty root (#56). The screens are sections
  of the server settings, not screens of their own: my devices, open invitations and (for the admin) the
  users are all about *this device and this person*, which is what the settings screen is. Removing the
  asking device from its own list *is* the sign-out — the server takes the entry, the device forgets its
  token through the same code the sign-out button runs — so there is one way to sign out, not two that
  drift apart. Groups are the exception and got a screen reached from the settings, because a group is
  about other people and outlives the device; the group dialog moved out of the share dialog so both
  reach it. Every section asks only what its caller's role would not have refused (a guest is asked
  nothing about users, invitations or groups) and shows the server's own sentence when it refuses. An
  empty listing says what it is instead of showing a black page: the guest's own root says nothing has
  been shared yet, a library root says it has no albums (and how to make one where the caller may), any
  other folder that it is empty; inside a share link the shared folder reads as a folder.

- **2026-09-14** — Management (#55), server side. Three gaps the screens could not do without. A device has
  an identity: a short opaque id assigned at pairing, given to the devices of an older `users.json` on the
  first load (written back once, the `devices.json` takeover pattern), so that two devices called "probe"
  can be told apart; `?type=devices` lists the caller's own with the asking one marked, `?action=unpair`
  removes one of them — the asking one included, which is "sign out here" done properly — and an id of
  anybody else's device is the same 404 as an unknown one. The admin manages users, not other people's
  devices. The admin's user list carries space, creation instant and device count. A group is renamed in
  one step with every grant naming it, groups first, grants second: a crash in between leaves a grant to a
  name nobody carries, which matches nobody (fail-closed), and renaming back restores the prior state
  exactly. Found by the review probe: a group could be *created* under a user's name though a user may not
  take a group's (#52) and a rename refused it — both directions now refuse with one sentence.

- **2026-09-13 (late, later)** — Camera-roll inbox (#54). The inbox is an album in the own space, and
  choosing one is optional: the first run without a chosen inbox creates `Inbox` at the space root and
  stores the path the server answers — the root's placement rule may have filed it into a year — so the
  server, not the request, says where new photos go. A name already taken is resolved by handling the
  server's conflict, not by asking the listing first (two devices can create the inbox in the same
  moment): an album standing there is adopted, anything else is the server's sentence. The picker offers
  no link tiles — a camera roll dropped into a shared album would pour the device into somebody else's
  library. A guest has no space: the switch and the picker are disabled with the issue's sentence, and a
  run refuses with it too, since a device's config may still say "enabled" from another life; the
  background run asks the server the same question and refuses the same way. Nobody said who is calling
  reads as "not a guest", so anonymous and older servers behave as before.

- **2026-09-13 (late)** — Uploader attribution (#53), app side. One caption per image: "Added by <label>"
  above the comment wherever the image is looked at, shown to everybody but the contributor themself — a
  share-link caller is a `token:` subject whose id the app never learns, so a link always sees the line, as
  does an anonymous caller. The tile properties name the contributor to the editor too. "Take back…" in the
  image view is the move of #47 with the picker confined to the caller's own space, offered exactly where
  the server would allow it: the caller is the contributor, holds `contribute` but not `edit`, is no share
  link and no guest; the viewer leaves the photo with it. No bulk take-back — selection lives in the edit
  mode a contributor does not have — and none from inside a group's alternatives, since a group moves whole
  by its representative.

- **2026-09-13 (night)** — Uploader attribution (#53), server side. Attribution is recorded once, at the
  upload, in the sidecar the upload already writes — `.hashes.json`, not `index.json`, which is built from
  disk and written by the app: each hash entry gains the uploader's subject (`user:<name>`, `token:<id>`,
  `anonymous`) and a label copied at that moment (the user's name, the link's label), so a withdrawn link
  still names who contributed, and an upload already present keeps its first contributor. On the wire
  `ImagePart.contributor`/`contributorLabel` are derived on read like the effective date and cleared before
  any sidecar write, so the app's PUT can neither persist nor lose them; a move carries the hash entry and
  with it the attribution, folder moves rename the sidecar along. A file changed on disk is rehashed but
  keeps its contributor. The rights seam of #49 became precise: a move out of an album needs `edit` on the
  source *or* the caller must be the contributor of every named image — taking one's own contribution back
  is a move into one's own space, never a delete; a share link (no space) and a guest (photo-free root) are
  told why they cannot. Uploads now invalidate the resource cache. The app half landed the same night (see
  above).

- **2026-09-13 (evening)** — Invitations and guests (#52), app side. Share links and invitations are one
  session mechanism with two kinds: the app base `<context>/s/<token>/` or `<context>/i/<token>/` names
  the kind, the token goes to `?type=auth` once, and the answer decides — a share opens the album, an
  invitation opens a welcome that ends in a sign-in, and a token the server knows as neither falls back to
  the ordinary start without a word. Joining is the pairing with the invitation instead of the secret; the
  device token that comes out is stored like any sign-in together with the plain server URL, the invitation
  token is stored nowhere, and "Open your albums" replaces the browser location so the used-up token leaves
  the URL and the history. On the phone the same link is pasted into the server field, which recognises it
  (server plus invitation) and switches the sign-in to it; a pasted share link is told to open in a browser.
  "Invite…" lives in the server settings for admins and members, the URL shown once. The app learns the
  caller's role from one `?type=auth` per client and hides at a guest's own root what the server would
  refuse by role — creating, moving, placement, and (found by the review probe) sharing — while a guest
  contributing through a link keeps what the target's grant gives.

- **2026-09-13 (later)** — Invitations and guests (#52), server side. An invitation is a single-use token
  that creates a user: `?action=invite` (a member, or the admin alone under `--invite admin`) records it
  hash-only in `<basepath>/.valbum/invitations.json` with role, inviter, note and an expiry that is never
  empty (seven days by default), and answers the token once with `<context>/i/<token>/`. Accepting *is*
  pairing: `?action=pair` with the invitation instead of the secret, a free name, and the device token
  comes out exactly as one earned by the secret; the invitation is used up inside the same lock, so a token
  that races itself creates one user. An invitation bearer is anonymous everywhere but `?type=auth`, which
  names inviter and role so the app can say who asked. A guest's root is
  `<basepath>/.valbum/guests/<name>/`, shaped exactly like a member's space root (links sidecar, own share
  registry), which is why materialisation, tiles, moves and declining work for a guest without a line of
  new code; the one thing that folder is not for — a photo — is refused by role on creation, upload and
  move-target, and no grant can target it. Promotion is therefore one rename of that folder to
  `<basepath>/<name>/` — it becomes the space, links and registry already in place; demotion is not
  offered. Names: a free name is neither a user, a group, nor a top-level folder, and — found by the review
  probe — may not start with `~`, the canonical form of another user's space. Token lookup order is
  devices, shares, invitations; a token in none of them is unknown. The app half landed the same evening
  (see above).

- **2026-09-13** — Share links (#51), app side. A link is a session, not a pairing: the web app recognises
  `<context>/s/<token>/` in its own app base (never in the document location, which is the album being
  looked at after the first navigation), talks to `<context>/data` with the token as bearer, and consults
  the device's stored server and token not at all — neither read nor written. The two starts therefore wait
  for different things: an ordinary start waits for the device (its stored settings), a link session waits
  for the server (the `?type=auth` answer confirming the link); a token the server does not know as a link
  falls back to the ordinary start without comment. Inside a link there is no edit mode, no settings screen
  and nothing that grants, moves or unlinks; the upload button follows `writeAllowed`. A 410 shows the
  server's own sentence and nothing else; a 404 inside a link is always "outside the link", with one way
  back to its root. "Share link…" is a dialog beside "Share with…", offered under the same rights rule,
  listing links with inherited ones marked, creating with label, expiry, privacy ceiling, rating floor and
  rights, showing the URL exactly once. Found in the browser check, not in the tests: the router gate had
  waited for the settings in every session, so a real link never left the splash — the tests had handed the
  app already-loaded settings. Nothing is cached on disk in a link session.

- **2026-09-12 (night)** — Share links (#51), server side. A share link is a grant whose subject is a
  token: `?action=share` records the link in `<basepath>/.valbum/shares.json` (hash only, with label,
  expiry, privacy and rating limits) and its grant in one step, so the one rights method answers for links
  too, and the grant API refuses `token:` subjects outright — a link comes and goes only through
  `?action=share` / `?action=unshare`, so the two stores can never disagree. A link caller's `/` is the
  shared folder itself and nothing outside it exists (404), it reads even in a migrated library, writes
  only what `contribute` allows, sees `min(members, maxPrivacy)` and nothing rated below `minRating`
  (the rating joined the privacy filter), and is answered 410 with a spoken reason on every endpoint once
  the link expired or was withdrawn. The web app is served under `<context>/s/<token>/` by the same
  static handler, which never looks at the token. The app half landed the next day (see above).

- **2026-09-12 (later)** — Link entries (#50), server side. A shared album appears in the recipient's own
  tree as a link: a record in the folder's `.links.json` sidecar naming the target in the owner's
  coordinates. The resolver walks a request path segment by segment and follows a link to its target, so
  the URL is the viewer's path while every rights, clearance and privacy question is asked about the
  target — access is checked against the grant on the target, never against the link. Links are
  materialised when a member lists their own root, filed by the root's placement rule, and remembered in
  the space's `.valbum/share-registry.json` (named so because #51 claims `shares.json`); a removed link
  is recorded as declined and does not come back until a management screen (#55) clears it. A real
  folder always wins a name back from a link; the disk is asked first. The owner's library is
  byte-identical before and after anyone links, browses, moves or unlinks. The app half landed the same
  day: a link tile carries a badge and "from <owner>", "Remove from my albums" declines a share after a
  confirmation, and a canonical `~owner/…` URL opened by a signed-in member is rewritten to the member's
  own link when the root listing knows one, so a copied URL lands in the viewer's tree. The album menu
  through a link says "Shared with you" without the owner's name: the owner is named on the tile, since a
  reloaded or bookmarked route has no parent tile to ask.

- **2026-09-12** — Groups and grants (#49), server side. Sharing is one mechanism, the grant
  `{owner, path, subject, rights}` in `.valbum/grants.json`, with named groups in `.valbum/groups.json`;
  `AuthService.rights(caller, path)` is the one method every endpoint asks. Three decisions beyond the
  issue: (1) the admin manages users and grants but holds no rights in anybody else's space — a role
  that could read every album would make the privacy levels of #46 a decoration; (2) whose space a path
  lies in is the deepest space folder containing it, so in a library that was never migrated the
  owner's grant on her base folder never covers the member spaces inside it, while her own direct access
  to them stays as it was until `--migrate-to-user` closes it; (3) every path the server answers is
  spelled in the coordinates of the request — a request through the canonical form `~<owner>/…` is
  answered with `~<owner>/…` — so a recipient's app never navigates into its own space by mistake.
  `download` gates the original bytes; since the app's viewer opens the original, a `view`-only grant
  shows thumbnails only until a preview rendition exists (Phase 4). The app half landed the same day:
  the app offers only what the answered rights allow (no edit mode, upload or folder actions without
  the right, a "Shared by <owner> — you may …" line instead), "Share with…" on albums and folders with
  the users, groups and "everybody" of the server and inline group creation, the server's reason in
  place of a refused original, and the offline cache keyed by the signed-in user. The admin shares
  other users' spaces through the management screens of #55, not from the tile.

- **2026-09-06 (night)** — Phase 3 sharing, first four issues: users and spaces (#45), privacy
  enforced on the server (#46), moving by rename with duplicates set aside in `.valbum/duplicates/`
  rather than removed (#47, overriding the issue's "removes the source" to keep "the server never
  deletes an original"), and album dates with placement rules (#48, server side). Two dates travel on
  the wire — the explicit `date` that is stored and the derived `effectiveDate` that never is — so a
  round trip can never freeze a derived date into a sidecar. Year folders are `YYYY`, month folders
  `YYYY/YYYY-MM`. Listings are ordered newest first from now on. The app half of #48 landed
  2026-09-12: the album properties carry the date (saying when it is derived from the folder name or
  the photos), the folder properties set the rule, "Apply rule" files what is already there, and
  "Create album" follows the `CreateResult` to where the album landed.

- **2026-09-06 (evening)** — Phase 3 is redefined as *users, groups and sharing* (issues #45–#55);
  the former Phase 3 (sync API, previews, metadata) becomes Phase 4 and distribution Phase 5. The
  brainstorm settled three alternatives: one space per user with sharing to named groups beats
  several spaces per user (a member wants one tree they arrange themselves, not spaces to
  remember); shared albums are link entries in the recipient's tree placed by a date-based folder
  rule, not links to the owner's year folders (those would leak private albums or never merge
  with the recipient's own years); photos move between albums by file rename, not by albums that
  reference images elsewhere (which would break "the folder tree is the truth"). Invitation-only,
  no open registration.

- **2026-09-06 (later still)** — A double-height row section reads **row-wise**: its upper row shows
  a prefix of the section's images in stored order, its lower row the remaining suffix, and the
  split point is the one that balances the two row heights best (a tie gives the upper row the
  extra image). Before, every image went to the currently narrower row, so the section zig-zagged
  against the stored order and a drop right of an image landed *below* it (#44). This reverses the
  "the Java-generated goldens are the contract" rule for the 16 fixtures that contain a `DoubleRow`
  and disagreed: they were regenerated from Dart by `test/tool/regenerate_layout_goldens.dart` and
  Dart is their reference from now on; every fixture without a `DoubleRow` is untouched, see
  `valbum_ui/test/fixtures/layout/README.md`. What is *not* fixed by this: the row computation still
  buffers a run of landscape images across a portrait image, so a portrait can change places with
  the landscapes around it — inside a section the order is now exact, between a portrait and its
  neighbours it is not, and the reorder keeps working off the displayed order for that reason.

- **2026-09-06 (later)** — Background camera-roll sync (#32) rests on one seam: `runBackgroundSync`
  is a plain function that rebuilds settings → client → photo library → `CameraRollSync` from
  nothing but the persisted `SettingsStore`, and `CameraRollSync.runOnce` runs exactly one sync
  without arming a change stream, a periodic scan or a retry timer — a background isolate is torn
  down when its run returns, so nothing may outlive it. The platform side is a `BackgroundScheduler`
  interface chosen by the same conditional import that picks the photo library, so the web and the
  desktops answer "not available on this platform" instead of promising a sync nothing keeps. A
  refused background run is not a failed task: the platform re-runs the periodic work anyway, and
  the reason is written into a second store blob the settings section shows.

- **2026-09-06** — Phase 2 complete (issues #27–#31): a device names its server, pairs with it,
  browses from a cached copy when it is away, and its camera roll flows into an inbox album with
  the server de-duplicating by content hash. The Android build was repaired the same day (#33, the
  checked-in Gradle wrapper could not run on JDK 21) and the background execution of the sync
  followed (#32), so nothing of Phase 2 is left open. Phase 3 is next; its issues are filed
  when work on it starts.

- **2026-09-05 (evening)** — Phase 0 and Phase 1 complete (issues #9–#24). The Flutter app does
  everything the GWT client did, verified live on the bundled jar: deep links, keyboard navigation
  and the row layout under a context path. Server follow-ups from the parity work: #25 (root album
  save), #26 (video content type and range requests). Phase 2 is next; its issues are filed when
  work on it starts.

- **2026-09-05** — GWT and HTML front ends are retired; Flutter is the only client. The album
  layout algorithm is preserved in Dart with Java-generated golden fixtures. Java moves off 1.8.
  Cleanup (Phase 0) precedes parity (Phase 1) precedes any new feature.
