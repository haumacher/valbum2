/// Probe of the placement rule of issue #344: whatever a pan, a pinch, the
/// wheel or a tap asks for — any picture, any page, turned, cropped, any
/// sequence — the picture never shows an edge inside the page, is never
/// smaller than fitted, and placing it where it already is changes nothing.
library;

import 'dart:math';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/image_transform.dart';
import 'package:valbum_ui/resource.dart';

void main() {
  test('no sequence of placements leaves the limits', () {
    var random = Random(344);
    double between(double low, double high) =>
        low + random.nextDouble() * (high - low);
    const slack = 1e-6;

    for (var round = 0; round < 400; round++) {
      var pageWidth = between(200, 2600);
      var pageHeight = between(200, 1600);
      var region = random.nextInt(3) == 0
          ? Rect.fromLTWH(
              between(0, 0.4), between(0, 0.4), between(0.2, 0.6), between(0.2, 0.6))
          : null;
      var tx = ImageTransform.fit(
        orientation:
            Orientation.values[random.nextInt(Orientation.values.length)],
        rawWidth: between(50, 9000),
        rawHeight: between(50, 9000),
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        region: region,
      );

      void check(String what) {
        var reason = "$what, round $round";
        expect(tx.scale, greaterThanOrEqualTo(tx.fitScale - slack),
            reason: reason);
        var width = tx.width * tx.scale;
        var height = tx.height * tx.scale;
        for (var (t, size, page) in [
          (tx.tx, width, pageWidth),
          (tx.ty, height, pageHeight),
        ]) {
          if (size >= page) {
            expect(t, lessThanOrEqualTo(slack), reason: reason);
            expect(t + size, greaterThanOrEqualTo(page - slack),
                reason: reason);
          } else {
            expect(t, closeTo((page - size) / 2, 1e-6), reason: reason);
          }
        }
        if (tx.scale == tx.fitScale) {
          expect(tx.tx, closeTo(tx.fitTx, 1e-6), reason: reason);
          expect(tx.ty, closeTo(tx.fitTy, 1e-6), reason: reason);
        }
        // Where it is, it stays.
        var (x, y, s, initial) = (tx.tx, tx.ty, tx.scale, tx.isInitial);
        if (!initial) {
          tx.place(x, y, s);
          expect((tx.tx, tx.ty, tx.scale), (x, y, s), reason: "$reason, again");
        }
      }

      check("fitted");
      for (var step = 0; step < 40; step++) {
        var x = between(-200, pageWidth + 200);
        var y = between(-200, pageHeight + 200);
        switch (random.nextInt(4)) {
          case 0:
            tx.place(between(-20000, 20000), between(-20000, 20000),
                tx.scale * between(0.05, 4));
            check("placed");
          case 1:
            tx.zoom(random.nextBool() ? 1 : -1, x, y);
            check("wheel");
          case 2:
            tx.toggle(x, y);
            check("tap");
          case 3:
            // A pan by a pointer: the grabbed point follows as far as it may.
            tx.place(tx.tx + between(-3000, 3000), tx.ty + between(-3000, 3000),
                tx.scale);
            check("pan");
        }
      }
    }
  });
}
