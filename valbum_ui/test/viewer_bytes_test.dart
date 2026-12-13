/// The viewer fetches the bytes of a picture once and decodes both its
/// screen-sized and its whole picture from them (issue #343).
///
/// Decoding for the screen made zooming in a second download of the original
/// under the engine's `NetworkImage`. The viewer's own provider
/// (`ViewerImage`) fetches through the client and the `ViewerPictureBytes`
/// keep the bytes of exactly the pictures the viewer pins.
library;

import 'dart:async';

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/client.dart';
import 'package:valbum_ui/image_view.dart';
import 'package:valbum_ui/not_ready.dart';
import 'package:valbum_ui/viewer_picture.dart';

import 'util/fake_image_http.dart' show transparentPixelPng;
import 'util/fixtures.dart' show isThumbnailRequest;
import 'util/l10n.dart';
import 'util/viewer_harness.dart';
import 'viewer_pin_test.dart' show sharpPictureShown;

late List<String> fetched;

/// How often [url] was fetched by the viewer.
int fetchesOf(String url) => fetched.where((each) => each == url).length;

/// A screen of 800 x 600 at 1: the harness's pictures are decoded for it.
void smallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Whether the whole picture of a zoom is painted.
bool wholePictureShown(WidgetTester tester) => tester.any(find.descendant(
      of: find.byKey(const Key("image-picture-whole")),
      matching: find.byType(RawImage),
    ));

/// A click on the picture: zooms in, or back to the fitted picture.
Future<void> click(WidgetTester tester) =>
    settleViewer(tester, () => tester.tapAt(const Offset(400, 300)));

/// A client whose originals answer when [answer] completes, recording them.
VAlbumClient slowClient(Completer<void> answer) => VAlbumClient(
      dataUrl: viewerDataUrl,
      httpClient: MockClient((request) async {
        if (isThumbnailRequest(request)) {
          return http.Response.bytes(transparentPixelPng, 200);
        }
        fetched.add(request.url.toString());
        await answer.future;
        return http.Response.bytes(transparentPixelPng, 200,
            headers: {"content-type": "image/png"});
      }),
    );

void main() {
  setUp(() {
    withEmptyImageCache();
    resetNotReady();
    fetched = [];
  });

  group('ViewerPictureBytes', () {
    ViewerBytesKey key(String url) =>
        (client: VAlbumClient(dataUrl: viewerDataUrl), url: url);

    test('shares a download on its way and keeps what is held', () async {
      var store = ViewerPictureBytes();
      var k = key("a");
      store.hold(k);
      var downloads = 0;
      var answer = Completer<Uint8List>();
      Future<Uint8List> download() {
        downloads++;
        return answer.future;
      }

      var first = store.fetch(k, download);
      var second = store.fetch(k, download);
      answer.complete(Uint8List(10));
      expect(await first, hasLength(10));
      expect(await second, hasLength(10));
      expect(downloads, 1);
      expect(store.size, 10);

      // Kept: a third decode asks nothing.
      await store.fetch(k, download);
      expect(downloads, 1);

      store.release(k);
      expect(store.size, 0);
      expect(store.length, 0);
    });

    test('keeps nothing nobody holds', () async {
      var store = ViewerPictureBytes();
      var k = key("a");
      await store.fetch(k, () async => Uint8List(10));
      expect(store.contains(k), isFalse);
      expect(store.size, 0);
    });

    test('keeps no failure', () async {
      var store = ViewerPictureBytes();
      var k = key("a");
      store.hold(k);
      var downloads = 0;
      await expectLater(
        store.fetch(k, () async {
          downloads++;
          throw NetworkImageLoadException(statusCode: 500, uri: Uri());
        }),
        throwsA(isA<NetworkImageLoadException>()),
      );
      expect(store.contains(k), isFalse);
      await store.fetch(k, () async {
        downloads++;
        return Uint8List(3);
      });
      expect(downloads, 2, reason: "the failure is asked again");
    });

    test('forgets everything on clear, so it is fetched anew', () async {
      var store = ViewerPictureBytes();
      var k = key("a");
      store.hold(k);
      var downloads = 0;
      Future<Uint8List> download() async {
        downloads++;
        return Uint8List(4);
      }

      await store.fetch(k, download);
      store.clear();
      expect(store.size, 0);
      await store.fetch(k, download);
      expect(downloads, 2);
      expect(store.size, 4, reason: "still held");
    });
  });

  group('pictureBytes', () {
    VAlbumClient answering(http.Response response) => VAlbumClient(
        dataUrl: viewerDataUrl,
        token: "tok",
        httpClient: MockClient((request) async {
          expect(request.headers["Authorization"], "Bearer tok");
          return response;
        }));

    test('says a picture not made yet, with the wait', () async {
      var client =
          answering(http.Response("", 202, headers: {"retry-after": "7"}));
      await expectLater(
        client.pictureBytes("$viewerBaseUrl/a.heic?type=display"),
        throwsA(isA<ImageNotReady>().having((error) => error.retryAfter,
            "retryAfter", const Duration(seconds: 7))),
      );
    });

    test('tells a refusal and a missing picture from undecodable bytes',
        () async {
      for (var status in [403, 404, 500]) {
        Object? error;
        try {
          await answering(http.Response("", status))
              .pictureBytes("$viewerBaseUrl/a.jpg");
        } catch (e) {
          error = e;
        }
        expect(error, isA<NetworkImageLoadException>());
        expect(isUndecodable(error!), isFalse, reason: "$status");
        expect(isImageNotReady(error), isFalse, reason: "$status");
      }
    });

    test('is no undecodable picture where the server cannot be reached', () {
      expect(isUndecodable(http.ClientException("XMLHttpRequest error.")),
          isFalse);
    });
  });

  testWidgets(
      'one request for the original from opening through zooming in, out '
      'and in again', (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);
    var requests = <http.Request>[];

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));
    await click(tester);
    expect(wholePictureShown(tester), isTrue);
    await click(tester);
    await click(tester);

    expect(wholePictureShown(tester), isTrue);
    expect(fetchesOf("$viewerBaseUrl/a.jpg"), 1, reason: "$fetched");
    expect(
        requests.where((request) =>
            request.url.path.endsWith("/a.jpg") && !request.url.hasQuery),
        hasLength(1));
  });

  testWidgets(
      'a zoom asked while the original is still on its way shares its '
      'fetch', (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    var answer = Completer<void>();

    await pumpViewerHarness(tester, images[0],
        client: slowClient(answer), caller: viewerMember("bob"));
    expect(sharpPictureShown(tester), isFalse, reason: "on its way");

    // The screen-sized decode (the page and its pin) and the whole one ask
    // at once.
    await withFakeImageHttp(() async {
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
    });
    expect(find.byKey(const Key("image-picture-whole")), findsOneWidget);

    answer.complete();
    await letImagesDecode(tester);

    expect(sharpPictureShown(tester), isTrue);
    expect(wholePictureShown(tester), isTrue);
    expect(fetchesOf("$viewerBaseUrl/a.jpg"), 1, reason: "$fetched");
  });

  testWidgets('paging far and back keeps the bytes of the pinned pictures only',
      (tester) async {
    smallScreen(tester);
    var images = [for (var i = 0; i < 8; i++) viewerImagePart("p$i.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient([]), caller: viewerMember("bob"));
    // The first and its one neighbour.
    expect(viewerPictureBytes.length, 2);
    expect(viewerPictureBytes.size, 2 * transparentPixelPng.length);

    for (var i = 1; i < images.length; i++) {
      await pageViewer(tester, LogicalKeyboardKey.arrowRight);
      await letImagesDecode(tester);
      expect(viewerPictureBytes.length, lessThanOrEqualTo(3), reason: "at $i");
      expect(viewerPictureBytes.size,
          lessThanOrEqualTo(3 * transparentPixelPng.length));
    }
    for (var i = images.length - 2; i >= 0; i--) {
      await pageViewer(tester, LogicalKeyboardKey.arrowLeft);
      await letImagesDecode(tester);
      expect(viewerPictureBytes.length, lessThanOrEqualTo(3), reason: "at $i");
    }

    // Leaving the viewer lets go of all of them.
    await tester.pumpWidget(const SizedBox());
    expect(viewerPictureBytes.length, 0);
    expect(viewerPictureBytes.size, 0);
  });

  testWidgets('a display copy answered 202, then 200 on the re-ask, shows',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.heic")];
    viewerAlbum(images, rights: const ["view", "download"]);
    const display = "$viewerBaseUrl/a.heic?type=display";
    var ready = false;
    fakeImageRequests(
      requested: fetched,
      notReady: (url) => !ready && "$url" == display,
    );

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient([]), caller: viewerMember("bob"));
    expect(sharpPictureShown(tester), isFalse);
    expect(find.byType(SnackBar), findsNothing, reason: "no failure");
    var asked = fetchesOf(display);
    expect(asked, greaterThanOrEqualTo(1));

    ready = true;
    await settleViewer(tester, () => tester.pump(reAskDefault));

    expect(fetchesOf(display), greaterThan(asked));
    expect(sharpPictureShown(tester), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the reload asks for a picture not made yet anew',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.heic")];
    viewerAlbum(images, rights: const ["view", "download"]);
    const display = "$viewerBaseUrl/a.heic?type=display";
    var ready = false;
    fakeImageRequests(
      requested: fetched,
      notReady: (url) => !ready && "$url" == display,
    );

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient([]), caller: viewerMember("bob"));
    var asked = fetchesOf(display);

    ready = true;
    // What the app's reload does for the pictures, see `forgetNotReadyImages`.
    await settleViewer(tester, () async => forgetNotReadyImages());

    expect(fetchesOf(display), greaterThan(asked));
    expect(sharpPictureShown(tester), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a 500 is a failure, not undecodable bytes, and is not kept',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg"), viewerImagePart("b.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    const original = "$viewerBaseUrl/a.jpg";
    fakeImageRequests(
      requested: fetched,
      failing: (url) => "$url" == original,
    );
    var client = recordingViewerClient([]);

    await pumpViewerHarness(tester, images[0],
        client: client, caller: viewerMember("bob"));

    expect(find.text(testL10n.pictureFailedMessage), findsOneWidget);
    expect(client.undecodableOriginals, isEmpty);
    expect(fetched, isNot(contains("$original?type=display")));
    var key = (client: client, url: original);
    expect(viewerPictureBytes.contains(key), isFalse);

    // Paged away and back: asked again, nothing was kept of the failure.
    var before = fetchesOf(original);
    await pageViewer(tester, LogicalKeyboardKey.arrowRight);
    await pageViewer(tester, LogicalKeyboardKey.arrowLeft);
    await letImagesDecode(tester);
    expect(fetchesOf(original), greaterThan(before));
  });

  testWidgets(
      'an undecodable original falls back to the display copy, fetched once '
      'through a zoom', (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("wrong.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    const original = "$viewerBaseUrl/wrong.jpg";
    const display = "$original?type=display";
    fakeImageRequests(
      requested: fetched,
      undecodable: (url) => "$url" == original,
    );

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient([]), caller: viewerMember("bob"));
    await letImagesDecode(tester);
    expect(shownPictureUrl(tester), display);
    expect(sharpPictureShown(tester), isTrue);

    await click(tester);
    expect(wholePictureShown(tester), isTrue);
    expect(
        providerUrl(tester
            .widget<Image>(find.byKey(const Key("image-picture-whole")))
            .image),
        display);

    expect(fetchesOf(original), 1, reason: "$fetched");
    expect(fetchesOf(display), 1, reason: "$fetched");
  });
}
