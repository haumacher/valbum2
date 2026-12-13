/// One "Image properties" dialog for the description and the labels
/// (issue #323): opened reading — the description and the labels shown, Edit
/// for whoever may change the photo — and switched to editing in place, the
/// same dialog; the description, the place choice and the labels written
/// together, at once outside the edit mode, into the buffer inside it. Driven
/// by taps, as the user does it.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/image_properties.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';

import 'album_labels_widget_test.dart' show FakeLabelServer, chip, pumpAlbum;
import 'photo_menu_test.dart'
    show MenuSpace, albumState, openViewerMenu, photoIn, tapEntry;
import 'util/l10n.dart';
import 'util/photo_space.dart';

/// `trip` with labels: `a.jpg` described and carrying `Day`, `b.jpg`
/// carrying `Party` where the server named its place, `c.jpg` bare.
class LabelSpace extends MenuSpace {
  LabelSpace({super.role, super.rights, super.refusal});

  static String _labeled(
    String name,
    int index, {
    String comment = "",
    List<String> labels = const [],
    bool placed = false,
  }) =>
      '["ImagePart", {"kind": "IMAGE", "name": "$name", '
      '"date": ${1015113600000 + index * 10000}, "width": 2048, '
      '"height": 1536, "orientation": "IDENTITY", "rating": 0, '
      '"comment": "$comment", '
      '"labels": [${labels.map((l) => '{"name": "$l"}').join(", ")}]'
      '${placed ? ', "location": {"latitude": 49.01, "longitude": 8.4}, '
          '"places": {"tags": [{"kind": "PLACE", "name": "Karlsruhe"}]}' : ""}'
      '}]';

  @override
  String get trip => '["AlbumInfo", {"path": "trip", "title": "Trip", '
      '"subTitle": "", "rights": ${rightsOf(rights)}, "parts": ['
      '${_labeled("a.jpg", 0, comment: "Am Meer", labels: ["Day"])}, '
      '${_labeled("b.jpg", 1, labels: ["Party"], placed: true)}, '
      '${_labeled("c.jpg", 2)}'
      ']}]';
}

Finder byKey(String key) => find.byKey(Key(key));

/// The open dialog's element: the same object while it stays open.
Element dialogElement() => find.byType(ImagePropertiesDialog).evaluate().single;

/// The description field of the dialog while editing.
Finder descriptionField() => find
    .descendant(
        of: byKey("image-properties-editing"), matching: find.byType(TextField))
    .first;

/// Whether the chip of [label] is ticked in the editing dialog.
bool ticked(WidgetTester tester, String label) =>
    tester.widget<FilterChip>(byKey("label-option-$label")).selected;

Future<void> tap(WidgetTester tester, String key) async {
  await tester.tap(byKey(key));
  await settle(tester);
}

/// Opens `trip`, then the viewer on [name].
Future<void> openViewer(WidgetTester tester, PhotoSpace space,
    [String name = "a.jpg"]) async {
  await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
  await tester.tap(tileOf(name));
  await settle(tester);
  expect(find.byType(ImageView), findsOneWidget);
}

/// Opens the properties by the viewer's ⋮.
Future<void> openViewerProperties(WidgetTester tester) async {
  await openViewerMenu(tester);
  await tapEntry(tester, "viewer-properties");
}

/// Opens the properties of [name] by a secondary click on its tile.
Future<void> openTileProperties(WidgetTester tester, String name) async {
  await rightClick(tester, name);
  await tapEntry(tester, "tile-context-properties");
}

void main() {
  group("the viewer", () {
    testWidgets(
        "shows description and labels, Edit switches the same dialog, Save "
        "writes both at once", (tester) async {
      var space = LabelSpace();
      await openViewer(tester, space);
      await openViewerProperties(tester);

      expect(byKey("image-properties-read-only"), findsOneWidget);
      expect(
          tester.widget<SelectableText>(byKey("properties-description")).data,
          "Am Meer");
      expect(
          find.descendant(
              of: byKey("properties-labels"),
              matching: byKey("properties-label-Day")),
          findsOneWidget);
      expect(find.text(testL10n.imagePropertiesLabels), findsOneWidget);
      expect(find.byType(TextField), findsNothing, reason: "reading");

      var element = dialogElement();
      var state = tester.state(find.byType(ImagePropertiesDialog));
      await tap(tester, "image-properties-edit");

      // In place: the very dialog, now editing.
      expect(dialogElement(), same(element));
      expect(tester.state(find.byType(ImagePropertiesDialog)), same(state));
      expect(byKey("image-properties-read-only"), findsNothing);
      expect(byKey("image-properties-editing"), findsOneWidget);
      expect(ticked(tester, "Day"), isTrue);
      expect(ticked(tester, "Party"), isFalse, reason: "the album's label");
      expect(byKey("label-new"), findsOneWidget);
      expect(byKey("label-new-add"), findsOneWidget);
      expect(space.puts, isEmpty);

      await tester.enterText(descriptionField(), "Am Meer, abends");
      await tap(tester, "label-option-Party");
      await tap(tester, "image-properties-save");

      expect(space.puts, hasLength(1), reason: "one write for everything");
      expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
      var stored = photoIn(space.lastWritten, "a.jpg");
      expect(stored.comment, "Am Meer, abends");
      expect([for (var l in stored.labels) l.name], ["Day", "Party"]);
      expect(find.byType(ImagePropertiesDialog), findsNothing);
    });

    testWidgets("offers no Edit to whoever may not change the photo",
        (tester) async {
      await openViewer(
          tester, LabelSpace(role: "view", rights: const ["view"]));
      await openViewerProperties(tester);

      expect(byKey("image-properties-read-only"), findsOneWidget);
      expect(byKey("properties-label-Day"), findsOneWidget);
      expect(byKey("image-properties-edit"), findsNothing);
    });

    testWidgets("a long press opens them editing, as before", (tester) async {
      await openViewer(tester, LabelSpace());
      await tester.longPress(byKey("viewer-surface"));
      await settle(tester);
      expect(byKey("image-properties-editing"), findsOneWidget);
      expect(ticked(tester, "Day"), isTrue);
    });

    testWidgets(
        "a photo found by a search is offered the labels of its album and "
        "written there", (tester) async {
      var space = LabelSpace();
      await openSpace(tester, space, const SearchRoute([]));
      await chooseAnne(tester);
      await tester.tap(tileOf("trip/b.jpg"));
      await settle(tester);
      expect(find.byType(ImageView), findsOneWidget);

      await openViewerProperties(tester);
      await tap(tester, "image-properties-edit");
      // The labels of `trip`, where the photo lies, b.jpg's own ticked.
      expect(ticked(tester, "Party"), isTrue);
      expect(ticked(tester, "Day"), isFalse);
      await tap(tester, "label-option-Day");
      await tap(tester, "image-properties-save");

      expect(space.puts, hasLength(1));
      expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
      var stored = photoIn(space.lastWritten, "b.jpg");
      expect([for (var l in stored.labels) l.name], ["Party", "Day"]);
      expect(photoIn(space.lastWritten, "a.jpg").comment, "Am Meer",
          reason: "the rest of the album as it was");
    });
  });

  group("a tile in the view mode", () {
    testWidgets(
        "Edit, Save writes description, place choice and labels at once, an "
        "unticked label taken off", (tester) async {
      var space = LabelSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await openTileProperties(tester, "b.jpg");
      expect(byKey("image-properties-read-only"), findsOneWidget);

      await tap(tester, "image-properties-edit");
      await tester.enterText(descriptionField(), "Feier");
      await tester.tap(byKey("image-place-caption-choice"));
      await settle(tester);
      await tester.tap(find.text(testL10n.placeCaptionHidden).last);
      await settle(tester);
      await tap(tester, "label-option-Party");
      await tap(tester, "label-option-Day");
      expect(space.puts, isEmpty);
      await tap(tester, "image-properties-save");

      expect(space.puts, hasLength(1));
      var stored = photoIn(space.lastWritten, "b.jpg");
      expect(stored.comment, "Feier");
      expect(stored.placeCaption, PlaceCaption.hidden);
      expect([for (var l in stored.labels) l.name], ["Day"]);
      var shown = photoIn(albumState(tester).widget.album, "b.jpg");
      expect([for (var l in shown.labels) l.name], ["Day"]);
      expect(byKey("edit-cancel"), findsNothing, reason: "no edit mode");
    });

    testWidgets(
        "a refused write opens the dialog again editing, with what was "
        "entered", (tester) async {
      var space = LabelSpace(refusal: "The album is read-only.");
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await openTileProperties(tester, "b.jpg");
      await tap(tester, "image-properties-edit");
      await tester.enterText(descriptionField(), "Feier");
      await tap(tester, "label-option-Day");
      await tester.enterText(byKey("label-new"), "Anna");
      await tap(tester, "image-properties-save");

      expect(space.puts, hasLength(1), reason: "the write was asked");
      expect(find.text("The album is read-only."), findsOneWidget);
      expect(byKey("image-properties-editing"), findsOneWidget);
      expect(tester.widget<TextField>(descriptionField()).controller!.text,
          "Feier");
      expect(ticked(tester, "Day"), isTrue);
      expect(ticked(tester, "Party"), isTrue);
      expect(ticked(tester, "Anna"), isTrue,
          reason: "the label typed and not added is kept too");

      // Cancelled: what the server holds.
      await tap(tester, "image-properties-cancel");
      var shown = photoIn(albumState(tester).widget.album, "b.jpg");
      expect(shown.comment, "");
      expect([for (var l in shown.labels) l.name], ["Party"]);
    });

    testWidgets("reading, a tap beside closes it", (tester) async {
      await openSpace(
          tester, LabelSpace(), const ListingOrAlbumRoute(["trip"]));
      await openTileProperties(tester, "a.jpg");
      expect(byKey("image-properties-read-only"), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      expect(find.byType(ImagePropertiesDialog), findsNothing);
    });

    testWidgets(
        "editing, a tap beside does not close it, Escape does and discards",
        (tester) async {
      var space = LabelSpace();
      await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
      await openTileProperties(tester, "a.jpg");
      await tap(tester, "image-properties-edit");
      await tester.enterText(descriptionField(), "Weg damit");
      await tap(tester, "label-option-Party");

      await tester.tapAt(const Offset(4, 4));
      await settle(tester);
      expect(byKey("image-properties-editing"), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(ImagePropertiesDialog), findsNothing);
      expect(space.puts, isEmpty);
      var shown = photoIn(albumState(tester).widget.album, "a.jpg");
      expect(shown.comment, "Am Meer");
      expect([for (var l in shown.labels) l.name], ["Day"]);
    });
  });

  group("the edit tile", () {
    testWidgets(
        "opens them editing; a new label is on the photo and among the "
        "album's chips, saved with the album", (tester) async {
      var server = FakeLabelServer();
      await pumpAlbum(tester, server);
      await tester.longPress(find.byKey(const ValueKey("b.jpg")));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey("b.jpg")),
          matching: find.byIcon(Icons.notes)));
      await tester.pumpAndSettle();

      expect(byKey("image-properties-editing"), findsOneWidget);
      expect(byKey("image-properties-read-only"), findsNothing);
      expect(ticked(tester, "Day"), isFalse);
      expect(ticked(tester, "Party"), isFalse);
      await tester.enterText(byKey("label-new"), " Anna ");
      await tester.tap(byKey("label-new-add"));
      await tester.pumpAndSettle();
      expect(ticked(tester, "Anna"), isTrue);
      await tester.tap(byKey("image-properties-save"));
      await tester.pumpAndSettle();

      expect(server.requests.where((r) => r.method == "PUT"), isEmpty,
          reason: "into the buffer, written by the album's Save");
      var shown = photoIn(albumState(tester).widget.album, "b.jpg");
      expect([for (var l in shown.labels) l.name], ["Anna"]);

      await tester.tap(find.byIcon(Icons.save));
      await tester.pumpAndSettle();
      var put = server.requests.singleWhere((r) => r.method == "PUT");
      var stored = Resource.fromString(put.body) as AlbumInfo;
      expect([for (var l in photoIn(stored, "b.jpg").labels) l.name], ["Anna"]);
      expect(chip("Anna"), findsOneWidget, reason: "among the album's chips");
    });
  });
}
