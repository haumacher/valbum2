/// Probe of issue #343's rule "a picture's bytes are fetched once": whatever
/// asks for another decode of a picture the viewer holds — a window resized
/// across a decode step, a device turned, a zoom on a neighbour paged to and
/// back — reads the bytes that are there and sends no request.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/image_view.dart';

import 'util/viewer_harness.dart';
import 'viewer_pin_test.dart' show sharpPictureShown;

void main() {
  late List<String> fetched;
  setUp(() {
    fetched = [];
    withEmptyImageCache();
  });

  int fetchesOf(String name) =>
      fetched.where((each) => each == "$viewerBaseUrl/$name").length;

  Future<void> resize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await settleViewer(tester, () async {});
    await letImagesDecode(tester);
  }

  testWidgets('a window resized and turned decodes anew from the same bytes',
      (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var images = [viewerImagePart("a.jpg"), viewerImagePart("b.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(<http.Request>[]),
        caller: viewerMember("bob"));
    expect(sharpPictureShown(tester), isTrue);

    for (var size in const [
      Size(1500, 1100),
      Size(600, 1300),
      Size(320, 240),
      Size(1900, 1000),
    ]) {
      await resize(tester, size);
      expect(sharpPictureShown(tester), isTrue, reason: "at $size");
    }

    expect(fetchesOf("a.jpg"), 1, reason: "$fetched");
    expect(fetchesOf("b.jpg"), 1, reason: "the neighbour, fetched ahead once");
  });

  testWidgets('zooming on a neighbour paged to, and back, fetches each once',
      (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var images = [viewerImagePart("a.jpg"), viewerImagePart("b.jpg")];
    viewerAlbum(images, rights: const ["view", "download"]);
    fakeImageRequests(requested: fetched);

    await pumpViewerHarness(tester, images[0],
        client: recordingViewerClient(<http.Request>[]),
        caller: viewerMember("bob"));
    Future<void> click() =>
        settleViewer(tester, () => tester.tapAt(const Offset(400, 300)));

    for (var round = 0; round < 2; round++) {
      await click(); // in
      await letImagesDecode(tester);
      await click(); // out
      await pageViewer(tester, LogicalKeyboardKey.arrowRight);
      await letImagesDecode(tester);
      expect(tester.state<ImageViewState>(find.byType(ImageView)).part.name,
          "b.jpg");
      await click();
      await letImagesDecode(tester);
      await click();
      await pageViewer(tester, LogicalKeyboardKey.arrowLeft);
      await letImagesDecode(tester);
    }

    expect(fetchesOf("a.jpg"), 1, reason: "$fetched");
    expect(fetchesOf("b.jpg"), 1, reason: "$fetched");
  });
}
