/// Probe of issue #337: errors the framework reports from other places than
/// a plain build — a builder run during layout, a gesture handler — and two
/// parts of one page failing at once.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'app_errors_test.dart';

void main() {
  testWidgets('a builder that throws during layout shows the box and is logged',
      (tester) async {
    await withAppErrorHooks(() async {
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log, route: () => "/Reisen/");
      await tester.pumpWidget(inApp(LayoutBuilder(
        builder: (context, constraints) =>
            throw StateError("failed while laid out"),
      )));
      expect(tester.takeException(), isStateError);
      expect(errorText, findsOneWidget);
      expect(log.entries, hasLength(1));
      expect(log.entries.single.message, contains("failed while laid out"));
    });
  });

  testWidgets('an error in a tap handler is logged and the page stays',
      (tester) async {
    await withAppErrorHooks(() async {
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log, route: () => "/Reisen/");
      await tester.pumpWidget(inApp(Center(
        child: GestureDetector(
          onTap: () => throw ArgumentError("a tap went wrong"),
          child: const Text("tap me"),
        ),
      )));
      await tester.tap(find.text("tap me"));
      await tester.pump();
      expect(tester.takeException(), isArgumentError);
      expect(log.entries, hasLength(1));
      expect(log.entries.single.message, contains("a tap went wrong"));
      expect(find.text("tap me"), findsOneWidget);
      expect(errorText, findsNothing);
      expect(errorIcon, findsNothing);
    });
  });

  testWidgets('two parts failing differently are two boxes and two entries',
      (tester) async {
    await withAppErrorHooks(() async {
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log, route: () => "/Reisen/");
      await tester.pumpWidget(inApp(Column(children: [
        Expanded(child: Builder(builder: (_) => throw StateError("first"))),
        SizedBox(
          width: 40,
          height: 40,
          child: Builder(builder: (_) => throw ArgumentError("second")),
        ),
        const Text("the rest of the page"),
      ])));
      // The binding keeps the first; both were reported.
      expect(tester.takeException(), isNotNull);
      expect(errorText, findsOneWidget);
      expect(errorIcon, findsOneWidget);
      expect(find.text("the rest of the page"), findsOneWidget);
      expect(log.entries, hasLength(2));
    });
  });
}
