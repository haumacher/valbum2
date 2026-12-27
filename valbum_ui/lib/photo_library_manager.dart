/// The [PhotoLibrary] of Android and iOS, backed by `photo_manager`.
///
/// Reached only through the conditional import in `platform.dart`, and only
/// after the platform was checked: `photo_manager` is a plugin with no
/// implementation on the desktops or in a browser, so nothing but a phone ever
/// constructs this.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:media_location/media_location.dart';
import 'package:photo_manager/photo_manager.dart';

import 'photo_library.dart';
import 'notices.dart';

/// The media permission asked for together with `ACCESS_MEDIA_LOCATION`.
///
/// Since Android 10 the media provider redacts the position out of every
/// photograph an app reads — the GPS tags come back zero-filled, the
/// hemisphere letters blank — unless the app holds that permission and asks
/// for the original; `photo_manager` does the asking, but only when the
/// permission is declared in the manifest **and** requested here (issue
/// #166). Every photograph the sync uploaded before carried the redacted
/// zeros as a faithful part of its bytes.
const PermissionRequestOption withMediaLocation = PermissionRequestOption(
  androidPermission: AndroidPermission(
    type: RequestType.common,
    mediaLocation: true,
  ),
);

/// The number of items one scan looks at.
///
/// A first run on a full phone must not build ten thousand upload descriptors
/// before it transfers the first photo. The watermark advances with every
/// batch, so the next run continues where this one stopped — and the engine
/// asks for that next run itself as long as a run still transferred something.
const int photoScanLimit = 500;

/// The page size the platform is asked with.
const int _pageSize = 100;

/// The device's photo library on Android and iOS.
class PhotoManagerLibrary extends PhotoLibrary {
  @override
  AppNotice? accessProblem;

  @override
  Object? accessError;

  /// The album paths the last [albums] answered, by their id.
  final Map<String, AssetPathEntity> _paths = {};

  final StreamController<void> _changes = StreamController<void>.broadcast();
  bool _watching = false;

  /// Whether this library may ask the user for a permission (issue #169).
  ///
  /// `true` for the app on the screen, which asks through
  /// `requestPermissionExtend` — the photos *and* `ACCESS_MEDIA_LOCATION`
  /// (issue #166). `false` for a background run: on Android 14 and later that
  /// request needs an Activity whenever a permission is not held yet, and the
  /// engine WorkManager starts has none, so asking there threw instead of
  /// answering. A background library therefore only *reads* what was granted
  /// ([photoAccess] and [locationGranted], neither of which needs an
  /// Activity) and declines where that is not enough.
  ///
  /// A property of the library rather than a parameter of [requestAccess],
  /// because it is a property of the process the library lives in: the sync
  /// engine asks for access the same way wherever it runs, and the one place
  /// that knows it builds a background run ([runBackgroundSync]) says so once,
  /// where it builds the library.
  final bool interactive;

  /// Whether the app may read where the photos were taken.
  ///
  /// `photo_manager` cannot say: its `getPermissionState` ignores
  /// `mediaLocation` on Android, and reading an original without the
  /// permission silently answers the redacted copy. So the question goes to
  /// the app's own plugin (`packages/media_location`), which is registered
  /// in every engine, the background one included. A test replaces it.
  final Future<bool> Function() locationGranted;

  /// Which photos and videos the app may read, asked without asking anybody
  /// — the check of a background library, see [interactive].
  ///
  /// Not `photo_manager`: on Android its `getPermissionState` reads through
  /// the `Application` of the Activity it was bound to, which the engine
  /// WorkManager starts never binds, and it answers with a
  /// `NullPointerException` there — "Attempt to invoke virtual method
  /// 'java.lang.Class java.lang.Object.getClass()' on a null object
  /// reference" in a release build, whose R8 turns Kotlin's `!!` into a
  /// `getClass()` (photo_manager 3.12.0, `PermissionsUtils.getAuthValue`).
  /// Since every run of the app is handed to such an engine (issue #300),
  /// every run failed with it. The question goes to the app's own plugin
  /// instead (`packages/media_location`), which asks
  /// `Context.checkSelfPermission` of the application context. A test
  /// replaces it.
  final Future<MediaAccess> Function() photoAccess;

  /// When the media with the given ids were added to the device, by id; an id
  /// that is gone meanwhile is missing from the answer. `null` where the
  /// platform finds photos by the date they were taken.
  ///
  /// `photo_manager` filters and orders by MediaStore's `DATE_ADDED` on
  /// Android, but the date it reports of an asset is `DATE_TAKEN`; so the one
  /// the sync's position needs is asked of the app's own plugin
  /// (`packages/media_location`), see issue #350. A test replaces it.
  final Future<Map<String, DateTime>> Function(List<String> ids)? addedDates;

  PhotoManagerLibrary({
    this.interactive = true,
    Future<bool> Function()? locationGranted,
    Future<MediaAccess> Function()? photoAccess,
    Future<Map<String, DateTime>> Function(List<String> ids)? addedDates,
  })  : addedDates =
            addedDates ?? (Platform.isAndroid ? readMediaAddedDates : null),
        locationGranted = locationGranted ?? _deviceLocationGranted,
        photoAccess = photoAccess ?? _devicePhotoAccess;

  /// The device's answer: asked on Android, where the position is redacted
  /// without the permission; `true` everywhere else, where there is nothing
  /// to ask.
  static Future<bool> _deviceLocationGranted() =>
      Platform.isAndroid ? isMediaLocationGranted() : Future.value(true);

  /// The device's answer: the app's own plugin on Android, see
  /// [photoAccess]; `photo_manager` on iOS, whose answer needs no Activity.
  static Future<MediaAccess> _devicePhotoAccess() async {
    if (Platform.isAndroid) {
      return readMediaAccess();
    }
    var state = await PhotoManager.getPermissionState(
      requestOption: withMediaLocation,
    );
    return state.isAuth
        ? MediaAccess.full
        : state == PermissionState.limited
            ? MediaAccess.limited
            : MediaAccess.none;
  }

  /// Answers that the library cannot be opened, for [error].
  bool _openFailed(Object error) {
    accessProblem = PhotoLibraryOpenFailed(platformErrorText(error));
    accessError = error;
    return false;
  }

  /// Answers [problem], a refusal that is no platform failure.
  bool _refused(AppNotice problem) {
    accessProblem = problem;
    accessError = null;
    return false;
  }

  @override
  int get scanLimit => photoScanLimit;

  @override
  Future<bool> requestAccess() async {
    if (!interactive) {
      return _checkAccess();
    }
    PermissionState state;
    try {
      state = await PhotoManager.requestPermissionExtend(
        requestOption: withMediaLocation,
      );
    } catch (error) {
      return _openFailed(error);
    }
    if (state.isAuth || state == PermissionState.limited) {
      // "Limited" is a legitimate answer: the user picked the photos this app
      // may see, and those are the ones that get uploaded.
      accessProblem = null;
      accessError = null;
      return true;
    }
    return _refused(const PhotoAccessDenied());
  }

  /// [requestAccess] without asking anybody, see [interactive].
  ///
  /// Access to the photos alone is not enough in the background: without the
  /// location permission every original would be read as its redacted copy
  /// and uploaded for good, which is what issue #166 ended. The run declines
  /// with [MediaLocationNotGranted] instead, until the app is opened and
  /// asks. A question the platform cannot answer declines as well — never is
  /// an unknown answer read as "granted".
  ///
  /// "Limited" counts, as it does in the foreground: the user picked the
  /// photos this app may see.
  Future<bool> _checkAccess() async {
    MediaAccess access;
    try {
      access = await photoAccess();
    } catch (error) {
      return _openFailed(error);
    }
    if (access == MediaAccess.none) {
      return _refused(const PhotoAccessDenied());
    }
    bool located;
    try {
      located = await locationGranted();
    } catch (error) {
      return _openFailed(error);
    }
    if (!located) {
      return _refused(const MediaLocationNotGranted());
    }
    accessProblem = null;
    accessError = null;
    return true;
  }

  @override
  Future<List<PhotoItem>> itemsSince(
    DateTime? since, {
    List<String> sources = const [],
  }) async {
    var filter = FilterOptionGroup(
      createTimeCond: DateTimeCond(
        min: since ?? DateTime.fromMillisecondsSinceEpoch(0),
        // The future holds no photos, but a clock that is off by a minute
        // would hide the one just taken.
        max: DateTime.now().add(const Duration(days: 1)),
      ),
      orders: const [OrderOption(type: OrderOptionType.createDate, asc: true)],
    );

    if (sources.isEmpty) {
      return _paged(
        (page) => PhotoManager.getAssetListPaged(
          page: page,
          pageCount: _pageSize,
          filterOption: filter,
          type: RequestType.common,
        ),
        since,
      );
    }

    // One album at a time (issue #117): asking without a path is asking for
    // the whole library — the camera, and every folder any app ever wrote a
    // picture into.
    var result = <PhotoItem>[];
    var seen = <String>{};
    for (var source in sources) {
      var path = await _pathOf(source);
      if (path == null) {
        // An album that is no longer there is not a reason to fail the run:
        // the user removed it on the device, and the section shows the
        // albums it does have.
        continue;
      }
      // The filter of the path decides what a paged request answers, so the
      // date bound and the order are put on the path itself.
      var bounded = await path.fetchPathProperties(filterOptionGroup: filter);
      if (bounded == null) {
        continue;
      }
      for (var item in await _paged(
        (page) => bounded.getAssetListPaged(page: page, size: _pageSize),
        since,
        limit: photoScanLimit - result.length,
      )) {
        // A photo can lie in two of the chosen albums; it is one item.
        if (seen.add(item.id)) {
          result.add(item);
        }
      }
      if (result.length >= photoScanLimit) {
        break;
      }
    }
    result.sort((a, b) => a.addedAt.compareTo(b.addedAt));
    return result;
  }

  /// The items of a paged source that is bounded by [since] and ordered by
  /// the date of [PhotoItem.addedAt].
  ///
  /// Ends after [limit] items, but never between two of the same date, and
  /// without counting the ones at [since] itself: the sync's position is a
  /// date, so an answer that ended there could not be continued — hundreds of
  /// photos copied in one second would be all it ever got (issue #350).
  Future<List<PhotoItem>> _paged(
    Future<List<AssetEntity>> Function(int page) page,
    DateTime? since, {
    int limit = photoScanLimit,
  }) async {
    var result = <PhotoItem>[];
    var counted = 0;
    DateTime? last;
    for (var index = 0;; index++) {
      var assets = await page(index);
      var dates = assets.isEmpty
          ? null
          : await addedDates?.call([for (var asset in assets) asset.id]);
      for (var asset in assets) {
        var addedAt = dates == null ? asset.createDateTime : dates[asset.id];
        if (addedAt == null) {
          // Deleted since the page was read.
          continue;
        }
        if (counted >= limit && !addedAt.isAtSameMomentAs(last!)) {
          return result;
        }
        if (since == null || addedAt.isAfter(since)) {
          counted++;
        }
        last = addedAt;
        result.add(await _item(asset, addedAt: addedAt));
      }
      if (assets.length < _pageSize) {
        return result;
      }
    }
  }

  /// The album of the given [PhotoAlbum.id], `null` where the device has none
  /// of that id any more.
  Future<AssetPathEntity?> _pathOf(String id) async {
    var path = _paths[id];
    if (path != null) {
      return path;
    }
    // The albums were never listed in this process (a background run), or the
    // library changed under the sync: ask again before giving up.
    await albums();
    return _paths[id];
  }

  @override
  Future<List<PhotoAlbum>> albums() async {
    List<AssetPathEntity> paths;
    try {
      paths = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        filterOption: FilterOptionGroup(
          orders: const [
            OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
    } catch (error) {
      accessProblem = PhotoLibraryFailed(platformErrorText(error));
      accessError = error;
      return const [];
    }
    var albums = <PhotoAlbum>[];
    for (var path in paths) {
      var count = await path.assetCountAsync;
      if (count == 0) {
        continue;
      }
      albums.add(PhotoAlbum(
        id: path.id,
        name: path.name,
        count: count,
        isAll: path.isAll,
        isCamera: isCameraPath(path),
      ));
      _paths[path.id] = path;
    }
    albums.sort((a, b) => b.count.compareTo(a.count));
    return albums;
  }

  /// Whether [path] is the album the device's camera writes into (issue
  /// #117).
  ///
  /// The two platforms name it differently, and `photo_manager` reports what
  /// each of them says:
  ///
  /// * **Android** keeps the camera's pictures in `DCIM/Camera`, whose
  ///   `MediaStore` bucket is reported with the display name of the directory
  ///   — `Camera`. It is an ordinary album beside `WhatsApp Images`,
  ///   `Screenshots` and the rest, and it is never the `isAll` pseudo-album.
  /// * **iOS/macOS** has no such folder: the camera writes into the *user
  ///   library*, the smart album the Photos app shows as *Recents*
  ///   ([PMDarwinAssetCollectionSubtype.smartAlbumUserLibrary]). That album
  ///   *is* everything the device holds — which is why it is also the
  ///   `isAll` album there — and it is exactly what the sync uploaded before
  ///   issue #117, so an iPhone that is updated keeps doing what it did and
  ///   the section says so. Ticking a narrower album instead is one tap away.
  static bool isCameraPath(AssetPathEntity path) {
    if (path.albumTypeEx?.darwin?.subtype ==
        PMDarwinAssetCollectionSubtype.smartAlbumUserLibrary) {
      return true;
    }
    return !path.isAll && path.name.trim().toLowerCase() == "camera";
  }

  @override
  Future<List<PhotoItem>> itemsOf(PhotoAlbum album) async {
    var path = _paths[album.id];
    if (path == null) {
      // The albums were never listed (or the library changed under the
      // picker): ask again rather than answering an empty album.
      await albums();
      path = _paths[album.id];
      if (path == null) {
        return const [];
      }
    }
    var result = <PhotoItem>[];
    var total = await path.assetCountAsync;
    for (var start = 0; start < total; start += _pageSize) {
      var end = start + _pageSize > total ? total : start + _pageSize;
      var assets = await path.getAssetListRange(start: start, end: end);
      for (var asset in assets) {
        result.add(await _item(asset));
      }
      if (assets.isEmpty) {
        break;
      }
    }
    result.sort((a, b) => b.takenAt.compareTo(a.takenAt));
    return result;
  }

  @override
  Future<Uint8List?> thumbnail(PhotoItem item, {int size = 256}) async {
    try {
      var asset = await AssetEntity.fromId(item.id);
      return await asset?.thumbnailDataWithSize(ThumbnailSize.square(size));
    } catch (_) {
      // A tile without a picture is a tile the user can still select; the
      // picker draws a placeholder for it.
      return null;
    }
  }

  /// The upload description of one asset.
  ///
  /// The contents are opened lazily: an asset that lives in iCloud is fetched
  /// when it is transferred, not while the library is scanned.
  Future<PhotoItem> _item(AssetEntity asset, {DateTime? addedAt}) async {
    var name = asset.title ?? await asset.titleAsync;
    return PhotoItem(
      id: asset.id,
      name: name.isEmpty ? "${asset.id}.jpg" : name,
      takenAt: asset.createDateTime,
      addedAt: addedAt,
      length: await asset.fileSize,
      openRead: () => _read(asset),
      // Seconds, as the platform keeps it; absent means "never cached", see
      // [HashCache] and issue #299.
      modifiedAt: asset.modifiedDateSecond == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              asset.modifiedDateSecond! * 1000,
              isUtc: true,
            ),
      filePath: () => _path(asset),
    );
  }

  /// The file of [asset] to hash it from off the UI isolate, see
  /// [PhotoItem.filePath]; the same file [_read] streams.
  Future<String?> _path(AssetEntity asset) async {
    try {
      return (await asset.originFile)?.path;
    } catch (error) {
      throw PhotoLibraryException(
        PhotoLibraryFailed(platformErrorText(error)),
        error: error,
      );
    }
  }

  Stream<List<int>> _read(AssetEntity asset) async* {
    File? file;
    try {
      file = await asset.originFile;
    } catch (error) {
      throw PhotoLibraryException(
        PhotoLibraryFailed(platformErrorText(error)),
        error: error,
      );
    }
    if (file == null) {
      // Not a reason to skip it: skipping would advance the watermark past a
      // photo that was never uploaded. The run fails, says so, and retries.
      throw PhotoLibraryException(
        PhotoNotOnDevice("'${asset.title ?? asset.id}'"),
      );
    }
    yield* file.openRead();
  }

  @override
  Stream<void> get changes {
    if (!_watching) {
      _watching = true;
      PhotoManager.addChangeCallback(_changed);
      unawaited(PhotoManager.startChangeNotify());
    }
    return _changes.stream;
  }

  void _changed(MethodCall call) {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  @override
  void dispose() {
    if (_watching) {
      PhotoManager.removeChangeCallback(_changed);
      unawaited(PhotoManager.stopChangeNotify());
      _watching = false;
    }
    _changes.close();
  }
}

/// Asks for the photo library's permission to add a downloaded original
/// (#164), before anything is transferred (#209).
///
/// Adding needs it on older Androids and on iOS — "limited" access may add
/// as well — and a refusal is thrown as a [PhotoLibraryException] naming it,
/// so the download says why nothing was saved, and says it before a video of
/// a gigabyte was fetched for nothing.
Future<void> askToAddToPhotoLibrary() async {
  PermissionState state;
  try {
    state = await PhotoManager.requestPermissionExtend(
      requestOption: withMediaLocation,
    );
  } catch (error) {
    throw PhotoLibraryException(
      PhotoLibraryOpenFailed(platformErrorText(error)),
      error: error,
    );
  }
  if (!state.isAuth && state != PermissionState.limited) {
    throw const PhotoLibraryException(PhotoAccessDenied());
  }
}

/// Puts a downloaded original, streamed into [file] (#209), into the photo
/// library of the phone under [name] (#164).
///
/// Where a phone keeps its pictures, and the one place its gallery app and
/// every other app looks. Both a photograph and a video are handed over by
/// their file, so neither is ever held in memory; the file stays the
/// caller's to remove. Ask [askToAddToPhotoLibrary] first.
Future<void> saveFileToPhotoLibrary(
  String name,
  File file,
  String contentType,
) async {
  try {
    if (contentType.startsWith("video/")) {
      await PhotoManager.editor.saveVideo(file, title: name);
    } else {
      await PhotoManager.editor.saveImageWithPath(file.path, title: name);
    }
  } on PhotoLibraryException {
    rethrow;
  } catch (error) {
    throw PhotoLibraryException(
      PhotoLibraryOpenFailed(platformErrorText(error)),
      error: error,
    );
  }
}
