/// The photo's ⋮ (issue #322): one menu of a photo, the same entries in the
/// same order on the edit tile (its ⋮ button), on a secondary click and in
/// the viewer, with the rating, visibility and turn rows; the album's ⋮
/// holds what concerns the album. Driven by taps, as the user does it.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/photo_actions.dart';
import 'package:valbum_ui/resource.dart';
import 'package:valbum_ui/trash_view.dart' show trashRating;

import 'util/l10n.dart';
import 'util/photo_space.dart';

/// [PhotoSpace] with a second album `Other` to move into, a refusal of the
/// writes where asked, and portrait photographs in `trip` where asked.
class MenuSpace extends PhotoSpace {
  /// The reason every write of a sidecar is refused with; `null` accepts.
  String? refusal;

  /// Whether the photographs of `trip` are tall and narrow.
  bool portrait;

  MenuSpace({
    super.role,
    super.rights,
    this.refusal,
    this.portrait = false,
  });

  String get other => '["AlbumInfo", {"path": "Other", "title": "Other", '
      '"subTitle": "", "rights": ${rightsOf(rights)}, "parts": []}]';

  static String tall(String name, int index) =>
      '["ImagePart", {"kind": "IMAGE", "name": "$name", '
      '"date": ${1015113600000 + index * 10000}, "width": 1000, '
      '"height": 3000, "orientation": "IDENTITY", "rating": 0}]';

  String get tallTrip => '["AlbumInfo", {"path": "trip", "title": "Trip", '
      '"subTitle": "", "rights": ${rightsOf(rights)}, "parts": ['
      '${[
        for (var (i, name) in tripNames(0).indexed) tall(name, i)
      ].join(", ")}'
      ']}]';

  @override
  http.Response answer(http.Request request) {
    var path = Uri.decodeFull(request.url.path);
    var query = request.url.queryParameters;
    if (request.method == "PUT") {
      var reason = refusal;
      return reason == null
          ? http.Response("", 200)
          : http.Response('["ErrorInfo", {"message": "$reason"}]', 403);
    }
    if (request.method == "POST" && query["action"] == "move") {
      return json('{"outcomes":[{"name":"a.jpg","newName":"a.jpg",'
          '"message":""}]}');
    }
    var plain = query["type"] == null || query["type"] == "json";
    if (request.method == "GET" && plain) {
      switch (path) {
        case "/valbum/data/":
          return json('["ListingInfo", {"path": "", "title": "Library", '
              '"folders": [{"name": "trip", "title": "Trip"}, '
              '{"name": "Other", "title": "Other"}]}]');
        case "/valbum/data/Other/":
          return json(other);
        case "/valbum/data/trip/" when portrait:
          return json(tallTrip);
      }
    }
    return super.answer(request);
  }

  /// The writes of sidecars, in order.
  List<http.Request> get puts => [
        for (var request in requests)
          if (request.method == "PUT") request,
      ];

  /// The album the last write carried.
  AlbumInfo get lastWritten => Resource.fromString(puts.last.body) as AlbumInfo;
}

/// The photo [name] of [album], wherever it stands.
ImagePart photoIn(AlbumInfo album, String name) {
  for (var part in album.parts) {
    var images = part is ImageGroup
        ? part.images
        : part is ImagePart
            ? [part]
            : const <ImagePart>[];
    for (var image in images) {
      if (image.name == name) {
        return image;
      }
    }
  }
  throw StateError("No photo $name");
}

/// Opens the viewer's ⋮.
Future<void> openViewerMenu(WidgetTester tester) async {
  await tester.tap(find.descendant(
      of: find.byKey(const Key("viewer-menu")),
      matching: find.byType(PopupMenuButton<void Function(BuildContext)>)));
  await settle(tester);
}

/// Taps [key] in the open menu, scrolled into view first.
Future<void> tapEntry(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await settle(tester);
  await tester.tap(find.byKey(Key(key)));
  await settle(tester);
}

/// Whether the row button [key] of the open menu is highlighted.
bool highlighted(WidgetTester tester, String key) =>
    tester.widget<IconButton>(find.byKey(Key(key))).isSelected ?? false;

/// The state of the album page on top.
AlbumContentState albumState(WidgetTester tester) =>
    tester.state<AlbumContentState>(find.byType(AlbumContent).last);

/// The ⋮ on the tile of [name].
Finder tileMenu(String name) => find.descendant(
    of: tileOf(name), matching: find.byKey(const Key("tile-menu")));

/// Sets the test screen to [size], one logical pixel a device pixel.
void screen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Taps with a missed hit test failing the test instead of warning: the
/// control is really there for a finger.
Future<void> tapForReal(WidgetTester tester, Finder finder) async {
  var before = WidgetController.hitTestWarningShouldBeFatal;
  WidgetController.hitTestWarningShouldBeFatal = true;
  try {
    await tester.tap(finder);
  } finally {
    WidgetController.hitTestWarningShouldBeFatal = before;
  }
  await settle(tester);
}

void main() {
  group("the viewer's rating row", () {
    testWidgets('rates the photo shown into its album at once, and back',
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));

      await openViewerMenu(tester);
      expect(highlighted(tester, "viewer-rate-very-good"), isFalse);
      await tapEntry(tester, "viewer-rate-very-good");

      expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
      expect(photoIn(space.lastWritten, "a.jpg").rating, 2);
      expect(routeOf(tester), const ImageRoute(["trip"], "a.jpg"),
          reason: "a very good photo stays shown");

      // The highlighted button resets to unrated.
      await openViewerMenu(tester);
      expect(highlighted(tester, "viewer-rate-very-good"), isTrue);
      await tapEntry(tester, "viewer-rate-very-good");
      expect(space.puts, hasLength(2));
      expect(photoIn(space.lastWritten, "a.jpg").rating, 0);
    });

    testWidgets('a refused write leaves the old rating and says why',
        (tester) async {
      var space = MenuSpace(refusal: "The album is read-only.");
      await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));

      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-rate-very-good");

      expect(space.puts, hasLength(1), reason: "the write was asked");
      expect(find.text("The album is read-only."), findsOneWidget);
      await openViewerMenu(tester);
      for (var name in ["very-good", "good", "poor", "trash"]) {
        expect(highlighted(tester, "viewer-rate-$name"), isFalse,
            reason: "$name: the photo is unrated, as the server holds it");
      }
    });

    testWidgets(
        'as trash goes on to the next photo, the previous at the end, and '
        'back to the album where none is left', (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "b.jpg"));

      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-rate-trash");
      expect(photoIn(space.lastWritten, "b.jpg").rating, trashRating);
      expect(routeOf(tester), const ImageRoute(["trip"], "c.jpg"));

      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-rate-trash");
      expect(routeOf(tester), const ImageRoute(["trip"], "a.jpg"),
          reason: "the last one goes back to the previous one shown");

      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-rate-trash");
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]),
          reason: "none is left to show");
      expect(space.puts, hasLength(3));
    });

    testWidgets('is not there for a reader without edit', (tester) async {
      var space = MenuSpace(role: "view", rights: const ["view", "download"]);
      await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));

      await openViewerMenu(tester);
      expect(find.byKey(const Key("viewer-properties")), findsOneWidget);
      for (var key in [
        "viewer-rate",
        "viewer-privacy",
        "viewer-turn",
        "viewer-label",
        "viewer-time",
        "viewer-album-picture",
        "viewer-move",
        "viewer-delete",
      ]) {
        expect(find.byKey(Key(key)), findsNothing, reason: key);
      }
    });

    testWidgets('opened from a search, writes into the album the photo lies in',
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      await tester.tap(tileOf("trip/a.jpg"));
      await settle(tester);
      expect(find.byType(ImageView), findsOneWidget);

      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-rate-very-good");

      var put = space.puts.single;
      expect(Uri.decodeFull(put.url.path), "/valbum/data/trip/");
      var written = space.lastWritten;
      expect(photoIn(written, "a.jpg").rating, 2);
      expect(photoIn(written, "b.jpg").rating, 0);
    });
  });

  group("the viewer's move", () {
    testWidgets('moves the photo shown and shows the next one', (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "a.jpg"));

      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-move");
      await tester.tap(find.byKey(const Key("picker-folder-Other")));
      await settle(tester);
      await tester.tap(find.byKey(const Key("picker-confirm")));
      await settle(tester);

      var post = space.posts("move").single;
      expect(Uri.decodeFull(post.url.path), "/valbum/data/trip/");
      expect(post.body, '{"target":"Other","names":[{"name":"a.jpg"}]}');
      expect(routeOf(tester), const ImageRoute(["trip"], "b.jpg"));
    });

    testWidgets('is refused with unsaved edits in the session', (tester) async {
      var space = MenuSpace();
      var delegate =
          await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      // The edit mode, an edit not saved.
      await longPressOn(tester, "a.jpg");
      await tester.tap(find.descendant(
          of: tileOf("a.jpg"), matching: find.byKey(const Key("rating-good"))));
      await settle(tester);
      expect(albumState(tester).dirty, isTrue);

      delegate.go(const ImageRoute(["trip"], "b.jpg"));
      await settle(tester);
      expect(find.byType(ImageView), findsOneWidget);
      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-move");

      expect(find.text(testL10n.saveOrDiscardFirst), findsOneWidget);
      expect(find.byKey(const Key("folder-picker")), findsNothing);
      expect(space.posts("move"), isEmpty);
    });
  });

  group("the edit tile's ⋮", () {
    testWidgets(
        'is a finger\'s target on a narrow portrait tile of a phone, and '
        'its visibility row sets the whole selection', (tester) async {
      screen(tester, const Size(360, 640));
      var space = MenuSpace(portrait: true);
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "a.jpg");
      await longPressOn(tester, "b.jpg");
      expect(albumState(tester).selection, hasLength(2));

      var button = tileMenu("b.jpg");
      expect(button, findsOneWidget);
      var size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(28));
      expect(size.height, greaterThanOrEqualTo(28));
      await tapForReal(tester, button);
      expect(find.byKey(const Key("tile-context-privacy")), findsOneWidget);

      await tapEntry(tester, "tile-context-privacy-private");
      var album = albumState(tester).widget.album;
      expect(photoIn(album, "a.jpg").privacy, privacyPrivate);
      expect(photoIn(album, "b.jpg").privacy, privacyPrivate);
      expect(photoIn(album, "c.jpg").privacy, privacyPublic,
          reason: "not selected");
      expect(albumState(tester).dirty, isTrue);
    });

    testWidgets('reaches every action the edit mode allows, by touch alone',
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "a.jpg");
      var state = albumState(tester);
      var image = photoIn(state.widget.album, "a.jpg");
      var allowed = [
        for (var action in photoActions)
          if (action.offeredOn(image, state.photoFacts)) action,
      ];
      expect(
          allowed,
          containsAll([
            PhotoAction.rate,
            PhotoAction.privacy,
            PhotoAction.turn,
            PhotoAction.time,
            PhotoAction.labels,
            PhotoAction.albumPicture,
            PhotoAction.move,
            PhotoAction.delete,
            PhotoAction.sameCamera,
            PhotoAction.properties,
          ]));

      await tapForReal(tester, tileMenu("a.jpg"));
      for (var action in allowed) {
        expect(find.byKey(Key("tile-context-${action.id}")), findsOneWidget,
            reason: action.id);
      }
    });
  });

  group("the album's ⋮ in the edit mode", () {
    testWidgets(
        'holds none of the selection\'s entries, and sets the lowest rating '
        'shown in one tap', (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "a.jpg");
      await longPressOn(tester, "b.jpg");
      expect(albumState(tester).selection, hasLength(2));

      await tester.tap(find.byIcon(Icons.more_vert).last);
      await settle(tester);
      for (var key in [
        "label-selection",
        "add-to-collection",
        "remove-from-collection",
      ]) {
        expect(find.byKey(Key(key)), findsNothing, reason: key);
      }
      // The move and the download are the album's and the whole view's.
      expect(
          find.descendant(
              of: find.byKey(const Key("move-to")),
              matching: find.text(testL10n.moveAlbumTo)),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key("download-selection")),
              matching: find.text(testL10n.downloadSelection(3))),
          findsOneWidget);

      await tapEntry(tester, "min-rating-2");
      expect(albumState(tester).minRating, 2);
      expect(find.byKey(const Key("minRating")), findsNothing,
          reason: "the menu closed with the tap");
    });
  });
}
