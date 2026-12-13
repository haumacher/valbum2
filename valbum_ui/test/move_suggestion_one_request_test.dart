/// The move dialog shows the album it suggests after one request, issue #329:
/// the server answers the suggestion together with the level it lies in, and
/// the album suggested is one the caller may add to, so nothing more is asked.
/// An older server answers the suggestion alone, and the level is asked for
/// as before. An album the user taps is still asked about where only an album
/// they may add to will do.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/form_dialog.dart';
import 'package:valbum_ui/main.dart';

import 'folder_picker_select_test.dart' as select
    show albumName, dataUrl, library;
import 'move_suggestion_test.dart'
    show albums2002, library, noon, pathLine, pumpSelection, row, suggested;
import 'move_target_kind_test.dart'
    show confirmEnabled, json, openPicker, pathOf, recordingClient;
import 'util/fake_image_http.dart';
import 'util/l10n.dart';

/// The level of 2002 as the server carries it in the answer: the listing's
/// own content, without its type.
final String level2002 = '{"path": "2002", "title": "2002", '
    '"rights": [{"name": "edit"}], "folders": [${[
  for (var (name, date) in albums2002)
    '{"name": "$name", "title": "${name.substring(5)}", '
        '"effectiveDate": $date}',
].join(", ")}]}';

/// A server of issue #329: the suggestion with the level it lies in.
http.Response suggestingWithLevel(http.Request request) =>
    json('{"folders": [{"path": "2002/$suggested", "folder": '
        '{"name": "$suggested", "title": "Week"}}], "listing": $level2002}');

/// A server before issue #329: the suggestion alone.
http.Response suggestingAlone(http.Request request) =>
    json('{"folders": [{"path": "2002/$suggested", "folder": '
        '{"name": "$suggested", "title": "Week"}}]}');

void main() {
  testWidgets('one request: the level comes with the suggestion',
      (tester) async {
    var requests = <http.Request>[];
    var client = recordingClient(library(suggestingWithLevel), requests);

    await withFakeImageHttp(() async {
      await pumpSelection(tester, client, "Holiday");
      var before = requests.length;
      await openPicker(tester);

      var asked = requests.sublist(before);
      expect(asked, hasLength(1), reason: "${asked.map((r) => r.url)}");
      expect(asked.single.url.queryParameters["type"], "folders");
      expect(asked.single.url.queryParameters["near"], "${noon(2002, 5, 27)}");

      expect(pathLine(tester), "2002");
      expect(row(tester, suggested).selected, isTrue);
      expect(find.byKey(const Key("picker-selected")), findsOneWidget);
      expect(confirmEnabled(tester), isTrue);
      expect(find.text("Move 3 images to '2002/$suggested'"), findsOneWidget);

      await tester.tap(find.byKey(const Key("picker-confirm")));
      await tester.pumpAndSettle();
    });

    var move =
        requests.singleWhere((r) => r.url.queryParameters["action"] == "move");
    expect(move.body, startsWith('{"target":"2002/$suggested",'));
  });

  testWidgets('an older server: the level is asked for, two requests',
      (tester) async {
    var requests = <http.Request>[];
    var client = recordingClient(library(suggestingAlone), requests);

    await withFakeImageHttp(() async {
      await pumpSelection(tester, client, "Holiday");
      var before = requests.length;
      await openPicker(tester);

      var asked = requests.sublist(before);
      expect(asked, hasLength(2), reason: "${asked.map((r) => r.url)}");
      expect(asked[0].url.queryParameters["type"], "folders");
      expect(pathOf(asked[1]), "/valbum/data/2002/");

      expect(pathLine(tester), "2002");
      expect(row(tester, suggested).selected, isTrue);
      expect(confirmEnabled(tester), isTrue);
    });
  });

  group('where only an album the caller may add to will do', () {
    /// The library of the select tests, the suggestion carrying its level
    /// where [withLevel].
    http.Response Function(http.Request) server(bool withLevel) => (request) {
          if (withLevel && request.url.queryParameters["near"] != null) {
            var level = select.library(
                http.Request("GET", Uri.parse("${select.dataUrl}/2002/")));
            var listing = level.body.substring(
                level.body.indexOf("{"), level.body.lastIndexOf("]"));
            return json('{"folders": [{"path": "2002/${select.albumName(50)}", '
                '"folder": {"name": "${select.albumName(50)}", '
                '"title": "Week", "kind": "ALBUM"}}], "listing": $listing}');
          }
          return select.library(request);
        };

    Future<List<http.Request>> open(WidgetTester tester, bool withLevel) async {
      var requests = <http.Request>[];
      var api = VAlbumClient(
        dataUrl: select.dataUrl,
        httpClient: MockClient((request) async {
          requests.add(request);
          return server(withLevel)(request);
        }),
      );
      await tester.pumpWidget(localizedApp(Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFormDialog<PickedTarget>(
              context: context,
              builder: (context) => FolderPicker(
                client: api,
                initialPath: const [],
                confirmLabel: (path) => "Here",
                targetIsAlbum: true,
                requireContribute: true,
                suggestNear: DateTime(2002, 12, 20),
              ),
            ),
            child: const Text("open"),
          ),
        ),
      )));
      await tester.tap(find.text("open"));
      await tester.pumpAndSettle();
      return requests;
    }

    bool askedAbout(List<http.Request> requests, String album) => requests
        .any((r) => Uri.decodeFull(r.url.path) == "/valbum/data/2002/$album/");

    for (var withLevel in [true, false]) {
      testWidgets(
          'the suggested album is not asked about, a tapped one is '
          '(${withLevel ? "level carried" : "level asked for"})',
          (tester) async {
        var requests = await open(tester, withLevel);
        var suggestion = select.albumName(50);

        expect(requests, hasLength(withLevel ? 1 : 2),
            reason: "${requests.map((r) => r.url)}");
        expect(pathLine(tester), "2002");
        expect(row(tester, suggestion).selected, isTrue);
        expect(askedAbout(requests, suggestion), isFalse,
            reason: "the server suggests only an album the caller may add to");

        var tapped = select.albumName(52);
        await tester.ensureVisible(find.byKey(Key("picker-folder-$tapped")));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key("picker-folder-$tapped")));
        await tester.pumpAndSettle();
        expect(askedAbout(requests, tapped), isTrue,
            reason: "an album the user taps is asked about, as before");
      });
    }
  });
}
