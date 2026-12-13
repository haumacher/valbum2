/// Issue #338: the picture of a folder of folders names the album it comes
/// from in a tooltip, with the mouse only. A long press keeps opening the
/// tile's menu and a tap keeps opening the folder.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'folder_picture_test.dart' show pumpAt, longPressTileNamed;
import 'listing_count_bubble_test.dart'
    show tileOf, pictureArea, bubble, bubbleSaying, mouse, leave;
import 'move_test.dart' show json, jsonGets;

/// The library: the year `2025`, shown by the picture of its album `Lake`,
/// the album `A` of 42 photographs, and the year `2024`, whose picture an
/// older server answered without naming its album.
const String root = '["ListingInfo", {"path": "", "title": "Library", '
    '"folders": ['
    '{"name": "2025", "title": "2025", "kind": "FOLDER", '
    '"indexPicture": {"image": "2025-06-01 Lake/a.jpg", "scale": 1, '
    '"tx": 0, "ty": 0, "album": "Lakeside"}}, '
    '{"name": "A", "title": "Holiday", "kind": "ALBUM", "imageCount": 42, '
    '"indexPicture": {"image": "b.jpg", "scale": 1, "tx": 0, "ty": 0, '
    '"album": "Stray"}}, '
    '{"name": "2024", "title": "2024", "kind": "FOLDER", '
    '"indexPicture": {"image": "Sea/c.jpg", "scale": 1, "tx": 0, "ty": 0}}'
    ']}]';

const String year = '["ListingInfo", {"path": "2025", "title": "2025", '
    '"folders": []}]';

http.Response server(http.Request request) =>
    json(request.url.path.endsWith("/2025/") ? year : root);

final Finder albumTooltip = find.byKey(const Key("folder-picture-album"));

/// Rests the mouse on the picture of [name] for longer than the tooltip
/// waits.
Future<void> hoverOn(WidgetTester tester, var gesture, String name) async {
  await gesture.moveTo(tester.getCenter(pictureArea(name)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('hovering the picture of a folder of folders names its album',
      (tester) async {
    await pumpAt(tester, server);
    expect(find.text("Lakeside"), findsNothing);
    expect(find.descendant(of: tileOf("2025"), matching: albumTooltip),
        findsOneWidget);

    var gesture = await mouse(tester);
    await hoverOn(tester, gesture, "2025");
    expect(find.text("Lakeside"), findsOneWidget);
    // A folder of folders shows no count, as before.
    expect(bubble, findsNothing);

    await leave(tester, gesture);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text("Lakeside"), findsNothing);
  });

  testWidgets('an album tile names no album and keeps its count bubble',
      (tester) async {
    await pumpAt(tester, server);
    expect(
        find.descendant(of: tileOf("A"), matching: albumTooltip), findsNothing);

    var gesture = await mouse(tester);
    await hoverOn(tester, gesture, "A");
    expect(find.text("Stray"), findsNothing);
    expect(bubbleSaying("42"), findsOneWidget);
  });

  testWidgets('a picture whose album the server did not name has no tooltip',
      (tester) async {
    await pumpAt(tester, server);
    expect(find.descendant(of: tileOf("2024"), matching: albumTooltip),
        findsNothing);
    var gesture = await mouse(tester);
    await hoverOn(tester, gesture, "2024");
    expect(
        find.descendant(
            of: tileOf("2024"),
            matching: find.byWidgetPredicate((widget) => widget is Tooltip)),
        findsNothing);
  });

  testWidgets('a long press opens the menu and shows no tooltip',
      (tester) async {
    await pumpAt(tester, server);
    await longPressTileNamed(tester, "2025");
    expect(find.byKey(const Key("use-as-folder-picture")), findsOneWidget);
    expect(find.text("Lakeside"), findsNothing);
  });

  testWidgets('a tap opens the folder', (tester) async {
    var requests = <http.Request>[];
    await pumpAt(tester, server, requests: requests);
    await tester.tap(pictureArea("2025"));
    await tester.pumpAndSettle();
    expect(jsonGets(requests), contains("/valbum/data/2025/"));
    expect(find.text("Lakeside"), findsNothing);
  });
}
