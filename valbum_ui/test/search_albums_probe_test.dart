/// Probe of issue #332: the way back from an album the search found, where
/// the album's address is opened afresh (a reload, a link pasted) and where
/// the search went on between two albums opened from it.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/page_app_bar.dart' show WayBackButton;

import 'search_albums_test.dart';
import 'search_view_test.dart' show pumpRoute, settle;

void main() {
  testWidgets(
      'the address of an album found, opened afresh, shows the album and '
      'goes back to the search', (tester) async {
    tall(tester);
    var delegate = await pumpRoute(tester, AlbumSpace(),
        const ListingOrAlbumRoute(["2020 Trip"], searchedFrom: []));
    expect(tester.takeException(), isNull);
    expect(find.byType(AlbumContent), findsOneWidget,
        reason: "The album itself, not the search.");
    expect(find.byKey(const Key("search-text")), findsNothing);

    await tester.tap(find.byType(WayBackButton).last);
    await settle(tester);
    expect(delegate.currentConfiguration, const SearchRoute([]));
    expect(find.byKey(const Key("search-text")), findsOneWidget);
    expect(albumRow, findsNothing, reason: "Nothing was searched yet.");
  });

  testWidgets('the search goes on after the way back, and finds its way again',
      (tester) async {
    tall(tester);
    var space = AlbumSpace();
    var delegate = await pumpRoute(tester, space, const SearchRoute([]));
    await type(tester, "trip");
    await tester.tap(tripTile);
    await settle(tester);
    await tester.tap(find.byType(WayBackButton).last);
    await settle(tester);
    expect(delegate.currentConfiguration, isA<SearchRoute>());

    // Another text: the row goes with it.
    await type(tester, "nothing like it");
    expect(albumRow, findsNothing);
    await type(tester, "trip");
    expect(tripTile, findsOneWidget);

    await tester.tap(tripTile);
    await settle(tester);
    expect(delegate.currentConfiguration,
        const ListingOrAlbumRoute(["2020 Trip"], searchedFrom: []));
    await tester.tap(find.byType(WayBackButton).last);
    await settle(tester);
    expect(delegate.currentConfiguration, isA<SearchRoute>());
    expect(
        tester
            .widget<TextField>(find.byKey(const Key("search-text")))
            .controller!
            .text,
        "trip");
    expect(tripTile, findsOneWidget);
  });
}
