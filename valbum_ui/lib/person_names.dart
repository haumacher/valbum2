/// What a person is called, see issue #146.
///
/// A [Person] carries two names: the canonical [Person.name] they are
/// *identified* by — unique in the space, what `?type=users` answers — and the
/// optional [Person.nickname] they are *called* on a photograph. Both are
/// typed into one field with the convention `Berta Müller (Tante Berta)` and
/// split by the server, which is the only place that rule lives; the app only
/// has to decide which of the two to put on the screen.
///
/// That decision is these three functions and nothing else:
///
///  * [displayName] where a person is simply named — a heading of the face
///    editor, the tooltip of the viewer, a guess "Anna?" ([guessLabel]);
///  * [fullLabel] where a person is identified or edited — the second line of
///    a chooser, the prefill of the rename dialog, which is why the round trip
///    keeps both halves and deleting the bracket clears the nickname;
///  * [disambiguate] where several people are shown side by side, because a
///    nickname need not be unique: two grandmothers are both "Oma", and a list
///    that says "Oma" twice says nothing.
///
/// None of these is a sentence, so none of them needs a translation: a name is
/// a name in every language.
library;

import 'resource.dart';

/// What to write under a face: the nickname where there is one, else the name.
String displayName(Person person) {
  var nickname = person.nickname.trim();
  return nickname.isEmpty ? person.name.trim() : nickname;
}

/// The whole statement about a person: `<name> (<nickname>)`, or just the name.
///
/// Exactly what the name field takes, so the rename dialog is prefilled with
/// it and whatever comes back is parsed by the server into the two halves it
/// was composed from.
String fullLabel(Person person) {
  var name = person.name.trim();
  var nickname = person.nickname.trim();
  return nickname.isEmpty ? name : "$name ($nickname)";
}

/// What each of the given people is called where they are shown together.
///
/// The [displayName] normally, and the [fullLabel] for *both* of two people
/// whose display names are the same ignoring case — the canonical name is
/// unique, so saying it is always enough to tell them apart. Keyed by
/// [Person.id]; a person that is not in the list is not in the answer.
Map<String, String> disambiguate(Iterable<Person> people) {
  var seen = <String, int>{};
  for (var person in people) {
    var key = displayName(person).toLowerCase();
    seen[key] = (seen[key] ?? 0) + 1;
  }
  return {
    for (var person in people)
      person.id: (seen[displayName(person).toLowerCase()] ?? 0) > 1
          ? fullLabel(person)
          : displayName(person),
  };
}

/// How a guess is written: the name followed by a question mark (issue #340).
///
/// The one place a name is followed by "?", and a button that confirms the
/// guess — the chip over a suggested face, the rows of a face's sheet, the
/// headers of the persons editor. The same in every language, so no
/// translation.
String guessLabel(String name) => "$name?";

/// Who the given face is guessed to be, best first, at most two (issue #340).
///
/// The server's [FaceInfo.candidates], or the given [candidates] where the
/// screen asked for them apart (the server answers them only where they are
/// asked for, issue #341); where there are none — an older server, a plain
/// answer, an answer still on its way — the suggestion of issue #127 alone
/// stands. A confirmed face is no guess, and a person the face was rejected
/// for never is one.
List<String> guessesOf(FaceInfo face, [List<FaceCandidate>? candidates]) {
  if (face.state == FaceState.confirmed || face.state == FaceState.notAFace) {
    return const [];
  }
  var rejected = face.state == FaceState.rejected ? face.person : null;
  var result = <String>[];
  if (face.state == FaceState.undecided && face.person.isNotEmpty) {
    result.add(face.person);
  }
  for (var candidate in candidates ?? face.candidates) {
    var id = candidate.person;
    if (id.isEmpty || id == rejected || result.contains(id)) {
      continue;
    }
    result.add(id);
  }
  return result.length > 2 ? result.sublist(0, 2) : result;
}

/// The guesses of a group of faces nobody has decided about (issue #340).
///
/// The first: the given [first] where the group has one (the suggested
/// person of a suggested group), else the person who is the first guess of
/// most of its faces. The second: the person who is the best guess other than
/// the first of most of its faces. A tie goes to the person guessed for more
/// faces at all, and then to the one guessed first in the group's order — the
/// similarity itself never reaches the app.
///
/// The candidates of each face as [candidatesOf] answers them, see [guessesOf].
List<String> groupGuesses(Iterable<FaceInfo> faces,
    {String first = "", List<FaceCandidate>? Function(FaceInfo)? candidatesOf}) {
  var guesses = [
    for (var face in faces) guessesOf(face, candidatesOf?.call(face)),
  ];
  String? best(String excluded) {
    var leads = <String, int>{};
    var any = <String, int>{};
    for (var list in guesses) {
      var lead = list.where((id) => id != excluded).firstOrNull;
      if (lead != null) {
        leads[lead] = (leads[lead] ?? 0) + 1;
      }
      for (var id in list) {
        any[id] = (any[id] ?? 0) + 1;
      }
    }
    String? winner;
    for (var id in leads.keys) {
      if (winner == null ||
          leads[id]! > leads[winner]! ||
          (leads[id] == leads[winner] && any[id]! > any[winner]!)) {
        winner = id;
      }
    }
    return winner;
  }

  var one = first.isNotEmpty ? first : best("");
  if (one == null) {
    return const [];
  }
  var two = best(one);
  return [one, if (two != null) two];
}
