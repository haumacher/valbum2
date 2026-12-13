/// The keys of the album's edit mode and of the viewer (issue #325), sent as
/// the user types them: `R` `L` `F` turn, `+` `-` step the rating, `2` `1`
/// `0` `9` set it, `Delete` puts into the trash after the question — on the
/// highlighted tile, the selection it is part of, or the selection; a group
/// and a folded burst turned with all of their photos; the keys of the
/// group's page; and `Escape`, which goes one level up everywhere once
/// everything open has been closed.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/album_layout.dart' show ToImage;
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';
import 'package:valbum_ui/trash_view.dart' show trashRating;

import 'album_stacks_gestures_test.dart' show burstA, pumpTwin;
import 'photo_menu_test.dart' show MenuSpace, openViewerMenu, photoIn, tapEntry;
import 'tile_keys_test.dart' show desk, highlighted, press;
import 'util/l10n.dart';
import 'util/photo_space.dart';

/// Types [character] by [key], as a keyboard does.
Future<void> type(WidgetTester tester, String character,
    {LogicalKeyboardKey? key}) async {
  var logical = key ?? _keyOf(character);
  await tester.sendKeyDownEvent(logical, character: character);
  await tester.sendKeyUpEvent(logical);
  await settle(tester);
}

LogicalKeyboardKey _keyOf(String character) => switch (character) {
      "r" || "R" => LogicalKeyboardKey.keyR,
      "l" || "L" => LogicalKeyboardKey.keyL,
      "f" || "F" => LogicalKeyboardKey.keyF,
      "+" => LogicalKeyboardKey.equal,
      "-" => LogicalKeyboardKey.minus,
      "0" => LogicalKeyboardKey.digit0,
      "1" => LogicalKeyboardKey.digit1,
      "2" => LogicalKeyboardKey.digit2,
      "9" => LogicalKeyboardKey.digit9,
      _ => throw ArgumentError(character),
    };

/// The album page on top.
AlbumContentState albumState(WidgetTester tester) =>
    tester.state<AlbumContentState>(find.byType(AlbumContent).last);

AlbumInfo album(WidgetTester tester) => albumState(tester).widget.album;

/// The orientation of the photo [name] as the album page holds it.
Orientation orientationOf(WidgetTester tester, String name) =>
    photoIn(album(tester), name).orientation;

/// The rating of the photo [name] as the album page holds it.
int ratingOf(WidgetTester tester, String name) =>
    photoIn(album(tester), name).rating;

Set<String> selectionOf(WidgetTester tester) => {
      for (var part in albumState(tester).selection)
        if (part is AbstractImage) ToImage.toImage(part).name,
    };

final Orientation right = OrientationOps.rotR(Orientation.identity);
final Orientation left = OrientationOps.rotL(Orientation.identity);
final Orientation flipped = OrientationOps.flipV(Orientation.identity);

/// One photo of `trip` as the server answers it.
String part(String name, int index, {int rating = 0, String? refHash}) =>
    '["ImagePart", {"kind": "IMAGE", "name": "$name", '
    '"date": ${1015113600000 + index * 10000}, "width": 2048, '
    '"height": 1536, "orientation": "IDENTITY", "rating": $rating'
    '${refHash == null ? "" : ', "ref": {"hash": "$refHash", "path": "x/$name"}'}}]';

/// A member of a group as the server answers it.
String member(String name, int index) => '{"kind": "IMAGE", "name": "$name", '
    '"date": ${1015113600000 + index * 10000}, "width": 2048, '
    '"height": 1536, "orientation": "IDENTITY", "rating": 0}';

/// [MenuSpace] whose album `trip` is [parts].
class TripSpace extends MenuSpace {
  final List<String> parts;

  TripSpace(this.parts, {super.role, super.rights});

  @override
  String get trip => '["AlbumInfo", {"path": "trip", "title": "Trip", '
      '"subTitle": "", "rights": ${rightsOf(rights)}, '
      '"parts": [${parts.join(", ")}]}]';
}

/// `a.jpg`, the group `g1.jpg`/`g2.jpg` shown by `g1.jpg`, and `c.jpg`.
TripSpace groupSpace() => TripSpace([
      part("a.jpg", 0),
      '["ImageGroup", {"representative": 0, "images": '
          '[${member("g1.jpg", 1)}, ${member("g2.jpg", 2)}]}]',
      part("c.jpg", 3),
    ]);

/// Opens `trip` of [space] and enters the edit mode by a long press on the
/// tile of [select], which is selected afterwards.
///
/// [minRating] is the lowest rating shown, as the album's menu sets it.
Future<void> editTrip(WidgetTester tester, PhotoSpace space,
    {String select = "a.jpg", int? minRating}) async {
  desk(tester);
  await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
  if (minRating != null) {
    albumState(tester).setMinRating(minRating);
    await settle(tester);
  }
  await longPressOn(tester, select);
  expect(find.byKey(const Key("edit-cancel")), findsOneWidget);
}

/// Shows the highlight on the tile the long press put it on, and moves it
/// [steps] tiles on to the right.
Future<void> walk(WidgetTester tester, int steps) async {
  await press(tester, LogicalKeyboardKey.arrowRight);
  for (var step = 0; step < steps; step++) {
    await press(tester, LogicalKeyboardKey.arrowRight);
  }
}

/// Selects the tile of [name] in addition, as Ctrl and a click do.
Future<void> ctrlTap(WidgetTester tester, String name) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  var box = tester.getRect(tileOf(name));
  await tester.tapAt(Offset(box.left + 8, box.center.dy));
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await settle(tester);
}

void main() {
  group('turning in the edit mode', () {
    for (var (letter, turned) in [("R", right), ("L", left), ("F", flipped)]) {
      testWidgets('$letter turns the highlighted tile into the buffer',
          (tester) async {
        await editTrip(tester, PhotoSpace());
        await walk(tester, 1);
        expect(highlighted(tester), "b.jpg");

        await type(tester, letter.toLowerCase());

        expect(orientationOf(tester, "b.jpg"), turned);
        expect(orientationOf(tester, "a.jpg"), Orientation.identity);
        expect(albumState(tester).session.dirty, isTrue);
      });
    }

    testWidgets('upper case turns as well', (tester) async {
      await editTrip(tester, PhotoSpace());
      await walk(tester, 0);
      await type(tester, "R");
      expect(orientationOf(tester, "a.jpg"), right);
    });

    testWidgets('three selected, the highlight on one: all three turn',
        (tester) async {
      await editTrip(tester, PhotoSpace(extra: 1));
      await ctrlTap(tester, "b.jpg");
      await ctrlTap(tester, "c.jpg");
      expect(selectionOf(tester), {"a.jpg", "b.jpg", "c.jpg"});
      // The click put the highlight on c.jpg, unseen: the arrow shows it.
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "c.jpg");

      await type(tester, "r");

      for (var name in ["a.jpg", "b.jpg", "c.jpg"]) {
        expect(orientationOf(tester, name), right, reason: name);
      }
      expect(orientationOf(tester, "img0.jpg"), Orientation.identity);
    });

    testWidgets('the highlight outside the selection turns that tile alone',
        (tester) async {
      await editTrip(tester, PhotoSpace(extra: 1));
      await ctrlTap(tester, "b.jpg");
      await ctrlTap(tester, "c.jpg");
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "img0.jpg");

      await type(tester, "r");

      expect(orientationOf(tester, "img0.jpg"), right);
      for (var name in ["a.jpg", "b.jpg", "c.jpg"]) {
        expect(orientationOf(tester, name), Orientation.identity, reason: name);
      }
    });

    testWidgets('no highlight: the selection turns', (tester) async {
      await editTrip(tester, PhotoSpace());
      await ctrlTap(tester, "c.jpg");
      await type(tester, "f");
      expect(orientationOf(tester, "a.jpg"), flipped);
      expect(orientationOf(tester, "b.jpg"), Orientation.identity);
      expect(orientationOf(tester, "c.jpg"), flipped);
    });

    testWidgets('neither highlight nor selection: nothing turns',
        (tester) async {
      await editTrip(tester, PhotoSpace());
      await ctrlTap(tester, "a.jpg");
      expect(selectionOf(tester), isEmpty);
      await type(tester, "r");
      for (var name in ["a.jpg", "b.jpg", "c.jpg"]) {
        expect(orientationOf(tester, name), Orientation.identity);
      }
      expect(albumState(tester).session.dirty, isFalse);
    });

    testWidgets('the turn button of one of three selected turns all three',
        (tester) async {
      await editTrip(tester, PhotoSpace(extra: 1));
      await ctrlTap(tester, "b.jpg");
      await ctrlTap(tester, "c.jpg");

      await tester.tap(find.descendant(
          of: tileOf("b.jpg"), matching: find.byIcon(Icons.rotate_right)));
      await settle(tester);

      for (var name in ["a.jpg", "b.jpg", "c.jpg"]) {
        expect(orientationOf(tester, name), right, reason: name);
      }
      expect(orientationOf(tester, "img0.jpg"), Orientation.identity);
    });
  });

  group('rating in the edit mode', () {
    TripSpace ratings(List<int> values) => TripSpace([
          for (var (index, name) in ["a.jpg", "b.jpg", "c.jpg"].indexed)
            part(name, index, rating: values[index]),
        ]);

    testWidgets('+ steps unrated to good to very good, and stays',
        (tester) async {
      await editTrip(tester, minRating: -1, ratings([0, 0, 0]));
      await walk(tester, 1);
      for (var expected in [1, 2, 2]) {
        await type(tester, "+");
        expect(ratingOf(tester, "b.jpg"), expected);
      }
      expect(ratingOf(tester, "a.jpg"), 0);
      expect(albumState(tester).session.dirty, isTrue);
    });

    testWidgets('- steps down to poor, and stays: never into the trash',
        (tester) async {
      await editTrip(tester, minRating: -1, ratings([0, 2, 0]));
      await walk(tester, 1);
      for (var expected in [1, 0, -1, -1]) {
        await type(tester, "-");
        expect(ratingOf(tester, "b.jpg"), expected);
      }
      expect(find.byKey(const Key("trash-confirm-dialog")), findsNothing);
    });

    testWidgets('a mixed selection steps each from its own rating',
        (tester) async {
      await editTrip(tester, minRating: -1, ratings([2, 0, -1]));
      await ctrlTap(tester, "b.jpg");
      await ctrlTap(tester, "c.jpg");
      await type(tester, "+");
      expect([
        for (var n in ["a.jpg", "b.jpg", "c.jpg"]) ratingOf(tester, n)
      ], [
        2,
        1,
        0
      ]);
      await type(tester, "-");
      await type(tester, "-");
      expect([
        for (var n in ["a.jpg", "b.jpg", "c.jpg"]) ratingOf(tester, n)
      ], [
        0,
        -1,
        -1
      ]);
    });

    testWidgets('2 1 0 9 set the rating; 2 twice stays very good',
        (tester) async {
      await editTrip(tester, minRating: -1, ratings([0, 0, 0]));
      await walk(tester, 1);
      for (var (character, expected) in [
        ("2", 2),
        ("2", 2),
        ("1", 1),
        ("9", -1),
        ("0", 0),
      ]) {
        await type(tester, character);
        expect(ratingOf(tester, "b.jpg"), expected, reason: character);
      }
    });

    testWidgets('on a German layout and on the numpad', (tester) async {
      await editTrip(tester, minRating: -1, ratings([0, 0, 0]));
      await walk(tester, 0);
      // `+` has a key of its own, which Flutter names after the US key at
      // its place; `-` lies where the US layout has `/`.
      await type(tester, "+", key: LogicalKeyboardKey.bracketRight);
      expect(ratingOf(tester, "a.jpg"), 1);
      await type(tester, "-", key: LogicalKeyboardKey.slash);
      expect(ratingOf(tester, "a.jpg"), 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadAdd);
      await settle(tester);
      expect(ratingOf(tester, "a.jpg"), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadSubtract);
      await settle(tester);
      expect(ratingOf(tester, "a.jpg"), 0);
      // A German `ß` on the US key of `-` rates nothing.
      await type(tester, "ß", key: LogicalKeyboardKey.minus);
      expect(ratingOf(tester, "a.jpg"), 0);
    });

    testWidgets(
        'a rating below the filter takes the photo out of the grid and the '
        'selection, the highlight to the tile taking its place',
        (tester) async {
      await editTrip(tester, PhotoSpace());
      await ctrlTap(tester, "b.jpg");
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "b.jpg");
      // b.jpg is part of the selection of two: both are rated poor.
      await ctrlTap(tester, "a.jpg");
      expect(selectionOf(tester), {"b.jpg"});
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "b.jpg");

      await type(tester, "9");

      expect(ratingOf(tester, "b.jpg"), -1);
      expect(tileOf("b.jpg"), findsNothing);
      expect(selectionOf(tester), isEmpty);
      expect(highlighted(tester), "c.jpg");
    });
  });

  group('Delete in the edit mode', () {
    testWidgets('asks for one photo; Cancel changes nothing', (tester) async {
      await editTrip(tester, PhotoSpace());
      await walk(tester, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);

      expect(find.byKey(const Key("trash-confirm-dialog")), findsOneWidget);
      expect(find.text(testL10n.trashSeveralQuestion(1)), findsOneWidget);
      await tester.tap(find.byKey(const Key("trash-confirm-cancel")));
      await settle(tester);

      expect(ratingOf(tester, "b.jpg"), 0);
      expect(albumState(tester).session.dirty, isFalse);
    });

    testWidgets('confirmed, rates as trash and the tile is gone',
        (tester) async {
      await editTrip(tester, PhotoSpace());
      await walk(tester, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      await tester.tap(find.byKey(const Key("trash-confirm")));
      await settle(tester);

      expect(ratingOf(tester, "b.jpg"), trashRating);
      expect(tileOf("b.jpg"), findsNothing);
      expect(highlighted(tester), "c.jpg");
      expect(albumState(tester).session.dirty, isTrue);
    });

    testWidgets('leaves a reference out; a reference alone asks nothing',
        (tester) async {
      await editTrip(
          tester,
          TripSpace([
            part("a.jpg", 0),
            part("r.jpg", 1, refHash: "abc"),
            part("c.jpg", 2),
          ]),
          select: "r.jpg");
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      expect(find.byKey(const Key("trash-confirm-dialog")), findsNothing);
      expect(ratingOf(tester, "r.jpg"), 0);

      await ctrlTap(tester, "a.jpg");
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      expect(find.text(testL10n.trashSeveralQuestion(1)), findsOneWidget);
      await tester.tap(find.byKey(const Key("trash-confirm")));
      await settle(tester);
      expect(ratingOf(tester, "a.jpg"), trashRating);
      expect(ratingOf(tester, "r.jpg"), 0);
    });
  });

  group('+ and - and the filter', () {
    testWidgets('in the view mode they change the filter', (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
      var start = albumState(tester).minRating;
      await type(tester, "-");
      expect(albumState(tester).minRating, start + 1);
      await type(tester, "+");
      expect(albumState(tester).minRating, start);
      expect(ratingOf(tester, "a.jpg"), 0);
    });

    testWidgets('in the edit mode they rate and leave the filter',
        (tester) async {
      await editTrip(tester, PhotoSpace());
      var start = albumState(tester).minRating;
      await type(tester, "+");
      await type(tester, "+");
      await type(tester, "-");
      expect(albumState(tester).minRating, start);
      expect(ratingOf(tester, "a.jpg"), 1);
    });
  });

  group('the keys of a text field and a dialog', () {
    testWidgets('while a dialog has the focus, no key of the edit acts',
        (tester) async {
      await editTrip(tester, PhotoSpace());
      await walk(tester, 0);
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await settle(tester);
      await tester.tap(find.byKey(const Key("album-properties")));
      await settle(tester);
      expect(find.byKey(const Key("album-title")), findsOneWidget);

      for (var character in ["r", "l", "f", "+", "-", "2", "1", "9"]) {
        await type(tester, character);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);

      expect(orientationOf(tester, "a.jpg"), Orientation.identity);
      expect(ratingOf(tester, "a.jpg"), 0);
      expect(find.byKey(const Key("trash-confirm-dialog")), findsNothing);
    });
  });

  group('turning a group', () {
    testWidgets('by its button turns every member', (tester) async {
      await editTrip(tester, groupSpace(), select: "g1.jpg");
      await tester.tap(find.descendant(
          of: tileOf("g1.jpg"), matching: find.byIcon(Icons.rotate_right)));
      await settle(tester);
      expect(orientationOf(tester, "g1.jpg"), right);
      expect(orientationOf(tester, "g2.jpg"), right);
      expect(orientationOf(tester, "a.jpg"), Orientation.identity);
    });

    testWidgets('by R turns every member, each from its own orientation',
        (tester) async {
      await editTrip(tester, groupSpace());
      photoIn(album(tester), "g2.jpg").orientation = left;
      await walk(tester, 1);
      expect(highlighted(tester), "g1.jpg");
      await type(tester, "r");
      expect(orientationOf(tester, "g1.jpg"), right);
      expect(orientationOf(tester, "g2.jpg"), Orientation.identity);
      expect(orientationOf(tester, "a.jpg"), Orientation.identity);
    });

    testWidgets('a folded burst by R turns every shot', (tester) async {
      await pumpTwin(tester);
      await longPressOn(tester, "s.jpg");
      await walk(tester, 1);
      expect(highlighted(tester), "a1.jpg");
      await type(tester, "r");
      for (var name in burstA) {
        expect(orientationOf(tester, name), right, reason: name);
      }
      expect(orientationOf(tester, "s.jpg"), Orientation.identity);
    });

    testWidgets('a folded burst by its button turns every shot',
        (tester) async {
      await pumpTwin(tester);
      await longPressOn(tester, "a1.jpg");
      await tester.tap(find
          .descendant(
              of: tileOf("a1.jpg"), matching: find.byIcon(Icons.rotate_left))
          .first);
      await settle(tester);
      for (var name in burstA) {
        expect(orientationOf(tester, name), left, reason: name);
      }
      expect(orientationOf(tester, "s.jpg"), Orientation.identity);
    });

    testWidgets('in the viewer of one member turns that member alone',
        (tester) async {
      var space = groupSpace();
      await openSpace(
          tester, space, const MemberRoute(["trip"], "g1.jpg", "g2.jpg"));
      expect(find.byType(ImageView), findsOneWidget);
      await type(tester, "r");
      expect(space.puts, hasLength(1));
      expect(photoIn(space.lastWritten, "g2.jpg").orientation, right);
      expect(photoIn(space.lastWritten, "g1.jpg").orientation,
          Orientation.identity);
    });
  });

  group('the viewer', () {
    testWidgets('R writes the turned photo at once for an editor',
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "b.jpg"));
      await type(tester, "r");
      expect(Uri.decodeFull(space.puts.single.url.path), "/valbum/data/trip/");
      expect(photoIn(space.lastWritten, "b.jpg").orientation, right);
      expect(photoIn(space.lastWritten, "a.jpg").orientation,
          Orientation.identity);
    });

    testWidgets('the keys do nothing for a reader', (tester) async {
      var space = MenuSpace(role: "view", rights: const ["view", "download"]);
      await openSpace(tester, space, const ImageRoute(["trip"], "b.jpg"));
      for (var character in ["r", "l", "f", "+", "-", "2", "1", "0", "9"]) {
        await type(tester, character);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      expect(space.puts, isEmpty);
      expect(find.byKey(const Key("trash-confirm-dialog")), findsNothing);
      expect(routeOf(tester), const ImageRoute(["trip"], "b.jpg"));
    });

    testWidgets('+ and 2 rate at once; a rating hiding it goes on',
        (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "b.jpg"));
      await type(tester, "+");
      expect(photoIn(space.lastWritten, "b.jpg").rating, 1);
      await type(tester, "2");
      await type(tester, "2");
      expect(space.puts, hasLength(2), reason: "2 twice stays very good");
      expect(photoIn(space.lastWritten, "b.jpg").rating, 2);
      expect(routeOf(tester), const ImageRoute(["trip"], "b.jpg"));
      await type(tester, "9");
      expect(photoIn(space.lastWritten, "b.jpg").rating, -1);
      expect(routeOf(tester), const ImageRoute(["trip"], "c.jpg"),
          reason: "poor is below the filter: the viewer goes on");
    });

    testWidgets('Delete asks, and goes on to the next photo', (tester) async {
      var space = MenuSpace();
      await openSpace(tester, space, const ImageRoute(["trip"], "b.jpg"));
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      expect(find.text(testL10n.trashSeveralQuestion(1)), findsOneWidget);
      await tester.tap(find.byKey(const Key("trash-confirm-cancel")));
      await settle(tester);
      expect(space.puts, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      await tester.tap(find.byKey(const Key("trash-confirm")));
      await settle(tester);
      expect(photoIn(space.lastWritten, "b.jpg").rating, trashRating);
      expect(routeOf(tester), const ImageRoute(["trip"], "c.jpg"));
    });
  });

  group("the group's page", () {
    testWidgets('Down, the arrows and Enter open a member', (tester) async {
      desk(tester);
      await openSpace(
          tester, groupSpace(), const ImageRoute(["trip"], "g1.jpg"));
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(routeOf(tester), const AlternativesRoute(["trip"], "g1.jpg"));
      expect(find.byType(GroupView), findsOneWidget);

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "g1.jpg");
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(highlighted(tester), "g1.jpg", reason: "Up in the top row");
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "g2.jpg");
      await press(tester, LogicalKeyboardKey.enter);
      expect(routeOf(tester), const MemberRoute(["trip"], "g1.jpg", "g2.jpg"));
    });

    testWidgets('Space makes the highlighted member the picture',
        (tester) async {
      desk(tester);
      var space = groupSpace();
      await openSpace(
          tester, space, const AlternativesRoute(["trip"], "g1.jpg"));
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(highlighted(tester), "g2.jpg");
      await press(tester, LogicalKeyboardKey.space);
      var group = tester.widget<GroupView>(find.byType(GroupView)).group;
      expect(group.images[group.representative].name, "g2.jpg");
    });

    testWidgets('Escape goes the way of its back arrow', (tester) async {
      desk(tester);
      await openSpace(
          tester, groupSpace(), const ImageRoute(["trip"], "g1.jpg"));
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(find.byType(GroupView), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });
  });

  group('Escape', () {
    testWidgets('in an album in the view mode shows the folder above',
        (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute([]));
    });

    testWidgets('in a folder shows the folder above', (tester) async {
      desk(tester);
      await openSpace(
          tester, NestedSpace(), const ListingOrAlbumRoute(["more"]));
      expect(find.text("Deeper"), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute([]));
    });

    testWidgets('on the start page does nothing', (tester) async {
      desk(tester);
      await openSpace(tester, NestedSpace(), const ListingOrAlbumRoute([]));
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute([]));
      expect(tester.takeException(), isNull);
    });

    testWidgets('in the edit mode cancels it; a second one goes up',
        (tester) async {
      await editTrip(tester, PhotoSpace());
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key("edit-cancel")), findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute([]));
    });

    testWidgets('in the select mode leaves the mode alone', (tester) async {
      desk(tester);
      await openSpace(
          tester,
          PhotoSpace(role: "view", rights: const ["view", "download"]),
          const ListingOrAlbumRoute(["trip"]));
      await longPressOn(tester, "a.jpg");
      expect(find.byKey(const Key("select-mode-bar")), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key("select-mode-bar")), findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets('with a dialog open closes the dialog alone', (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await settle(tester);
      await tester.tap(find.byKey(const Key("album-properties")));
      await settle(tester);
      expect(find.byKey(const Key("album-title")), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key("album-title")), findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets("with the album's menu open closes the menu alone",
        (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await settle(tester);
      expect(menuOpen(), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(menuOpen(), isFalse);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets("with the photo's menu open closes the menu alone",
        (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
      await rightClick(tester, "a.jpg");
      expect(menuOpen(), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(menuOpen(), isFalse);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets('with the search field focused does not navigate',
        (tester) async {
      desk(tester);
      await openSpace(tester, PhotoSpace(), const SearchRoute(["trip"]));
      await tester.tap(find.byKey(const Key("search-text")));
      await settle(tester);
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const SearchRoute(["trip"]));
    });

    testWidgets('in the trash goes back to the album', (tester) async {
      desk(tester);
      await openSpace(tester, PhotoSpace(), const TrashRoute(["trip"]));
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets('on the persons page goes back to the album', (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(faces: true), const PersonsRoute(["trip"]));
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets('on the settings goes back', (tester) async {
      desk(tester);
      await openSpace(
          tester, PhotoSpace(), const ListingOrAlbumRoute(["trip"]));
      openServerSettings(tester.element(find.byType(AlbumContent)));
      await settle(tester);
      expect(find.byType(ServerSettingsScreen), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(ServerSettingsScreen), findsNothing);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets('in the viewer goes back to the album', (tester) async {
      await openSpace(
          tester, PhotoSpace(), const ImageRoute(["trip"], "b.jpg"));
      await press(tester, LogicalKeyboardKey.escape);
      expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    });

    testWidgets('in the crop editor ends the crop alone', (tester) async {
      await openSpace(tester, MenuSpace(), const ImageRoute(["trip"], "b.jpg"));
      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-crop");
      expect(find.byKey(const Key("crop-editor")), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key("crop-editor")), findsNothing);
      expect(routeOf(tester), const ImageRoute(["trip"], "b.jpg"));
    });

    testWidgets("in the viewer's edit-persons mode ends the mode alone",
        (tester) async {
      await openSpace(
          tester, PhotoSpace(faces: true), const ImageRoute(["trip"], "b.jpg"));
      await openViewerMenu(tester);
      await tapEntry(tester, "viewer-edit-persons");
      expect(find.byKey(const Key("viewer-edit-persons-done")), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key("viewer-edit-persons-done")), findsNothing);
      expect(routeOf(tester), const ImageRoute(["trip"], "b.jpg"));
    });
  });
}

/// A library of a folder `more` holding an album, for the way up out of a
/// folder.
class NestedSpace extends PhotoSpace {
  @override
  http.Response answer(http.Request request) {
    var path = Uri.decodeFull(request.url.path);
    var type = request.url.queryParameters["type"];
    if (type == null || type == "json") {
      if (path == "/valbum/data/") {
        return json('["ListingInfo", {"path": "", "title": "Library", '
            '"rights": ${rightsOf(rights)}, "folders": ['
            '{"name": "more", "title": "More", "kind": "FOLDER"}]}]');
      }
      if (path == "/valbum/data/more/") {
        return json('["ListingInfo", {"path": "more", "title": "More", '
            '"rights": ${rightsOf(rights)}, "folders": ['
            '{"name": "deeper", "title": "Deeper", "kind": "ALBUM"}]}]');
      }
    }
    return super.answer(request);
  }
}
