/// The photo's menu of a tile, reached as a finger reaches it (issue #322):
/// the ⋮ on the tile of the edit mode or the inbox.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_image_http.dart';

/// Opens the photo's menu of [tile] by the ⋮ on it.
Future<void> openPhotoMenu(WidgetTester tester, Finder tile) =>
    withFakeImageHttp(() async {
      var button = find.descendant(
          of: tile, matching: find.byKey(const Key("tile-menu")));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    });

/// Taps the entry (or the row's button) of the open photo's menu keyed
/// [key], scrolled into view first: a long menu scrolls on the test's small
/// screen.
Future<void> tapPhotoMenuEntry(WidgetTester tester, String key) =>
    withFakeImageHttp(() async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    });

/// Opens the photo's menu of [tile] by its ⋮ and taps `<prefix>-<id>`.
Future<void> tapTileMenu(
  WidgetTester tester,
  Finder tile,
  String id, {
  String prefix = "tile-context",
}) async {
  await openPhotoMenu(tester, tile);
  await tapPhotoMenuEntry(tester, "$prefix-$id");
}
