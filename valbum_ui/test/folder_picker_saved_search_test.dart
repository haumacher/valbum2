/// The folder picker never lists a saved search (issue #321): it is no
/// target of any move and holds no folders to open — not when browsing, not
/// as the suggestion the picker opens with, not among the matches of the
/// picker's search field.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/form_dialog.dart';
import 'package:valbum_ui/main.dart';

import 'util/l10n.dart';

const String dataUrl = "http://server/valbum/data";

http.Response json(String body) => http.Response(body, 200,
    headers: {"content-type": "application/json; charset=utf-8"});

/// Noon of 2002-03-03.
final DateTime march3rd = DateTime(2002, 3, 3, 12);

/// The library: its root holds the album `Loose` and the saved search
/// `Saved`. The suggestion of issue #279 and every search of the picker's
/// field answer the saved search first, the album behind it where [both].
http.Response library(http.Request request, {bool both = true}) {
  var saved = '{"path": "Saved", "folder": '
      '{"name": "Saved", "title": "Saved", "kind": "SEARCH"}}';
  var album = '{"path": "Loose", "folder": '
      '{"name": "Loose", "title": "Loose", "kind": "ALBUM"}}';
  if (request.url.queryParameters["type"] == "folders") {
    return json('{"folders": [$saved${both ? ", $album" : ""}]}');
  }
  switch (Uri.decodeFull(request.url.path)) {
    case "/valbum/data/":
      return json('["ListingInfo", {"path": "", "title": "Library", '
          '"rights": [{"name": "edit"}], "folders": ['
          '{"name": "Loose", "title": "Loose", "kind": "ALBUM"}, '
          '{"name": "Saved", "title": "Saved", "kind": "SEARCH"}'
          ']}]');
    case "/valbum/data/Loose/":
      return json('["AlbumInfo", {"path": "Loose", "title": "Loose", '
          '"rights": [{"name": "edit"}], "parts": []}]');
  }
  return http.Response("No such resource", 404);
}

/// Opens a picker in a dialog, as the move does.
Future<void> openPicker(
  WidgetTester tester, {
  bool targetIsAlbum = true,
  DateTime? near,
  bool both = true,
}) async {
  var client = VAlbumClient(
    dataUrl: dataUrl,
    httpClient: MockClient((request) async => library(request, both: both)),
  );
  await tester.pumpWidget(localizedApp(Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showFormDialog<PickedTarget>(
          context: context,
          builder: (context) => FolderPicker(
            client: client,
            initialPath: const [],
            confirmLabel: (path) => "Move to ${path.join("/")}",
            targetIsAlbum: targetIsAlbum,
            suggestNear: near,
          ),
        ),
        child: const Text("open"),
      ),
    ),
  )));
  await tester.tap(find.text("open"));
  await tester.pumpAndSettle();
}

Finder get albumRow => find.byKey(const Key("picker-folder-Loose"));
Finder get savedRow => find.byKey(const Key("picker-folder-Saved"));

void main() {
  testWidgets('a folder holding an album and a saved search lists the album',
      (tester) async {
    await openPicker(tester);

    expect(albumRow, findsOneWidget);
    expect(savedRow, findsNothing);
    expect(find.text("Saved"), findsNothing);
  });

  testWidgets('a move of a folder does not list the saved search either',
      (tester) async {
    await openPicker(tester, targetIsAlbum: false);

    // The album is listed, refused: an album holds no folders.
    expect(albumRow, findsOneWidget);
    expect(find.text(testL10n.albumHoldsNoFolders), findsOneWidget);
    expect(savedRow, findsNothing);
  });

  testWidgets('a saved search is never the suggestion the picker opens with',
      (tester) async {
    await openPicker(tester, near: march3rd);

    expect(savedRow, findsNothing);
    // The first suggestion the picker can take: the album behind it.
    expect(find.byKey(const Key("picker-selected")), findsOneWidget);
    expect(
      find.descendant(
          of: albumRow, matching: find.byKey(const Key("picker-selected"))),
      findsOneWidget,
    );
  });

  testWidgets('a suggestion that is only a saved search selects nothing',
      (tester) async {
    await openPicker(tester, near: march3rd, both: false);

    expect(savedRow, findsNothing);
    expect(albumRow, findsOneWidget);
    expect(find.byKey(const Key("picker-selected")), findsNothing);
  });

  testWidgets('the search field does not find the saved search',
      (tester) async {
    await openPicker(tester);
    await tester.enterText(find.byKey(const Key("picker-search")), "s");
    await tester.pump(FolderPickerState.searchDelay);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key("picker-match-Loose")), findsOneWidget);
    expect(find.byKey(const Key("picker-match-Saved")), findsNothing);
    expect(find.text("Saved"), findsNothing);
  });
}
