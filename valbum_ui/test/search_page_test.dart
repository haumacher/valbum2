/// The search page of issue #333: the bar is the search field with the one
/// ⋮ of the page, the chosen criteria stand above the row that adds them,
/// the range of days and photos/videos are chips of their own, and the
/// number found and the grouping share one line above the photos — one row
/// on a desktop, two on a phone, no overflow on the narrowest phone.
library;

import 'dart:convert';

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/page_app_bar.dart' show WayBackButton;
import 'package:valbum_ui/search_query.dart' show SearchMediaKind;
import 'package:valbum_ui/search_view.dart' show SearchSession, SearchView;

import 'download_test.dart' show installSaver, postedNames;
import 'search_albums_test.dart' show AlbumSpace, tripTile;
import 'search_select_test.dart' show SelectSpace, tile;
import 'search_view_test.dart'
    show chooseAnne, openSearchMenu, pumpRoute, settle, tapSearchMenuEntry;
import 'util/l10n.dart';

/// A screen of [width] by [height] pixels.
void screen(WidgetTester tester, double width, [double height = 1600]) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// The bar of the search page.
Finder get bar =>
    find.descendant(of: find.byType(SearchView), matching: find.byType(AppBar));

Finder get chosenRow => find.byKey(const Key("search-chosen"));

Finder get addRow => find.byKey(const Key("search-add"));

Finder get resultLine => find.byKey(const Key("search-result-line"));

/// The session of the search of the whole library.
SearchSession sessionOf(VAlbumRouterDelegate delegate) =>
    delegate.searchSession(const []);

/// Chooses Philipp in the person chooser, beside what is chosen.
Future<void> choosePhilipp(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key("search-add-persons")));
  await settle(tester);
  await tester.tap(find.byKey(const Key("search-choice-p2")));
  await settle(tester);
  await tester.tap(find.byKey(const Key("search-choose-done")));
  await settle(tester);
}

/// Chooses 2024-05-01 to 2024-05-31 with the range picker of `+ Date
/// range`, typed into its fields.
Future<void> chooseMay(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key("search-add-date")));
  await settle(tester);
  await tester.tap(find.byIcon(Icons.edit_outlined));
  await settle(tester);
  var fields = find.descendant(
      of: find.byType(DateRangePickerDialog), matching: find.byType(TextField));
  await tester.enterText(fields.at(0), "05/01/2024");
  await tester.enterText(fields.at(1), "05/31/2024");
  await tester.tap(find.text("OK"));
  await settle(tester);
}

/// The text of the chip of the range of days.
String dateChipText(WidgetTester tester) => tester
    .widget<Text>(find.descendant(
        of: find.byKey(const Key("search-date")), matching: find.byType(Text)))
    .data!;

void main() {
  var l10n = l10nOf();

  group('the bar', () {
    testWidgets(
        'holds the one ⋮ of the page with the five entries, and nothing of '
        'the album\'s', (tester) async {
      screen(tester, 1200, 2400);
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);

      var dots = find.byIcon(Icons.more_vert);
      expect(dots, findsOneWidget, reason: "One ⋮ on the page with results.");
      expect(find.descendant(of: bar, matching: dots), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key("search-menu")), matching: dots),
          findsOneWidget);

      await openSearchMenu(tester);
      var entries = [
        for (var item in tester.widgetList<PopupMenuItem<Object?>>(
            find.byWidgetPredicate((widget) => widget is PopupMenuItem)))
          (item.key as ValueKey<String>).value,
      ];
      expect(entries, [
        "search-save-as-view",
        "search-create-collection",
        "select-mode",
        "download-selection",
        "search-reload",
      ]);
      expect(find.byKey(const Key("minRating")), findsNothing);
      expect(find.byKey(const Key("about")), findsNothing);
      expect(
          find.descendant(
              of: find.byKey(const Key("download-selection")),
              matching: find.text(l10n.rightLabelDownload)),
          findsOneWidget);
    });

    testWidgets('without a search the entries needing one are disabled',
        (tester) async {
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await openSearchMenu(tester);
      for (var key in [
        "search-save-as-view",
        "search-create-collection",
        "select-mode",
        "download-selection",
        "search-reload",
      ]) {
        expect(
            tester.widget<PopupMenuItem<Object?>>(find.byKey(Key(key))).enabled,
            isFalse,
            reason: key);
      }
    });

    testWidgets(
        '"Select photos…" enters the select mode, which hides the '
        'criteria and the result line', (tester) async {
      screen(tester, 1200, 2400);
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      expect(resultLine, findsOneWidget);

      await tapSearchMenuEntry(tester, "select-mode");

      expect(find.byKey(const Key("select-mode-bar")), findsOneWidget);
      expect(find.byKey(const Key("select-mode-count")), findsOneWidget);
      expect(find.byKey(const Key("search-criteria")), findsNothing);
      expect(resultLine, findsNothing);
      expect(find.byKey(const Key("search-menu")), findsNothing);

      await tester.tap(find.byKey(const Key("select-mode-leave")));
      await settle(tester);
      expect(find.byKey(const Key("search-menu")), findsOneWidget);
      expect(resultLine, findsOneWidget);
    });

    testWidgets('"Download" downloads every photo found as one archive',
        (tester) async {
      screen(tester, 1200, 2400);
      var saver = installSaver();
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);

      await tapSearchMenuEntry(tester, "download-selection");

      var zip = space.posts("zip").single;
      expect(postedNames(zip),
          ["2020 Trip/x.jpg", "2020 Trip/y.jpg", "2021 Zoo/z.jpg"]);
      expect(saver.saved.single.name, "Anne.zip",
          reason: "Named after the search, as the select mode names it.");
    });

    testWidgets('without the right to download, "Download" is disabled',
        (tester) async {
      screen(tester, 1200, 2400);
      var space = SelectSpace(rights: const ["view"]);
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      await openSearchMenu(tester);
      expect(
          tester
              .widget<PopupMenuItem<Object?>>(
                  find.byKey(const Key("download-selection")))
              .enabled,
          isFalse);
      expect(
          tester
              .widget<PopupMenuItem<Object?>>(
                  find.byKey(const Key("select-mode")))
              .enabled,
          isTrue,
          reason: "The mode gathers for a collection (issue #290).");
    });

    for (var (name, width) in [("a phone", 360.0), ("a desktop", 1200.0)]) {
      testWidgets('the field takes the bar\'s width on $name; Enter searches',
          (tester) async {
        screen(tester, width, 1200);
        var space = SelectSpace();
        var delegate = await pumpRoute(tester, space, const SearchRoute([]));

        var field = tester.getRect(find.byKey(const Key("search-text")));
        var up = tester.getRect(find.byKey(const Key("search-up")));
        var menu = tester.getRect(find.byKey(const Key("search-menu")));
        expect(field.left - up.right, lessThanOrEqualTo(24));
        expect(menu.left - field.right, lessThanOrEqualTo(24));
        expect(find.text(l10n.searchAction), findsNothing,
            reason: "No title: the field says what the page is.");

        await tester.enterText(find.byKey(const Key("search-text")), "lake");
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(tester);
        expect(space.posts("search"), hasLength(1));
        expect(sessionOf(delegate).criteria.text, "lake");
      });
    }
  });

  group('the criteria', () {
    testWidgets(
        'nothing chosen, no chosen row; a person stands in it, and stays '
        'addable; a second one brings "All of these"', (tester) async {
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      expect(chosenRow, findsNothing);
      expect(addRow, findsOneWidget);

      await chooseAnne(tester);
      expect(
          find.descendant(
              of: chosenRow,
              matching: find.byKey(const Key("search-person-p1"))),
          findsOneWidget);
      expect(
          find.descendant(
              of: addRow,
              matching: find.byKey(const Key("search-add-persons"))),
          findsOneWidget);
      expect(find.byKey(const Key("search-any-of")), findsNothing,
          reason: "One criterion has nothing to combine.");
      expect(tester.getRect(chosenRow).bottom,
          lessThanOrEqualTo(tester.getRect(addRow).top));

      await choosePhilipp(tester);
      expect(
          find.descendant(
              of: chosenRow,
              matching: find.byKey(const Key("search-person-p2"))),
          findsOneWidget);
      expect(
          find.descendant(
              of: chosenRow, matching: find.byKey(const Key("search-any-of"))),
          findsOneWidget);
      expect(find.text(l10n.searchAllOf), findsOneWidget);
    });

    testWidgets('a tap on a chosen person opens the chooser again',
        (tester) async {
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      await tester.tap(find.byKey(const Key("search-person-p1")));
      await settle(tester);
      expect(find.byKey(const Key("search-choose-dialog")), findsOneWidget);
    });

    testWidgets('the range of days: both ends, one end, and ✕ clears both',
        (tester) async {
      var space = SelectSpace();
      var delegate = await pumpRoute(tester, space, const SearchRoute([]));

      await chooseMay(tester);
      var criteria = sessionOf(delegate).criteria;
      expect(criteria.from, DateTime(2024, 5, 1));
      expect(criteria.to, DateTime(2024, 5, 31));
      expect(dateChipText(tester), "5/1/2024 – 5/31/2024");
      expect(
          find.descendant(
              of: chosenRow, matching: find.byKey(const Key("search-date"))),
          findsOneWidget);
      expect(space.posts("search"), hasLength(1));
      expect(space.posts("search").last.body, contains("SearchDate"));

      // One end left open in the chooser of the chip.
      await tester.tap(find.byKey(const Key("search-date")));
      await settle(tester);
      expect(find.byKey(const Key("search-dates-dialog")), findsOneWidget);
      await tester.tap(find.byKey(const Key("search-date-to-clear")));
      await settle(tester);
      await tester.tap(find.byKey(const Key("search-dates-apply")));
      await settle(tester);
      criteria = sessionOf(delegate).criteria;
      expect(criteria.from, DateTime(2024, 5, 1));
      expect(criteria.to, isNull);
      expect(dateChipText(tester), l10n.searchDateFromOn("5/1/2024"));

      // The other end alone.
      await chooseMay(tester);
      await tester.tap(find.byKey(const Key("search-date")));
      await settle(tester);
      await tester.tap(find.byKey(const Key("search-date-from-clear")));
      await settle(tester);
      await tester.tap(find.byKey(const Key("search-dates-apply")));
      await settle(tester);
      expect(sessionOf(delegate).criteria.from, isNull);
      expect(dateChipText(tester), l10n.searchDateUntil("5/31/2024"));

      // ✕ takes the range away, both ends.
      await chooseMay(tester);
      await tester.tap(find.descendant(
          of: find.byKey(const Key("search-date")),
          matching: find.byIcon(Icons.clear)));
      await settle(tester);
      criteria = sessionOf(delegate).criteria;
      expect(criteria.from, isNull);
      expect(criteria.to, isNull);
      expect(find.byKey(const Key("search-date")), findsNothing);
    });

    testWidgets('"Videos only" shows its chip and narrows the search',
        (tester) async {
      var space = SelectSpace();
      var delegate = await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);

      await tester.tap(find.byKey(const Key("search-add-media")));
      await settle(tester);
      expect(find.text(l10n.searchMediaAll), findsOneWidget);
      expect(find.text(l10n.searchMediaPhotos), findsOneWidget);
      await tester.tap(find.byKey(const Key("search-media-videos")));
      await settle(tester);

      expect(sessionOf(delegate).criteria.media, SearchMediaKind.videos);
      var chip = find.descendant(
          of: chosenRow, matching: find.byKey(const Key("search-media")));
      expect(chip, findsOneWidget);
      expect(
          find.descendant(
              of: chip, matching: find.text(l10n.searchMediaVideos)),
          findsOneWidget);
      var query = jsonDecode(space.posts("search").last.body);
      expect(jsonEncode(query["root"]), contains('"SearchMedia"'));
      expect(jsonEncode(query["root"]), contains('"video":true'));

      // "Photos and videos" is no chip.
      await tester.tap(find.byKey(const Key("search-media")));
      await settle(tester);
      await tester.tap(find.byKey(const Key("search-media-all")));
      await settle(tester);
      expect(find.byKey(const Key("search-media")), findsNothing);
      expect(sessionOf(delegate).criteria.media, SearchMediaKind.all);
    });
  });

  group('the result line', () {
    testWidgets(
        'on a desktop: the count at the left, the grouping at the '
        'right, in one row', (tester) async {
      screen(tester, 1000);
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);

      var count = tester.getRect(find.byKey(const Key("search-count")));
      var grouping = tester.getRect(find.byKey(const Key("search-group-by")));
      expect(
          find.descendant(
              of: resultLine, matching: find.byKey(const Key("search-count"))),
          findsOneWidget);
      expect((count.center.dy - grouping.center.dy).abs(), lessThan(2));
      expect(count.left, lessThan(40));
      expect(grouping.right, greaterThan(1000 - 40));
      expect(tester.getRect(find.byKey(const Key("search-criteria"))).bottom,
          lessThanOrEqualTo(tester.getRect(resultLine).top));
      expect(tester.getRect(resultLine).bottom,
          lessThanOrEqualTo(tester.getRect(tile("2020 Trip/x.jpg")).top));
    });

    testWidgets('on a phone: the grouping below the count', (tester) async {
      screen(tester, 360);
      var space = SelectSpace();
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);

      var count = tester.getRect(find.byKey(const Key("search-count")));
      var grouping = tester.getRect(find.byKey(const Key("search-group-by")));
      expect(grouping.top, greaterThanOrEqualTo(count.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 320 px nothing overflows, with a long name and a long text',
        (tester) async {
      screen(tester, 320, 1200);
      var space = SelectSpace()
        ..optionsAnswer = '{"persons":[{"id":"p1","name":"Anne-Kathrin '
            'Wilhelmine von Hohenzollern-Sigmaringen"},'
            '{"id":"p2","name":"Philipp"}],"places":[],"labels":[],'
            '"cameras":[{"name":"Pixel 7"}]}';
      await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      await tester.enterText(find.byKey(const Key("search-text")),
          "a very long text about the lake at sunset in the mountains");
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);
      await tester.tap(find.byKey(const Key("search-group-by")));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key("search-person-p1")), findsOneWidget);
      expect(find.byKey(const Key("search-count")), findsOneWidget);
    });
  });

  group('beside what landed before', () {
    testWidgets(
        'the albums found stand with their heading above the result line, '
        'and their way back finds the criteria chosen', (tester) async {
      screen(tester, 1200, 2400);
      var space = AlbumSpace();
      var delegate = await pumpRoute(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      await tester.enterText(find.byKey(const Key("search-text")), "trip");
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);

      var heading = find.byKey(const Key("search-albums-heading"));
      expect(heading, findsOneWidget);
      expect(tester.getRect(find.byKey(const Key("search-criteria"))).bottom,
          lessThanOrEqualTo(tester.getRect(heading).top));
      expect(tester.getRect(tripTile).bottom,
          lessThanOrEqualTo(tester.getRect(resultLine).top));

      await tester.tap(tripTile);
      await settle(tester);
      expect(delegate.currentConfiguration,
          const ListingOrAlbumRoute(["2020 Trip"], searchedFrom: []));
      await tester.tap(find.byType(WayBackButton).last);
      await settle(tester);

      expect(delegate.currentConfiguration, isA<SearchRoute>());
      expect(
          find.descendant(
              of: chosenRow,
              matching: find.byKey(const Key("search-person-p1"))),
          findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.byKey(const Key("search-text")))
              .controller!
              .text,
          "trip");
    });

    testWidgets(
        'Escape in the focused field stays; once the field has no focus it '
        'goes back', (tester) async {
      var space = SelectSpace();
      var delegate = await pumpRoute(
          tester, space, const ListingOrAlbumRoute(["2020 Trip"]));
      delegate.go(const SearchRoute(["2020 Trip"]));
      await settle(tester);

      await tester.showKeyboard(find.byKey(const Key("search-text")));
      await tester.enterText(find.byKey(const Key("search-text")), "lake");
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(delegate.currentConfiguration, const SearchRoute(["2020 Trip"]));

      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      // The focus back in the page, not in the field.
      expect(ModalRoute.of(FocusManager.instance.primaryFocus!.context!),
          ModalRoute.of(tester.element(find.byType(SearchView))));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(delegate.currentConfiguration,
          const ListingOrAlbumRoute(["2020 Trip"]));
    });
  });
}
