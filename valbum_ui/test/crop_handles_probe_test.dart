/// Probe of issue #326: a handle taken beside the picture composed with what
/// the editor did before — pulling outwards changes nothing, a click on the
/// handle neither applies nor draws, and a corner pulled in is taken again
/// where it lies now.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'crop_editor_test.dart';

void main() {
  testWidgets('a corner pulled outwards from beside the picture stays',
      (tester) async {
    var outcome = await pumpEditor(tester, photo());
    await tester.tap(find.byKey(const Key("crop-aspect-free")));
    await tester.pumpAndSettle();
    var whole = current(tester);

    var corner = beside(tester, 1, 1, const Offset(3, 3));
    await dragAt(tester, corner, corner + const Offset(20, 20));
    expectRect(current(tester), whole);

    // A click on the handle, no drag: nothing is applied, nothing is drawn.
    var click =
        await tester.startGesture(corner, kind: PointerDeviceKind.mouse);
    await click.up();
    await tester.pumpAndSettle();
    expectRect(current(tester), whole);
    expect(outcome.closed, isFalse);
    expect(find.byKey(const Key("crop-editor")), findsOneWidget);
  });

  testWidgets('a corner pulled in is taken again where it lies now',
      (tester) async {
    await pumpEditor(tester, photo());
    await tester.tap(find.byKey(const Key("crop-aspect-free")));
    await tester.pumpAndSettle();

    await dragAt(
        tester, beside(tester, 1, 1, const Offset(3, 3)), at(tester, 0.6, 0.6));
    expectRect(current(tester), const Rect.fromLTRB(0, 0, 0.6, 0.6));
    // The top-left corner is still at the picture's corner, taken from
    // outside; the other one from inside the picture, where it is now.
    await dragAt(tester, beside(tester, 0, 0, const Offset(-3, -3)),
        at(tester, 0.2, 0.1));
    expectRect(current(tester), const Rect.fromLTRB(0.2, 0.1, 0.6, 0.6));
    await dragAt(tester, beside(tester, 0.6, 0.6, const Offset(3, 3)),
        at(tester, 0.5, 0.4));
    expectRect(current(tester), const Rect.fromLTRB(0.2, 0.1, 0.5, 0.4));
    // And the frame, now smaller, is moved by its middle.
    await dragAt(tester, at(tester, 0.35, 0.25), at(tester, 0.45, 0.35));
    expectRect(current(tester), const Rect.fromLTRB(0.3, 0.2, 0.6, 0.5));
  });
}
