/// Probe of issue #333: the tidied search page composed with what the page
/// did before — a criterion turned into "not" stays among the chosen ones,
/// "Reload" asks the same search again, and the select mode gives the page
/// back as it was, Escape leaving the mode alone.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'search_page_test.dart';
import 'search_select_test.dart' show SelectSpace;
import 'search_view_test.dart'
    show chooseAnne, pumpRoute, settle, tapSearchMenuEntry;

void main() {
  testWidgets('a person turned into "not" stays chosen, and can be added to',
      (tester) async {
    screen(tester, 1200, 2400);
    var space = SelectSpace();
    await pumpRoute(tester, space, const SearchRoute([]));
    await chooseAnne(tester);
    var chip = find.byKey(const Key("search-person-p1"));
    expect(find.descendant(of: chosenRow, matching: chip), findsOneWidget);

    await tester.longPress(chip);
    await settle(tester);

    expect(
        find.descendant(
            of: chosenRow,
            matching: find.byKey(const Key("search-person-p1-excluded"))),
        findsOneWidget,
        reason: "Excluded is still chosen.");
    expect(space.posts("search").last.body, contains("SearchNot"));
    expect(
        find.descendant(
            of: addRow, matching: find.byKey(const Key("search-add-persons"))),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Reload" asks the same search again and keeps the page',
      (tester) async {
    screen(tester, 1200, 2400);
    var space = SelectSpace();
    await pumpRoute(tester, space, const SearchRoute([]));
    await chooseAnne(tester);
    var before = space.posts("search");
    expect(before, hasLength(1));

    await tapSearchMenuEntry(tester, "search-reload");

    var after = space.posts("search");
    expect(after.length, greaterThan(1));
    expect(after.last.body, before.last.body);
    expect(find.byKey(const Key("search-person-p1")), findsOneWidget);
    expect(resultLine, findsOneWidget);
  });

  testWidgets('Escape in the select mode leaves the mode, not the page',
      (tester) async {
    screen(tester, 1200, 2400);
    var space = SelectSpace();
    var delegate = await pumpRoute(tester, space, const SearchRoute([]));
    await chooseAnne(tester);
    await tapSearchMenuEntry(tester, "select-mode");
    expect(find.byKey(const Key("select-mode-bar")), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);

    expect(find.byKey(const Key("select-mode-bar")), findsNothing);
    expect(delegate.currentConfiguration, isA<SearchRoute>());
    expect(find.byKey(const Key("search-person-p1")), findsOneWidget,
        reason: "The criteria are back as they were.");
    expect(find.byKey(const Key("search-menu")), findsOneWidget);
    expect(space.posts("search"), hasLength(1),
        reason: "Nothing was searched again.");
  });
}
