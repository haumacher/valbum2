/// The arithmetic of the guesses of issue #340, without a screen.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/person_names.dart';
import 'package:valbum_ui/resource.dart';

FaceInfo face(
  List<String> candidates, {
  String person = "",
  FaceState state = FaceState.undecided,
}) =>
    FaceInfo(
      person: person,
      state: state,
      confirmed: state == FaceState.confirmed,
      candidates: [for (var id in candidates) FaceCandidate(person: id)],
    );

void main() {
  test("a guess is the name and a question mark", () {
    expect(guessLabel("Bernhard Haumacher"), "Bernhard Haumacher?");
  });

  group("the guesses of a face", () {
    test("are the candidates, at most two", () {
      expect(guessesOf(face(["a", "b", "c"])), ["a", "b"]);
      expect(guessesOf(face(["a"])), ["a"]);
      expect(guessesOf(face([])), isEmpty);
    });

    test("put the suggestion first, also from an older server", () {
      expect(guessesOf(face(["a", "b"], person: "a")), ["a", "b"]);
      expect(guessesOf(face([], person: "a")), ["a"]);
    });

    test("never name a confirmed, ignored or rejected-for person", () {
      expect(
          guessesOf(face(["a", "b"], person: "a", state: FaceState.confirmed)),
          isEmpty);
      expect(guessesOf(face(["a"], state: FaceState.notAFace)), isEmpty);
      expect(
          guessesOf(face(["a", "b"], person: "a", state: FaceState.rejected)),
          ["b"]);
    });
  });

  group("the guesses of a group", () {
    test("the first guess of most faces, then the best other one of most", () {
      expect(
        groupGuesses([
          face(["b", "a"]),
          face(["b", "c"]),
          face(["c", "b"]),
        ]),
        ["b", "c"],
      );
    });

    test("a suggested group's own person first", () {
      expect(
        groupGuesses([
          face(["a", "b"], person: "a"),
          face(["a", "c"], person: "a"),
          face(["a", "c"], person: "a"),
        ], first: "a"),
        ["a", "c"],
      );
    });

    test("a tie goes to the person guessed for more faces", () {
      expect(
        groupGuesses([
          face(["a", "c"]),
          face(["b", "c"]),
          face(["c", "b"]),
          face(["d", "b"]),
        ]),
        ["b", "c"],
      );
    });

    test("nothing guessed is nothing", () {
      expect(groupGuesses([face([]), face([])]), isEmpty);
      expect(
          groupGuesses([
            face(["a"])
          ]),
          ["a"]);
    });
  });
}
