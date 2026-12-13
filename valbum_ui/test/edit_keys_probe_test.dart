/// Probe of issue #325: the keys composed with what was there before — an
/// edit with unsaved changes that Escape asks about, a photo's menu that
/// keeps the keys to itself, and the search page, which Escape leaves by its
/// back arrow like every other page.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart' hide ratingOf;
import 'package:valbum_ui/resource.dart';

import 'edit_keys_test.dart';
import 'tile_keys_test.dart' show desk, press;
import 'util/photo_space.dart';

void main() {
  testWidgets(
      'Escape on an edit with changes asks; Escape on the question keeps '
      'the edit and its changes', (tester) async {
    await editTrip(tester, PhotoSpace());
    await type(tester, "2");
    expect(ratingOf(tester, "a.jpg"), 2);
    expect(albumState(tester).dirty, isTrue);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(Dialog), findsOneWidget,
        reason: "Unsaved changes are asked about.");
    await press(tester, LogicalKeyboardKey.escape);

    expect(find.byType(Dialog), findsNothing);
    expect(find.byKey(const Key("edit-cancel")), findsOneWidget,
        reason: "Still editing.");
    expect(ratingOf(tester, "a.jpg"), 2);
    expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    // And the keys act again, the question gone.
    await type(tester, "r");
    expect(orientationOf(tester, "a.jpg"), right);
  });

  testWidgets('while a photo\'s menu is open the keys of the edit do nothing',
      (tester) async {
    await editTrip(tester, PhotoSpace());
    await tester.tap(find.descendant(
        of: tileOf("a.jpg"), matching: find.byKey(const Key("tile-menu"))));
    await settle(tester);
    expect(menuOpen(), isTrue);

    await type(tester, "r");
    await type(tester, "2");
    expect(orientationOf(tester, "a.jpg"), Orientation.identity);
    expect(ratingOf(tester, "a.jpg"), 0);

    await press(tester, LogicalKeyboardKey.escape);
    expect(menuOpen(), isFalse);
    expect(find.byKey(const Key("edit-cancel")), findsOneWidget,
        reason: "Escape closed the menu alone.");
  });

  testWidgets('Escape on the search page goes back to where it was opened',
      (tester) async {
    desk(tester);
    var delegate = await openSpace(
        tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
    delegate.go(const SearchRoute(["trip"]));
    await settle(tester);
    expect(routeOf(tester), const SearchRoute(["trip"]));

    await press(tester, LogicalKeyboardKey.escape);
    expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
  });
}
