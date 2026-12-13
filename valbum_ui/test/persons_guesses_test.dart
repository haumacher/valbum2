/// The guesses of the persons editor (issue #340): every group of faces
/// nobody has decided about is headed by the same thing — up to two guesses
/// "Anna?" and "Name person…" — the ⋮ of a named group changes the decision
/// about this album's faces of that person, the menu of an undecided face
/// offers its guesses, and no header says how many faces it holds.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';

import 'persons_selection_test.dart' show editorState;
import 'persons_view_test.dart'
    show
        albumOf,
        authOf,
        editorClient,
        faceOf,
        faceTile,
        header,
        imageOf,
        json,
        pathOf,
        posted,
        pumpEditor,
        saveEditor;
import 'util/fake_image_http.dart';
import 'util/l10n.dart';

/// The register: three people.
String threePeople() => '{"people": ['
    '{"id": "p-anna", "name": "Anna"}, '
    '{"id": "p-bob", "name": "Bob"}, '
    '{"id": "p-carl", "name": "Carl"}]}';

/// One face as the server answers it, guessed to be [candidates].
String guessedFace(
  int index, {
  String cluster = "",
  String person = "",
  String state = "UNDECIDED",
  List<String> candidates = const [],
  double y = 0.1,
}) {
  var plain =
      faceOf(index, cluster: cluster, person: person, state: state, y: y);
  var list = candidates.map((id) => '{"person": "$id"}').join(",");
  return '${plain.substring(0, plain.length - 1)}, "candidates": [$list]}';
}

/// The album: `s.jpg` two faces suggested to be Anna, `t.jpg` and `u.jpg`
/// three faces of the cluster `c1` nobody knows, `b.jpg` Anna confirmed, and
/// `c.jpg` a face somebody ignored.
String guessedAlbum() => albumOf(images: [
      imageOf("s.jpg", [
        guessedFace(0,
            cluster: "c0", person: "p-anna", candidates: ["p-anna", "p-bob"]),
        guessedFace(1,
            cluster: "c0",
            person: "p-anna",
            candidates: ["p-anna", "p-carl"],
            y: 0.5),
      ]),
      imageOf("t.jpg", [
        guessedFace(0, cluster: "c1", candidates: ["p-bob", "p-anna"]),
        guessedFace(1, cluster: "c1", candidates: ["p-bob", "p-carl"], y: 0.5),
      ]),
      imageOf("u.jpg", [
        guessedFace(0, cluster: "c1", candidates: ["p-carl", "p-bob"]),
      ]),
      imageOf("b.jpg", [
        faceOf(0, cluster: "c2", person: "p-anna", state: "CONFIRMED"),
      ]),
      imageOf("c.jpg", [
        faceOf(0, cluster: "c3", state: "NOT_A_FACE"),
      ]),
    ]);

/// The editor over [album], recording into [requests].
Future<void> pumpGuesses(
  WidgetTester tester,
  List<http.Request> requests, {
  String? album,
  String Function() people = threePeople,
}) =>
    pumpEditor(
      tester,
      editorClient(
        requests,
        auth: authOf(),
        album: album ?? guessedAlbum(),
        people: people,
        post: (request) => json(album ?? guessedAlbum()),
      ),
    );

/// Taps what the given key finds, in the editor.
Future<void> tapKey(WidgetTester tester, String key) async {
  await withFakeImageHttp(() async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  });
}

/// The text inside what the given key finds.
Finder textIn(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

/// The assignments of the one Save.
List<Map<String, dynamic>> saved(List<http.Request> requests) => [
      for (var face in posted(requests, "tag-faces").single["faces"] as List)
        face as Map<String, dynamic>,
    ];

/// Right-clicks the tile of the given face.
Future<void> rightClick(WidgetTester tester, String face) async {
  await withFakeImageHttp(() async {
    await tester.ensureVisible(faceTile(face));
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(faceTile(face)),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  });
}

void main() {
  group("the header of a group nobody has decided about", () {
    testWidgets("is the same for a suggestion and for unknown faces",
        (tester) async {
      await pumpGuesses(tester, []);

      for (var group in ["suggest:p-anna", "cluster:c1"]) {
        expect(find.byKey(Key("persons-confirm-$group")), findsOneWidget,
            reason: group);
        expect(find.byKey(Key("persons-confirm-second-$group")), findsOneWidget,
            reason: group);
        expect(textIn("persons-name-$group", testL10n.personsNameEntry),
            findsOneWidget,
            reason: group);
        // No heading text: the guesses are the header.
        expect(find.byKey(Key("persons-heading-$group")), findsNothing,
            reason: group);
      }
      // The suggested person first, then the best other guess of its faces.
      expect(textIn("persons-confirm-suggest:p-anna", "Anna?"), findsOneWidget);
      expect(textIn("persons-confirm-second-suggest:p-anna", "Bob?"),
          findsOneWidget);
      // The first guess of most faces, then the best other one of most.
      expect(textIn("persons-confirm-cluster:c1", "Bob?"), findsOneWidget);
      expect(
          textIn("persons-confirm-second-cluster:c1", "Carl?"), findsOneWidget);

      // No question and no count anywhere.
      expect(find.textContaining("Who is this"), findsNothing);
      expect(find.textContaining("Is this"), findsNothing);
      expect(find.textContaining("face"), findsNothing);
      for (var group in [
        "suggest:p-anna",
        "cluster:c1",
        "person:p-anna",
        "notAFace",
      ]) {
        expect(find.byKey(Key("persons-count-$group")), findsNothing);
      }
      // A name with a question mark is a guess, and only a guess.
      expect(find.text("Anna"), findsOneWidget);
    });

    testWidgets("a guess names the whole group", (tester) async {
      var requests = <http.Request>[];
      await pumpGuesses(tester, requests);

      await tapKey(tester, "persons-confirm-cluster:c1");
      for (var face in ["t.jpg#0", "t.jpg#1", "u.jpg#0"]) {
        expect(editorState(tester).placement[face], "${personGroupPrefix}p-bob",
            reason: face);
      }
      await saveEditor(tester);
      expect(saved(requests), [
        for (var face in [("t.jpg", 0), ("t.jpg", 1), ("u.jpg", 0)])
          {
            "image": face.$1,
            "face": face.$2,
            "x": 0.0,
            "y": 0.0,
            "w": 0.0,
            "h": 0.0,
            "person": "p-bob",
            "state": "CONFIRMED",
          },
      ]);
    });

    testWidgets("the second guess of a suggestion names it somebody else",
        (tester) async {
      var requests = <http.Request>[];
      await pumpGuesses(tester, requests);

      await tapKey(tester, "persons-confirm-second-suggest:p-anna");
      await saveEditor(tester);
      expect(
        [for (var face in saved(requests)) (face["image"], face["person"])],
        [("s.jpg", "p-bob"), ("s.jpg", "p-bob")],
      );
    });

    testWidgets("where nobody is named, Name person… alone", (tester) async {
      await pumpGuesses(
        tester,
        [],
        people: () => '{"people": []}',
        album: albumOf(images: [
          imageOf("t.jpg", [faceOf(0, cluster: "c1")]),
        ]),
      );

      expect(find.byKey(const Key("persons-name-cluster:c1")), findsOneWidget);
      expect(find.byKey(const Key("persons-confirm-cluster:c1")), findsNothing);
      expect(find.byKey(const Key("persons-confirm-second-cluster:c1")),
          findsNothing);
    });

    testWidgets("an older server's suggestion is still the first guess",
        (tester) async {
      // No candidates on the wire: the suggestion alone is guessed.
      await pumpGuesses(
        tester,
        [],
        album: albumOf(images: [
          imageOf("s.jpg", [faceOf(0, cluster: "c0", person: "p-anna")]),
          imageOf("t.jpg", [faceOf(0, cluster: "c1")]),
        ]),
      );

      expect(textIn("persons-confirm-suggest:p-anna", "Anna?"), findsOneWidget);
      expect(find.byKey(const Key("persons-confirm-second-suggest:p-anna")),
          findsNothing);
      expect(
          find.byKey(const Key("persons-name-suggest:p-anna")), findsOneWidget);
      expect(find.byKey(const Key("persons-confirm-cluster:c1")), findsNothing);
      expect(find.byKey(const Key("persons-name-cluster:c1")), findsOneWidget);
    });
  });

  group("the ⋮ of a named group", () {
    testWidgets("offers Name person… and Ignore, and no take-back",
        (tester) async {
      await pumpGuesses(tester, []);
      await tapKey(tester, "persons-menu-p-anna");

      expect(textIn("persons-group-name", testL10n.personsNameEntry),
          findsOneWidget);
      expect(textIn("persons-group-ignore", testL10n.personsNotAFaceEntry),
          findsOneWidget);
      expect(find.text(testL10n.personsForgetEntry), findsNothing);
      // Below the person's own entries.
      expect(
        tester.getTopLeft(find.byKey(const Key("persons-group-name"))).dy,
        greaterThan(
            tester.getTopLeft(find.byKey(const Key("persons-merge"))).dy),
      );
    });

    testWidgets("Ignore ignores this album's faces of the person, nothing else",
        (tester) async {
      var requests = <http.Request>[];
      await pumpGuesses(tester, requests);
      await tapKey(tester, "persons-menu-p-anna");
      await tapKey(tester, "persons-group-ignore");

      expect(editorState(tester).placement["b.jpg#0"], notAFaceGroup);
      await saveEditor(tester);
      expect(saved(requests), [
        {
          "image": "b.jpg",
          "face": 0,
          "x": 0.0,
          "y": 0.0,
          "w": 0.0,
          "h": 0.0,
          "person": "",
          "state": "NOT_A_FACE",
        },
      ]);
      // Written to this album alone: the person's faces elsewhere are not
      // this editor's.
      var post = requests.singleWhere(
          (request) => request.url.queryParameters["action"] == "tag-faces");
      expect(pathOf(post), "/valbum/data/");
    });

    testWidgets("Name person… makes this album's faces somebody else",
        (tester) async {
      var requests = <http.Request>[];
      await pumpGuesses(tester, requests);
      await tapKey(tester, "persons-menu-p-anna");
      await tapKey(tester, "persons-group-name");
      await tapKey(tester, "persons-pick-p-carl");

      await saveEditor(tester);
      expect(
        [
          for (var face in saved(requests))
            (face["image"], face["face"], face["person"], face["state"])
        ],
        [("b.jpg", 0, "p-carl", "CONFIRMED")],
      );
    });
  });

  group("the ignored faces", () {
    testWidgets("stand under Ignored, and are taken back from there",
        (tester) async {
      await pumpGuesses(tester, []);

      expect(find.text("Ignored"), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key("persons-heading-notAFace")))
            .data,
        testL10n.personsNotAFaceGroup,
      );

      // Ignore puts a face there.
      await rightClick(tester, "t.jpg#0");
      await tapKey(tester, "persons-context-not-a-face");
      expect(
          editorState(tester).groupShown(
              PersonsContentState.facesOf(editorState(tester).widget.album)
                  .firstWhere((face) => face.key == "t.jpg#0")),
          notAFaceGroup);

      // Opened, its faces offer the take-back.
      await withFakeImageHttp(() async {
        await tester.ensureVisible(header(notAFaceGroup));
        await tester.pumpAndSettle();
        await tester.tap(header(notAFaceGroup));
        await tester.pumpAndSettle();
      });
      await rightClick(tester, "t.jpg#0");
      expect(textIn("persons-context-forget", testL10n.personsForgetEntry),
          findsOneWidget);
      // An ignored face is guessed to be nobody.
      expect(
          find.byKey(const Key("persons-context-candidate-0")), findsNothing);
      await tapKey(tester, "persons-context-forget");
      expect(editorState(tester).placement["t.jpg#0"], "cluster:c1");
    });
  });

  group("the menu of an undecided face", () {
    testWidgets("holds its guesses above its entries, and assigns on a tap",
        (tester) async {
      var requests = <http.Request>[];
      await pumpGuesses(tester, requests);

      await rightClick(tester, "t.jpg#0");
      expect(textIn("persons-context-candidate-0", "Bob?"), findsOneWidget);
      expect(textIn("persons-context-candidate-1", "Anna?"), findsOneWidget);
      var show =
          tester.getTopLeft(find.byKey(const Key("persons-context-show")));
      expect(
        tester
            .getTopLeft(find.byKey(const Key("persons-context-candidate-1")))
            .dy,
        lessThan(show.dy),
      );

      await tapKey(tester, "persons-context-candidate-1");
      expect(editorState(tester).placement["t.jpg#0"],
          "${personGroupPrefix}p-anna");
      expect(editorState(tester).placement["t.jpg#1"], "cluster:c1");

      await saveEditor(tester);
      expect(
        [
          for (var face in saved(requests))
            (face["image"], face["face"], face["person"])
        ],
        [("t.jpg", 0, "p-anna")],
      );
    });

    testWidgets("a named face's menu guesses nothing", (tester) async {
      await pumpGuesses(tester, []);
      await rightClick(tester, "b.jpg#0");
      expect(find.byKey(const Key("persons-context-show")), findsOneWidget);
      expect(
          find.byKey(const Key("persons-context-candidate-0")), findsNothing);
    });
  });
}
