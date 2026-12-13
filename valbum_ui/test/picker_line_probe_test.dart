/// Probe of issue #328: the picker's line names the folder shown also where
/// the picker starts inside the tree without a suggestion, and where the
/// level it went into cannot be shown.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/form_dialog.dart';
import 'package:valbum_ui/main.dart';

import 'picker_line_test.dart'
    show dataUrl, folder, json, library, line, listing, pathLine, tapKey;
import 'util/l10n.dart';

/// The library of the line's tests, with a folder `Broken` in `Trips` that
/// the server does not answer.
http.Response broken(http.Request request) {
  if (Uri.decodeFull(request.url.path) == "/valbum/data/Trips/" &&
      !request.url.queryParameters.containsKey("q")) {
    return json(listing("Trips", [
      folder("Europe", kind: "FOLDER"),
      folder("Broken", kind: "FOLDER"),
    ]));
  }
  return library(request);
}

Future<void> openAt(WidgetTester tester, List<String> path) async {
  var api = VAlbumClient(
    dataUrl: dataUrl,
    httpClient: MockClient((request) async => broken(request)),
  );
  await tester.pumpWidget(localizedApp(Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showFormDialog<PickedTarget>(
          context: context,
          builder: (context) => FolderPicker(
            client: api,
            initialPath: path,
            confirmLabel: (path) => "Move to ${path.join("/")}",
            targetIsAlbum: true,
          ),
        ),
        child: const Text("open"),
      ),
    ),
  )));
  await tester.tap(find.text("open"));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('started inside the tree, the line names where it stands',
      (tester) async {
    await openAt(tester, const ["Trips", "Europe"]);
    expect(pathLine(tester), "Trips / Europe");
    await tapKey(tester, "picker-folder-Paris");
    expect(pathLine(tester), "Trips / Europe");
  });

  testWidgets('a level that cannot be shown is still named, and left again',
      (tester) async {
    await openAt(tester, const ["Trips"]);
    await tapKey(tester, "picker-folder-Broken");
    expect(line, findsOneWidget);
    expect(pathLine(tester), "Trips / Broken");
    await tapKey(tester, "picker-up");
    expect(pathLine(tester), "Trips");
    expect(find.byKey(const Key("picker-folder-Europe")), findsOneWidget);
  });
}
