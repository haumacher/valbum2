/// Probe of issue #320: the slider of the cut is held through every kind of
/// answer — also one that finds nothing, which shows another page than the
/// photos found, and the photos coming back after it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/search_view.dart';

import 'search_similarity_cut_test.dart'
    show CutSpace, scored, searchByContent, slider;
import 'search_view_test.dart' show pumpRoute, settle;

/// A search that finds nothing.
const String nothing = '["AlbumInfo",{"kind":"SEARCH","parts":[],'
    '"rights":[{"name":"view"}]}]';

void main() {
  testWidgets(
      'the slider held survives an answer that finds nothing, and the '
      'photos coming back', (tester) async {
    var space = CutSpace()..searchAnswer = scored;
    await pumpRoute(tester, space, const SearchRoute([]));
    await searchByContent(tester, "sea");
    await tester.tap(find.byKey(const Key("search-similarity")));
    await settle(tester);
    slider(tester).onChangeEnd!(0.5);
    await settle(tester);
    var sliderKey = find.byKey(const Key("search-similarity-slider"));
    var held = tester.state(sliderKey);
    var searches = space.posts("search").length;

    var drag = await tester.startGesture(tester.getCenter(sliderKey));
    await tester.pump();

    // Up: the cut is above every photo, the server finds nothing.
    space.searchAnswer = nothing;
    await drag.moveBy(const Offset(120, 0));
    await tester.pump();
    var high = slider(tester).value;
    expect(high, greaterThan(0.5));
    await tester.pump(cutDelay);
    await settle(tester);
    expect(space.posts("search").length, searches + 1);
    expect(find.byKey(const ValueKey("2021 Sea/late.jpg")), findsNothing);
    expect(find.byKey(const Key("search-similarity-panel")), findsOneWidget,
        reason: "A search finding nothing keeps the slider that caused it.");
    expect(tester.state(sliderKey), same(held));
    expect(slider(tester).value, high);

    // Down again with the same gesture: the photos come back.
    space.searchAnswer = scored;
    await drag.moveBy(const Offset(-240, 0));
    await tester.pump();
    var low = slider(tester).value;
    expect(low, lessThan(0.5), reason: "The drag is still alive.");
    await tester.pump(cutDelay);
    await settle(tester);
    expect(space.posts("search").length, searches + 2);
    expect(space.lastCut, (low * 100).round() / 100);
    expect(find.byKey(const ValueKey("2021 Sea/late.jpg")), findsOneWidget);
    expect(tester.state(sliderKey), same(held));
    expect(slider(tester).value, low);
    await drag.up();
    await settle(tester);
    expect(space.posts("search").length, searches + 2);
  });
}
