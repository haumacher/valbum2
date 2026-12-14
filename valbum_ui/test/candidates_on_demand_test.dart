/// The guesses of issue #340 are asked for where they are shown (issue #341):
/// an album answer carries the suggestions and no candidates, so the persons
/// editor asks for its album's once it opens (and again after a save), the
/// viewer's face sheet for the shown photograph's, and the album view never.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/main.dart';

import 'persons_guesses_test.dart'
    show guessedFace, tapKey, textIn, threePeople;
import 'persons_view_test.dart'
    show
        albumOf,
        authOf,
        candidateFetches,
        dataUrl,
        faceOf,
        imageOf,
        json,
        pathOf,
        pumpAlbum,
        pumpEditor,
        saveEditor;
import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/viewer_harness.dart';
import 'viewer_edit_persons_test.dart' as viewer;

/// The album as a plain answer carries it: suggestions, no candidates.
String plainAlbum() => albumOf(images: [
      imageOf("s.jpg", [
        faceOf(0, cluster: "c0", person: "p-anna"),
        faceOf(1, cluster: "c0", person: "p-anna", y: 0.5),
      ]),
      imageOf("t.jpg", [
        faceOf(0, cluster: "c1"),
        faceOf(1, cluster: "c1", y: 0.5),
      ]),
    ]);

/// The same album with the candidates of its faces, as asked for.
String guessedAlbum() => albumOf(images: [
      imageOf("s.jpg", [
        guessedFace(0,
            cluster: "c0", person: "p-anna", candidates: ["p-anna", "p-bob"]),
        guessedFace(1,
            cluster: "c0",
            person: "p-anna",
            candidates: ["p-anna", "p-bob"],
            y: 0.5),
      ]),
      imageOf("t.jpg", [
        guessedFace(0, cluster: "c1", candidates: ["p-carl", "p-bob"]),
        guessedFace(1, cluster: "c1", candidates: ["p-carl", "p-bob"], y: 0.5),
      ]),
    ]);

/// A server answering the album plainly, and with candidates where asked.
VAlbumClient candidatesClient(List<http.Request> requests) => VAlbumClient(
      dataUrl: dataUrl,
      token: "dev-9",
      userName: "carol",
      httpClient: MockClient(servingThumbnails((request) async {
        requests.add(request);
        var query = request.url.queryParameters;
        if (query["type"] == "auth") {
          return json(authOf());
        }
        if (query["type"] == "people") {
          return json(threePeople());
        }
        if (query["type"] == "users") {
          return json('{"users": []}');
        }
        if (query["type"] == "face") {
          return http.Response.bytes(transparentPixelPng, 200,
              headers: {"content-type": "image/png"});
        }
        if (request.method == "POST") {
          return json(plainAlbum());
        }
        if (query["type"] == "json" || pathOf(request) == "/valbum/data/") {
          return json(
              query["candidates"] == "true" ? guessedAlbum() : plainAlbum());
        }
        return http.Response("No such resource: ${pathOf(request)}", 404);
      })),
    );

/// Every request that asked for candidates.
List<http.Request> candidateRequests(List<http.Request> requests) => [
      for (var request in requests)
        if (request.url.queryParameters.containsKey("candidates")) request,
    ];

void main() {
  testWidgets("the album view asks for no candidates", (tester) async {
    var requests = <http.Request>[];
    await pumpAlbum(tester, candidatesClient(requests));
    expect(candidateRequests(requests), isEmpty);
  });

  testWidgets(
      "the persons editor asks for its album's candidates once it opens, "
      "and shows the guesses", (tester) async {
    var requests = <http.Request>[];
    await pumpEditor(tester, candidatesClient(requests));

    expect(candidateFetches(requests), 1);
    // The guesses arrived: the suggested person first, the best other next.
    expect(textIn("persons-confirm-suggest:p-anna", "Anna?"), findsOneWidget);
    expect(textIn("persons-confirm-second-suggest:p-anna", "Bob?"),
        findsOneWidget);
    expect(textIn("persons-confirm-cluster:c1", "Carl?"), findsOneWidget);
    expect(textIn("persons-confirm-second-cluster:c1", "Bob?"), findsOneWidget);

    // A save brings a new answer of the album: its guesses are asked again.
    await tapKey(tester, "persons-confirm-cluster:c1");
    await saveEditor(tester);
    expect(candidateFetches(requests), 2);
  });

  group("the viewer's face sheet", () {
    setUp(withEmptyImageCache);

    testWidgets("shows two guesses once the photograph's are asked for",
        (tester) async {
      var requests = <http.Request>[];
      var posted = <Map<String, dynamic>>[];
      var client = VAlbumClient(
        dataUrl: viewerDataUrl,
        httpClient: MockClient(servingPictures((request) async {
          requests.add(request);
          if (request.url.query.contains("type=people")) {
            return http.Response(viewer.register, 200,
                headers: {"content-type": "application/json; charset=utf-8"});
          }
          if (request.url.queryParameters["candidates"] == "true") {
            return http.Response(
                '["ImagePart", {"name": "a.jpg", "width": 2000, '
                '"height": 1000, "faces": ['
                '{"index": 1, "x": 0.5, "y": 0.2, "w": 0.2, "h": 0.3, '
                '"person": "p-anna", "confirmed": false, "state": "UNDECIDED", '
                '"candidates": [{"person": "p-anna"}, {"person": "p-bob"}]}]}]',
                200,
                headers: {"content-type": "application/json; charset=utf-8"});
          }
          if (isThumbnailRequest(request)) {
            return http.Response.bytes(transparentPixelPng, 200,
                headers: {"content-type": "image/png"});
          }
          return http.Response("No such resource: ${request.url.path}", 404);
        })),
      );
      await viewer.pumpEditor(tester, client: client);
      expect(candidateRequests(requests), isEmpty,
          reason: "nothing asked while the photograph is only looked at");
      await viewer.enterMode(tester);
      expect(candidateRequests(requests), hasLength(1));

      await viewer.tapFace(tester, 1);
      expect(
        find.descendant(
          of: find.byKey(const Key("face-decision-candidate-0")),
          matching: find.text("Anna?"),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key("face-decision-candidate-1")),
          matching: find.text("Bob?"),
        ),
        findsOneWidget,
      );
      expect(candidateRequests(requests), hasLength(1),
          reason: "asked once per photograph");
      expect(posted, isEmpty);
    });
  });
}
