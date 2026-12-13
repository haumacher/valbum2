/// The floating "+" of a folder (the author's wish: "An album has a floating
/// upload button - can you add a floating + button to create an album in a
/// folder?"): the menu's "Create album", one tap away, for whoever may change
/// the folder.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'placement_test.dart'
    show json, pathOf, pumpRoot, recordingClient, rootListing;
import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';

const Key _button = Key("create-album-button");

void main() {
  testWidgets('creates an album in the folder shown', (tester) async {
    var requests = <http.Request>[];
    var client = recordingClient((request) {
      if (request.method == "PUT") {
        return json('{"path":"Lake","message":""}');
      }
      if (pathOf(request) == "/valbum/data/Lake/") {
        return json(fixture("album-target.json"));
      }
      return json(rootListing("NONE"));
    }, requests);
    await pumpRoot(tester, client);

    expect(find.byKey(_button), findsOneWidget);
    expect(find.byTooltip(testL10n.createAlbum), findsOneWidget);
    await withFakeImageHttp(() async {
      await tester.tap(find.byKey(_button));
      await tester.pumpAndSettle();
      expect(find.text(testL10n.newAlbumTitle), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, "Lake");
      await tester.tap(find.text(testL10n.create));
      await tester.pumpAndSettle();
    });

    var put = requests.singleWhere((request) => request.method == "PUT");
    expect(put.body, contains('"title":"Lake"'));
  });

  testWidgets('is not offered to a caller who may only look', (tester) async {
    var listing = rootListing("NONE").replaceFirst(
        '"path": "",', '"path": "", "rights": [{"name": "view"}],');
    var client = recordingClient((request) => json(listing), []);
    await pumpRoot(tester, client);

    expect(find.text("2026"), findsOneWidget);
    expect(find.byKey(_button), findsNothing);
  });

  testWidgets('the last row of folders ends above the button', (tester) async {
    var client =
        recordingClient((request) => json(rootListing("NONE")), []);
    await pumpRoot(tester, client);

    var scroll = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView).first);
    var bottom = (scroll.padding! as EdgeInsets).bottom;
    expect(bottom, greaterThanOrEqualTo(tester.getSize(find.byKey(_button)).height));
  });
}
