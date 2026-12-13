/// Probe of issue #322: the rows of the viewer's ⋮ composed with what was
/// there before — a photo found by a search whose album refuses the write,
/// an edit session whose buffer takes the change, and turns that add up.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';

import 'photo_menu_test.dart';
import 'util/photo_space.dart';

void main() {
  testWidgets(
      'a refused visibility of a photo found by a search is put back, with '
      'the reason', (tester) async {
    var space = MenuSpace(refusal: "The album is read-only.");
    await openSpace(tester, space, const SearchRoute([]));
    await chooseAnne(tester);
    await tester.tap(tileOf("trip/a.jpg"));
    await settle(tester);

    await openViewerMenu(tester);
    var before = {
      for (var level in ["public", "members", "private"])
        level: highlighted(tester, "viewer-privacy-$level"),
    };
    expect(before.values.where((on) => on), hasLength(1));
    var target = before["private"]! ? "public" : "private";
    await tapEntry(tester, "viewer-privacy-$target");

    expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/",
        reason: "Written into the album the photo lies in.");
    expect(find.text("The album is read-only."), findsOneWidget);
    await openViewerMenu(tester);
    for (var level in before.keys) {
      expect(highlighted(tester, "viewer-privacy-$level"), before[level],
          reason: "$level: as the server holds it.");
    }
  });

  testWidgets('in an edit session the rows go into the buffer, not the server',
      (tester) async {
    var space = MenuSpace();
    var delegate =
        await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
    await longPressOn(tester, "a.jpg");
    expect(albumState(tester).dirty, isFalse);

    delegate.go(const ImageRoute(["trip"], "b.jpg"));
    await settle(tester);
    await openViewerMenu(tester);
    await tapEntry(tester, "viewer-rate-good");
    await openViewerMenu(tester);
    expect(highlighted(tester, "viewer-rate-good"), isTrue);
    await tapEntry(tester, "viewer-turn-right");

    expect(space.puts, isEmpty, reason: "Saved with the album, not before.");
    delegate.go(const ListingOrAlbumRoute(["trip"]));
    await settle(tester);
    var state = albumState(tester);
    expect(state.dirty, isTrue);
    var edited = photoIn(state.widget.album, "b.jpg");
    expect(edited.rating, 1);
    expect(edited.orientation, isNot(Orientation.identity));
    expect(photoIn(state.widget.album, "a.jpg").rating, 0);
  });

  testWidgets('four turns to the right written at once come round',
      (tester) async {
    var space = MenuSpace();
    await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));
    var seen = <Orientation>[];
    for (var i = 0; i < 4; i++) {
      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-turn-right");
      seen.add(photoIn(space.lastWritten, "a.jpg").orientation);
    }
    expect(space.puts, hasLength(4));
    expect(seen.toSet(), hasLength(4), reason: "Each turn starts at the last.");
    expect(seen.last, Orientation.identity);
  });
}
