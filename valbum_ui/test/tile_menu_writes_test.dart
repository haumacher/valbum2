/// A thumbnail's menu offers what the viewer's offers (issue #327): outside
/// a mode with a selection — an album in its view mode, a saved search, the
/// search, an entry of the bell — the menu of a tile offers for its one photo
/// everything the viewer offers for it, under the same rights, plus Open,
/// Select and Edit, and writes it at once into the album the photo lies in,
/// exactly as the viewer writes it; the grid shows the change. Every entry of
/// every photo menu has its icon. Driven by a secondary click on the tile, as
/// the user does it.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jsontool/jsontool.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/menu_rows.dart';
import 'package:valbum_ui/resource.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'crop_album_test.dart'
    show FakeAlbumServer, cropTo, pumpInbox, secondaryClick, tileUrl;
import 'photo_menu_test.dart'
    show MenuSpace, albumState, openViewerMenu, photoIn, tapEntry;
import 'util/fake_image_http.dart';
import 'util/fake_video_player.dart';
import 'util/l10n.dart';
import 'util/photo_space.dart';

/// The ids of the entries and rows of the open photo's menu keyed [prefix]:
/// `<prefix>-<id>`, the viewer's few keys of old mapped to their ids.
Set<String> offeredIds(String prefix) {
  const renamed = {"add-to-collection": "collect"};
  var ids = <String>{};
  for (var element in find
      .byWidgetPredicate((widget) =>
          (widget is PopupMenuItem || widget is MenuButtonRow) &&
          widget.key is ValueKey<String>)
      .evaluate()) {
    var key = (element.widget.key as ValueKey<String>).value;
    if (key.startsWith("$prefix-")) {
      var id = key.substring(prefix.length + 1);
      ids.add(renamed[id] ?? id);
    }
  }
  return ids;
}

/// Closes the open menu.
Future<void> closeMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await settle(tester);
}

/// The entries that write: none of them for whoever may not write.
const List<String> writing = [
  "rate",
  "privacy",
  "turn",
  "crop",
  "time",
  "label",
  "album-picture",
  "edit-persons",
  "reset-poster",
  "move",
  "remove-from-collection",
  "delete",
];

/// One photo seen by one caller: the space, the view its tile is in, the
/// tile.
class Seen {
  final String name;
  final PhotoSpace Function() space;
  final VAlbumRoute route;
  final String tile;
  final bool video;

  Seen(this.name, this.space, this.route, this.tile, {this.video = false});
}

PhotoSpace editor() => PhotoSpace(faces: true);

PhotoSpace member() =>
    PhotoSpace(role: "view", rights: const ["view", "download"], faces: true);

PhotoSpace looker() =>
    PhotoSpace(role: "view", rights: const ["view"], faces: true);

final List<Seen> seen = [
  Seen("album, editor", editor, const ListingOrAlbumRoute(["trip"]), "a.jpg"),
  Seen("album, member who may download", member,
      const ListingOrAlbumRoute(["trip"]), "a.jpg"),
  Seen("album, member who may look", looker,
      const ListingOrAlbumRoute(["trip"]), "a.jpg"),
  Seen("album, editor, a video", () => PhotoSpace(aKind: "VIDEO"),
      const ListingOrAlbumRoute(["trip"]), "a.jpg",
      video: true),
  Seen("collection, editor", editor, const ListingOrAlbumRoute(["Best"]),
      "b.jpg"),
  Seen("saved search, editor", editor, const ListingOrAlbumRoute(["Saved"]),
      "trip/b.jpg"),
  Seen("saved search, member", member, const ListingOrAlbumRoute(["Saved"]),
      "trip/b.jpg"),
  Seen("search, editor", editor, const SearchRoute([]), "trip/b.jpg"),
  Seen("entry of the bell, editor", editor, const NewsRoute(["trip"], newsKey),
      "b.jpg"),
];

/// Opens [view] and, for the search, asks it.
Future<PhotoSpace> openSeen(WidgetTester tester, Seen view) async {
  if (view.video) {
    VideoPlayerPlatform.instance = FakeVideoPlayerPlatform();
  }
  var space = view.space();
  await openSpace(tester, space, view.route);
  if (view.route is SearchRoute) {
    await chooseAnne(tester);
  }
  return space;
}

/// Whether the tile of [name] holds an [Icon] in every entry of its open
/// menu — and the menu has entries.
void expectIconsEverywhere(String surface) {
  var items = find.byWidgetPredicate((widget) => widget is PopupMenuItem);
  expect(items, findsWidgets, reason: "$surface: the menu is open");
  for (var element in items.evaluate()) {
    var key = element.widget.key;
    expect(
        find.descendant(
            of: find.byElementPredicate((e) => identical(e, element)),
            matching: find.byType(Icon)),
        findsWidgets,
        reason: "$surface: $key has its icon");
  }
}

void main() {
  group("written at once from a tile of the album's view mode", () {
    testWidgets(
        "the crop: the editor, the crop request for that photo, the tile "
        "cut — and no edit mode", (tester) async {
      var server = FakeAlbumServer();
      await pumpInbox(tester, server);
      expect(find.byKey(const Key("edit-cancel")), findsNothing);

      await secondaryClick(tester, "b.jpg");
      expect(find.byKey(const Key("tile-context-crop")), findsOneWidget);
      await tester.tap(find.byKey(const Key("tile-context-crop")));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("crop-editor")), findsOneWidget,
          reason: "the editor, not the viewer");
      await withFakeImageHttp(
          () => cropTo(tester, const Rect.fromLTRB(0.1, 0.1, 0.6, 0.9)));

      var post = server.requests.singleWhere((r) => r.method == "POST");
      expect(post.url.queryParameters["action"], "crop");
      var sent =
          AbstractImage.read(JsonReader.fromString(post.body)) as ImagePart;
      expect(sent.name, "b.jpg");
      expect(server.image("b.jpg").crop!.x, closeTo(0.1, 0.01));
      expect(tileUrl(tester, "b.jpg"), contains("crop=0.1"),
          reason: "the tile is drawn cut at once");
      expect(find.byKey(const Key("edit-cancel")), findsNothing,
          reason: "the album stays in its view mode");
      expect(server.requests.where((r) => r.method == "PUT"), isEmpty,
          reason: "a crop has its own request");
    });

    testWidgets(
        "the rating row writes the rating; rated below the filter the tile "
        "is gone", (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));

      await rightClick(tester, "a.jpg");
      await tapEntry(tester, "tile-context-rate-very-good");
      expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
      expect(photoIn(space.lastWritten, "a.jpg").rating, 2);
      expect(tileOf("a.jpg"), findsOneWidget);
      expect(find.byKey(const Key("edit-cancel")), findsNothing);

      await rightClick(tester, "b.jpg");
      await tapEntry(tester, "tile-context-rate-poor");
      expect(space.puts, hasLength(2));
      expect(photoIn(space.lastWritten, "b.jpg").rating, -1);
      expect(tileOf("b.jpg"), findsNothing,
          reason: "a poor photo is below the album's filter");
      expect(tileOf("c.jpg"), findsOneWidget);
    });

    testWidgets("the turn row turns the tile", (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      var before = tester.getSize(tileOf("a.jpg"));
      expect(before.width, greaterThan(before.height));

      await rightClick(tester, "a.jpg");
      await tapEntry(tester, "tile-context-turn-right");

      expect(photoIn(space.lastWritten, "a.jpg").orientation,
          isNot(Orientation.identity));
      expect(photoIn(albumState(tester).widget.album, "a.jpg").orientation,
          photoIn(space.lastWritten, "a.jpg").orientation);
      expect(
          find.descendant(
              of: tileOf("a.jpg"), matching: find.byType(RotatedBox)),
          findsOneWidget,
          reason: "the picture is drawn turned");
      var after = tester.getSize(tileOf("a.jpg"));
      expect(after.height, greaterThan(after.width),
          reason: "the tile stands upright");
      expect(find.byKey(const Key("edit-cancel")), findsNothing);
    });

    testWidgets("a refused write leaves the tile as it was and says why",
        (tester) async {
      var space = MenuSpace(refusal: "The album is read-only.");
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));

      await rightClick(tester, "b.jpg");
      await tapEntry(tester, "tile-context-rate-poor");

      expect(space.puts, hasLength(1), reason: "the write was asked");
      expect(find.text("The album is read-only."), findsOneWidget);
      expect(tileOf("b.jpg"), findsOneWidget, reason: "still shown");
      expect(photoIn(albumState(tester).widget.album, "b.jpg").rating, 0,
          reason: "as the server holds it");

      await rightClick(tester, "b.jpg");
      expect(
          tester
                  .widget<IconButton>(
                      find.byKey(const Key("tile-context-rate-poor")))
                  .isSelected ??
              false,
          isFalse);
    });

    testWidgets("the properties edit the description, written at once",
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await rightClick(tester, "b.jpg");
      await tapEntry(tester, "tile-context-properties");
      // Opened reading (#323); Edit switches to the field in place.
      expect(
          find.byKey(const Key("image-properties-read-only")), findsOneWidget);
      await tester.tap(find.byKey(const Key("image-properties-edit")));
      await settle(tester);
      expect(find.byKey(const Key("image-properties-read-only")), findsNothing);
      await tester.enterText(find.byType(TextField).first, "Am Meer");
      await tester.tap(find.text(testL10n.save));
      await settle(tester);

      expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
      expect(photoIn(space.lastWritten, "b.jpg").comment, "Am Meer");
      expect(photoIn(albumState(tester).widget.album, "b.jpg").comment,
          "Am Meer");
      expect(find.byKey(const Key("edit-cancel")), findsNothing);
    });

    testWidgets(
        "\"Edit persons\" opens the viewer on the photo in the edit-persons "
        "mode", (tester) async {
      await openSpace(
          tester, PhotoSpace(faces: true), const ListingOrAlbumRoute(["trip"]));
      await rightClick(tester, "b.jpg");
      await tapEntry(tester, "tile-context-edit-persons");

      expect(routeOf(tester), const ImageRoute(["trip"], "b.jpg"));
      expect(find.byKey(const Key("viewer-mark-face")), findsOneWidget,
          reason: "the faces are being named");
    });
  });

  testWidgets(
      "a search result: the crop is written into the album the photo lies in",
      (tester) async {
    var space = MenuSpace();
    await openSpace(tester, space, const SearchRoute([]));
    await chooseAnne(tester);

    await rightClick(tester, "trip/a.jpg");
    await tapEntry(tester, "tile-context-crop");
    expect(find.byKey(const Key("crop-editor")), findsOneWidget);
    await withFakeImageHttp(
        () => cropTo(tester, const Rect.fromLTRB(0.1, 0.1, 0.6, 0.9)));
    await settle(tester);

    var post = space.posts("crop").single;
    expect(Uri.decodeFull(post.url.path), "/valbum/data/trip/",
        reason: "the album the photo lies in, not the folder searched");
    var sent =
        AbstractImage.read(JsonReader.fromString(post.body)) as ImagePart;
    expect(sent.name, "a.jpg", reason: "its own name there");
    expect(sent.crop!.x, closeTo(0.1, 0.01));
    expect(tileUrl(tester, "trip/a.jpg"), contains("crop=0.1"));
  });

  testWidgets("a reader without edit is offered none of the writing entries",
      (tester) async {
    await openSpace(tester, member(), const ListingOrAlbumRoute(["trip"]));
    await rightClick(tester, "a.jpg");
    var ids = offeredIds("tile-context");
    expect(ids, containsAll(["open", "properties", "download"]));
    for (var id in writing) {
      expect(ids, isNot(contains(id)), reason: id);
    }
  });

  group("the same photo offers the same, on its tile and in the viewer", () {
    for (var view in seen) {
      testWidgets(view.name, (tester) async {
        await openSeen(tester, view);
        await rightClick(tester, view.tile);
        var onTile = offeredIds("tile-context");
        await closeMenu(tester);

        await tester.tap(tileOf(view.tile));
        await settle(tester);
        expect(find.byType(ImageView), findsOneWidget);
        await openViewerMenu(tester);
        var inViewer = offeredIds("viewer");
        await closeMenu(tester);

        expect(onTile, {
          ...inViewer.difference({"use-as-poster"}),
          ...onTile.intersection({"open", "select", "edit"}),
        });
        expect(onTile, contains("open"));
        if (view.video) {
          expect(inViewer, contains("use-as-poster"));
        }
        expect(onTile.difference(inViewer),
            everyElement(isIn(["open", "select", "edit"])));
      });
    }
  });

  group("every entry of every photo menu has its icon", () {
    for (var (surface, space, route, tile, prepare) in [
      (
        "album tile, view mode",
        editor,
        const ListingOrAlbumRoute(["trip"]),
        "a.jpg",
        null,
      ),
      (
        "album tile, edit mode",
        editor,
        const ListingOrAlbumRoute(["trip"]),
        "a.jpg",
        (WidgetTester tester) => longPressOn(tester, "a.jpg"),
      ),
      (
        "album tile, select mode",
        member,
        const ListingOrAlbumRoute(["trip"]),
        "a.jpg",
        (WidgetTester tester) => longPressOn(tester, "a.jpg"),
      ),
      (
        "inbox tile",
        editor,
        const ListingOrAlbumRoute(["Inbox"]),
        "a.jpg",
        null,
      ),
      (
        "search result",
        editor,
        const SearchRoute([]),
        "trip/a.jpg",
        chooseAnne
      ),
      (
        "saved search",
        editor,
        const ListingOrAlbumRoute(["Saved"]),
        "trip/a.jpg",
        null,
      ),
      (
        "entry of the bell",
        editor,
        const NewsRoute(["trip"], newsKey),
        "a.jpg",
        null,
      ),
    ]) {
      testWidgets(surface, (tester) async {
        await openSpace(tester, space(), route);
        await prepare?.call(tester);
        await rightClick(tester, tile);
        expectIconsEverywhere(surface);
      });
    }

    testWidgets("viewer", (tester) async {
      await openSpace(tester, editor(), const ImageRoute(["trip"], "a.jpg"));
      await openViewerMenu(tester);
      expectIconsEverywhere("viewer");
    });
  });

  group("the modes with a selection keep what #322 left", () {
    testWidgets("the edit mode acts on the selection, into the buffer",
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "a.jpg");
      await rightClick(tester, "a.jpg");
      expect(offeredIds("tile-context"), {
        "rate",
        "privacy",
        "turn",
        "crop",
        "properties",
        "time",
        "label",
        "album-picture",
        "move",
        "collect",
        "download",
        "delete",
        "same-camera",
      });
      await tapEntry(tester, "tile-context-rate-good");
      expect(space.puts, isEmpty, reason: "saved with the album");
      expect(albumState(tester).dirty, isTrue);
    });

    testWidgets("the select mode offers what it did", (tester) async {
      await openSpace(tester, member(), const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "a.jpg");
      await rightClick(tester, "a.jpg");
      expect(offeredIds("tile-context"), {
        "open",
        "properties",
        "collect",
        "download",
        "same-camera",
      });
    });
  });
}
