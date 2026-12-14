/// The guard of the localization (issue #108).
///
/// Two things this asserts, and both of them are about what is *not* there:
///
///  * every language has exactly the keys the English source has, with the
///    same placeholders in each — a translation that dropped or renamed a
///    placeholder compiles to a different method signature and is a bug the
///    generator only finds where the key is used;
///  * the files already converted carry no user-facing literal any more.
///
/// [convertedFiles] is the list a later slice extends: a file goes in when
/// every word it shows comes from `AppLocalizations`. What a file may still
/// hold in spite of that is named in [allowedLiterals] — and each entry says
/// why, because an allowlist nobody argues with is a list that grows.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/locales.dart';

/// The ARB the app is written in; everything else is generated from it.
const String templateArb = "lib/l10n/app_en.arb";

/// The languages generated beside it.
const List<String> generatedArbs = ["lib/l10n/app_de.arb"];

/// The files whose every user-facing word comes from `AppLocalizations`.
///
/// Since slice 3 of issue #108 this is **every hand-written file under
/// `lib/`** — the generated `resource.dart` and the generated `l10n/` are the
/// only ones left out. The app is converted; what a file may still hold in
/// spite of that is named in [allowedLiterals], and each entry says why.
const List<String> convertedFiles = [
  "lib/about.dart",
  "lib/action_guard.dart",
  "lib/album_date.dart",
  "lib/add_email.dart",
  "lib/album_edit.dart",
  "lib/album_labels.dart",
  "lib/album_layout.dart",
  "lib/album_model.dart",
  "lib/album_stacks.dart",
  "lib/album_view.dart",
  "lib/app.dart",
  "lib/app_errors.dart",
  "lib/attribution.dart",
  "lib/broken.dart",
  "lib/background.dart",
  "lib/background_workmanager.dart",
  "lib/browser_upload.dart",
  "lib/cache_refresh.dart",
  "lib/catch_up.dart",
  "lib/caller.dart",
  "lib/camera_roll.dart",
  "lib/camera_roll_view.dart",
  "lib/client.dart",
  "lib/collections.dart",
  "lib/connectivity.dart",
  "lib/connectivity_plugin.dart",
  "lib/contact_session.dart",
  "lib/crop.dart",
  "lib/crop_editor.dart",
  "lib/deep_link.dart",
  "lib/device_code_payload.dart",
  "lib/device_code_scanner.dart",
  "lib/device_code_scanner_plugin.dart",
  "lib/device_name.dart",
  "lib/device_name_plugin.dart",
  "lib/diagnostics.dart",
  "lib/diagnostics_file.dart",
  "lib/dialog_style.dart",
  "lib/duplicates_view.dart",
  "lib/downloads.dart",
  "lib/drag_scroll.dart",
  "lib/filter_list.dart",
  "lib/first_screen.dart",
  "lib/foreground_timer.dart",
  "lib/form_dialog.dart",
  "lib/group_by.dart",
  "lib/hash_cache.dart",
  "lib/hash_cache_file.dart",
  "lib/group_by_dialog.dart",
  "lib/group_view.dart",
  "lib/identify_view.dart",
  "lib/image_properties.dart",
  "lib/image_transform.dart",
  "lib/image_view.dart",
  "lib/inbox_view.dart",
  "lib/invitation.dart",
  "lib/kept_photos.dart",
  "lib/key_guard.dart",
  "lib/keyboard_scroll.dart",
  "lib/label_dialog.dart",
  "lib/listing_layout.dart",
  "lib/listing_view.dart",
  "lib/load_failure.dart",
  "lib/loadable.dart",
  "lib/locales.dart",
  "lib/main.dart",
  "lib/manage_view.dart",
  "lib/media_picker.dart",
  "lib/menu_rows.dart",
  "lib/move_view.dart",
  "lib/name_date.dart",
  "lib/news.dart",
  "lib/notices.dart",
  "lib/offline.dart",
  "lib/offline_file.dart",
  "lib/not_ready.dart",
  "lib/oriented_thumbnail.dart",
  "lib/page_app_bar.dart",
  "lib/page_insets.dart",
  "lib/passkeys.dart",
  "lib/passkeys_web.dart",
  "lib/people_registry.dart",
  "lib/person_names.dart",
  "lib/phone_contacts.dart",
  "lib/photo_actions.dart",
  "lib/photo_library.dart",
  "lib/photo_library_manager.dart",
  "lib/photo_writer.dart",
  "lib/persons_view.dart",
  "lib/photo_picker_view.dart",
  "lib/platform.dart",
  "lib/platform_io.dart",
  "lib/platform_web.dart",
  "lib/recipient_chooser.dart",
  "lib/recipient_send.dart",
  "lib/return_reveal.dart",
  "lib/rights.dart",
  "lib/routes.dart",
  "lib/search_grouping.dart",
  "lib/search_query.dart",
  "lib/search_view.dart",
  "lib/select_mode.dart",
  "lib/selectable.dart",
  "lib/settings.dart",
  "lib/share_session.dart",
  "lib/share_view.dart",
  "lib/sync_notifier.dart",
  "lib/sync_relay.dart",
  "lib/sync_relay_io.dart",
  "lib/shares_view.dart",
  "lib/shared_overview.dart",
  "lib/similar_view.dart",
  "lib/sign_in_form.dart",
  "lib/sign_in_options.dart",
  "lib/sign_in_page.dart",
  "lib/space_settings_view.dart",
  "lib/status.dart",
  "lib/thumbnails.dart",
  "lib/tile_keys.dart",
  "lib/trash_view.dart",
  "lib/upload_progress.dart",
  "lib/upload_target.dart",
  "lib/upload_target_view.dart",
  "lib/urls.dart",
  "lib/video_view.dart",
  "lib/viewer_picture.dart",
  "lib/wakelock.dart",
  "lib/wakelock_plugin.dart",
];

/// The files under `lib/` this test does not hold to the rule, and why.
///
/// Both of them are generated, and both are regenerated on every build: the
/// model from `model.proto`, the localizations from the ARB files.
const List<String> generatedFiles = [
  "lib/resource.dart",
];

/// The literals a converted file may still hold, and why.
const Map<String, String> allowedLiterals = {
  // The server's own sentence, matched against what arrives so that the app
  // can show the name field; never shown instead of it, see issue #89.
  "This code signs in a user who has no name yet. Choose the name you want "
      "to be known by in this space.": "protocol constant, matched not shown",
  // `toString()` of a value class: a debugger reads these, never a user.
  r"CallerPermission(${}, ${}, ${})": "toString()",
  r"CallerInfo(${}, ${}, ${})": "toString()",
  r"SessionUrl(${} ${} at ${})": "toString()",
  r"OverviewUrl(at ${})": "toString()",
  r"UploadProgress(${}, ${}/${}, sent: ${}, ${})": "toString()",
  r"RenditionState(${}, ${}, ${})": "toString()",
  r"SignedMediaUrl(${}, ${})": "toString()",
  "no video file": "ArgumentError of a programming mistake, never shown",
  r"DeviceCodePayload(${}, ${})": "toString()",
  r"PhotoAlbum(${}, ${}, ${})": "toString()",
  r"PlaneTransform(${}, mirrored: ${})": "toString()",
  // A browser and its system name a device by their own names, which no
  // language translates; the system as a user agent spells it, matched not
  // shown (issue #346).
  "Samsung Internet": "a browser's name",
  "Mac OS X": "user agent token, matched not shown",
  "Chrome OS": "user agent platform, matched not shown",
  // The diagnostics log of issues #58 and #184, pasted into a bug report in
  // English: the failure entries, one fact per line, and the words they are
  // made of. A developer reads them beside the source code; what the person
  // is told is a sentence of its own, localized, see `video_view.dart`.
  // The headings of that log itself, see `diagnostics.dart`: the whole file
  // is a bug report, and a bug report is read by a developer.
  "VAlbum diagnostics": "diagnostics log",
  r"App: ${}": "diagnostics log",
  r"Platform: ${}": "diagnostics log",
  r"Server: ${}": "diagnostics log",
  r"Copied: ${}": "diagnostics log",
  r"Server answered: nothing — ${}": "diagnostics log",
  r"Server said: ${}": "diagnostics log",
  "No problems recorded.": "diagnostics log",
  r"Could not ${}: the server answered ${}": "diagnostics log",
  r"Could not ${}: no answer from the server": "diagnostics log",
  r"Problems: ${} (the last ${} are kept)": "diagnostics log",
  r"Request: ${} ${}${}": "diagnostics log",
  r"Content-Type ${}": "diagnostics log",
  r"Content-Length ${}": "diagnostics log",
  r"of ${}": "diagnostics log",
  r"Server answered: ${}": "diagnostics log",
  r"${} bytes": "diagnostics log",
  r"${} bytes (${} ${})": "diagnostics log",
  r"code ${}": "diagnostics log",
  r"message ${}": "diagnostics log",
  r"details ${}": "diagnostics log",
  r"Platform error: ${}": "diagnostics log",
  r"send ${} ${}": "diagnostics log",
  "sign this device in": "diagnostics log",
  "ask which photos the server already has": "diagnostics log",
  "download the selection as an archive": "diagnostics log",
  "create a share link": "diagnostics log",
  "save a decision about a face": "diagnostics log",
  r"carry out '${}'": "diagnostics log",
  r" of '${}'": "diagnostics log",
  "load the album listing": "diagnostics log",
  r"load the thumbnail${}": "diagnostics log",
  r"load the playable version${}": "diagnostics log",
  r"load the teaser${}": "diagnostics log",
  r"load a face${}": "diagnostics log",
  "ask the server who this device is": "diagnostics log",
  r"load '${}'": "diagnostics log",
  r"upload to or save the folder${}": "diagnostics log",
  r"send a request to the folder${}": "diagnostics log",
  r"load the folder${}": "diagnostics log",
  r"load the original${}": "diagnostics log",
  "the top level": "diagnostics log",
  r"extension ${}": "diagnostics log",
  r"kind ${}": "diagnostics log",
  "size unknown": "diagnostics log",
  r"Original: ${} (${})": "diagnostics log",
  r"Picture could not be shown: ${} in ${}": "diagnostics log",
  "Tried: the original, because this caller may download it": "diagnostics log",
  "Tried: the preview (?type=tn), because this caller may not download the original":
      "diagnostics log",
  "Tried: the display rendition (?type=display), because the original is a HEIC/HEIF, AVIF, JPEG XL or raw picture the platform cannot be expected to decode":
      "diagnostics log",
  "Tried: the display rendition (?type=display), because the platform could not decode the original":
      "diagnostics log",
  r"URL: ${}": "diagnostics log",
  r"Lookup ${} ${}: ${}": "diagnostics log",
  r"Lookup ${} ${} failed: ${}": "diagnostics log",
  r"web, ${}": "diagnostics log",
  r"Lookup ${}: name resolution cannot be asked in a browser; the page sees only whether the request went through.":
      "diagnostics log",
  r"Connection test failed: ${}": "diagnostics log",
  r"Data URL: ${}": "diagnostics log",
  r"Root listing: ${}": "diagnostics log",
  r"Sign-in: ${}": "diagnostics log",
  r"No host in '${}' (${})": "diagnostics log",
  r"No host in '${}'": "diagnostics log",
  r"the server was still making the playable version after ${} asks":
      "diagnostics log",
  "the server could not be reached": "diagnostics log",
  "the server refused the file": "diagnostics log",
  "the server delivered the file and the platform refused it":
      "diagnostics log",
  "the browser fetched the video without the sign-in and was refused":
      "diagnostics log",
  "Media address: refused, the player was handed nothing": "diagnostics log",
  r"Media address: signed for the browser's player${}${}": "diagnostics log",
  "the server delivers the file and the player could not fetch it":
      "diagnostics log",
  r"the player neither started nor failed within ${} s": "diagnostics log",
  "the player failed and the server could not be asked": "diagnostics log",
  "no playable version is asked for here": "diagnostics log",
  "the server has a playable version ready": "diagnostics log",
  "the playable version was refused (see below)": "diagnostics log",
  "the server makes a playable version of this video": "diagnostics log",
  "the person chose to play the original": "diagnostics log",
  r"Video: the playable version was refused, the original plays instead: ${} in ${}":
      "diagnostics log",
  "Tried first: the playable version (?type=video), because the server makes one for every video":
      "diagnostics log",
  "Then: the original, which plays": "diagnostics log",
  "an album": "diagnostics log",
  r"Player: ${}, ${}, duration ${}, buffered up to ${}${}": "diagnostics log",
  r"Video could not be played: ${} in ${}": "diagnostics log",
  r"Tried: the playable version (?type=video), because ${}": "diagnostics log",
  r"Tried: the original, because ${}": "diagnostics log",
  "Server answered: not asked (no probe)": "diagnostics log",
  r"Playable version before: ${}": "diagnostics log",
  r"Asked: ${} times, waiting the server's Retry-After (${} s) in between":
      "diagnostics log",
  "Platform error: none reported": "diagnostics log",
  r"Waited: ${} s for the player to start": "diagnostics log",
  r"Diagnosis: ${}": "diagnostics log",
  // The merge of issue #184: how a repeated failure is counted, and the
  // cause two failures are compared by (a key, never shown at all).
  r"Repeated: ${} times, ${}–${}": "diagnostics log",
  r"Affected: ${}${}": "diagnostics log",
  r"request ${}": "diagnostics cause key, never shown",
  r"${} action=${}": "diagnostics cause key, never shown",
  r"${} type=${}": "diagnostics cause key, never shown",
  r"ClientException: ${}": "diagnostics cause key, never shown",
  r"picture ${}": "diagnostics cause key, never shown",
  "video fallback": "diagnostics cause key, never shown",
  r"video ${} ${}": "diagnostics cause key, never shown",
  // The `kDebugMode` prints of the app: a developer's console, never a screen.
  r"fetching ${}": "debug log",
  r"fetching preview ${}": "debug log",
  r"offline, copy from ${} of ${}": "debug log",
  r"upload check !! ${}": "debug log",
  r"upload check refused !! ${}": "debug log",
  r"rendering listing ${} / ${}": "debug log",
  "context gone": "debug log",
  r"files picked ${}": "debug log",
  "upload started": "debug log",
  "upload aborted": "debug log",
  r"upload complete: ${}": "debug log",
  "album view gone, no reload after upload": "debug log",
  r"no messenger for ${}": "debug log",
  r"background sync task !! ${}": "debug log",
  r"background sync task: no next trigger !! ${}": "debug log",
  r"wakelock !! ${}": "debug log",
  r"Cannot open the offline cache: ${}": "debug log",
  r"The offline cache index is damaged, rebuilding it: ${}": "debug log",
  r"Cannot read the offline cache directory: ${}": "debug log",
  r"Cannot read a cached entry: ${}": "debug log",
  r"Cannot write a cached entry: ${}": "debug log",
  r"Cannot drop a cached entry: ${}": "debug log",
  r"Cannot clear the offline cache: ${}": "debug log",
  r"Cannot write the offline cache index: ${}": "debug log",
  r"Unknown cache index version: ${}": "debug log, and thrown inside the "
      "cache where the rebuild catches it",
  r"Thumbnail: ${}": "an ErrorDescription of the image stream, read in a "
      "flutter error report",
  r"Face: ${}": "an ErrorDescription of the image stream, read in a "
      "flutter error report",
  r"Picture: ${}": "an ErrorDescription of the image stream, read in a "
      "flutter error report",
  // Assertion messages, read by a developer.
  "No ServerSettingsScope found in the widget tree.":
      "assertion, never shown to a user",
  "no OfflineScope in the widget tree": "assertion, never shown to a user",
  "no VAlbumNavigator in the widget tree": "assertion, never shown to a user",
  "the way up is the leading control, never an action (issue #308)":
      "assertion, never shown to a user",
  "No VAlbumScope found in the widget tree.":
      "assertion, never shown to a user",
  // The entries every failure of a camera-roll run writes, in any engine
  // (2.15.0), see `logSyncFailure` and `diagnostics_file.dart`.
  r"background task ${}": "diagnostics log",
  "background trigger": "diagnostics log",
  "camera-roll settings": "diagnostics log",
  r"camera-roll sync ${}": "diagnostics log",
  r"Camera-roll sync did not finish: ${}": "diagnostics log",
  r"Could not ${} the background sync: ${}": "diagnostics log",
  "Could not follow the camera-roll runs elsewhere in the app":
      "diagnostics log",
  "Could not read the camera-roll settings afresh": "diagnostics log",
  "Could not read the camera-roll settings: the sync is switched off until it is switched on again":
      "diagnostics log",
  "background network": "diagnostics log",
  "background retry": "diagnostics log",
  "background upload": "diagnostics log",
  r"${}: the device is connected (${}), and the name of the server could not be looked up":
      "diagnostics log",
  "Could not hand the background run to the upload work: it uploads itself":
      "diagnostics log",
  r"Host: ${}": "diagnostics log",
  "Could not make sure a new photo starts a background run":
      "diagnostics log",
  "Could not register the next background trigger: a new photo starts no camera-roll run until the app or another background run registers it":
      "diagnostics log",
  "Could not register the retry of a background run: the photos wait for the next run":
      "diagnostics log",
  "Could not report the camera-roll run to the app": "diagnostics log",
  "Could not stop the camera-roll run elsewhere": "diagnostics log",
  "Could not wait for the other camera-roll runs of the app: this one runs regardless":
      "diagnostics log",
  "no reason given": "diagnostics log",
  "not retried until a server is set up in the app": "diagnostics log",
  "retried by the next background run": "diagnostics log",
  r"Run: ${}": "diagnostics log",
  r"Server answered: ${}${}": "diagnostics log",
  r"Stack: ${}": "diagnostics log",
  r"Stack: … ${} more": "diagnostics log",
  r"The background task '${}' failed: ${}": "diagnostics log",
  r"${} min": "diagnostics log",
  "ask which network the device is on": "diagnostics log",
  r"camera-roll ${}": "diagnostics log",
  r"camera-roll handover ${}": "diagnostics log",
  "Camera-roll sync did not finish: the run handed to WorkManager ended without a report":
      "diagnostics log",
  r"connectivity ${}": "diagnostics log",
  r"Could not ${}${}": "diagnostics log",
  r"Could not ${}: the network is taken as unknown": "diagnostics log",
  "Could not ask the server which photos it holds: the photos are offered by their uploads instead":
      "diagnostics log",
  "Could not ask WorkManager about the camera-roll run": "diagnostics log",
  "Could not hand the camera-roll run to WorkManager: it runs in the app":
      "diagnostics log",
  "follow the network of the device": "diagnostics log",
  "list the albums of the device": "diagnostics log",
  "no report": "diagnostics log",
  "not retried: a retry changes nothing": "diagnostics log",
  "not retried until the app is opened and access is granted":
      "diagnostics log",
  "Outcome: the platform stopped the work, cut it off, or it crashed; what it wrote itself is above":
      "diagnostics log",
  "retried by the next run": "diagnostics log",
  r"retried in ${}": "diagnostics log",
  r"Run: ${}, handed to ${}": "diagnostics log",
  "ask for the permission to show notifications": "diagnostics log",
  "ask whether notifications are shown": "diagnostics log",
  "ask whether notifications may be asked for": "diagnostics log",
  r"Cannot ${} the hash cache: ${}": "diagnostics log",
  r"Could not ${}: the camera-roll sync goes on without it": "diagnostics log",
  r"Could not ${} the hash cache: the camera-roll sync hashes the photos again":
      "diagnostics log",
  "Could not keep the diagnostics log on the device: it is kept in memory from now on":
      "diagnostics log",
  "Engine: the entries of other engines (a background run) are not shown here until the app is started again":
      "diagnostics log",
  r"hash cache ${}": "diagnostics log",
  r"notification ${}": "diagnostics log",
  "remove the upload notification": "diagnostics log",
  "show the upload notification": "diagnostics log",
  // Thrown, never shown: see `allowedThrownLiterals`.
  "not a JSON object": "thrown, see allowedThrownLiterals",
  "Not an absolute server URL (expected e.g. 'http://host:8080/valbum/').":
      "thrown, see allowedThrownLiterals",
  r"The thumbnail at ${} is empty.": "thrown, see allowedThrownLiterals",
  r"The picture at ${} is empty.": "thrown, see allowedThrownLiterals",
  r"The face crop at ${} is empty.": "thrown, see allowedThrownLiterals",
  "XMLHttpRequest error.": "thrown, see allowedThrownLiterals",
  // What the connection test appends to its own, already localized, message.
  r"${} (${})": "punctuation around a localized message",
  // The countdown of a device code: digits and a colon.
  r"${}:${}": "a duration, not a sentence",
  // A byte count and its unit, see `formatBytes`.
  r"${} B": "a byte count, not a sentence",
  // The wire form of a bearer token.
  r"Bearer ${}": "an HTTP header, not a sentence",
  // A format pattern, not a text: `yyyy-MM-dd HH:mm:ss` is what the recording
  // time is typed and read in, and it is the same in every language.
  "yyyy-MM-dd HH:mm:ss": "a date format pattern, not a text",
  // The regular expression of `nameDate`, pinned by the shared fixture
  // `image-server/src/test/fixtures/name-dates.json` (issue #102).
  r"(?<!\d)(?<y1>\d{4})(?<m1>\d{2})(?<d1>\d{2})[_\- ]?": "a regular expression",
  r"|(?<!\d)(?<y2>\d{4})-(?<m2>\d{2})-(?<d2>\d{2})(?: at |[_ T])":
      "a regular expression",
  // Two adjacent literals of `isLegalFolderName`, which the scanner joins:
  // `"/"`, `r"\"` and `"\u0000"` are the path separators a folder name may
  // not carry.
  "\\\") &&\n      !name.contains(": "path separators, not a sentence",
  // The diagnostics log of the video renditions, issues #73/#74: English in
  // a bug report, like every other line of `diagnostics.dart`.
  r"video rendition ${} !! ${}": "diagnostics log",
  r"video rendition ${} unavailable${}": "diagnostics log",
  r"video ${} !! ${}": "diagnostics log",
  // The words a player's own failure is classified by, see `videoErrorHint`:
  // they are matched against the platform's English message, which no
  // translation of this app ever changes, and none of them is ever shown.
  "Failed to load network image":
      "the web engine's transport failure, matched in isUndecodable, never shown",
  "renderer error": "keyword of the video failure classification",
  "no suitable": "keyword of the video failure classification",
  "source error": "keyword of the video failure classification",
  "unable to connect": "keyword of the video failure classification",
  "failed to connect": "keyword of the video failure classification",
  "connect timed out": "keyword of the video failure classification",
  "response code": "keyword of the video failure classification",
  "unknown host": "keyword of the video failure classification",
  "not permitted": "keyword of the video failure classification",
  // The timing record of a camera-roll sync run, issue #299: English in a
  // bug report, like every other line of `diagnostics.dart`.
  r"${} s": "diagnostics log",
  r"Camera-roll sync looked at ${} photos in ${}": "diagnostics log",
  r"Hashes: ${} remembered, ${} computed (${} bytes read)": "diagnostics log",
  r"Checks: ${} (${} hashes)": "diagnostics log",
  r"Uploads: ${} batches, ${} photos (${} bytes)": "diagnostics log",
  r"Time: scan ${}, hash ${}, check ${}, upload ${}": "diagnostics log",
  r"Outcome: ${}": "diagnostics log",
  // An uncaught error of the app, issue #337, see `app_errors.dart`.
  "The app ran into an error": "diagnostics log",
  "outside the widget tree (a timer, a future, a callback)": "diagnostics log",
  r"(could not be read: ${})": "diagnostics log",
  "(could not be read)": "diagnostics log",
  r"Exception: ${}": "diagnostics log",
  "Message: (none)": "diagnostics log",
  r"Message: ${}": "diagnostics log",
  r"Library: ${}": "diagnostics log",
  r"Context: ${}": "diagnostics log",
  r"Widget: ${}": "diagnostics log",
  r"Route: ${}": "diagnostics log",
  "Stack: (none)": "diagnostics log",
  r"app error | ${} | ${} | ${}": "merge key of the diagnostics log",
  r"Could not record an app error: ${}": "debug output",
  // The English of `errorHere` for an error box above the localizations: the
  // part that failed may be the one that provides them.
  "Something went wrong here.": "fallback where no AppLocalizations exist",
  // The hash cache's own debug output and file header, issue #299: printed
  // in a debug build only, or written into a file nobody reads but the app.
  "valbum-hashes 1": "file format header",
  r"Cannot read the hash cache: ${}": "debug output",
  r"Cannot write the hash cache: ${}": "debug output",
  // The thrown message of `album_layout.dart`, see `allowedThrownLiterals`.
  r"Invalid JPEG orientation code: ${}": "thrown, see allowedThrownLiterals",
};

/// The message of an exception a converted file throws, and why it may be
/// English.
///
/// A thrown sentence is the one user-facing literal a `Text(…)` scan never
/// sees: it travels as `error.message` and lands in a refusal on the screen
/// unless somebody stops it. So every one of them is named here, and the rule
/// is that it is named **because nothing shows it** — the catch turns it into
/// a localized sentence of the app's own. A message that is shown belongs in
/// the ARB, not in this map.
const Map<String, String> allowedThrownLiterals = {
  "not a JSON object":
      "FormatException of `CameraRollConfig.parse`, caught there and written "
          "into the diagnostics log only, which is English by design",
  "XMLHttpRequest error.":
      "the `ClientException` of `browser_upload.dart`, in the very words "
          "`BrowserClient` throws for the same failure (issue #170); a "
          "transport failure is told as `uploadConnectionLost`, never quoted",
  "Not an absolute server URL (expected e.g. 'http://host:8080/valbum/').":
      "FormatException of dataUrlOf/serverLocationOf; serverUrlError answers "
          "`serverUrlInvalid` instead of showing it, and the other callers "
          "match on the exception rather than reading it",
  r"Unknown cache index version: ${}":
      "thrown inside `offline_file.dart` and caught two lines further on, "
          "where the index is rebuilt; it never leaves the cache",
  r"The thumbnail at ${} is empty.":
      "thrown into the image stream, where a failed decode is shown as the "
          "viewer's own `testL10n.pictureFailedMessage` (issue #95)",
  r"The picture at ${} is empty.":
      "thrown into the image stream of the viewer, which says its own "
          "`testL10n.pictureFailedMessage` (issues #95, #343)",
  r"The face crop at ${} is empty.":
      "thrown into the image stream of a face tile, which falls back to the "
          "picture and the box instead of showing it (issue #126)",
  r"Invalid JPEG orientation code: ${}":
      "a programming error of the layout: the codes come from the model, and "
          "an unknown one is a bug, not something a reader is told",
  r"${}":
      "not a sentence at all: the exception is built from what the transport "
          "or the server said, and that text is not a literal of this app",
};

/// The exception constructors whose first argument is a message.
const List<String> messageCarryingErrors = [
  "FormatException",
  "Exception",
  "ArgumentError",
  "StateError",
  "UnsupportedError",
  "UnimplementedError",
];

/// The keys of an ARB file, in order.
List<String> keysOf(Map<String, dynamic> arb) => [
      for (var key in arb.keys)
        if (!key.startsWith("@")) key
    ];

/// The placeholders an ICU message names.
///
/// A placeholder is `{name}` or the argument of a plural, `{name, plural,
/// …}` — the name is followed by a `}` or a `,` and by nothing else. The
/// branches of a plural open a brace of their own (`=1{1 photo}`,
/// `other{{count} photos}`), and the first word of such a branch is text,
/// not a placeholder: reading it as one would make two languages that say
/// the same thing differently look like a renamed placeholder.
Set<String> placeholdersOf(String message) => {
      for (var match in RegExp(r"\{(\w+)\s*[},]").allMatches(message))
        match.group(1)!,
    };

/// [source] without its comments.
String withoutComments(String source) {
  var out = StringBuffer();
  var inBlock = false;
  for (var line in source.split("\n")) {
    var trimmed = line.trimLeft();
    if (inBlock) {
      if (trimmed.contains("*/")) {
        inBlock = false;
      }
      continue;
    }
    if (trimmed.startsWith("/*")) {
      inBlock = !trimmed.contains("*/");
      continue;
    }
    if (trimmed.startsWith("///") || trimmed.startsWith("//")) {
      continue;
    }
    out.writeln(line);
  }
  return out.toString();
}

/// Every string literal of [source], with adjacent ones joined.
///
/// Dart writes a long sentence as several literals in a row, so they are
/// joined again here — an allowlist that had to name half a sentence would be
/// unreadable. An interpolation (`${…}`) is skipped over rather than cut
/// through, so a literal carrying one comes out in one piece.
List<String> stringLiterals(String source) {
  var text = withoutComments(source);
  var literals = <String>[];
  var pending = StringBuffer();
  var pendingOpen = false;
  var i = 0;

  void flush() {
    if (pendingOpen) {
      literals.add(pending.toString());
      pending.clear();
      pendingOpen = false;
    }
  }

  while (i < text.length) {
    var char = text[i];
    if (char == '"' || char == "'") {
      var quote = char;
      var triple = text.startsWith(quote * 3, i);
      i += triple ? 3 : 1;
      var value = StringBuffer();
      while (i < text.length) {
        if (triple && text.startsWith(quote * 3, i)) {
          i += 3;
          break;
        }
        if (!triple && text[i] == quote) {
          i++;
          break;
        }
        if (text[i] == "\\") {
          value.write(text[i]);
          if (i + 1 < text.length) {
            value.write(text[i + 1]);
          }
          i += 2;
          continue;
        }
        if (text[i] == r"$" &&
            i + 1 < text.length &&
            RegExp("[A-Za-z_]").hasMatch(text[i + 1])) {
          // A bare `$name` interpolation, spelled like a braced one.
          i++;
          while (i < text.length && RegExp("[A-Za-z0-9_]").hasMatch(text[i])) {
            i++;
          }
          value.write(r"${}");
          continue;
        }
        if (text.startsWith(r"${", i)) {
          var depth = 0;
          while (i < text.length) {
            if (text[i] == "{") {
              depth++;
            } else if (text[i] == "}") {
              depth--;
              if (depth == 0) {
                i++;
                break;
              }
            }
            i++;
          }
          value.write(r"${}");
          continue;
        }
        value.write(text[i]);
        i++;
      }
      pending.write(value);
      pendingOpen = true;
      // Another literal right behind this one belongs to the same sentence.
      var ahead = i;
      while (
          ahead < text.length && (text[ahead] == " " || text[ahead] == "\n")) {
        ahead++;
      }
      if (ahead >= text.length || (text[ahead] != '"' && text[ahead] != "'")) {
        flush();
      } else {
        i = ahead;
      }
      continue;
    }
    i++;
  }
  flush();
  return literals;
}

/// The literals of [source] that read like a sentence somebody is shown.
///
/// A sentence is at least two words and holds a letter; a key, a role name, a
/// URL and a format pattern are one word and are not what this hunts for.
List<String> sentenceLiterals(String source) => [
      for (var literal in stringLiterals(source))
        if (literal.contains(RegExp("[A-Za-z]")) &&
            literal.trim().contains(" "))
          literal,
    ];

/// The literals [source] hands to an exception constructor.
List<String> thrownLiterals(String source) {
  var text = withoutComments(source);
  var found = <String>[];
  for (var name in messageCarryingErrors) {
    var pattern = RegExp(
      "$name\\s*\\(\\s*((?:\"(?:[^\"\\\\]|\\\\.)*\"\\s*)+)",
    );
    for (var match in pattern.allMatches(text)) {
      var literals = stringLiterals(match.group(1)!);
      if (literals.isNotEmpty) {
        found.add(literals.join());
      }
    }
  }
  return found;
}

void main() {
  group("the ARB files", () {
    late Map<String, dynamic> template;

    setUp(() {
      template = jsonDecode(File(templateArb).readAsStringSync())
          as Map<String, dynamic>;
    });

    test("have the keys of the English source, and only those", () {
      for (var path in generatedArbs) {
        var other =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        expect(
          keysOf(other).toSet(),
          keysOf(template).toSet(),
          reason: "$path does not carry the keys of $templateArb; "
              "run `gradle translateArb` after changing the source",
        );
      }
    });

    test("name the same placeholders in every language", () {
      for (var path in generatedArbs) {
        var other =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        for (var key in keysOf(template)) {
          expect(
            placeholdersOf(other[key] as String),
            placeholdersOf(template[key] as String),
            reason: "$path, '$key': the translation renamed or dropped a "
                "placeholder, which the generator turns into a different "
                "method signature",
          );
        }
      }
    });
  });

  group("the language shown", () {
    test("falls back to English, not to the first of the alphabet", () {
      // What `gen-l10n` writes today, and what it would write with a third
      // language: the alphabet puts German first either way.
      const two = [Locale("de"), Locale("en")];
      const three = [Locale("de"), Locale("en"), Locale("fr")];
      for (var supported in [two, three]) {
        expect(
          resolveAppLocale(const [Locale("nl")], supported),
          const Locale("en"),
          reason: "an unsupported language must read the source language",
        );
        expect(resolveAppLocale(null, supported), const Locale("en"));
        expect(resolveAppLocale(const [], supported), const Locale("en"));
      }
    });

    test("is the one asked for where the app carries it", () {
      const supported = [Locale("de"), Locale("en")];
      expect(resolveAppLocale(const [Locale("de")], supported),
          const Locale("de"));
      // A region the app has no strings of its own for still reads its
      // language.
      expect(resolveAppLocale(const [Locale("de", "AT")], supported),
          const Locale("de"));
      // The device's own order of preference decides.
      expect(
        resolveAppLocale(const [Locale("nl"), Locale("de")], supported),
        const Locale("de"),
      );
    });

    test("never answers a locale the app has no strings for", () {
      const supported = [Locale("de")];
      expect(resolveAppLocale(const [Locale("fr")], supported),
          const Locale("de"));
    });
  });

  group("the converted files", () {
    test("hold no user-facing literal any more", () {
      var offenders = <String>[];
      for (var path in convertedFiles) {
        var source = File(path).readAsStringSync();
        for (var literal in sentenceLiterals(source)) {
          if (allowedLiterals.containsKey(literal)) {
            continue;
          }
          offenders.add("$path: \"$literal\"");
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: "these read like sentences a user sees; put them into "
            "$templateArb and read them through AppLocalizations, or say in "
            "`allowedLiterals` why they are not shown",
      );
    });

    test("throw no sentence that could reach a reader unlocalized", () {
      var offenders = <String>[];
      for (var path in convertedFiles) {
        for (var literal in thrownLiterals(File(path).readAsStringSync())) {
          if (allowedThrownLiterals.containsKey(literal)) {
            continue;
          }
          offenders.add("$path: \"$literal\"");
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: "a thrown message reaches the screen as `error.message` "
            "wherever somebody shows it, and it is English whatever the app "
            "speaks; answer a localized sentence at the catch and name the "
            "thrown one in `allowedThrownLiterals` with that reason",
      );
    });

    test("are all there", () {
      for (var path in convertedFiles) {
        expect(File(path).existsSync(), isTrue, reason: "$path is gone");
      }
    });

    test("are every hand-written file under lib/", () {
      var found = [
        for (var entry in Directory("lib").listSync())
          if (entry is File && entry.path.endsWith(".dart")) entry.path,
      ]..sort();
      expect(
        found.toSet(),
        {...convertedFiles, ...generatedFiles},
        reason: "every file under lib/ is either converted (and named in "
            "`convertedFiles`) or generated (and named in `generatedFiles`); "
            "a file added since is neither",
      );
    });
  });
}
