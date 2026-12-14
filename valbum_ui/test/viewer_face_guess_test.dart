/// The viewer asks "Anna?" over a face the server recognises as Anna and says
/// "Anna" over one confirmed as her (issue #341).
///
/// A recognised face is an undecided face that carries a person: the
/// suggestion of issue #127, kept by the server and found by the search. The
/// hover region of issue #145 names it as the guess it is. A link visitor is
/// told nothing at all, and a tile of the search results carries no mark of
/// who is recognised on it.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';

import 'search_partial_test.dart' show PartialSpace;
import 'search_select_test.dart' show tile;
import 'search_view_test.dart' show chooseAnne, json, pathOf, pumpRoute, settle;
import 'util/viewer_harness.dart';
import 'viewer_face_hover_test.dart'
    show facesImage, hover, peopleClient, pumpFaces, regionOf;

/// The space of the search tests, whose photographs' own descriptions carry a
/// face recognised as Anne and nobody confirmed.
class RecognisedSpace extends PartialSpace {
  @override
  http.Response answer(http.Request request) {
    var path = pathOf(request);
    if (request.method == "GET" &&
        request.url.queryParameters["type"] == "json" &&
        path.endsWith(".jpg")) {
      var name = path.substring(path.lastIndexOf("/") + 1);
      return json('["ImagePart",{"kind":"IMAGE","name":"$name",'
          '"date":1015113600000,"width":2048,"height":1536,'
          '"orientation":"IDENTITY",'
          '"faces":[{"index":0,"x":0.1,"y":0.1,"w":0.2,"h":0.2,'
          '"person":"p1","confirmed":false,"state":"UNDECIDED",'
          '"candidates":[{"person":"p1"}]}]}]');
    }
    return super.answer(request);
  }
}

void main() {
  setUp(withEmptyImageCache);

  testWidgets('asks "Anna?" over a recognised face', (tester) async {
    var asked = <String>[];
    await pumpFaces(tester, facesImage(), client: peopleClient(asked));

    // The confirmed face and the recognised one; the face nobody is
    // recognised as names nobody.
    expect(regionOf(0), findsOneWidget);
    expect(regionOf(1), findsOneWidget);
    expect(regionOf(2), findsNothing);

    // The box (0.5, 0.2, 0.2, 0.3) of the picture at (0, 100) to (800, 500).
    var region = tester.getRect(regionOf(1));
    expect(region, const Rect.fromLTWH(400, 180, 160, 120));
    expect(find.text("Anna?"), findsNothing);
    await hover(tester, region.center);
    expect(find.text("Anna?"), findsOneWidget);
    expect(find.text("Anna"), findsNothing);
  });

  testWidgets('says "Anna" over a confirmed face', (tester) async {
    var asked = <String>[];
    await pumpFaces(tester, facesImage(), client: peopleClient(asked));

    await hover(tester, tester.getRect(regionOf(0)).center);
    expect(find.text("Anna"), findsOneWidget);
    expect(find.text("Anna?"), findsNothing);
  });

  testWidgets('asks nothing inside a share session', (tester) async {
    var asked = <String>[];
    await pumpFaces(
      tester,
      facesImage(),
      client: peopleClient(asked),
      share: viewerShareSession(),
    );

    expect(regionOf(0), findsNothing);
    expect(regionOf(1), findsNothing);
    expect(asked, isEmpty);
  });

  testWidgets('a result tile carries no mark of who is recognised on it',
      (tester) async {
    var space = RecognisedSpace();
    await pumpRoute(tester, space, const SearchRoute([]));
    await chooseAnne(tester);

    var result = tile("2020 Trip/x.jpg");
    expect(result, findsOneWidget);
    expect(find.descendant(of: result, matching: find.textContaining("?")),
        findsNothing);
    expect(find.descendant(of: result, matching: find.textContaining("Anne")),
        findsNothing);

    // Opened, the photograph's own description carries the guess.
    await tester.tap(result);
    await settle(tester);
    var part = tester.state<ImageViewState>(find.byType(ImageView)).part;
    expect(part.faces.single.person, "p1");
    expect(part.faces.single.confirmed, isFalse);
    expect(find.byType(FaceRegions), findsOneWidget);
  });
}
