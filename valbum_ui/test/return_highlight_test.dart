/// The keyboard's highlight on the way back to a grid (the author's report:
/// "When drilling up from a group we directly land in the album (OK) - but
/// the cursor is at the wrong image - not on the image (or group) you are
/// drilling up from. Same if you move to next/prev images in full-width."):
/// it stands on the tile of what the page above showed last.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'edit_keys_test.dart' show groupSpace;
import 'tile_keys_test.dart' show desk, highlighted, press;
import 'util/photo_space.dart';

void main() {
  /// The album `trip` with the highlight shown on `a.jpg`.
  Future<void> standOnA(WidgetTester tester) async {
    desk(tester);
    await openSpace(tester, groupSpace(), const ListingOrAlbumRoute(["trip"]));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(highlighted(tester), "a.jpg");
  }

  testWidgets('paging in the viewer moves the highlight along', (tester) async {
    await standOnA(tester);
    await press(tester, LogicalKeyboardKey.enter);
    expect(routeOf(tester), const ImageRoute(["trip"], "a.jpg"));
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(routeOf(tester), const ImageRoute(["trip"], "c.jpg"));
    await press(tester, LogicalKeyboardKey.escape);
    expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    expect(highlighted(tester), "c.jpg");
  });

  testWidgets('the way up from a group lands on the group', (tester) async {
    await standOnA(tester);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(routeOf(tester), const ImageRoute(["trip"], "g1.jpg"));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(routeOf(tester), const AlternativesRoute(["trip"], "g1.jpg"));
    await press(tester, LogicalKeyboardKey.escape);
    expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    expect(highlighted(tester), "g1.jpg");
  });

  testWidgets('the way up from a member of a group lands on the group',
      (tester) async {
    await standOnA(tester);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    // On the group's page: to the second member, into its viewer, and up
    // until the album is shown again.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(routeOf(tester), const MemberRoute(["trip"], "g1.jpg", "g2.jpg"));
    for (var n = 0; n < 3 && routeOf(tester) is! ListingOrAlbumRoute; n++) {
      await press(tester, LogicalKeyboardKey.escape);
    }
    expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    expect(highlighted(tester), "g1.jpg");
  });

  testWidgets("paging among a group's members moves its page's highlight",
      (tester) async {
    desk(tester);
    await openSpace(
        tester, groupSpace(), const AlternativesRoute(["trip"], "g1.jpg"));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(highlighted(tester), "g1.jpg");
    await press(tester, LogicalKeyboardKey.enter);
    expect(routeOf(tester), const MemberRoute(["trip"], "g1.jpg", "g1.jpg"));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(routeOf(tester), const MemberRoute(["trip"], "g1.jpg", "g2.jpg"));
    await press(tester, LogicalKeyboardKey.escape);
    if (routeOf(tester) is AlternativesRoute) {
      expect(highlighted(tester), "g2.jpg");
    } else {
      // The way up of a member leads to the album: the group's tile.
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    }
  });

  testWidgets('a click, then paging: the first arrow starts at the last photo',
      (tester) async {
    desk(tester);
    await openSpace(tester, groupSpace(), const ListingOrAlbumRoute(["trip"]));
    await tester.tap(tileOf("a.jpg"));
    await settle(tester);
    expect(routeOf(tester), const ImageRoute(["trip"], "a.jpg"));
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.escape);
    expect(highlighted(tester), isNull, reason: "no key was used on the grid");
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(highlighted(tester), "c.jpg");
  });
}
