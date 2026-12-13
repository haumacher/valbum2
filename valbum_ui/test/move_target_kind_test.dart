/// Tests of what the move dialog offers (issues #113 and #114): the kind of
/// the target decides whether it can be picked at all, every entry is one
/// `date title` line, and the album an image is to go into may be created
/// right there.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jsontool/jsontool.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';

import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';

const String dataUrl = "http://server/valbum/data";

/// The path of a request, with the percent-encoding of the wire undone.
String pathOf(http.BaseRequest request) => Uri.decodeFull(request.url.path);

http.Response json(String body, {int status = 200}) => http.Response(
      body,
      status,
      headers: {"content-type": "application/json; charset=utf-8"},
    );

/// The album with the date and the title the entry line is read from.
const String datedAlbumName = "2002-03-03 Schlosspark Karlsruhe";

/// 2002-03-03, midday UTC, so that the day is the same in every time zone.
const int march3rd = 1015156800000;

/// 2003-05-01, midday UTC.
const int may1st = 1051790400000;

/// 2005-08-24, midday UTC.
const int august24th = 1124884800000;

/// An album whose folder name still carries the title it was created with:
/// the line is composed from what the entry carries, so the stale name never
/// reaches the screen.
const String renamedAlbumName = "2005-08-24 Alter Titel";

/// The root: an album with a date and a title, a folder of folders without a
/// date, and the source album, whose title is empty.
const String root = '["ListingInfo", {"path": "", "title": "My albums", '
    '"rights": [{"name": "edit"}], "folders": ['
    '{"name": "$datedAlbumName", "title": "Schlosspark Karlsruhe", '
    '"effectiveDate": $march3rd}, '
    '{"name": "$renamedAlbumName", "title": "Blumen und Fliegen", '
    '"effectiveDate": $august24th}, '
    '{"name": "2021", "title": "2021", "kind": "FOLDER"}, '
    '{"name": "Inbox", "title": ""}'
    ']}]';

/// A folder of folders below the root.
const String folder2021 = '["ListingInfo", {"path": "2021", "title": "2021", '
    '"rights": [{"name": "edit"}], "folders": ['
    '{"name": "Summer", "title": "Summer"}'
    ']}]';

/// The album the images are taken out of: the later photo comes first, so
/// that the earliest date is really looked for and not simply the first one.
const String inbox = '["AlbumInfo", {"path": "Inbox", "title": "Inbox", '
    '"subTitle": "", "rights": [{"name": "edit"}], "parts": ['
    '["ImagePart", {"kind": "IMAGE", "name": "a.jpg", "date": $may1st, '
    '"width": 2048, "height": 1536, "orientation": "IDENTITY"}], '
    '["ImagePart", {"kind": "IMAGE", "name": "b.jpg", "date": $march3rd, '
    '"width": 2048, "height": 1536, "orientation": "IDENTITY"}]'
    ']}]';

const String datedAlbum = '["AlbumInfo", {"path": "$datedAlbumName", '
    '"title": "Schlosspark Karlsruhe", "subTitle": "", '
    '"rights": [{"name": "edit"}], "parts": []}]';

http.Response treeAnswer(http.Request request) {
  switch (pathOf(request)) {
    case "/valbum/data/":
      return json(root);
    case "/valbum/data/2021/":
      return json(folder2021);
    case "/valbum/data/Inbox/":
      return json(inbox);
    case "/valbum/data/$datedAlbumName/":
      return json(datedAlbum);
  }
  return http.Response("No such resource: ${pathOf(request)}", 404);
}

VAlbumClient recordingClient(
  http.Response Function(http.Request request) handler,
  List<http.Request> requests,
) =>
    VAlbumClient(
      dataUrl: dataUrl,
      httpClient: MockClient(servingThumbnails((request) async {
        requests.add(request);
        return handler(request);
      })),
    );

/// Whether the confirm button of the open picker can be pressed.
bool confirmEnabled(WidgetTester tester) =>
    tester
        .widget<ElevatedButton>(find.byKey(const Key("picker-confirm")))
        .onPressed !=
    null;

/// Shows `Inbox` in the edit mode with both images selected.
Future<void> pumpSelection(WidgetTester tester, VAlbumClient client) async {
  await tester.pumpWidget(VAlbumApp(
    client: client,
    initialRoute: const ListingOrAlbumRoute(["Inbox"]),
  ));
  await tester.pumpAndSettle();
  await tester.longPress(find.byType(Image).first);
  await tester.pumpAndSettle();
  var box = tester.getRect(find.byKey(const ValueKey("b.jpg")));
  await tester.longPressAt(Offset(box.left + 8, box.center.dy));
  await tester.pumpAndSettle();
}

/// Opens the folder picker for what is to move: the selection of the
/// album's edit mode from the photo's menu of a selected tile, by its ⋮
/// (issue #322); otherwise — the album itself, an inbox — from the menu of
/// the page.
Future<void> openPicker(WidgetTester tester) async {
  var selected = find.descendant(
      of: find.byType(ThumbnailEditor),
      matching: find.byKey(const Key("tile-menu")));
  if (selected.evaluate().isNotEmpty) {
    await tester.ensureVisible(selected.first);
    await tester.pumpAndSettle();
    await tester.tap(selected.first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key("tile-context-move")));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key("tile-context-move")));
    await tester.pumpAndSettle();
    return;
  }
  // The move of the album lives in the album's menu since issue #121.
  await tester.tap(find.byIcon(Icons.more_vert).last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key("move-to")));
  await tester.pumpAndSettle();
}

/// Taps the row of [name]: a folder of folders is opened, a leaf is chosen.
Future<void> enterFolder(WidgetTester tester, String name) async {
  // The search field of issue #261 stands above the tree: an entry further
  // down is scrolled to, as a user would.
  var entry = find.byKey(Key("picker-folder-$name"), skipOffstage: false);
  await tester.ensureVisible(entry);
  await tester.pumpAndSettle();
  await tester.tap(entry);
  await tester.pumpAndSettle();
}

/// Opens the picker on the folder `2021` of the root listing.
Future<void> openEntryPicker(WidgetTester tester, VAlbumClient client) async {
  await tester.pumpWidget(VAlbumApp(client: client));
  await tester.pumpAndSettle();
  await tester.longPress(
    find
        .ancestor(of: find.text("2021"), matching: find.byType(GestureDetector))
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text("Move to…"));
  await tester.pumpAndSettle();
}

void main() {
  group('the kind of the target decides (#113)', () {
    testWidgets('images are refused a folder of folders and take an album',
        (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(treeAnswer, requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);

        // With the search field of every folder picker (issue #261).
        expect(find.byKey(const Key("picker-search")), findsOneWidget);
        // The top level is a folder of folders: nothing to confirm until an
        // album is chosen, and no line in the list says so — the disabled
        // confirm does.
        expect(find.text("Top level"), findsOneWidget);
        expect(find.byKey(const Key("picker-needs-album")), findsNothing);
        expect(confirmEnabled(tester), isFalse);
        // The label stays honest either way.
        expect(find.text("Move 2 images to the top level"), findsOneWidget);

        // A folder of folders one level down is no better.
        await enterFolder(tester, "2021");
        expect(confirmEnabled(tester), isFalse);
        await tester.tap(find.byKey(const Key("picker-up")));
        await tester.pumpAndSettle();

        // An album takes images: a tap chooses it, at the level it lies in.
        await enterFolder(tester, datedAlbumName);
        expect(find.byKey(const Key("picker-up")), findsNothing);
        expect(find.byKey(const Key("picker-selected")), findsOneWidget);
        expect(confirmEnabled(tester), isTrue);
        expect(find.text("Move 2 images to '$datedAlbumName'"), findsOneWidget);
      });

      // Nothing was sent while the picker was open.
      expect(requests.where((r) => r.method != "GET"), isEmpty);
    });

    testWidgets('an album takes a folder of folders and no album',
        (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(treeAnswer, requests);

      await withFakeImageHttp(() async {
        await openEntryPicker(tester, client);

        // The top level is a folder of folders: a folder may go there.
        expect(confirmEnabled(tester), isTrue);
        expect(find.byKey(const Key("picker-needs-album")), findsNothing);

        // An album holds no folders: its row says so and takes no tap.
        expect(
            tester
                .widget<Text>(
                    find.byKey(const Key("picker-refused-$datedAlbumName")))
                .data,
            testL10n.albumHoldsNoFolders);
        await enterFolder(tester, datedAlbumName);
        expect(find.byKey(const Key("picker-selected")), findsNothing);
        expect(find.text("Top level"), findsOneWidget);
        expect(confirmEnabled(tester), isTrue,
            reason: "the confirm still acts on the level shown");
      });

      expect(requests.where((r) => r.method != "GET"), isEmpty);
    });
  });

  group('one line per entry (#113)', () {
    testWidgets('the date and the title, and no second line', (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(treeAnswer, requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);

        var dated = tester.widget<ListTile>(
            find.byKey(const Key("picker-folder-$datedAlbumName")));
        expect((dated.title as Text).data, "2002-03-03 Schlosspark Karlsruhe");
        expect(dated.subtitle, isNull,
            reason: "the folder name says the same thing twice");

        // The line is composed from the entry, never read off the name: a
        // title that was changed since shows, the stale name does not.
        var renamed = tester.widget<ListTile>(
            find.byKey(const Key("picker-folder-$renamedAlbumName")));
        expect((renamed.title as Text).data, "2005-08-24 Blumen und Fliegen");
        expect(renamed.subtitle, isNull);
        expect(find.text(renamedAlbumName), findsNothing);

        // Nothing says when this folder happened: the title alone.
        var undated = tester
            .widget<ListTile>(find.byKey(const Key("picker-folder-2021")));
        expect((undated.title as Text).data, "2021");
        expect(undated.subtitle, isNull);

        // No title: the name is what there is.
        var untitled = tester.widget<ListTile>(
            find.byKey(const Key("picker-folder-Inbox"), skipOffstage: false));
        expect((untitled.title as Text).data, "Inbox");
      });
    });
  });

  group('creating the album to move into (#114)', () {
    /// Answers the tree, the album creation and the move; the created album
    /// is filed into its year folder, as a placement rule would file it.
    http.Response Function(http.Request) creating(
      http.Response Function(http.Request request)? onCreate,
    ) =>
        (request) {
          if (request.method == "PUT") {
            return onCreate != null
                ? onCreate(request)
                : json('{"path":"2002/2002-03-03 Ausflug",'
                    '"message":"Filed into \'2002\'."}');
          }
          if (request.url.queryParameters["action"] == "move") {
            return json('{"outcomes":['
                '{"name":"a.jpg","newName":"a.jpg","message":""},'
                '{"name":"b.jpg","newName":"b.jpg","message":""}]}');
          }
          return treeAnswer(request);
        };

    /// Opens "Create new album…" and fills the dialog in.
    Future<void> createAlbumNamed(WidgetTester tester, String title) async {
      await tester.tap(find.byKey(const Key("picker-create-album")));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, title);
      await tester.pumpAndSettle();
      await tester.tap(find.text(testL10n.create));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'the dialog is dated by the earliest photo, and the move follows the '
        'album to where the server put it', (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(creating(null), requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);

        expect(find.byKey(const Key("picker-create-album")), findsOneWidget);
        await tester.tap(find.byKey(const Key("picker-create-album")));
        await tester.pumpAndSettle();

        // The earliest of the two photos, not the first of them.
        expect(find.text("2002-03-03"), findsOneWidget);

        await tester.enterText(find.byType(TextFormField).first, "Ausflug");
        await tester.pumpAndSettle();
        await tester.tap(find.text(testL10n.create));
        await tester.pumpAndSettle();
      });

      var put = requests.singleWhere((r) => r.method == "PUT");
      expect(Uri.decodeFull(put.url.toString()),
          "$dataUrl/2002-03-03 Ausflug/?file=date");

      var post = requests
          .singleWhere((r) => r.url.queryParameters["action"] == "move");
      expect(
          Uri.decodeFull(post.url.toString()), "$dataUrl/Inbox/?action=move");
      expect(
        post.body,
        '{"target":"2002/2002-03-03 Ausflug",'
        '"names":[{"name":"a.jpg"},{"name":"b.jpg"}],'
        // The album was created for the move, see issue #277; the photo
        // whose menu moved the selection covers it (#273, #322).
        '"created":{"cover":"a.jpg"}}',
        reason: "the images follow the album to where the server filed it",
      );
      // Where the album landed is said, not passed over in silence.
      expect(
        find.textContaining("Moved 2 images to '2002/2002-03-03 Ausflug'."),
        findsOneWidget,
      );
      expect(find.textContaining("Filed into '2002'."), findsOneWidget);
    });

    testWidgets('a refused creation moves nothing and says why',
        (tester) async {
      const refusal = "You may not add anything to this folder.";
      var requests = <http.Request>[];
      var client = recordingClient(
        creating(
            (_) => json('["ErrorInfo",{"message":"$refusal"}]', status: 403)),
        requests,
      );

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        await createAlbumNamed(tester, "Ausflug");

        expect(find.text(refusal), findsOneWidget);
      });

      expect(
        requests.where((r) => r.url.queryParameters["action"] == "move"),
        isEmpty,
        reason: "no album, nothing to move into",
      );
    });

    testWidgets('an album that was created keeps its place when the move fails',
        (tester) async {
      const refusal = "You may only move photos you contributed yourself.";
      var requests = <http.Request>[];
      var client = recordingClient(
        (request) {
          if (request.method == "PUT") {
            return json('{"path":"2002-03-03 Ausflug","message":""}');
          }
          if (request.url.queryParameters["action"] == "move") {
            return json('["ErrorInfo",{"message":"$refusal"}]', status: 403);
          }
          return treeAnswer(request);
        },
        requests,
      );

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        await createAlbumNamed(tester, "Ausflug");

        // Both halves of the truth: why nothing moved, and that the album is
        // there and empty.
        expect(find.textContaining(refusal), findsOneWidget);
        expect(
          find.textContaining(
              "The new album '2002-03-03 Ausflug' was created and is empty."),
          findsOneWidget,
        );
      });
    });

    testWidgets('it is offered below the top level too, and made there',
        (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(creating(null), requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        expect(find.byKey(const Key("picker-create-album")), findsOneWidget);

        // Choosing an album keeps it: the new album goes beside it.
        await enterFolder(tester, datedAlbumName);
        expect(find.byKey(const Key("picker-create-album")), findsOneWidget);

        await enterFolder(tester, "2021");
        expect(find.byKey(const Key("picker-create-album")), findsOneWidget);
        await createAlbumNamed(tester, "Ausflug");
      });

      var put = requests.singleWhere((r) => r.method == "PUT");
      expect(Uri.decodeFull(put.url.toString()),
          "$dataUrl/2021/2002-03-03 Ausflug/?file=date",
          reason: "made in the folder shown");
    });

    testWidgets('it is not offered for a folder that moves', (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(treeAnswer, requests);

      await withFakeImageHttp(() async {
        // A folder does not move into an album that is created for it.
        await openEntryPicker(tester, client);
        expect(find.byKey(const Key("picker-create-album")), findsNothing);
      });
    });

    testWidgets('it is not offered where the caller may not add anything',
        (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(
        (request) => pathOf(request) == "/valbum/data/"
            ? json(root.replaceAll(
                '"rights": [{"name": "edit"}]', '"rights": [{"name": "view"}]'))
            : treeAnswer(request),
        requests,
      );

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        expect(find.byKey(const Key("picker-create-album")), findsNothing);
      });
    });
  });

  group('the search field proposes the album to create', () {
    http.Response answer(http.Request request) {
      if (request.method == "PUT") {
        var name = pathOf(request).split("/").where((s) => s.isNotEmpty).last;
        return json('{"path":"$name","message":""}');
      }
      if (request.url.queryParameters["action"] == "move") {
        return json('{"outcomes":['
            '{"name":"a.jpg","newName":"a.jpg","message":""},'
            '{"name":"b.jpg","newName":"b.jpg","message":""}]}');
      }
      if (request.url.queryParameters["type"] == "folders") {
        return json('{}');
      }
      return treeAnswer(request);
    }

    /// Types [text] into the picker's search field and lets the typing rest.
    Future<void> typeSearch(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const Key("picker-search")), text);
      await tester.pump(FolderPickerState.searchDelay);
      await tester.pumpAndSettle();
    }

    Future<void> openCreate(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key("picker-create-album")));
      await tester.pumpAndSettle();
    }

    String titleField(WidgetTester tester) => tester
        .widget<EditableText>(find.descendant(
            of: find.byType(TextFormField).first,
            matching: find.byType(EditableText)))
        .controller
        .text;

    testWidgets('what was looked for is the title, beside the proposed day',
        (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(answer, requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        await typeSearch(tester, "  Ausflug ins Grüne ");
        await openCreate(tester);

        expect(titleField(tester), "Ausflug ins Grüne");
        // The earliest photo still proposes the day.
        expect(find.text("2002-03-03"), findsOneWidget);

        // The proposal is edited before it is confirmed.
        await tester.enterText(find.byType(TextFormField).first, "Ausflug");
        await tester.pumpAndSettle();
        await tester.tap(find.text(testL10n.create));
        await tester.pumpAndSettle();
      });

      var put = requests.singleWhere((r) => r.method == "PUT");
      expect(Uri.decodeFull(put.url.toString()),
          "$dataUrl/2002-03-03 Ausflug/?file=date");
      expect(
          (Resource.read(JsonReader.fromString(put.body)) as AlbumInfo).title,
          "Ausflug");
    });

    testWidgets('a text that begins with a date proposes that date',
        (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(answer, requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        await typeSearch(tester, "2025-11-26 Trip to Bangalore");
        await openCreate(tester);

        expect(titleField(tester), "Trip to Bangalore");
        expect(find.text("2025-11-26"), findsOneWidget);
        expect(find.text("2002-03-03"), findsNothing);

        await tester.tap(find.text(testL10n.create));
        await tester.pumpAndSettle();
      });

      var put = requests.singleWhere((r) => r.method == "PUT");
      expect(Uri.decodeFull(put.url.toString()),
          "$dataUrl/2025-11-26 Trip to Bangalore/?file=date");
    });

    testWidgets('an empty field proposes no title', (tester) async {
      var requests = <http.Request>[];
      var client = recordingClient(answer, requests);

      await withFakeImageHttp(() async {
        await pumpSelection(tester, client);
        await openPicker(tester);
        await typeSearch(tester, "   ");
        await openCreate(tester);

        expect(titleField(tester), "");
        expect(find.text("2002-03-03"), findsOneWidget);
        // Nothing is created without a title.
        await tester.tap(find.text(testL10n.create));
        await tester.pumpAndSettle();
        expect(find.text(testL10n.mustNotBeEmpty), findsOneWidget);
      });

      expect(requests.where((r) => r.method == "PUT"), isEmpty);
    });
  });
}
