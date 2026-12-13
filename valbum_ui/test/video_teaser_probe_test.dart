/// Probe of issue #335: the teaser on hover covers the poster under every
/// orientation a video can be stored with — the quarter turns left and the
/// two transposed ones included — not only under the one that was reported.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/client.dart';
import 'package:valbum_ui/resource.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'util/fake_video_player.dart';
import 'video_teaser_test.dart' show FakeProbe, hover, pumpTile;

void main() {
  const quarterTurns = {
    Orientation.rotL,
    Orientation.rotR,
    Orientation.rotLFlipV,
    Orientation.rotLFlipH,
  };

  for (var orientation in Orientation.values) {
    testWidgets('a teaser stored $orientation covers its poster',
        (tester) async {
      VideoPlayerPlatform.instance = FakeVideoPlayerPlatform()
        ..videoSize = const Size(1920, 1080);
      var upright = quarterTurns.contains(orientation);
      var tile = upright ? const Size(112.5, 200) : const Size(200, 112.5);
      await pumpTile(tester,
          probe: FakeProbe([const RenditionState(RenditionStatus.ready)]),
          tile: tile,
          orientation: orientation);
      await hover(tester);

      var poster = tester.getRect(find.byKey(const Key("the-poster")));
      var teaser = tester.getRect(find.byKey(const Key("fake-video-surface")));
      expect(teaser.width, closeTo(poster.width, 0.5));
      expect(teaser.height, closeTo(poster.height, 0.5));
      expect(teaser.center.dx, closeTo(poster.center.dx, 0.5));
      expect(teaser.center.dy, closeTo(poster.center.dy, 0.5));
      expect(teaser.height > teaser.width, upright);
    });
  }
}
