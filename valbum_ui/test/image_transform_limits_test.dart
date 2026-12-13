/// The one rule every free placement of the viewer goes through (issue #344).
///
/// A zoomed picture could be panned beyond its borders, so that a black border
/// appeared beside it, and a pinch on a phone shrank it below the size of the
/// screen. Now the scale never goes below the fitted one, an image at least as
/// large as the page never shows an edge inside it, and a smaller one is
/// centred — along each axis on its own.
library;

import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/image_transform.dart';
import 'package:valbum_ui/resource.dart';

/// The rectangle the image occupies on the page.
Rect shownRect(ImageTransform tx) =>
    Rect.fromLTWH(tx.tx, tx.ty, tx.width * tx.scale, tx.height * tx.scale);

/// 2000 x 1000 on a page of 800 x 600: fitted at 0.4.
ImageTransform landscape() => ImageTransform.fit(
      rawWidth: 2000,
      rawHeight: 1000,
      pageWidth: 800,
      pageHeight: 600,
    );

void main() {
  group("a picture larger than the page", () {
    test("panned past the left and the top edge stops at them", () {
      var tx = landscape();
      tx.place(500, 300, 1);
      expect(tx.tx, 0);
      expect(tx.ty, 0);
      expect(tx.scale, 1);
      expect(tx.isInitial, isFalse);
    });

    test("panned past the right and the bottom edge stops at them", () {
      var tx = landscape();
      tx.place(-5000, -5000, 1);
      expect(shownRect(tx).right, 800);
      expect(shownRect(tx).bottom, 600);
    });

    test("is placed as asked within the limits", () {
      var tx = landscape();
      tx.place(-300, -150, 1);
      expect(tx.tx, -300);
      expect(tx.ty, -150);
    });
  });

  test("a picture wider but not taller than the page is centred upright", () {
    var tx = landscape();
    // 0.5: 1000 x 500 on 800 x 600.
    tx.place(300, 0, 0.5);
    expect(tx.tx, 0, reason: "the left edge stays at the page's");
    expect(tx.ty, 50, reason: "centred");
    tx.place(-1000, 77, 0.5);
    expect(shownRect(tx).right, 800);
    expect(tx.ty, 50);
  });

  test("a pinch below the fitted scale shows the fitted picture", () {
    var tx = landscape();
    tx.place(-100, -100, 1);
    tx.place(10, 10, 0.2);
    expect(tx.isInitial, isTrue);
    expect(tx.scale, tx.fitScale);
    expect(tx.tx, tx.fitTx);
    expect(tx.ty, tx.fitTy);
  });

  test("a picture smaller than the page never goes below pixel by pixel", () {
    var tx = ImageTransform.fit(
      rawWidth: 400,
      rawHeight: 300,
      pageWidth: 800,
      pageHeight: 600,
    );
    expect(tx.fitScale, 1);
    tx.place(0, 0, 0.5);
    expect(tx.scale, 1);
    expect(tx.isInitial, isTrue);
    expect(tx.tx, 200);
    expect(tx.ty, 150);

    // Twice: exactly the page, which it then may not leave.
    tx.place(100, -50, 2);
    expect(tx.tx, 0);
    expect(tx.ty, 0);
  });

  test("a turned picture is limited by the sides it is shown with", () {
    // 2000 x 1000 turned: 1000 x 2000 on the page.
    var tx = ImageTransform.fit(
      orientation: Orientation.rotL,
      rawWidth: 2000,
      rawHeight: 1000,
      pageWidth: 800,
      pageHeight: 600,
    );
    tx.place(100, 100, 1);
    expect(shownRect(tx), const Rect.fromLTWH(0, 0, 1000, 2000));
    tx.place(-9999, -9999, 1);
    expect(shownRect(tx).right, 800);
    expect(shownRect(tx).bottom, 600);

    // What the matrix draws is that rectangle.
    var m = tx.matrix;
    for (var corner in [(0.0, 0.0), (2000.0, 0.0), (0.0, 1000.0)]) {
      var x =
          m.entry(0, 0) * corner.$1 + m.entry(0, 1) * corner.$2 + m.entry(0, 3);
      var y =
          m.entry(1, 0) * corner.$1 + m.entry(1, 1) * corner.$2 + m.entry(1, 3);
      expect(x, inInclusiveRange(-200 - 1e-9, 800 + 1e-9));
      expect(y, inInclusiveRange(-1400 - 1e-9, 600 + 1e-9));
    }
  });

  test("a cropped picture is limited by its region", () {
    // The left half of 4000 x 2000: a region of 2000 x 1000.
    var tx = ImageTransform.fit(
      rawWidth: 4000,
      rawHeight: 2000,
      pageWidth: 800,
      pageHeight: 600,
      region: const Rect.fromLTWH(0, 0, 0.5, 0.5),
    );
    tx.place(500, 500, 1);
    expect(shownRect(tx), const Rect.fromLTWH(0, 0, 2000, 1000));
    tx.place(-5000, -5000, 1);
    expect(shownRect(tx).right, 800);
    expect(shownRect(tx).bottom, 600);
  });

  test("a click zooms within the limits", () {
    var tx = landscape();
    // At the top left corner of the page: the fitted picture begins 100
    // below it, and pixel by pixel its top edge stays at the page's.
    tx.toggle(0, 0);
    expect(tx.scale, 1);
    expect(tx.tx, 0);
    expect(tx.ty, 0);
  });

  test("the wheel zooms in at a corner and out again to the fitted picture",
      () {
    var tx = landscape();
    for (var i = 0; i < 5; i++) {
      tx.zoom(1, 800, 600);
      expect(shownRect(tx).right, greaterThanOrEqualTo(800 - 1e-9));
      expect(shownRect(tx).left, lessThanOrEqualTo(1e-9));
    }
    for (var i = 0; i < 10 && !tx.isInitial; i++) {
      tx.zoom(-1, 800, 600);
      var shown = shownRect(tx);
      if (shown.height < 600) {
        expect(shown.top, closeTo((600 - shown.height) / 2, 1e-9));
      }
    }
    expect(tx.isInitial, isTrue);
    expect(tx.scale, tx.fitScale);
  });
}
