/// Probe of issue #324: the outcome of a move still reaches the messenger
/// where the view that started it is gone, and „Öffnen“ in the dialog opens
/// the album on the first photo that arrived, not on the first one asked.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/l10n/app_localizations.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';

import 'album_return_reveal_test.dart' show screen;
import 'move_open_target_test.dart';
import 'util/photo_space.dart';

void main() {
  testWidgets('the summary reaches the messenger of a view that is gone',
      (tester) async {
    var shown = ValueNotifier(true);
    late BuildContext view;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, value, _) => value
              ? Builder(builder: (context) {
                  view = context;
                  return const Text("view");
                })
              : const Text("gone"),
        ),
      ),
    ));
    var messenger = ScaffoldMessenger.of(view);
    shown.value = false;
    await tester.pump();
    expect(view.mounted, isFalse);

    await reportOutcomes(
      context: view,
      messenger: messenger,
      title: "Move",
      summary: "Moved 1 photo.",
      result:
          MoveResult(outcomes: [MoveOutcome(name: "a.jpg", newName: "a.jpg")]),
      onOpen: () {},
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text("Moved 1 photo."), findsOneWidget);
  });

  testWidgets('the dialog opens the album on the first photo that arrived',
      (tester) async {
    screen(tester, const Size(800, 600));
    // The first photo asked is refused, the second arrives under a new name.
    var space = TargetSpace(
      refusals: const {"a.jpg": "Not this one."},
      renamed: const {"b.jpg": "a-1.jpg"},
    );
    await openSpace(tester, space, const ListingOrAlbumRoute(["Inbox"]));
    await moveInboxPair(tester);
    await confirmLake(tester);

    expect(outcomeDialog, findsOneWidget);
    expect(find.textContaining("Not this one."), findsOneWidget);
    await tapOn(tester, dialogOpen);
    expect(outcomeDialog, findsNothing);
    expectOpenedOn(tester, const ["Lake"], "a-1.jpg");
  });
}
