/// „Öffnen“ after a move or a link (issue #324): the snack bar that says
/// where photos went takes the user there — the target album with the first
/// photo that arrived brought into view and marked, a moved album at the
/// place the server filed it — and the dialog listing refusals offers the
/// same beside OK, as long as anything arrived.
library;

import 'dart:convert';

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';

import 'album_return_reveal_test.dart' show expectRevealed, screen;
import 'util/l10n.dart';
import 'util/photo_menu.dart';
import 'util/photo_space.dart';

/// The action of the snack bar.
final Finder openAction = find.byKey(const Key("move-open-target"));

/// The second button of the dialog listing refusals.
final Finder dialogOpen = find.byKey(const Key("move-outcome-open"));

/// The dialog listing refusals.
final Finder outcomeDialog = find.byKey(const Key("move-outcome"));

/// A library with an album `Lake` to move and link into — sixty photos of its
/// own before what arrives, so that the arrived photo has to be brought into
/// view — and a folder `2026` to move albums into, besides the `trip`, the
/// inbox and the collection of [PhotoSpace].
class TargetSpace extends PhotoSpace {
  /// The name the server gives a moved or linked photo in the target, the
  /// name asked for where there is none.
  final Map<String, String> renamed;

  /// The reasons the server refuses a photo for, by its name.
  final Map<String, String> refusals;

  /// Where the server files an album created in the picker.
  String createdPath = "2026/2026-03-01 New";

  /// The path below the target the server answers for a moved album or
  /// folder, by its name: where a placement rule filed it.
  Map<String, String> filed = const {};

  /// Answers a request before everything else, where it answers one.
  http.Response? Function(http.Request request)? answerOverride;

  TargetSpace({
    super.role,
    super.rights,
    this.renamed = const {},
    this.refusals = const {},
  });

  /// The photos that arrive in an album, as every target answers them.
  static const List<String> arriving = ["a-1.jpg", "b.jpg", "a.jpg"];

  String album(String path, String title) =>
      '["AlbumInfo", {"path": "$path", "title": "$title", "subTitle": "", '
      '"rights": ${rightsOf(const [
            "view",
            "download",
            "contribute",
            "edit"
          ])}, '
      '"parts": [${[
        for (var i = 0; i < 60; i++) photo("l$i.jpg", i),
        for (var (i, name) in arriving.indexed) photo(name, 60 + i),
      ].join(", ")}]}]';

  static const String root = '["ListingInfo", {"path": "", '
      '"title": "Library", "folders": ['
      '{"name": "trip", "title": "Trip"}, '
      '{"name": "Lake", "title": "Lake"}, '
      '{"name": "2026", "title": "2026", "kind": "FOLDER"}, '
      '{"name": "Inbox", "title": "Inbox", "kind": "INBOX"}]}]';

  /// The outcome of every name posted to a move or a link.
  String outcomes(http.Request request, {bool entries = false}) {
    var names = [
      for (var entry in (jsonDecode(request.body) as Map)["names"] as List)
        (entry as Map)["name"] as String,
    ];
    return jsonEncode({
      "outcomes": [
        for (var name in names)
          refusals.containsKey(name)
              ? {"name": name, "newName": "", "message": refusals[name]}
              : {
                  "name": name,
                  "newName":
                      entries ? filed[name] ?? name : renamed[name] ?? name,
                  "message": "",
                },
      ],
    });
  }

  @override
  http.Response answer(http.Request request) {
    var answered = answerOverride?.call(request);
    if (answered != null) {
      return answered;
    }
    var query = request.url.queryParameters;
    var path = Uri.decodeFull(request.url.path);
    if (query["type"] == "folders") {
      // No album is suggested: the picker opens where it always did.
      return http.Response("", 404);
    }
    if (request.method == "PUT") {
      return json('{"path":"$createdPath","message":"Filed into \'2026\'."}');
    }
    if (request.method == "POST") {
      switch (query["action"]) {
        case "move":
          return json(outcomes(request, entries: path == "/valbum/data/"));
        case "collect":
          return json(outcomes(request));
      }
    }
    if (query["type"] == "json" || request.method == "GET") {
      switch (path) {
        case "/valbum/data/":
          return json(root);
        case "/valbum/data/2026/":
          return json('["ListingInfo", {"path": "2026", "title": "2026", '
              '"folders": []}]');
        case "/valbum/data/Lake/":
          return json(album("Lake", "Lake"));
        case "/valbum/data/2026/2026-03-01 New/":
          return json(album("2026/2026-03-01 New", "New"));
        case "/valbum/data/2026/03/Lake/":
          return json(album("2026/03/Lake", "Lake"));
      }
    }
    return super.answer(request);
  }
}

/// Taps [finder] and lets the app come to rest.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

Future<void> tapKey(WidgetTester tester, String key) =>
    tapOn(tester, find.byKey(Key(key)));

/// Opens the menu of the view's app bar.
Future<void> openViewMenu(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert).last);
  await settle(tester);
}

/// Selects `a.jpg` and `b.jpg` of the inbox and opens its move.
Future<void> moveInboxPair(WidgetTester tester) async {
  // A long press toggles a tile into the selection.
  await tester.longPressAt(tester.getRect(tileOf("a.jpg")).center);
  await settle(tester);
  await tester.longPressAt(tester.getRect(tileOf("b.jpg")).center);
  await settle(tester);
  await openViewMenu(tester);
  await tapKey(tester, "move-to");
}

/// Picks the album `Lake` in the open picker and confirms.
Future<void> confirmLake(WidgetTester tester) async {
  await tapKey(tester, "picker-folder-Lake");
  await tapKey(tester, "picker-confirm");
}

/// That the app shows the album at [path] with [name] brought into view and
/// the one photo marked.
void expectOpenedOn(WidgetTester tester, List<String> path, String name) {
  expect(routeOf(tester), ListingOrAlbumRoute(path));
  expectRevealed(tester, name);
  expect(
      find.descendant(
          of: tileOf(name), matching: find.byKey(shownInAlbumMarkKey)),
      findsOneWidget);
  expect(find.byKey(shownInAlbumMarkKey), findsOneWidget,
      reason: "The one photo is marked.");
}

/// The snack bar on the screen.
SnackBar snackBar(WidgetTester tester) =>
    tester.widget<SnackBar>(find.byType(SnackBar));

void main() {
  group('photos moved out of the inbox', () {
    testWidgets('„Öffnen“ opens the album on the first photo that arrived',
        (tester) async {
      screen(tester, const Size(800, 600));
      // The first one arrives under another name.
      var space = TargetSpace(renamed: const {"a.jpg": "a-1.jpg"});
      await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
      await moveInboxPair(tester);
      await confirmLake(tester);

      expect(space.posts("move").single.body,
          '{"target":"Lake","names":[{"name":"a.jpg"},{"name":"b.jpg"}]}');
      expect(
          find.text(testL10n.movedToTarget(testL10n.imageCount(2), "'Lake'")),
          findsOneWidget);
      expect(
          find.descendant(of: openAction, matching: find.text(testL10n.open)),
          findsOneWidget);

      await tapOn(tester, openAction);
      expectOpenedOn(tester, const ["Lake"], "a-1.jpg");
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'into an album created under a filing rule opens where the '
        'server filed it', (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
      await moveInboxPair(tester);
      await tapKey(tester, "picker-create-album");
      await tester.enterText(find.byType(TextFormField).first, "New");
      await settle(tester);
      await tapOn(tester, find.text(testL10n.create));

      expect(space.posts("move").single.body,
          contains('"target":"2026/2026-03-01 New"'));
      await tapOn(tester, openAction);
      expectOpenedOn(tester, const ["2026", "2026-03-01 New"], "a.jpg");
    });

    testWidgets('partly refused: the dialog opens the album beside OK',
        (tester) async {
      screen(tester, const Size(800, 600));
      var space =
          TargetSpace(refusals: const {"a.jpg": "Already in the album."});
      await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
      await moveInboxPair(tester);
      await confirmLake(tester);

      expect(outcomeDialog, findsOneWidget);
      expect(find.descendant(of: outcomeDialog, matching: find.text("OK")),
          findsOneWidget);
      expect(
          find.descendant(of: dialogOpen, matching: find.text(testL10n.open)),
          findsOneWidget);
      expect(openAction, findsNothing);

      await tapOn(tester, dialogOpen);
      expect(outcomeDialog, findsNothing);
      // The first photo that arrived, not the first one asked for.
      expectOpenedOn(tester, const ["Lake"], "b.jpg");
    });

    testWidgets('all refused: nothing to open, anywhere', (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace(refusals: const {
        "a.jpg": "Already in the album.",
        "b.jpg": "Already in the album.",
      });
      await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
      await moveInboxPair(tester);
      await confirmLake(tester);

      expect(outcomeDialog, findsOneWidget);
      expect(dialogOpen, findsNothing);
      await tapOn(tester, find.text("OK"));
      expect(openAction, findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["Inbox"]));
    });

    testWidgets('the snack bar with „Öffnen“ stays 8 seconds', (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
      await moveInboxPair(tester);
      await confirmLake(tester);

      expect(snackBar(tester).duration, const Duration(seconds: 8));
      await tester.pump(const Duration(seconds: 7));
      expect(openAction, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(openAction, findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["Inbox"]));
    });
  });

  group('photos added to an album as references', () {
    testWidgets('from an album\'s select mode', (tester) async {
      screen(tester, const Size(800, 600));
      // A member who may only look gathers in the select mode.
      var space = TargetSpace(
          role: "view",
          rights: const ["view"],
          renamed: const {"b.jpg": "a-1.jpg"});
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "b.jpg");
      expect(find.byKey(const Key("select-mode-bar")), findsOneWidget);
      await tapKey(tester, "select-mode-collect");
      await confirmLake(tester);

      expect(space.posts("collect").single.body,
          '{"target":"Lake","names":[{"name":"b.jpg"}]}');
      expect(snackBar(tester).duration, const Duration(seconds: 8));
      await tapOn(tester, openAction);
      expectOpenedOn(tester, const ["Lake"], "a-1.jpg");
    });

    testWidgets('from the viewer', (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));
      await tester.tap(find.descendant(
          of: find.byKey(const Key("viewer-menu")),
          matching: find.byType(PopupMenuButton<void Function(BuildContext)>)));
      await settle(tester);
      await tapKey(tester, "viewer-add-to-collection");
      await confirmLake(tester);

      expect(space.posts("collect").single.body,
          '{"target":"Lake","names":[{"name":"a.jpg"}]}');
      await tapOn(tester, openAction);
      expectOpenedOn(tester, const ["Lake"], "a.jpg");
    });
  });

  group('an album moved from the listing', () {
    testWidgets('opens at the place the server filed it', (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace()..filed = const {"Lake": "03/Lake"};
      await openSpace(tester, space, const ListingOrAlbumRoute([]));
      await tester.longPress(find
          .ancestor(
              of: find.text("Lake"), matching: find.byType(GestureDetector))
          .first);
      await settle(tester);
      await tapOn(tester, find.text(testL10n.moveToAction));
      await tapKey(tester, "picker-folder-2026");
      await tapKey(tester, "picker-confirm");

      expect(space.posts("move").single.body,
          '{"target":"2026","names":[{"name":"Lake"}]}');
      await tapOn(tester, openAction);
      expect(
          routeOf(tester), const ListingOrAlbumRoute(["2026", "03", "Lake"]));
      expect(tester.takeException(), isNull);
    });
  });

  group('without anything that arrived', () {
    testWidgets('no action, and 6 seconds as before', (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
      // The server answers no outcome at all: nothing arrived.
      space.answerOverride = (request) =>
          request.url.queryParameters["action"] == "move"
              ? json('{"outcomes":[]}')
              : null;
      await moveInboxPair(tester);
      await confirmLake(tester);

      expect(find.text(testL10n.nothingMovedTo("'Lake'")), findsOneWidget);
      expect(openAction, findsNothing);
      expect(snackBar(tester).duration, const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('"Apply rule"', () {
    String rootWithRule() => '["ListingInfo", {"path": "", '
        '"title": "Library", "placement": "BY_YEAR", "folders": ['
        '{"name": "a", "title": "a"}, {"name": "b", "title": "b"}]}]';

    testWidgets('keeps its snack bar without an action', (tester) async {
      var space = TargetSpace();
      space.answerOverride = (request) {
        if (request.url.queryParameters["action"] == "place") {
          return json('{"outcomes":['
              '{"name":"a","newName":"2026/a","message":""},'
              '{"name":"b","newName":"2026/b","message":""}]}');
        }
        if (request.method == "GET" &&
            Uri.decodeFull(request.url.path) == "/valbum/data/") {
          return json(rootWithRule());
        }
        return null;
      };
      await openSpace(tester, space, const ListingOrAlbumRoute([]));
      await openViewMenu(tester);
      await tapOn(tester, find.text(testL10n.applyRule));

      expect(find.text(testL10n.filedAlbums(2)), findsOneWidget);
      expect(openAction, findsNothing);
      expect(snackBar(tester).duration, const Duration(seconds: 6));
    });

    testWidgets('and its dialog only OK', (tester) async {
      var space = TargetSpace();
      space.answerOverride = (request) {
        if (request.url.queryParameters["action"] == "place") {
          return json('{"outcomes":['
              '{"name":"a","newName":"2026/a","message":""},'
              '{"name":"b","newName":"","message":"No date."}]}');
        }
        if (request.method == "GET" &&
            Uri.decodeFull(request.url.path) == "/valbum/data/") {
          return json(rootWithRule());
        }
        return null;
      };
      await openSpace(tester, space, const ListingOrAlbumRoute([]));
      await openViewMenu(tester);
      await tapOn(tester, find.text(testL10n.applyRule));

      expect(outcomeDialog, findsOneWidget);
      expect(dialogOpen, findsNothing);
    });
  });

  group('leaving an album with unsaved edits', () {
    testWidgets('„Öffnen“ asks the usual question, and "stay" stays',
        (tester) async {
      screen(tester, const Size(800, 600));
      var space = TargetSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      // The long press of the view mode enters the edit mode with that tile
      // selected.
      await longPressOn(tester, "a.jpg");
      // The move of photos is in the photo's menu (issue #322).
      await tapTileMenu(tester, tileOf("a.jpg"), "move");
      await confirmLake(tester);
      expect(space.posts("move").single.body,
          '{"target":"Lake","names":[{"name":"a.jpg"}]}');
      expect(openAction, findsOneWidget);

      // An edit after the move, not saved: another photo selected, turned.
      var box = tester.getRect(tileOf("b.jpg"));
      await tester.tapAt(Offset(box.left + 8, box.center.dy));
      await settle(tester);
      await tapOn(tester, find.byTooltip(testL10n.turnRight).first);
      await tapOn(tester, openAction);

      expect(find.byKey(const Key("leave-dialog")), findsOneWidget);
      await tapKey(tester, "stay");
      expect(find.byKey(const Key("leave-dialog")), findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });
  });
}
