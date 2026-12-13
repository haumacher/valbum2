/// The viewer decodes a picture for the screen, and whole only when it is
/// zoomed beyond that (issue #343).
///
/// It used to decode every original at full size: a 24-megapixel JPEG is
/// 96 MB of pixels and took seconds to appear, on a screen that shows a
/// fraction of them. Now the original (or the display rendition) is decoded at
/// the size it fills the screen with, in device pixels; zooming in beyond what
/// that resolves decodes it whole once, and the screen-sized picture stays
/// until the whole one is there.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/image_view.dart';
import 'package:valbum_ui/viewer_picture.dart';
import 'package:valbum_ui/resource.dart';
import 'package:valbum_ui/thumbnails.dart';

import 'util/viewer_harness.dart';
import 'viewer_pin_test.dart' show sharpPictureShown;

late List<http.Request> requests;
late List<String> fetched;

/// How often [url] was fetched by the platform.
int fetchesOf(String url) => fetched.where((each) => each == url).length;

/// A photograph of [width] x [height] pixels, turned by [orientation].
ImagePart photo(
  int width,
  int height, {
  Orientation orientation = Orientation.identity,
  Crop? crop,
}) =>
    ImagePart(
      name: "p.jpg",
      kind: ImageKind.image,
      width: width,
      height: height,
      orientation: orientation,
      crop: crop,
    );

/// A screen of 800 x 600 logical pixels at a device pixel ratio of 1: the
/// pictures of the harness (2000 x 1000) are larger than it.
void smallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Whether the whole picture of a zoom is painted over the screen-sized one.
bool wholePictureShown(WidgetTester tester) => tester.any(find.descendant(
      of: find.byKey(const Key("image-picture-whole")),
      matching: find.byType(RawImage),
    ));

/// The provider of the whole picture a zoom asked for.
ImageProvider zoomedProvider(WidgetTester tester) =>
    tester.widget<Image>(find.byKey(const Key("image-picture-whole"))).image;

void main() {
  setUp(() {
    withEmptyImageCache();
    requests = [];
    fetched = [];
  });

  group('screenDecodeSize', () {
    // 1024 x 768 at 2 is 2048 x 1536 device pixels, steps of 256 both.
    const screen = Size(1024, 768);

    test('fits the picture into the screen in device pixels', () {
      var size = screenDecodeSize(photo(6000, 4000), screen, 2)!;
      expect(size.width, 2048);
      expect(size.height, lessThanOrEqualTo(1536));
      expect(size.height, closeTo(2048 * 4000 / 6000, 1));
    });

    test('takes the device pixel ratio into account', () {
      var one = screenDecodeSize(photo(6000, 4000), screen, 1)!;
      var two = screenDecodeSize(photo(6000, 4000), screen, 2)!;
      expect(one.width, 1024);
      expect(two.width, 2 * one.width);
    });

    test('meets the height with a portrait', () {
      var size = screenDecodeSize(photo(4000, 6000), screen, 2)!;
      expect(size.height, 1536);
      expect(size.width, 1024);
    });

    test('swaps the sides of a turned photograph, in the frame of the file',
        () {
      // Stored 6000 x 4000, shown turned: a portrait of 4000 x 6000 on the
      // screen, meeting its height. In the file that is the width.
      var size = screenDecodeSize(
          photo(6000, 4000, orientation: Orientation.rotR), screen, 2)!;
      expect(size.width, 1536);
      expect(size.height, 1024);
    });

    test('is nothing for a picture not larger than the screen', () {
      expect(screenDecodeSize(photo(2000, 1500), screen, 1), isNotNull);
      expect(screenDecodeSize(photo(2000, 1500), screen, 2), isNull);
      expect(screenDecodeSize(photo(1000, 500), screen, 1), isNull);
      // A picture whose size is not known is decoded as it is.
      expect(screenDecodeSize(photo(0, 0), screen, 1), isNull);
    });

    test('rounds the screen up to the next step', () {
      var size = screenDecodeSize(photo(6000, 4000), const Size(1000, 700), 1)!;
      expect(size.width, 1024);
      // A window a few pixels wider asks for the same decode.
      expect(
          screenDecodeSize(photo(6000, 4000), const Size(1010, 710), 1), size);
    });

    test('decodes a cropped photograph so that its region fills the screen',
        () {
      // Half of the width and half of the height: the region is 3000 x 2000
      // and meets the screen's 2048, so the whole file is decoded at twice.
      var size = screenDecodeSize(
          photo(6000, 4000, crop: Crop(x: 0, y: 0, w: 0.5, h: 0.5)),
          screen,
          2)!;
      expect(size.width, 4096);
      expect(size.width, lessThan(6000));
    });
  });

  testWidgets('the viewer decodes the original for the screen', (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));

    var shown = shownPicture(tester) as ResizeImage;
    expect(shownPictureUrl(tester), "$viewerBaseUrl/a.jpg");
    // 800 x 600 rounded up to 1024 x 768; 2000 x 1000 fitted into it.
    expect(shown.width, 1024);
    expect(shown.height, lessThanOrEqualTo(768));
    expect(shown.policy, ResizeImagePolicy.fit);
    expect(shown.allowUpscaling, isFalse);
    expect(sharpPictureShown(tester), isTrue);
    expect(find.byKey(const Key("image-picture-whole")), findsNothing);
    expect(fetchesOf("$viewerBaseUrl/a.jpg"), 1);
  });

  testWidgets('a large screen decodes the picture whole', (tester) async {
    // The test's screen: 800 x 600 at 3, larger than 2000 x 1000.
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));

    expect(shownPicture(tester), isA<ViewerImage>());
  });

  testWidgets(
      'zooming in decodes the whole picture from the bytes at hand, and the '
      'screen-sized one stays meanwhile', (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    const original = "$viewerBaseUrl/a.jpg";
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));
    expect(sharpPictureShown(tester), isTrue);

    // A click zooms to the pixel-by-pixel display: 2.5 times the fitted one,
    // beyond what 1024 pixels resolve. The whole decode has not delivered
    // its frame yet — that takes the real event loop, see `letImagesDecode`.
    await withFakeImageHttp(() async {
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
    });

    expect(zoomedProvider(tester), isA<ViewerImage>());
    expect(providerUrl(zoomedProvider(tester)), original);
    expect(wholePictureShown(tester), isFalse,
        reason: "the whole picture is still being decoded");
    expect(sharpPictureShown(tester), isTrue,
        reason: "the screen-sized picture stays on the screen");

    await letImagesDecode(tester);
    expect(wholePictureShown(tester), isTrue);
    expect(fetchesOf(original), 1,
        reason: "decoded from the bytes of the first fetch: $fetched");
  });

  testWidgets('zoomed out and in again, nothing is decoded anew',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    const original = "$viewerBaseUrl/a.jpg";
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));
    expect(fetchesOf(original), 1);

    await settleViewer(tester, () => tester.tapAt(const Offset(400, 300)));
    expect(wholePictureShown(tester), isTrue);
    expect(fetchesOf(original), 1, reason: "no request for the zoom");

    // Out to the fitted picture, and in again.
    await settleViewer(tester, () => tester.tapAt(const Offset(400, 300)));
    await settleViewer(tester, () => tester.tapAt(const Offset(400, 300)));

    expect(wholePictureShown(tester), isTrue);
    expect(sharpPictureShown(tester), isTrue);
    expect(fetchesOf(original), 1, reason: "$fetched");
  });

  testWidgets('a zoom the screen-sized picture resolves decodes nothing more',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));

    // One step of the wheel: 1.2 times the fitted 0.4 is 0.48, still below
    // the 0.512 the decode has.
    var center = tester.getCenter(find.byKey(const Key("image-picture")));
    await settleViewer(tester, () async {
      var pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 1)));
    });

    expect(find.byKey(const Key("image-picture-whole")), findsNothing);
    expect(fetchesOf("$viewerBaseUrl/a.jpg"), 1);
  });

  testWidgets('the prefetched neighbour is the picture shown', (tester) async {
    smallScreen(tester);
    var images = [
      viewerImagePart("a.jpg"),
      viewerImagePart("b.jpg"),
      viewerImagePart("c.jpg"),
    ];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));
    expect(fetchesOf("$viewerBaseUrl/b.jpg"), 1);

    await pageViewer(tester, LogicalKeyboardKey.arrowRight);

    // Painted in the very first frame of the page: the same cache entry.
    expect(shownPicture(tester), isA<ResizeImage>());
    expect(shownPictureUrl(tester), "$viewerBaseUrl/b.jpg");
    expect(sharpPictureShown(tester), isTrue);
    await letImagesDecode(tester);
    expect(fetchesOf("$viewerBaseUrl/b.jpg"), 1, reason: "$fetched");
  });

  testWidgets('a HEIC is decoded for the screen from its display rendition',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.heic")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), caller: viewerMember("bob"));

    expect(shownPicture(tester), isA<ResizeImage>());
    expect(shownPictureUrl(tester), "$viewerBaseUrl/a.heic?type=display");
    expect(sharpPictureShown(tester), isTrue);
    expect(fetched, isNot(contains("$viewerBaseUrl/a.heic")));
  });

  testWidgets('a caller without download is shown the preview as it is',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("a.jpg")];
    viewerAlbum(images, rights: const ["view"]);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(requests), share: viewerShareSession());

    expect(shownPicture(tester), isA<ThumbnailImage>());
    expect(shownPictureUrl(tester), "$viewerBaseUrl/a.jpg?type=tn");

    // Zoomed in, there is nothing larger to decode.
    await settleViewer(tester, () => tester.tapAt(const Offset(400, 300)));
    expect(find.byKey(const Key("image-picture-whole")), findsNothing);
  });

  testWidgets('an undecodable original falls back to the display rendition',
      (tester) async {
    smallScreen(tester);
    var images = [viewerImagePart("wrong.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(
      requested: fetched,
      undecodable: (url) =>
          url.path.endsWith("/wrong.jpg") && url.query.isEmpty,
    );
    var client = recordingViewerClient(requests);

    await pumpViewerHarness(tester, images[0],
        client: client, caller: viewerMember("bob"));
    await letImagesDecode(tester);

    expect(shownPicture(tester), isA<ResizeImage>());
    expect(shownPictureUrl(tester), "$viewerBaseUrl/wrong.jpg?type=display");
    expect(sharpPictureShown(tester), isTrue);
    expect(client.undecodableOriginals, {"$viewerBaseUrl/wrong.jpg"});
    expect(fetchesOf("$viewerBaseUrl/wrong.jpg"), 1, reason: "$fetched");
  });
}
