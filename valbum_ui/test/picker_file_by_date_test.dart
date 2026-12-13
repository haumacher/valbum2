/// A new album created in the folder picker is filed by its own date, issue
/// #330: the picker opens at the album nearest in time — in `2019` for photos
/// of 2026 when an album there reaches into 2026 — and "New album" asks the
/// server with `?file=date` to file it from there upwards by the nearest
/// placement rule. The photos go where the server answers, and the summary
/// names it. The listing's own "Create album" asks for nothing of the kind.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/page_app_bar.dart' show WayBackButton;

import 'album_return_reveal_test.dart' show screen;
import 'move_open_target_test.dart' show TargetSpace, tapKey, tapOn;
import 'move_suggestion_test.dart' show album, noon, photo, pumpSelection;
import 'move_target_kind_test.dart'
    show json, openPicker, pathOf, recordingClient;
import 'util/fake_image_http.dart';
import 'util/l10n.dart';
import 'util/photo_space.dart' hide json, photo;

/// The album the server suggests: in `2019`, though the photos are of 2026.
const String suggested = "2019-08-01 Summer";

/// The name the dialog gives the new album: the day of the photos, the title.
const String newName = "2026-01-05 X";

/// Where the server files it.
const String filedPath = "2026/$newName";

/// What the server says about it.
const String filedMessage =
    "The placement rule of the folder above filed this album in '2026'.";

/// The root files by year; `2019` holds the album nearest in time.
const String root = '["ListingInfo", {"path": "", "title": "Library", '
    '"placement": "BY_YEAR", "rights": [{"name": "edit"}], "folders": ['
    '{"name": "2019", "title": "2019", "kind": "FOLDER"}, '
    '{"name": "2026", "title": "2026", "kind": "FOLDER"}, '
    '{"name": "Holiday", "title": "Holiday"}'
    ']}]';

const String year2019 = '["ListingInfo", {"path": "2019", "title": "2019", '
    '"rights": [{"name": "edit"}], "folders": ['
    '{"name": "$suggested", "title": "Summer", "effectiveDate": 1564660800000}'
    ']}]';

http.Response library(http.Request request) {
  var query = request.url.queryParameters;
  if (query["type"] == "folders") {
    return json('{"folders": [{"path": "2019/$suggested", "folder": '
        '{"name": "$suggested", "title": "Summer"}}]}');
  }
  if (request.method == "PUT") {
    return json('{"path":"$filedPath","message":"$filedMessage"}');
  }
  if (query["action"] == "move") {
    return json('{"outcomes":['
        '{"name":"a.jpg","newName":"a.jpg","message":""},'
        '{"name":"b.jpg","newName":"b.jpg","message":""}]}');
  }
  switch (pathOf(request)) {
    case "/valbum/data/":
      return json(root);
    case "/valbum/data/2019/":
      return json(year2019);
    case "/valbum/data/2019/$suggested/":
      return json(album("2019/$suggested", const []));
    case "/valbum/data/$filedPath/":
      return json(album(filedPath, const []));
    case "/valbum/data/Holiday/":
      return json(album("Holiday", [
        photo("b.jpg", noon(2026, 1, 6)),
        photo("a.jpg", noon(2026, 1, 5)),
      ]));
  }
  return http.Response("No such resource: ${pathOf(request)}", 404);
}

/// The `2026` listing: empty, and the new album once it is [filed].
String year2026({required bool filed}) =>
    '["ListingInfo", {"path": "2026", "title": "2026", '
    '"rights": [{"name": "edit"}], "folders": ['
    '${filed ? '{"name": "$newName", "title": "X"}' : ''}'
    ']}]';

/// The GET requests of the listing at [path] among [requests].
/// Goes up by the page's back arrow until the top level is shown; an edit
/// mode is left on the way.
Future<void> upToTheTop(WidgetTester tester) async {
  for (var n = 0;
      n < 4 && routeOf(tester) != const ListingOrAlbumRoute([]);
      n++) {
    await tester.tap(find.byType(WayBackButton).last);
    await tester.pumpAndSettle();
  }
  expect(routeOf(tester), const ListingOrAlbumRoute([]));
}

int listingGets(List<http.Request> requests, String path) =>
    requests.where((r) => r.method == "GET" && pathOf(r) == path).length;

/// Fills in the title of the open "New album" dialog and creates it.
Future<void> createNamed(WidgetTester tester, String title) async {
  await tester.enterText(find.byType(TextFormField).first, title);
  await tester.pumpAndSettle();
  await tester.tap(find.text(testL10n.create));
  await tester.pumpAndSettle();
}

void main() {
  test('what a creation changed: the deepest folder both paths lie in', () {
    expect(createdTree(const ["2019"], const ["2026", newName]), isEmpty);
    expect(createdTree(const ["Family", "2019"], const ["Family", "2026", "X"]),
        const ["Family"]);
    expect(createdTree(const ["2026"], const ["2026", "2026-01", "X"]),
        const ["2026"]);
    expect(createdTree(const ["2019"], const ["2019", "X"]), const ["2019"]);
  });

  testWidgets(
      'Move to…, New album: filed by its date, the photos go where the '
      'server filed it', (tester) async {
    var requests = <http.Request>[];
    var client = recordingClient(library, requests);

    await withFakeImageHttp(() async {
      await pumpSelection(tester, client, "Holiday");
      await openPicker(tester);

      // The picker stands in 2019, on the album nearest in time.
      expect(
          tester
              .widget<ListTile>(
                  find.byKey(const Key("picker-folder-$suggested")))
              .selected,
          isTrue);

      await tester.tap(find.byKey(const Key("picker-create-album")));
      await tester.pumpAndSettle();
      await createNamed(tester, "X");
    });

    var put = requests.singleWhere((r) => r.method == "PUT");
    expect(pathOf(put), "/valbum/data/2019/$newName/",
        reason: "asked in the level the picker shows");
    expect(put.url.queryParameters["file"], "date");

    var move =
        requests.singleWhere((r) => r.url.queryParameters["action"] == "move");
    expect(pathOf(move), "/valbum/data/Holiday/");
    expect(move.body, startsWith('{"target":"$filedPath",'),
        reason: "the photos go where the server filed the album");

    expect(
        find.text(
            "${testL10n.movedToTarget(testL10n.imageCount(2), "'$filedPath'")}"
            " $filedMessage"),
        findsOneWidget,
        reason: "the summary names where the album landed");
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add as reference…, new album: filed by its date as well',
      (tester) async {
    screen(tester, const Size(800, 600));
    var space = TargetSpace();
    await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));
    await tester.tap(find.descendant(
        of: find.byKey(const Key("viewer-menu")),
        matching: find.byType(PopupMenuButton<void Function(BuildContext)>)));
    await settle(tester);
    await tapKey(tester, "viewer-add-to-collection");
    await tapKey(tester, "picker-create-album");
    await tester.enterText(find.byType(TextFormField).first, "New");
    await settle(tester);
    await tapOn(tester, find.text(testL10n.create));

    var put = space.requests.singleWhere((r) => r.method == "PUT");
    expect(put.url.queryParameters["file"], "date");
    expect(
        space.posts("collect").single.body,
        startsWith(
            '{"target":"${space.createdPath}","names":[{"name":"a.jpg"}]'),
        reason: "the photos are added where the server filed the album");
  });

  testWidgets(
      'the root and 2026, read before, show the album filed upwards without '
      'a reload', (tester) async {
    var requests = <http.Request>[];
    var filed = false;
    var client = recordingClient((request) {
      if (request.method == "PUT") {
        filed = true;
      }
      if (request.method == "GET" && pathOf(request) == "/valbum/data/2026/") {
        return json(year2026(filed: filed));
      }
      return library(request);
    }, requests);

    await withFakeImageHttp(() async {
      await tester.pumpWidget(VAlbumApp(client: client));
      await tester.pumpAndSettle();
      // 2026 is read, empty, and left again.
      await tester.tap(find.text("2026"));
      await tester.pumpAndSettle();
      expect(find.text("X"), findsNothing);
      await upToTheTop(tester);

      // Into the album the photos come from; all of them selected.
      await tester.tap(find.text("Holiday"));
      await tester.pumpAndSettle();
      var count = find.byType(Image).evaluate().length;
      for (var n = 0; n < count; n++) {
        var box = tester.getRect(find.byType(Image).at(n));
        await tester.longPressAt(Offset(box.left + 8, box.center.dy));
        await tester.pumpAndSettle();
      }
      await openPicker(tester);
      await tester.tap(find.byKey(const Key("picker-create-album")));
      await tester.pumpAndSettle();
      await createNamed(tester, "X");
      expect(filed, isTrue);

      var rootBefore = listingGets(requests, "/valbum/data/");
      var yearBefore = listingGets(requests, "/valbum/data/2026/");

      await upToTheTop(tester);
      expect(listingGets(requests, "/valbum/data/"), greaterThan(rootBefore),
          reason: "the root is read again: it changed, not only 2019");

      await tester.tap(find.text("2026"));
      await tester.pumpAndSettle();
      expect(
          listingGets(requests, "/valbum/data/2026/"), greaterThan(yearBefore));
      expect(find.text("X"), findsOneWidget,
          reason: "the new album is in 2026 without a reload");
    });
  });
}
