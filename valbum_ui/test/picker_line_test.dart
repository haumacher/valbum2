/// The line under the folder picker's search field, issue #328: it names the
/// folder whose content the list shows — never the album selected, which
/// the check mark and the confirm button name. While the search field holds
/// text the line and its divider give way; each match says where it lies.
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

String folder(String name, {String kind = "ALBUM"}) =>
    '{"name": "$name", "title": "$name", "kind": "$kind"}';

String listing(String path, List<String> folders) =>
    '["ListingInfo", {"path": "$path", "title": "$path", '
    '"rights": [{"name": "edit"}], "folders": [${folders.join(", ")}]}]';

/// The library: a year `2024` of two albums, a folder `Trips` holding a
/// folder `Europe` holding the album `Paris`. The server suggests `Summer`
/// in 2024 and finds `Paris` for "par".
http.Response library(http.Request request) {
  var query = request.url.queryParameters;
  if (query.containsKey("q")) {
    return json('{"folders": [{"path": "Trips/Europe/Paris", "folder": '
        '${folder("Paris")}}]}');
  }
  if (query["type"] == "folders") {
    return json('{"folders": [{"path": "2024/Summer", "folder": '
        '${folder("Summer")}}]}');
  }
  switch (Uri.decodeFull(request.url.path)) {
    case "/valbum/data/":
      return json(listing("", [
        folder("2024", kind: "FOLDER"),
        folder("Trips", kind: "FOLDER"),
      ]));
    case "/valbum/data/2024/":
      return json(listing("2024", [folder("Summer"), folder("Winter")]));
    case "/valbum/data/Trips/":
      return json(listing("Trips", [folder("Europe", kind: "FOLDER")]));
    case "/valbum/data/Trips/Europe/":
      return json(listing("Trips/Europe", [folder("Paris")]));
  }
  return http.Response("No such resource", 404);
}

/// Opens the picker of a move of images, on the album suggested.
Future<void> openPicker(WidgetTester tester) async {
  var api = VAlbumClient(
    dataUrl: dataUrl,
    httpClient: MockClient((request) async => library(request)),
  );
  await tester.pumpWidget(localizedApp(Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showFormDialog<PickedTarget>(
          context: context,
          builder: (context) => FolderPicker(
            client: api,
            initialPath: const [],
            confirmLabel: (path) => "Move to ${path.join("/")}",
            targetIsAlbum: true,
            suggestNear: DateTime(2024, 7, 1),
          ),
        ),
        child: const Text("open"),
      ),
    ),
  )));
  await tester.tap(find.text("open"));
  await tester.pumpAndSettle();
}

Finder get line => find.byKey(const Key("picker-path"));

Finder get divider => find.descendant(
    of: find.byKey(const Key("folder-picker")), matching: find.byType(Divider));

Finder get field => find.byKey(const Key("picker-search"));

String pathLine(WidgetTester tester) => tester.widget<Text>(line).data!;

String confirmText(WidgetTester tester) => tester
    .widget<Text>(find.descendant(
        of: find.byKey(const Key("picker-confirm")),
        matching: find.byType(Text)))
    .data!;

bool selected(WidgetTester tester, String name) =>
    tester.widget<ListTile>(find.byKey(Key("picker-folder-$name"))).selected;

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> search(WidgetTester tester, String text) async {
  await tester.enterText(field, text);
  await tester.pump(FolderPickerState.searchDelay);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('names the folder shown, not the album selected', (tester) async {
    await openPicker(tester);
    expect(pathLine(tester), "2024");
    expect(selected(tester, "Summer"), isTrue);
    expect(find.byKey(const Key("picker-selected")), findsOneWidget);
    expect(confirmText(tester), "Move to 2024/Summer");

    await tapKey(tester, "picker-folder-Winter");
    expect(pathLine(tester), "2024", reason: "the level stays");
    expect(selected(tester, "Winter"), isTrue);
    expect(confirmText(tester), "Move to 2024/Winter");
  });

  testWidgets('follows the picker into a folder and back up', (tester) async {
    await openPicker(tester);
    await tapKey(tester, "picker-up");
    expect(pathLine(tester), testL10n.pickerTopLevel);

    await tapKey(tester, "picker-folder-Trips");
    expect(pathLine(tester), "Trips");
    await tapKey(tester, "picker-folder-Europe");
    expect(pathLine(tester), "Trips / Europe");

    await tapKey(tester, "picker-up");
    expect(pathLine(tester), "Trips");
    await tapKey(tester, "picker-up");
    expect(pathLine(tester), testL10n.pickerTopLevel);
  });

  testWidgets('gives way to the matches while the field holds text',
      (tester) async {
    await openPicker(tester);
    expect(line, findsOneWidget);
    expect(divider, findsOneWidget);

    await search(tester, "par");
    expect(find.byKey(const Key("picker-match-Trips/Europe/Paris")),
        findsOneWidget);
    expect(line, findsNothing);
    expect(divider, findsNothing);

    await search(tester, "");
    expect(pathLine(tester), "2024", reason: "the same folder as before");
    expect(divider, findsOneWidget);
    expect(selected(tester, "Summer"), isTrue);
  });

  testWidgets('a match chosen elsewhere names the level it lies in',
      (tester) async {
    await openPicker(tester);
    await search(tester, "par");
    await tapKey(tester, "picker-match-Trips/Europe/Paris");

    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(pathLine(tester), "Trips / Europe");
    expect(divider, findsOneWidget);
    expect(selected(tester, "Paris"), isTrue);
    expect(confirmText(tester), "Move to Trips/Europe/Paris");
  });
}
