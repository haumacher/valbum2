/// The camera-roll sync reaches every photo of an album, whatever its dates
/// say (issue #350).
///
/// Android's MediaStore is asked by the date a photo was *added* to the
/// device, and `photo_manager` reports the date it was *taken*. A first sync
/// uploaded 3500 photos of a phone and never the rest: its position was a
/// taken date, and 500 photos copied onto the phone filled every scan from
/// there on.
///
/// The real [PhotoManagerLibrary] runs here, over a mocked platform channel
/// that filters and orders as `photo_manager` does on Android.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:media_location/media_location.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/photo_library_manager.dart';

const MethodChannel photoManagerChannel =
    MethodChannel("com.fluttercandies/photo_manager");

/// One row of the fake MediaStore; dates in seconds.
typedef Row = ({String id, int taken, int added});

int seconds(DateTime date) => date.millisecondsSinceEpoch ~/ 1000;

/// The moment the photos were copied onto the phone.
final int copied = seconds(DateTime.utc(2026, 6, 1));

/// [count] photos named [prefix]..., one a minute.
List<Row> rows(
  String prefix,
  int count, {
  required DateTime taken,
  int Function(int i, int taken)? added,
}) =>
    [
      for (var i = 0; i < count; i++)
        (
          id: "$prefix$i",
          taken: seconds(taken) + 60 * i,
          added: added?.call(i, seconds(taken) + 60 * i) ??
              seconds(taken) + 60 * i,
        )
    ];

/// The media store of a phone with one album, `cam`.
class MediaStore {
  final List<Row> photos;

  MediaStore(this.photos);

  List<Row> _query(Map option) {
    var date = _find(option, "createDate") as Map;
    var min = (date["min"] as int) ~/ 1000;
    var max = (date["max"] as int) ~/ 1000;
    return [
      for (var row in photos)
        if (row.added >= min && row.added <= max) row
    ]..sort((a, b) {
        var order = a.added.compareTo(b.added);
        return order != 0 ? order : a.id.compareTo(b.id);
      });
  }

  static Object? _find(Map map, String key) {
    if (map.containsKey(key)) {
      return map[key];
    }
    for (var value in map.values) {
      var found = value is Map ? _find(value, key) : null;
      if (found != null) {
        return found;
      }
    }
    return null;
  }

  void install() {
    var messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const album = {"id": "cam", "name": "Camera", "isAll": false};
    messenger.setMockMethodCallHandler(photoManagerChannel, (call) async {
      switch (call.method) {
        case "getAssetPathList":
        case "fetchPathProperties":
          return {
            "data": [album]
          };
        case "getAssetCountFromPath":
          return photos.length;
        case "getAssetListPaged":
          var page = call.arguments["page"] as int;
          var size = call.arguments["size"] as int;
          return {
            "data": [
              for (var row in _query(call.arguments["option"])
                  .skip(page * size)
                  .take(size))
                {
                  "id": row.id,
                  "type": 1,
                  "width": 1,
                  "height": 1,
                  "title": "${row.id}.jpg",
                  "createDt": row.taken,
                  "modifiedDt": row.added,
                }
            ]
          };
        case "getFileSize":
          return 3;
        default:
          fail("unexpected call ${call.method}");
      }
    });
    messenger.setMockMethodCallHandler(mediaLocationChannel, (call) async {
      switch (call.method) {
        case mediaAccessMethod:
          return "full";
        case mediaLocationHeldMethod:
          return true;
        case mediaAddedDatesMethod:
          var ids = {...(call.arguments as List)};
          return {
            for (var row in photos)
              if (ids.contains(row.id)) row.id: row.added
          };
        default:
          fail("unexpected call ${call.method}");
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(photoManagerChannel, null);
      messenger.setMockMethodCallHandler(mediaLocationChannel, null);
    });
  }
}

/// Everything remembered, so that no photo has to be read: the hash of a
/// photo is its id.
class RememberedHashes extends HashCache {
  @override
  Future<String?> lookup(PhotoItem item) async => item.id;

  @override
  void put(PhotoItem item, String hash) {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> retainOnly(Set<String> ids) async {}

  @override
  int get length => 0;
}

/// Syncs [device] from [stored] and answers the ids the server was asked
/// about; it holds them all.
Future<(Set<String>, CameraRollSync)> syncAll(
  MediaStore device, {
  String? stored,
  InMemorySettingsStore? store,
}) async {
  device.install();
  store ??= InMemorySettingsStore();
  store.cameraRoll = stored ??
      store.cameraRoll ??
      const CameraRollConfig(enabled: true).toJson();
  var asked = <String>{};
  var client = VAlbumClient(
    dataUrl: "http://server/valbum/data",
    httpClient: MockClient((request) async {
      expect(request.method, "POST", reason: "Nothing is to be uploaded.");
      var hashes = [
        for (var entry in jsonDecode(request.body)["hashes"] as List)
          "${entry["hash"]}"
      ];
      asked.addAll(hashes);
      return http.Response(
          jsonEncode({
            "present": [
              for (var hash in hashes) {"hash": hash, "name": "x.jpg"}
            ]
          }),
          200);
    }),
  );
  var sync = CameraRollSync(
    callerOf: () async => const CallerInfo(role: roleMember, inbox: "Inbox"),
    store: store,
    library: PhotoManagerLibrary(
      interactive: false,
      locationGranted: isMediaLocationGranted,
      photoAccess: readMediaAccess,
      addedDates: readMediaAddedDates,
    ),
    clientOf: () => client,
    hashCache: RememberedHashes(),
  );
  addTearDown(sync.dispose);
  await sync.load();
  await sync.runOnce();
  expect(sync.status.phase, CameraRollPhase.idle, reason: "${sync.status}");
  return (asked, sync);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Set<String> idsOf(MediaStore device) =>
      {for (var row in device.photos) row.id};

  test('a first sync reaches the photos behind 500 copied ones', () async {
    var device = MediaStore([
      // Taken elsewhere years ago, copied onto this phone in a few minutes.
      ...rows("old", 1300,
          taken: DateTime.utc(2020), added: (i, _) => copied + i ~/ 10),
      // Taken with this phone afterwards.
      ...rows("new", 300, taken: DateTime.utc(2026, 7, 1)),
    ]);
    var (asked, _) = await syncAll(device);
    expect(idsOf(device).difference(asked), isEmpty);
  });

  test('more photos added in one second than a scan answers', () async {
    var device = MediaStore([
      ...rows("same", 1100,
          taken: DateTime.utc(2020), added: (_, __) => copied),
      ...rows("new", 700, taken: DateTime.utc(2026, 7, 1)),
    ]);
    var (asked, _) = await syncAll(device);
    expect(idsOf(device).difference(asked), isEmpty);
  });

  test('a photo dated into the future hides none added after it', () async {
    var store = InMemorySettingsStore();
    var device = MediaStore([
      ...rows("a", 3, taken: DateTime.utc(2026, 7, 1)),
      (
        id: "future",
        taken: seconds(DateTime.utc(2031)),
        added: seconds(DateTime.utc(2026, 7, 2)),
      ),
    ]);
    await syncAll(device, store: store);

    device.photos.addAll(rows("b", 3, taken: DateTime.utc(2026, 7, 3)));
    var (asked, _) = await syncAll(device, store: store);
    expect(asked, {"b0", "b1", "b2"}, reason: "only what is new");
  });

  test('the position an earlier version stored is scanned over once', () async {
    var device = MediaStore(rows("p", 5, taken: DateTime.utc(2026, 7, 1)));
    var store = InMemorySettingsStore();
    // As 2.20.0 wrote it.
    var (asked, sync) = await syncAll(
      device,
      store: store,
      stored: '{"enabled":true,"wifiOnly":false,"done":[],"sources":["cam"],'
          '"marks":{"cam":{"since":"2026-07-20T00:00:00.000Z","done":["x"]}}}',
    );
    expect(asked, idsOf(device));
    expect(sync.config.wifiOnly, isFalse);
    expect(sync.config.sources, ["cam"]);

    var (again, _) = await syncAll(device, store: store);
    expect(again, isEmpty, reason: "The new position is kept.");
  });
}
