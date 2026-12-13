/// The viewer keeps a zoomed picture on the page (issue #344).
///
/// A zoomed picture could be dragged beyond its borders — a black border
/// appeared at its left and top — and on a phone a pinch shrank it below the
/// size of the screen. Every free placement now goes through one rule
/// (`ImageTransform.place`); the drag of the fitted picture that pages is not
/// one and pages as before.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/image_view.dart';

import 'image_view_gesture_test.dart'
    show beginDrag, moveDrag, releaseDrag, settle, shownTransform, viewer;
import 'image_view_test.dart' show imagePart, linkedAlbum, pumpViewer;
import 'util/fake_image_http.dart';

void main() {
  testWidgets(
      'a zoomed picture dragged far to the lower right keeps its left and '
      'top edge at the page\'s', (tester) async {
    var images = [imagePart("a.jpg"), imagePart("b.jpg")];
    linkedAlbum(images);
    await pumpViewer(tester, images[0]);

    await withFakeImageHttp(() async {
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
    });
    var tx = shownTransform(tester);
    expect(tx.scale, 1.0);

    var gesture = await beginDrag(tester, const Offset(60, 60));
    await moveDrag(tester, gesture, const Offset(3000, 3000));
    await releaseDrag(tester, gesture);
    await settle(tester);

    expect(tx.tx, 0);
    expect(tx.ty, 0);
    expect(tx.scale, 1.0);
    // What is drawn: the picture's top left corner is the page's.
    var picture = tester.getTopLeft(find.byKey(const Key("image-picture")));
    expect(picture.dx, closeTo(0, 0.01));
    expect(picture.dy, closeTo(0, 0.01));
    expect(viewer(tester).part.name, "a.jpg", reason: "a pan, no paging");
  });

  testWidgets(
      'a pinch far in on a phone shows the fitted picture, and a drag pages '
      'again', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var images = [imagePart("a.jpg"), imagePart("b.jpg")];
    linkedAlbum(images);
    await pumpViewer(tester, images[0]);

    var centre = tester.getCenter(find.byType(ImageView));
    await withFakeImageHttp(() async {
      var first =
          await tester.startGesture(centre - const Offset(60, 0), pointer: 1);
      var second =
          await tester.startGesture(centre + const Offset(60, 0), pointer: 2);
      var time = Duration.zero;
      // The fingers come together: the picture would shrink to a tenth.
      for (var i = 0; i < 9; i++) {
        time += const Duration(milliseconds: 16);
        await first.moveBy(const Offset(6, 0), timeStamp: time);
        await second.moveBy(const Offset(-6, 0), timeStamp: time);
        await tester.pump();
      }
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
    });

    var tx = shownTransform(tester);
    expect(tx.scale, tx.fitScale);
    expect(tx.tx, tx.fitTx);
    expect(tx.ty, tx.fitTy);
    expect(tx.isInitial, isTrue);

    // The next horizontal drag of the fitted picture pages.
    var gesture = await beginDrag(tester, const Offset(-60, 0));
    await moveDrag(tester, gesture, const Offset(-200, 0));
    await releaseDrag(tester, gesture);
    await settle(tester);

    expect(viewer(tester).part.name, "b.jpg");
  });

  testWidgets('the wheel zooms in at the picture\'s corner and out to the fitted picture',
      (tester) async {
    var images = [imagePart("a.jpg")];
    linkedAlbum(images);
    await pumpViewer(tester, images[0]);

    var tx = shownTransform(tester);
    var pointer = TestPointer(1, PointerDeviceKind.mouse);
    Future<void> wheel(double dy) => withFakeImageHttp(() async {
          await tester.sendEventToBinding(pointer.hover(const Offset(5, 105)));
          await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
          await tester.pump();
        });

    for (var i = 0; i < 4; i++) {
      await wheel(1);
    }
    expect(tx.scale, greaterThan(tx.fitScale));
    // 0.4 * 1.2^4 = 0.83: 1659 x 829 on 800 x 600, wider and taller.
    expect(tx.tx, lessThanOrEqualTo(0));
    expect(tx.ty, lessThanOrEqualTo(0));
    expect(tx.tx + tx.width * tx.scale, greaterThanOrEqualTo(800));
    expect(tx.ty + tx.height * tx.scale, greaterThanOrEqualTo(600));

    for (var i = 0; i < 5; i++) {
      await wheel(-1);
    }
    expect(tx.isInitial, isTrue);
    expect(tx.scale, tx.fitScale);
    expect(tx.tx, tx.fitTx);
    expect(tx.ty, tx.fitTy);
  });
}
