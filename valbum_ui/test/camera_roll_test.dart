/// Tests of camera-roll sync (issue #30): the engine that watches the device's
/// photo library and fills an inbox album, what it persists, what it says when
/// it cannot run, and the settings section the user drives it from.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/main.dart';

import 'util/fake_image_http.dart';
import 'util/fake_timers.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';
import 'package:valbum_ui/notices.dart';

/// The server the tests talk to.
const String serverDataUrl = "http://server/valbum/data";

/// The album new photos go into.
const List<String> inbox = ["2026-03-01 Inbox"];

/// Who the harness's sync uploads as: a member the server names [inbox] to,
/// see `CallerInfo.inbox` (issue #226).
const CallerInfo inboxCaller =
    CallerInfo(role: roleMember, inbox: "2026-03-01 Inbox", inboxCount: 0);

/// A client answering through the given handler, without the thumbnail
/// wrapper: nothing in a camera-roll sync fetches an image.
VAlbumClient syncClient(
  Future<http.Response> Function(http.Request request) handler,
) =>
    VAlbumClient(dataUrl: serverDataUrl, httpClient: MockClient(handler));

/// The answer to an upload check that knows none of the asked hashes.
const String knowsNothing = '{"present":[]}';

/// The answer to an upload check that already holds every asked content.
String knowsEverything(http.Request request) {
  var asked = [
    for (var entry in (jsonDecode(request.body)["hashes"] as List))
      entry["hash"]
  ];
  return '{"present":[${asked.map((hash) => '{"hash":"$hash",'
      '"name":"known.jpg"}').join(",")}]}';
}

/// A photo taken [minute] minutes after noon.
PhotoItem photo(String name, int minute) => fakePhoto(
      name,
      name.codeUnits,
      takenAt: DateTime.utc(2026, 3, 1, 12, minute),
    );

/// The engine of a test: fake library, fake timers, in-memory store.
class Harness {
  final FakePhotoLibrary library;
  final InMemorySettingsStore store;
  final FakeTimers timers = FakeTimers();

  /// The bodies of the uploads the server received.
  final List<String> uploads = [];

  /// Every request the client sent.
  final List<http.Request> requests = [];

  /// Whether the app believes it is offline.
  bool offline = false;

  /// What the check endpoint answers; the default knows nothing.
  String Function(http.Request request) check = (_) => knowsNothing;

  /// Answers the upload, or throws to fail it.
  ///
  /// The default accepts everything with an empty body, which the client reads
  /// as "all stored", see [VAlbumClient.uploadResult].
  Future<http.Response> Function(http.Request request) upload =
      (_) async => http.Response("", 200);

  /// The URLs the run asked to create an album at (issue #54).
  final List<String> created = [];

  /// The URLs of the uploads, in order.
  final List<String> uploadUrls = [];

  /// Answers an album creation; the default creates it where it was asked
  /// for, see [VAlbumClient.createAlbum].
  Future<http.Response> Function(http.Request request) create =
      (_) async => http.Response('{"path":"Inbox"}', 200);

  /// What a listing request answers; the default is the fixture tree.
  Future<http.Response> Function(http.Request request) listing =
      (_) async => http.Response(fixture("listing.json"), 200);

  late final CameraRollSync sync;

  Harness({
    List<PhotoItem>? items,
    PhotoLibrary? photoLibrary,
    CameraRollConfig config = const CameraRollConfig(enabled: true),
    int batchSize = 10,
    bool withServer = true,
    CallerInfo? caller = inboxCaller,
  })  : library = photoLibrary is FakePhotoLibrary
            ? photoLibrary
            : FakePhotoLibrary(items: items),
        store = InMemorySettingsStore() {
    store.cameraRoll = config.toJson();
    var client = withServer
        ? syncClient((request) async {
            requests.add(request);
            if (request.method == "POST") {
              return http.Response(check(request), 200);
            }
            if (request.method == "PUT") {
              // An album creation carries a JSON sidecar, an upload the
              // photos themselves; both are a PUT.
              if (request.headers["content-type"]
                      ?.startsWith("application/json") ??
                  false) {
                created.add(request.url.toString());
                return create(request);
              }
              uploads.add(request.body);
              uploadUrls.add(request.url.toString());
              return upload(request);
            }
            return listing(request);
          })
        : null;
    sync = CameraRollSync(
      store: store,
      library: photoLibrary ?? library,
      clientOf: () => client,
      callerOf: () async => caller,
      isOffline: () => offline,
      batchSize: batchSize,
      clock: () => timers.now,
      timerFactory: timers.create,
    );
  }

  /// Reads the stored configuration and arms the triggers.
  Future<void> start() async {
    await sync.load();
    sync.start();
    await pumpEventQueue();
  }

  /// The names of the files of every upload, in order.
  List<List<String>> get uploadedNames => [
        for (var body in uploads)
          [
            for (var match in RegExp('filename="([^"]+)"').allMatches(body))
              match.group(1)!
          ]
      ];

  void dispose() {
    sync.dispose();
    library.dispose();
  }
}

/// Pumps the camera-roll section of the settings on its own.
Future<void> pumpSection(WidgetTester tester, CameraRollSync sync) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: CameraRollScope(
        sync: sync,
        child: const Scaffold(
          body: SingleChildScrollView(child: CameraRollSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('CameraRollConfig', () {
    test('round-trips through the store', () async {
      var store = InMemorySettingsStore();
      var config = CameraRollConfig(
        enabled: true,
        since: DateTime.utc(2026, 3, 1, 12, 30),
        done: const ["a", "b"],
      );

      await store.saveCameraRollConfig(config);

      expect(await store.loadCameraRollConfig(), config);
    });

    test('loads as disabled from a store that never heard of it', () async {
      var store = InMemorySettingsStore();

      var config = await store.loadCameraRollConfig();

      expect(config.enabled, isFalse);
      expect(config.since, isNull);
      expect(config, CameraRollConfig.disabled);
    });

    test('loads as disabled from a blob it cannot read', () {
      expect(CameraRollConfig.parse("{not json"), CameraRollConfig.disabled);
      expect(CameraRollConfig.parse("[1,2,3]"), CameraRollConfig.disabled);
      expect(CameraRollConfig.parse(""), CameraRollConfig.disabled);
    });
  });

  group('a run', () {
    test('uploads the new items in batches and reports the counts', () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 2), photo("c.jpg", 3)],
        batchSize: 2,
      );
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      // Two batches go out at once (issue #299), so the server may receive
      // the smaller one first.
      expect(
          harness.uploadedNames,
          unorderedEquals([
            ["a.jpg", "b.jpg"],
            ["c.jpg"],
          ]));
      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(harness.sync.status.lastStored, 3);
      expect(harness.sync.status.lastPresent, 0);
      expect(cameraRollLine(harness.sync.status, testL10n),
          contains("Synced 3 photos"));
    });

    test('uploads into the chosen inbox album', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(
        harness.requests.map((r) => r.url.toString()),
        [
          "$serverDataUrl/2026-03-01%20Inbox/?action=check",
          "$serverDataUrl/2026-03-01%20Inbox/",
        ],
      );
    });

    test('advances the watermark and remembers the ids at it', () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 5), photo("c.jpg", 5)],
      );
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      var stored = await harness.store.loadCameraRollConfig();
      expect(stored.since, DateTime.utc(2026, 3, 1, 12, 5));
      expect(stored.done..sort(), ["b.jpg", "c.jpg"]);
    });

    test('uploads nothing at all on a second run without new items', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      await harness.sync.load();
      await harness.sync.syncNow();
      harness.uploads.clear();
      harness.requests.clear();

      await harness.sync.syncNow();

      expect(harness.uploads, isEmpty);
      expect(harness.requests, isEmpty, reason: "Nothing to even ask about.");
      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(cameraRollLine(harness.sync.status, testL10n),
          contains("Nothing new"));
    });

    test('picks up an item added after the previous run', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      await harness.sync.load();
      await harness.sync.syncNow();

      harness.library.items.add(photo("b.jpg", 9));
      await harness.sync.syncNow();

      expect(harness.uploadedNames, [
        ["a.jpg"],
        ["b.jpg"],
      ]);
    });
  });

  group('idempotency', () {
    test('transfers nothing when the server holds every content', () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 2)],
      );
      addTearDown(harness.dispose);
      harness.check = knowsEverything;
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.uploads, isEmpty,
          reason: "The check answered 'present' for every hash.");
      expect(harness.sync.status.lastStored, 0);
      expect(harness.sync.status.lastPresent, 2);
      expect(cameraRollLine(harness.sync.status, testL10n),
          contains("Synced 2 photos"));
    });

    test('a reinstalled app converges without re-uploading', () async {
      // No watermark at all, as after a reinstall: the whole library is
      // scanned, and the server answers that it has everything.
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 2), photo("c.jpg", 3)],
        config: const CameraRollConfig(enabled: true),
        batchSize: 2,
      );
      addTearDown(harness.dispose);
      harness.check = knowsEverything;
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.uploads, isEmpty);
      expect((await harness.store.loadCameraRollConfig()).since,
          DateTime.utc(2026, 3, 1, 12, 3));
    });
  });

  group('failures', () {
    test('keeps the watermark at the last good batch and retries', () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 2), photo("c.jpg", 3)],
        batchSize: 1,
      );
      addTearDown(harness.dispose);
      var attempt = 0;
      harness.upload = (_) async {
        if (++attempt == 2) {
          throw http.ClientException("connection reset");
        }
        return http.Response("", 200);
      };
      await harness.sync.load();

      await harness.sync.syncNow();

      var stored = await harness.store.loadCameraRollConfig();
      expect(stored.since, DateTime.utc(2026, 3, 1, 12, 1),
          reason: "Only the first batch was accepted.");
      expect(harness.sync.status.phase, CameraRollPhase.waiting);
      expect(
        harness.sync.status.notice,
        isA<ServerUnreachable>().having(
          (n) => n.problem,
          "problem",
          contains("connection reset"),
        ),
      );
      expect(harness.sync.status.nextAttempt,
          harness.timers.now.add(const Duration(seconds: 30)));
      expect(cameraRollLine(harness.sync.status, testL10n),
          contains("retrying at"));
      expect(harness.timers.pending, contains(const Duration(seconds: 30)));
    });

    test('backs off further with every failed attempt', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.upload = (_) async => throw http.ClientException("no route");
      await harness.sync.load();

      await harness.sync.syncNow();
      expect(harness.timers.pending, [const Duration(seconds: 30)]);

      // The scheduled retry fires and fails again.
      expect(harness.timers.fire(const Duration(seconds: 30)), 1);
      await pumpEventQueue();
      expect(harness.timers.pending, [const Duration(minutes: 1)]);

      expect(harness.timers.fire(const Duration(minutes: 1)), 1);
      await pumpEventQueue();
      expect(harness.timers.pending, [const Duration(minutes: 2)]);
    });

    test('caps the back-off at half an hour', () {
      expect(retryDelays.first, const Duration(seconds: 30));
      expect(retryDelays.last, const Duration(minutes: 30));
      for (var index = 1; index < retryDelays.length - 1; index++) {
        expect(retryDelays[index], retryDelays[index - 1] * 2);
      }
    });

    test('"Sync now" runs at once and forgets the back-off', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      var fail = true;
      harness.upload = (_) async {
        if (fail) {
          throw http.ClientException("no route");
        }
        return http.Response("", 200);
      };
      await harness.sync.load();
      await harness.sync.syncNow();
      expect(harness.timers.fire(const Duration(seconds: 30)), 1);
      await pumpEventQueue();
      expect(harness.sync.nextDelay, const Duration(minutes: 2),
          reason: "Two attempts have failed.");

      await harness.sync.syncNow();
      expect(harness.timers.pending, [const Duration(seconds: 30)],
          reason: "The user asked, so the back-off starts over.");

      fail = false;
      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(harness.sync.status.message, isNull);
      expect(harness.timers.pending, isEmpty);
      expect(harness.sync.nextDelay, const Duration(seconds: 30));
    });

    test('surfaces the reason a server refuses the upload', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.upload = (_) async => http.Response(
            '["ErrorInfo",{"message":"Pair this device."}]',
            401,
          );
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.waiting);
      expect(harness.sync.status.message, "Pair this device.");
      expect(cameraRollLine(harness.sync.status, testL10n),
          contains("Pair this device."));
    });

    test('refuses to run while the app is offline', () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.offline = true;
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.uploads, isEmpty);
      expect(harness.sync.status.phase, CameraRollPhase.waiting);
      expect(harness.sync.status.notice, const ServerOffline());
    });

    test('uploads into the inbox the server names and creates nothing',
        () async {
      // Issue #226: the inbox is the server's word; the run never creates one.
      // What it does where none is named is pinned in
      // `camera_roll_inbox_test.dart`.
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(harness.created, isEmpty);
      expect(harness.uploadUrls, ["$serverDataUrl/2026-03-01%20Inbox/"]);
    });

    test('refuses to run without a server', () async {
      var harness = Harness(items: [photo("a.jpg", 1)], withServer: false);
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.failed);
      expect(harness.sync.status.notice, const NoServerConfigured());
    });

    test('says what the platform said when access is denied', () async {
      var library = FakePhotoLibrary(
        items: [photo("a.jpg", 1)],
        granted: false,
        accessProblem: const PhotoAccessDenied(),
      );
      var harness = Harness(photoLibrary: library);
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.unavailable);
      expect(harness.sync.status.notice, const PhotoAccessDenied());
      expect(
        cameraRollLine(harness.sync.status, testL10n),
        testL10n.noticePhotoAccessDenied,
      );
    });
  });

  group('the triggers', () {
    test('a change of the library starts a run', () async {
      var harness = Harness(items: []);
      addTearDown(harness.dispose);
      await harness.start();
      var scans = harness.library.scans.length;

      harness.library.add(photo("a.jpg", 1));
      await pumpEventQueue();

      expect(harness.library.scans.length, greaterThan(scans));
      expect(harness.uploadedNames, [
        ["a.jpg"],
      ]);
    });

    test('the periodic scan starts a run', () async {
      var harness = Harness(items: []);
      addTearDown(harness.dispose);
      await harness.start();
      harness.library.items.add(photo("a.jpg", 1));

      expect(harness.timers.fire(const Duration(minutes: 15)), 1);
      await pumpEventQueue();

      expect(harness.uploadedNames, [
        ["a.jpg"],
      ]);
      expect(harness.timers.pending, contains(const Duration(minutes: 15)),
          reason: "The next scan is armed again.");
    });

    test('a disabled sync arms no timer and watches nothing', () async {
      var harness = Harness(
        items: [photo("a.jpg", 1)],
        config: CameraRollConfig.disabled,
      );
      addTearDown(harness.dispose);

      await harness.start();
      harness.library.announceChange();
      await pumpEventQueue();

      expect(harness.timers.pending, isEmpty);
      expect(harness.uploads, isEmpty);
      expect(harness.sync.status.phase, CameraRollPhase.disabled);
    });

    test('runs never overlap; a change during a run is picked up after',
        () async {
      var gate = Completer<void>();
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.upload = (_) async {
        await gate.future;
        return http.Response("", 200);
      };
      // `start` arms the change stream and triggers the first run.
      await harness.start();
      expect(harness.sync.status.running, isTrue);
      var scans = harness.library.scans.length;

      // The device announces a new photo while the first one is in flight.
      harness.library.add(photo("b.jpg", 2));
      await pumpEventQueue();
      expect(harness.library.scans.length, scans,
          reason: "No second run alongside the running one.");
      expect(harness.uploads, hasLength(1));

      gate.complete();
      await pumpEventQueue();

      expect(
          harness.uploadedNames,
          [
            ["a.jpg"],
            ["b.jpg"],
          ],
          reason: "The change is picked up when the run is through.");
    });

    test('"Stop" ends a run after the batches it is transferring', () async {
      // Two batches are in flight at once (issue #299); both are finished
      // and covered by the watermark, the third is never started.
      var gate = Completer<void>();
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 2), photo("c.jpg", 3)],
        batchSize: 1,
      );
      addTearDown(harness.dispose);
      harness.upload = (_) async {
        await gate.future;
        return http.Response("", 200);
      };
      await harness.sync.load();

      unawaited(harness.sync.syncNow());
      await pumpEventQueue();
      harness.sync.stop();
      gate.complete();
      await pumpEventQueue();

      expect(harness.uploadedNames, [
        ["a.jpg"],
        ["b.jpg"],
      ]);
      expect(harness.sync.status.running, isFalse);
      expect((await harness.store.loadCameraRollConfig()).since,
          DateTime.utc(2026, 3, 1, 12, 2));
    });
  });

  group('switching the sync on', () {
    test('is allowed while no inbox album is chosen', () async {
      // The first run creates the inbox, so choosing one is no condition any
      // more (issue #54).
      var harness = Harness(config: CameraRollConfig.disabled);
      addTearDown(harness.dispose);
      await harness.sync.load();

      var problem = await harness.sync.setEnabled(true);

      expect(problem, isNull);
      expect(harness.sync.config.enabled, isTrue);
      expect((await harness.store.loadCameraRollConfig()).enabled, isTrue);
    });

    test('is refused when the platform has no photo library', () async {
      var harness = Harness(
        photoLibrary: const UnavailablePhotoLibrary(NoPhotoLibraryPlatform()),
        config: const CameraRollConfig(),
      );
      addTearDown(harness.sync.dispose);
      await harness.sync.load();

      expect(
        await harness.sync.setEnabled(true),
        const NoPhotoLibraryPlatform(),
      );
      expect(harness.sync.config.enabled, isFalse);
    });

    test('stores the switch and starts watching', () async {
      var harness = Harness(config: CameraRollConfig.disabled);
      addTearDown(harness.dispose);
      await harness.sync.load();

      expect(await harness.sync.setEnabled(true), isNull);
      await pumpEventQueue();

      expect((await harness.store.loadCameraRollConfig()).enabled, isTrue);
      expect(harness.timers.pending, contains(const Duration(minutes: 15)));

      await harness.sync.setEnabled(false);
      expect(harness.timers.pending, isEmpty);
      expect(harness.sync.status.phase, CameraRollPhase.disabled);
    });
  });

  group('the status line', () {
    test('says what every phase means', () {
      expect(
          cameraRollLine(const CameraRollStatus(), testL10n), contains("off"));
      expect(
        cameraRollLine(
            const CameraRollStatus(
              phase: CameraRollPhase.unavailable,
              notice: NoPhotoLibraryHere(),
            ),
            testL10n),
        "No photo library on this platform",
      );
      expect(
        cameraRollLine(
            const CameraRollStatus(
              phase: CameraRollPhase.running,
              done: 2,
              total: 8,
            ),
            testL10n),
        "Uploading 3 of 8...",
      );
      expect(
        cameraRollLine(
          CameraRollStatus(
            phase: CameraRollPhase.waiting,
            message: "no route",
            nextAttempt: DateTime.utc(2026, 3, 1, 12, 5).toLocal(),
          ),
          testL10n,
        ),
        startsWith("Failed: no route - retrying at "),
      );
      expect(
        cameraRollLine(
            const CameraRollStatus(
              phase: CameraRollPhase.failed,
              message: "no server",
            ),
            testL10n),
        "Failed: no server",
      );
      expect(
        cameraRollLine(
            const CameraRollStatus(phase: CameraRollPhase.idle), testL10n),
        "Waiting for new photos.",
      );
      expect(
        cameraRollLine(
          CameraRollStatus(
            phase: CameraRollPhase.idle,
            lastSuccess: DateTime.utc(2026, 3, 1, 12),
            lastStored: 1,
          ),
          testL10n,
        ),
        contains("Synced 1 photo at"),
      );
    });

    test('reports the progress of a run', () {
      expect(
        const CameraRollStatus(
          phase: CameraRollPhase.running,
          done: 2,
          total: 8,
        ).progress,
        0.25,
      );
      expect(const CameraRollStatus().progress, isNull);
    });
  });

  group('the settings section', () {
    testWidgets('switches on without an inbox album',
        (WidgetTester tester) async {
      var harness = Harness(config: CameraRollConfig.disabled);
      addTearDown(harness.dispose);
      await harness.sync.load();
      await pumpSection(tester, harness.sync);

      await tester.tap(find.byKey(cameraRollSwitchKey));
      await tester.pumpAndSettle();

      expect(harness.sync.config.enabled, isTrue);
      expect(find.byIcon(Icons.error), findsNothing);
    });

    testWidgets('says that a platform has no photo library',
        (WidgetTester tester) async {
      var harness = Harness(
        photoLibrary: const UnavailablePhotoLibrary(),
        config: CameraRollConfig.disabled,
      );
      addTearDown(harness.sync.dispose);
      await harness.sync.load();
      await pumpSection(tester, harness.sync);

      expect(find.text("No photo library on this platform"), findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(cameraRollSwitchKey))
            .onChanged,
        isNull,
      );
      expect(
        tester.widget<FilledButton>(find.byKey(cameraRollSyncNowKey)).onPressed,
        isNull,
      );
    });

    testWidgets('names the inbox the server names and offers no choice',
        (WidgetTester tester) async {
      var harness = Harness(config: CameraRollConfig.disabled);
      addTearDown(harness.dispose);
      await harness.sync.load();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: CallerScope(
            caller: inboxCaller,
            child: CameraRollScope(
              sync: harness.sync,
              child: const Scaffold(
                body: SingleChildScrollView(child: CameraRollSection()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(cameraRollInboxKey), findsOneWidget);
      expect(find.textContaining("2026-03-01 Inbox"), findsOneWidget);
      expect(find.byIcon(Icons.folder_open), findsNothing,
          reason: "the inbox is the server's word, never a choice (#226)");
    });

    testWidgets('shows the progress of a run and stops it',
        (WidgetTester tester) async {
      var gate = Completer<void>();
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("b.jpg", 2), photo("c.jpg", 3)],
        batchSize: 1,
      );
      addTearDown(harness.dispose);
      harness.upload = (_) async {
        await gate.future;
        return http.Response("", 200);
      };
      await harness.sync.load();
      await pumpSection(tester, harness.sync);

      await tester.tap(find.byKey(cameraRollSyncNowKey));
      await tester.pump();
      await tester.pump();

      expect(find.text("Uploading 1 of 3..."), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byKey(cameraRollStopKey), findsOneWidget);

      await tester.tap(find.byKey(cameraRollStopKey));
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byType(LinearProgressIndicator), findsNothing);
      // The two batches in flight are finished (issue #299), the third is
      // never started.
      expect(harness.uploads, hasLength(2));
    });

    testWidgets('"Sync now" runs a sync and reports what it did',
        (WidgetTester tester) async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      await harness.sync.load();
      await pumpSection(tester, harness.sync);

      await tester.tap(find.byKey(cameraRollSyncNowKey));
      await tester.pumpAndSettle();

      expect(harness.uploadedNames, [
        ["a.jpg"],
      ]);
      expect(find.textContaining("Synced 1 photo at"), findsOneWidget);
    });

    testWidgets('says why a run failed and when it is retried',
        (WidgetTester tester) async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.upload = (_) async => http.Response(
            '["ErrorInfo",{"message":"Pair this device."}]',
            401,
          );
      await harness.sync.load();
      await pumpSection(tester, harness.sync);

      await tester.tap(find.byKey(cameraRollSyncNowKey));
      await tester.pumpAndSettle();

      expect(
        find.textContaining("Failed: Pair this device. - retrying at"),
        findsOneWidget,
      );
    });
  });

  group('the settings screen of the app', () {
    testWidgets('carries the camera-roll section', (WidgetTester tester) async {
      var library = FakePhotoLibrary();
      addTearDown(library.dispose);
      var client = clientReturning(fixture("listing.json"));

      await withFakeImageHttp(() async {
        // The settings are a signed-in device's (issue #348).
        var settings = ServerSettings(
          store: InMemorySettingsStore(null, "dev-1", "Phone", "carol"),
          platformDefault: () => client.dataUrl,
        );
        await tester.pumpWidget(
          VAlbumApp(client: client, photoLibrary: library, settings: settings),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.text("Settings..."));
        await tester.pumpAndSettle();
        // The section sits below the pairing section of a long screen.
        await tester.scrollUntilVisible(
          find.byKey(cameraRollSwitchKey),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      });

      expect(find.text("Camera roll"), findsOneWidget);
      expect(find.byKey(cameraRollSwitchKey), findsOneWidget);
      // No choice of an inbox: it is the server's word (issue #226).
      expect(find.byIcon(Icons.folder_open), findsNothing);
    });
  });

  group('the app-bar indicator', () {
    testWidgets('appears while a sync runs and opens the settings',
        (WidgetTester tester) async {
      var gate = Completer<void>();
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.upload = (_) async {
        await gate.future;
        return http.Response("", 200);
      };
      await harness.sync.load();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: CameraRollScope(
            sync: harness.sync,
            child: Scaffold(
              appBar: AppBar(actions: const [StatusIndicator()]),
              body: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(statusIndicatorKey), findsNothing);

      unawaited(harness.sync.syncNow());
      await tester.pump();
      await tester.pump();

      expect(find.byKey(statusIndicatorKey), findsOneWidget);
      expect(
        tester.widget<IconButton>(find.byKey(statusIndicatorKey)).tooltip,
        "Uploading 1 of 1...",
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(statusIndicatorKey), findsNothing);
    });

    testWidgets('the listing shows it while a sync runs',
        (WidgetTester tester) async {
      var gate = Completer<void>();
      var library = FakePhotoLibrary(items: [photo("a.jpg", 1)]);
      addTearDown(library.dispose);
      var store = InMemorySettingsStore()
        ..cameraRoll = const CameraRollConfig(enabled: true).toJson();
      var client = VAlbumClient(
        dataUrl: serverDataUrl,
        httpClient: MockClient(servingThumbnails((request) async {
          if (request.method == "POST") {
            return http.Response(knowsNothing, 200);
          }
          if (request.method == "PUT") {
            await gate.future;
            return http.Response("", 200);
          }
          if (request.url.query == "type=auth") {
            // The run asks where the inbox is (issue #226).
            return http.Response('{"mode":"off","inbox":"Inbox"}', 200);
          }
          return http.Response(fixture("listing.json"), 200);
        })),
      );
      var settings = ServerSettings(
        store: store,
        platformDefault: () => serverDataUrl,
      );

      await withFakeImageHttp(() async {
        await tester.pumpWidget(VAlbumApp(
          client: client,
          settings: settings,
          photoLibrary: library,
        ));
        await tester.pumpAndSettle();

        expect(find.byKey(statusIndicatorKey), findsOneWidget,
            reason: "The sync starts with the app.");

        gate.complete();
        await tester.pumpAndSettle();
      });

      expect(find.byKey(statusIndicatorKey), findsNothing);
    });
  });

  group('an item the server does not take (issue #186)', () {
    test('is skipped, named, and the watermark moves past it', () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("x.bmp", 2), photo("c.heic", 3)],
      );
      addTearDown(harness.dispose);
      harness.upload = (request) async => http.Response(
            '{"files":[{"name":"a.jpg","storedAs":"a.jpg","hash":"h1",'
            '"status":"stored"},{"name":"c.heic","storedAs":"c.heic",'
            '"hash":"h3","status":"stored"}],"refused":[{"name":"x.bmp",'
            '"reason":"\'x.bmp\' was not uploaded: its format is not '
            'supported."}]}',
            200,
          );
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(harness.sync.status.lastStored, 2);
      expect(harness.sync.status.lastSkipped, ["x.bmp"]);
      expect((await harness.store.loadCameraRollConfig()).since,
          DateTime.utc(2026, 3, 1, 12, 3));
      expect(
        cameraRollLine(harness.sync.status, testL10n),
        contains("One file with an unsupported format was skipped: x.bmp."),
      );

      // The next run does not offer it again.
      harness.uploads.clear();
      await harness.sync.syncNow();
      expect(harness.uploads, isEmpty);
    });

    test(
        'a video of an iPhone, an iTunes export and an old phone is sent '
        '(issue #189)', () async {
      var harness = Harness(
        items: [
          photo("a.jpg", 1),
          photo("IMG_0001.MOV", 2),
          photo("clip.m4v", 3),
          photo("clip.3gp", 4),
        ],
      );
      addTearDown(harness.dispose);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.uploadedNames, [
        ["a.jpg", "IMG_0001.MOV", "clip.m4v", "clip.3gp"],
      ]);
      expect(harness.sync.status.phase, CameraRollPhase.idle);
    });

    test('a server before #186 refusing a movie with a bare 415 skips it alone',
        () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("IMG_0001.MOV", 2), photo("c.mp4", 3)],
      );
      addTearDown(harness.dispose);
      harness.upload = (request) async => request.body.contains("IMG_0001.MOV")
          ? http.Response("", 415)
          : http.Response("", 200);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(harness.sync.status.lastSkipped, ["IMG_0001.MOV"]);
      expect(harness.sync.status.lastStored, 2);
    });

    test('an older server refusing the whole batch is asked item by item',
        () async {
      var harness = Harness(
        items: [photo("a.jpg", 1), photo("x.bmp", 2), photo("c.jpg", 3)],
      );
      addTearDown(harness.dispose);
      // A server before #186: one file it does not take refuses the batch,
      // with a bare 415.
      harness.upload = (request) async => request.body.contains("x.bmp")
          ? http.Response("", 415)
          : http.Response("", 200);
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.uploadedNames, [
        ["a.jpg", "x.bmp", "c.jpg"],
        ["a.jpg"],
        ["x.bmp"],
        ["c.jpg"],
      ]);
      expect(harness.sync.status.phase, CameraRollPhase.idle);
      expect(harness.sync.status.lastStored, 2);
      expect(harness.sync.status.lastSkipped, ["x.bmp"]);
      expect((await harness.store.loadCameraRollConfig()).since,
          DateTime.utc(2026, 3, 1, 12, 3));
    });

    test('a 415 that is not about the item fails the run and keeps the mark',
        () async {
      var harness = Harness(items: [photo("a.jpg", 1)]);
      addTearDown(harness.dispose);
      harness.upload = (request) async => http.Response(
            '["ErrorInfo",{"message":"Missing content type."}]',
            415,
          );
      await harness.sync.load();

      await harness.sync.syncNow();

      expect(harness.sync.status.phase, isNot(CameraRollPhase.idle));
      expect(harness.sync.status.message, "Missing content type.");
      expect((await harness.store.loadCameraRollConfig()).since, isNull);
    });
  });
}
