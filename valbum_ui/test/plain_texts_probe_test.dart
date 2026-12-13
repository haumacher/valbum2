/// Probe of issue #321: the reset button of the similarity slider names the
/// value it resets to, and the texts keep one word per thing — "library" /
/// "Bibliothek", "AI search" / "KI-Suche" (CLAUDE.md, "Talking to the user").
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'search_similarity_cut_test.dart'
    show CutSpace, scored, searchByContent, slider;
import 'search_view_test.dart' show pumpRoute, settle;
import 'util/l10n.dart';

/// The texts of [file], without the metadata.
Map<String, String> textsOf(String file) {
  var arb = jsonDecode(File("lib/l10n/$file").readAsStringSync())
      as Map<String, dynamic>;
  return {
    for (var entry in arb.entries)
      if (!entry.key.startsWith("@") && entry.value is String)
        entry.key: entry.value as String,
  };
}

void main() {
  var en = l10nOf();

  testWidgets('the reset button says the value the chip shows after it',
      (tester) async {
    var space = CutSpace()..searchAnswer = scored;
    await pumpRoute(tester, space, const SearchRoute([]));
    await searchByContent(tester, "sea");
    await tester.tap(find.byKey(const Key("search-similarity")));
    await settle(tester);
    // The cut of the space in `cutOptions` for a text search.
    var reset = find.descendant(
      of: find.byKey(const Key("search-similarity-reset")),
      matching: find.text(en.searchSimilarityReset("0.05")),
    );
    expect(reset, findsOneWidget);
    expect(find.text(en.searchSimilarityLead), findsOneWidget);

    slider(tester).onChangeEnd!(0.4);
    await settle(tester);
    expect(find.text(en.searchSimilarityAtLeast("0.40")), findsOneWidget);
    expect(reset, findsOneWidget,
        reason: "The button names the default, not the cut of the search.");

    await tester.tap(find.byKey(const Key("search-similarity-reset")));
    await settle(tester);
    expect(find.text(en.searchSimilarityAtLeast("0.05")), findsOneWidget);
    expect(space.lastCut, 0);
  });

  test('no text says "space" or "content search"', () {
    var tenant = RegExp(r"\bspaces?\b|content search", caseSensitive: false);
    for (var MapEntry(:key, :value) in textsOf("app_en.arb").entries) {
      expect(tenant.hasMatch(value.replaceAll("{space}", "")), isFalse,
          reason: '$key: say "library" and "AI search": $value');
    }
  });

  test('no German text says "Bereich" or "Inhaltssuche"', () {
    // The word itself; "Zuschneidebereich" is another thing.
    var tenant = RegExp(r"\bBereich|Inhaltssuche");
    for (var MapEntry(:key, :value) in textsOf("app_de.arb").entries) {
      expect(tenant.hasMatch(value), isFalse,
          reason: '$key: "Bibliothek" und "KI-Suche": $value');
    }
  });
}
