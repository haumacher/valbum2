/// Probe of issue #327: what a thumbnail's menu wrote at once composed with
/// what was there before — the edit mode entered afterwards saves an album
/// that still holds it, and a refused write from a search result is put back
/// with the reason.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'photo_menu_test.dart' show MenuSpace, albumState, photoIn, tapEntry;
import 'util/l10n.dart';
import 'util/photo_space.dart';

void main() {
  testWidgets('an edit saved afterwards keeps what the menu wrote at once',
      (tester) async {
    var space = MenuSpace();
    await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));

    await rightClick(tester, "a.jpg");
    await tapEntry(tester, "tile-context-rate-very-good");
    await rightClick(tester, "a.jpg");
    await tapEntry(tester, "tile-context-turn-right");
    expect(space.puts, hasLength(2));
    var turned = photoIn(space.lastWritten, "a.jpg").orientation;

    // The edit mode, the photo selected rated there, saved.
    await longPressOn(tester, "b.jpg");
    await tester.tap(find.descendant(
        of: tileOf("b.jpg"), matching: find.byKey(const Key("rating-good"))));
    await settle(tester);
    expect(albumState(tester).dirty, isTrue);
    await tester.tap(find.byTooltip(testL10n.save));
    await settle(tester);

    expect(space.puts, hasLength(3));
    var saved = space.lastWritten;
    expect(photoIn(saved, "a.jpg").rating, 2);
    expect(photoIn(saved, "a.jpg").orientation, turned);
    expect(photoIn(saved, "b.jpg").rating, 1);
    expect(photoIn(saved, "c.jpg").rating, 0);
  });

  testWidgets(
      'cancelling an edit entered afterwards leaves what the menu wrote',
      (tester) async {
    var space = MenuSpace();
    await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
    await rightClick(tester, "a.jpg");
    await tapEntry(tester, "tile-context-rate-very-good");

    await longPressOn(tester, "b.jpg");
    await tester.tap(find.byKey(const Key("edit-cancel")));
    await settle(tester);

    expect(space.puts, hasLength(1));
    await rightClick(tester, "a.jpg");
    expect(
        tester
            .widget<IconButton>(
                find.byKey(const Key("tile-context-rate-very-good")))
            .isSelected,
        isTrue,
        reason: "The rating written at once is no part of the edit.");
  });

  testWidgets('a refused turn of a search result is put back, with the reason',
      (tester) async {
    var space = MenuSpace(refusal: "The album is read-only.");
    await openSpace(tester, space, const SearchRoute([]));
    await chooseAnne(tester);
    var before = tester.getSize(tileOf("trip/a.jpg"));

    await rightClick(tester, "trip/a.jpg");
    await tapEntry(tester, "tile-context-turn-right");

    expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
    expect(find.text("The album is read-only."), findsOneWidget);
    expect(tester.getSize(tileOf("trip/a.jpg")), before,
        reason: "The tile lies as the server holds it.");
    expect(
        find.descendant(
            of: tileOf("trip/a.jpg"), matching: find.byType(RotatedBox)),
        findsNothing);
  });
}
