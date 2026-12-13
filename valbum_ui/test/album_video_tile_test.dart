import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/video_view.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'album_return_test.dart' show albumStateOf, countingClient, settle;
import 'util/fake_image_http.dart';
import 'util/fake_video_player.dart';
import 'util/fixtures.dart';

/// An album with a photograph and a video, for the teaser of issue #271.
const String teaserAlbum = '''
["AlbumInfo", {"path": "", "title": "T", "subTitle": "",
 "parts": [
   ["ImagePart", {"kind": "IMAGE", "name": "a.jpg", "date": 1, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}],
   ["ImagePart", {"kind": "VIDEO", "name": "b.mp4", "date": 2, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}]
 ]}]''';

/// Where the tests of a teaser run: the test binding reports a phone, which
/// has no teaser at all.
final TargetPlatformVariant hovering =
    TargetPlatformVariant.only(TargetPlatform.linux);

/// Shows [teaserAlbum] where a pointer hovers, with a video surface that
/// takes the pointer for itself as the web's platform view does, and rests
/// a mouse on the video tile until its teaser plays.
Future<(FakeVideoPlayerPlatform, TestGesture)> playTeaser(WidgetTester tester,
    {String album = teaserAlbum, Size videoSize = const Size(100, 100)}) async {
  var platform = FakeVideoPlayerPlatform()
    ..surfaceTakesPointer = true
    ..videoSize = videoSize;
  VideoPlayerPlatform.instance = platform;

  await settle(
    tester,
    () => tester.pumpWidget(
      VAlbumApp(client: countingClient(album, <String>[])),
    ),
  );
  var mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  addTearDown(mouse.removePointer);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey("b.mp4"))));
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
  expect(find.byKey(const Key("video-teaser")), findsOneWidget,
      reason: "the teaser plays");
  return (platform, mouse);
}

/// [teaserAlbum] with its video `b.mp4` filmed 1920×1080 and stored turned
/// by [orientation] (issue #335).
String turnedVideoAlbum(String orientation) => '''
["AlbumInfo", {"path": "", "title": "T", "subTitle": "",
 "parts": [
   ["ImagePart", {"kind": "IMAGE", "name": "a.jpg", "date": 1, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}],
   ["ImagePart", {"kind": "VIDEO", "name": "b.mp4", "date": 2, "width": 1920, "height": 1080, "orientation": "$orientation", "rating": 0}]
 ]}]''';

/// The rectangle of the poster of the video tile, as drawn.
Rect posterRect(WidgetTester tester) => tester.getRect(find
    .descendant(
        of: find.byKey(const ValueKey("b.mp4")), matching: find.byType(Image))
    .first);

/// The rectangle of the playing teaser, as drawn.
Rect teaserRect(WidgetTester tester) =>
    tester.getRect(find.byKey(const Key("fake-video-surface")));

/// Expects [actual] to be [expected], to a pixel.
void expectRect(Rect actual, Rect expected, {String? reason}) {
  for (var (a, e) in [
    (actual.left, expected.left),
    (actual.top, expected.top),
    (actual.right, expected.right),
    (actual.bottom, expected.bottom),
  ]) {
    expect(a, closeTo(e, 1), reason: "$actual vs. $expected. ${reason ?? ""}");
  }
}

void main() {
  testWidgets('video tiles carry a play mark, image tiles do not',
      (tester) async {
    const album = '''
["AlbumInfo", {"path": "", "title": "T", "subTitle": "",
 "parts": [
   ["ImagePart", {"kind": "IMAGE", "name": "a.jpg", "date": 1, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}],
   ["ImagePart", {"kind": "VIDEO", "name": "b.mp4", "date": 2, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}],
   ["ImagePart", {"kind": "QUICKTIME", "name": "c.mov", "date": 3, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}]
 ]}]''';
    await withFakeImageHttp(() async {
      await tester.pumpWidget(VAlbumApp(client: clientReturning(album)));
      await tester.pumpAndSettle();
    });
    expect(find.byType(Image), findsNWidgets(3));
    expect(find.byKey(const Key("video-indicator")), findsNWidgets(2));
  });

  testWidgets('a video tile carries its teaser, an image tile does not',
      (tester) async {
    // The composition of issue #75: every video tile is one that *could* play
    // its teaser, and it knows which teaser is its own. Whether it really
    // plays one is the platform's word, see `video_teaser_test.dart`.
    const album = '''
["AlbumInfo", {"path": "", "title": "T", "subTitle": "",
 "parts": [
   ["ImagePart", {"kind": "IMAGE", "name": "a.jpg", "date": 1, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}],
   ["ImagePart", {"kind": "VIDEO", "name": "b.mp4", "date": 2, "width": 300, "height": 200, "orientation": "IDENTITY", "rating": 0}]
 ]}]''';
    await withFakeImageHttp(() async {
      await tester.pumpWidget(VAlbumApp(client: clientReturning(album)));
      await tester.pumpAndSettle();
    });

    var teasers = tester.widgetList<VideoTeaser>(find.byType(VideoTeaser));
    expect(teasers, hasLength(1), reason: "one video, one teaser");
    expect(
      teasers.single.teaserUrl,
      "http://server/valbum/data/b.mp4?type=teaser",
    );
    expect(teasers.single.probeTeaser, isNotNull);
  });

  testWidgets('a click on a playing teaser opens the viewer, as on the poster',
      (tester) async {
    // Issue #271: on the web the teaser is a platform view, which took the
    // click for itself, and the viewer never opened.
    var (platform, mouse) = await playTeaser(tester);
    var teaser = platform.lastPlayerId;

    await settle(tester, () async {
      await mouse.down(tester.getCenter(find.byKey(const ValueKey("b.mp4"))));
      await mouse.up();
    });

    expect(platform.surfaceTaps, 0, reason: "the tile takes the click");
    expect(find.byType(ImageView), findsOneWidget, reason: "the viewer");
    expect(find.byType(VideoView), findsOneWidget);
    // The teaser is released: its player is gone, nothing of it is left on
    // the album beneath the viewer.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(platform.disposedIds, contains(teaser));
    expect(
      find.byKey(const Key("video-teaser"), skipOffstage: false),
      findsNothing,
    );
  }, variant: hovering);

  testWidgets('a long press on a playing teaser is the long press of the tile',
      (tester) async {
    var (platform, mouse) = await playTeaser(tester);
    var teaser = platform.lastPlayerId;
    var album = albumStateOf(tester);
    expect(album.selectMode || album.editMode, isFalse);

    await settle(tester, () async {
      await mouse.down(tester.getCenter(find.byKey(const ValueKey("b.mp4"))));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await mouse.up();
    });

    expect(album.selectMode || album.editMode, isTrue,
        reason: "the tile's long press, not the teaser's");
    expect(find.byType(ImageView), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(platform.disposedIds, contains(teaser),
        reason: "no teaser while the album is worked on");
  }, variant: hovering);

  testWidgets('the teaser of a video turned right is turned like its poster',
      (tester) async {
    await playTeaser(tester,
        album: turnedVideoAlbum("ROT_R"), videoSize: const Size(1920, 1080));
    var poster = posterRect(tester);
    expect(poster.height, greaterThan(poster.width),
        reason: "the poster stands upright");
    var teaser = teaserRect(tester);
    expect(teaser.height, greaterThan(teaser.width),
        reason: "the teaser stands upright as well");
    expectRect(teaser, poster, reason: "the teaser covers the poster");
  }, variant: hovering);

  testWidgets('a video turned in the edit mode and saved teases turned',
      (tester) async {
    String onlyVideo(String orientation) => '''
["AlbumInfo", {"path": "", "title": "T", "subTitle": "",
 "parts": [
   ["ImagePart", {"kind": "VIDEO", "name": "b.mp4", "date": 2, "width": 1920, "height": 1080, "orientation": "$orientation", "rating": 0}]
 ]}]''';
    var stored = onlyVideo("IDENTITY");
    var client = clientHandling((request) {
      if (request.method == "PUT") {
        stored = onlyVideo("ROT_R");
        return http.Response("", 200);
      }
      return http.Response(stored, 200,
          headers: {"content-type": "application/json; charset=utf-8"});
    });
    var platform = FakeVideoPlayerPlatform()
      ..videoSize = const Size(1920, 1080);
    VideoPlayerPlatform.instance = platform;

    await settle(tester, () => tester.pumpWidget(VAlbumApp(client: client)));
    await settle(
        tester, () => tester.longPress(find.byKey(const ValueKey("b.mp4"))));
    await settle(tester, () => tester.tap(find.byIcon(Icons.rotate_right)));
    await settle(tester, () => tester.tap(find.byIcon(Icons.save)));
    expect(find.byIcon(Icons.save), findsNothing, reason: "the edit ended");

    var mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey("b.mp4"))));
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.byKey(const Key("video-teaser")), findsOneWidget,
        reason: "the teaser plays");
    var poster = posterRect(tester);
    expect(poster.height, greaterThan(poster.width));
    expectRect(teaserRect(tester), poster,
        reason: "the teaser is turned with its tile");
  }, variant: hovering);
}
