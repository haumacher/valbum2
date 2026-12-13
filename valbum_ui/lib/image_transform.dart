/// Widget-free helpers of the single image viewer.
///
/// This library holds the arithmetic of the image viewport ([ImageTransform])
/// and the rating-filter-aware navigation over the images of an album
/// ([nextVisible] and friends), so that both can be unit-tested without pumping
/// a widget tree. It is the Dart port of the GWT client's `TXInfo` and of the
/// `navigate0`/`navigate1` methods of its `ImageDisplay`.
library;

import 'dart:math';

import 'package:flutter/widgets.dart' show Matrix4, Offset, Rect;

import 'album_labels.dart' show shownByLabelFilter;
import 'album_layout.dart' show Orientations, ToImage;
import 'album_model.dart' show shownByCameraFilter;
import 'crop.dart' show renditionRegion;
import 'resource.dart';

/// The zoom and pan state of the image shown by the viewer.
///
/// All coordinates are page coordinates (pixels of the viewport the image is
/// shown in), the origin being the top left corner of the viewport. The image
/// is placed by scaling it by [scale] and translating it by [tx]/[ty], with the
/// [orientation] applied before that (so [width]/[height] are the dimensions
/// the image occupies on screen at a [scale] of `1.0`).
class ImageTransform {
  /// The orientation to apply to the raw image, see [Orientations].
  final Orientation orientation;

  /// The width of the image in raw pixels, before [orientation] is applied.
  final double rawWidth;

  /// The height of the image in raw pixels, before [orientation] is applied.
  final double rawHeight;

  /// The width of the viewport the image is displayed in.
  final double pageWidth;

  /// The height of the viewport the image is displayed in.
  final double pageHeight;

  /// The scale that fits the image into the viewport, see [reset].
  final double fitScale;

  /// The horizontal translation that centers the fitted image, see [reset].
  final double fitTx;

  /// The region of the file's picture that is shown, `null` for all of it
  /// (issue #212): normalised `0..1` in the frame of the server's renditions,
  /// before [orientation]. Where it is given, [rawWidth] and [rawHeight] are
  /// the size of the *region* — the picture this transform places is the
  /// region — and [fullRawWidth]/[fullRawHeight] the size of the whole one.
  final Rect? region;

  /// The width of the whole picture in raw pixels, [rawWidth] where nothing is
  /// cropped.
  final double fullRawWidth;

  /// The height of the whole picture in raw pixels, see [fullRawWidth].
  final double fullRawHeight;

  /// The vertical translation that centers the fitted image, see [reset].
  final double fitTy;

  double _scale;
  double _tx;
  double _ty;
  bool _initial = true;

  ImageTransform._({
    required this.orientation,
    required this.rawWidth,
    required this.rawHeight,
    required this.pageWidth,
    required this.pageHeight,
    required this.fitScale,
    required this.fitTx,
    required this.fitTy,
    this.region,
    required this.fullRawWidth,
    required this.fullRawHeight,
  })  : _scale = fitScale,
        _tx = fitTx,
        _ty = fitTy;

  /// The transform showing the given image fitted into the given viewport.
  ///
  /// The image is scaled down to fit, but never scaled up beyond its original
  /// resolution, and it is centered in the viewport.
  ///
  /// With a [region] (issue #212), [rawWidth] and [rawHeight] are the size of
  /// the whole picture and the region is what is fitted, see [region].
  factory ImageTransform.fit({
    Orientation orientation = Orientation.identity,
    required double rawWidth,
    required double rawHeight,
    required double pageWidth,
    required double pageHeight,
    Rect? region,
  }) {
    var fullRawWidth = rawWidth;
    var fullRawHeight = rawHeight;
    if (region != null) {
      rawWidth = fullRawWidth * region.width;
      rawHeight = fullRawHeight * region.height;
    }
    var width = Orientations.width(orientation, rawWidth, rawHeight);
    var height = Orientations.height(orientation, rawWidth, rawHeight);

    var scale = width <= 0 || height <= 0
        ? 1.0
        : min(pageWidth / width, pageHeight / height);
    if (scale > 1.0) {
      scale = 1.0;
    }

    return ImageTransform._(
      orientation: orientation,
      rawWidth: rawWidth,
      rawHeight: rawHeight,
      pageWidth: pageWidth,
      pageHeight: pageHeight,
      fitScale: scale,
      fitTx: (pageWidth - scale * width) / 2,
      fitTy: (pageHeight - scale * height) / 2,
      region: region,
      fullRawWidth: fullRawWidth,
      fullRawHeight: fullRawHeight,
    );
  }

  /// The transform for the given image part, fitted into the given viewport.
  factory ImageTransform.ofImage(
    ImagePart image, {
    required double pageWidth,
    required double pageHeight,
  }) =>
      ImageTransform.fit(
        orientation: image.orientation,
        rawWidth: image.width.toDouble(),
        rawHeight: image.height.toDouble(),
        pageWidth: pageWidth,
        pageHeight: pageHeight,
        // Only the region of a cropped photograph is shown (issue #212).
        region: renditionRegion(image),
      );

  /// The width of the image in image pixels after [orientation] was applied.
  double get width => Orientations.width(orientation, rawWidth, rawHeight);

  /// The height of the image in image pixels after [orientation] was applied.
  double get height => Orientations.height(orientation, rawWidth, rawHeight);

  /// The scale currently applied, `1.0` meaning a pixel-by-pixel display.
  double get scale => _scale;

  /// The horizontal translation currently applied.
  double get tx => _tx;

  /// The vertical translation currently applied.
  double get ty => _ty;

  /// Whether the image is shown fitted and centered, see [reset].
  bool get isInitial => _initial;

  /// Applies a custom zoom and pan as it is, see [isInitial].
  ///
  /// Unlimited: for the fitted image moved on purpose (the drag that pages,
  /// its sliding back). Every free placement goes through [place] (#344).
  void setCustom(double tx, double ty, double scale) {
    _tx = tx;
    _ty = ty;
    _scale = scale;
    _initial = false;
  }

  /// Places the image freely — a pan, a pinch, the wheel, a click — within
  /// the limits of the page (issue #344).
  ///
  /// The one rule every free placement goes through: the scale is never below
  /// [fitScale] (which is never below pixel by pixel for a picture smaller
  /// than the page), and a placement that reaches it shows the fitted image
  /// ([reset], [isInitial] again, so that the next drag pages). Along each
  /// axis an image at least as large as the page never shows an edge inside
  /// it — no black border beside a zoomed picture — and a smaller one is
  /// centred. What is asked within the limits is kept as it is, so a pinch
  /// keeps the point it grabbed under the fingers as far as they allow.
  ///
  /// Not for the drag of the fitted image that pages to its neighbour, nor
  /// for its sliding back: those move the fitted image on purpose, see
  /// [setCustom].
  void place(double tx, double ty, double scale) {
    if (scale <= fitScale) {
      reset();
      return;
    }
    setCustom(
      _limit(tx, width * scale, pageWidth),
      _limit(ty, height * scale, pageHeight),
      scale,
    );
  }

  /// The translation [t] of an image of [size] along an axis of the page of
  /// [pageSize], limited by the rule of [place].
  static double _limit(double t, double size, double pageSize) =>
      size >= pageSize ? t.clamp(pageSize - size, 0.0) : (pageSize - size) / 2;

  /// Shows the image fitted into the viewport and centered.
  void reset() {
    _tx = fitTx;
    _ty = fitTy;
    _scale = fitScale;
    _initial = true;
  }

  /// Zooms by 20% around the given position in page coordinates.
  ///
  /// A positive [direction] zooms in, a negative one zooms out. Zooming out to
  /// (or below) the fitted scale snaps back to the fitted state; in and out
  /// alike the image stays within the limits of [place] (issue #344).
  void zoom(double direction, double posX, double posY) {
    if (direction == 0) {
      return;
    }
    var newScale = _scale * (1 + direction.sign * 0.2);

    // The point of the image that should stay under the given position.
    var imgX = (posX - _tx) / _scale;
    var imgY = (posY - _ty) / _scale;

    place(posX - imgX * newScale, posY - imgY * newScale, newScale);
  }

  /// Toggles between the fitted state and a pixel-by-pixel display anchored at
  /// the given position in page coordinates.
  void toggle(double posX, double posY) {
    if (!_initial) {
      reset();
      return;
    }

    const newScale = 1.0;
    var imgX = (posX - _tx) / _scale;
    var imgY = (posY - _ty) / _scale;
    // Within the limits of the page, see [place] and issue #344.
    place(posX - imgX * newScale, posY - imgY * newScale, newScale);
  }

  /// The transformation mapping the raw image onto the viewport.
  ///
  /// It maps the rectangle `(0, 0)` to `(`[rawWidth]`, `[rawHeight]`)` to the
  /// place the image occupies on screen, applying [orientation], [scale],
  /// [tx] and [ty]. Apply it to a box of the raw image size, anchored at the
  /// top left corner of the viewport.
  Matrix4 get matrix {
    var orient = orientationMatrix;
    return _affine(
      orient.entry(0, 0) * _scale,
      orient.entry(0, 1) * _scale,
      orient.entry(1, 0) * _scale,
      orient.entry(1, 1) * _scale,
      orient.entry(0, 3) * _scale + _tx,
      orient.entry(1, 3) * _scale + _ty,
    );
  }

  /// The transformation applying [orientation] to the raw image.
  ///
  /// It maps the raw image onto the rectangle `(0, 0)` to
  /// `(`[width]`, `[height]`)`.
  Matrix4 get orientationMatrix =>
      orientationTransform(orientation, rawWidth, rawHeight);

  /// The transformation applying the given [Orientation] to an image of the
  /// given raw size, see [orientationMatrix].
  static Matrix4 orientationTransform(
    Orientation orientation,
    double rawWidth,
    double rawHeight,
  ) {
    // x' = a * x + b * y + e, y' = c * x + d * y + f.
    double a, b, c, d, e, f;
    switch (orientation) {
      case Orientation.identity:
        a = 1;
        b = 0;
        c = 0;
        d = 1;
        e = 0;
        f = 0;
        break;
      case Orientation.flipH:
        a = -1;
        b = 0;
        c = 0;
        d = 1;
        e = rawWidth;
        f = 0;
        break;
      case Orientation.rot180:
        a = -1;
        b = 0;
        c = 0;
        d = -1;
        e = rawWidth;
        f = rawHeight;
        break;
      case Orientation.flipV:
        a = 1;
        b = 0;
        c = 0;
        d = -1;
        e = 0;
        f = rawHeight;
        break;
      case Orientation.rotLFlipV:
        // Rotate left, then mirror vertically: the transposition.
        a = 0;
        b = 1;
        c = 1;
        d = 0;
        e = 0;
        f = 0;
        break;
      case Orientation.rotL:
        // (x, y) -> (y, rawWidth - x).
        a = 0;
        b = 1;
        c = -1;
        d = 0;
        e = 0;
        f = rawWidth;
        break;
      case Orientation.rotLFlipH:
        // Rotate left, then mirror horizontally.
        a = 0;
        b = -1;
        c = -1;
        d = 0;
        e = rawHeight;
        f = rawWidth;
        break;
      case Orientation.rotR:
        // (x, y) -> (rawHeight - y, x).
        a = 0;
        b = -1;
        c = 1;
        d = 0;
        e = rawHeight;
        f = 0;
        break;
    }

    return _affine(a, b, c, d, e, f);
  }

  /// The [Matrix4] of the affine transformation
  /// `x' = a * x + b * y + e`, `y' = c * x + d * y + f`.
  static Matrix4 _affine(
    double a,
    double b,
    double c,
    double d,
    double e,
    double f,
  ) {
    var result = Matrix4.identity();
    result.setEntry(0, 0, a);
    result.setEntry(0, 1, b);
    result.setEntry(0, 3, e);
    result.setEntry(1, 0, c);
    result.setEntry(1, 1, d);
    result.setEntry(1, 3, f);
    return result;
  }
}

/// A face box as the wire speaks it, see issue #147 and `FaceAssignment`.
///
/// Normalised to `0..1` of the picture *as it is shown*: the file's EXIF
/// orientation applied (which every rendition the server delivers carries),
/// [ImagePart.orientation] not — the frame [ImageTransform.matrix] maps onto
/// the viewport, and therefore the frame every [FaceInfo] is answered in.
class MarkedBox {
  final double x;
  final double y;
  final double w;
  final double h;

  const MarkedBox(this.x, this.y, this.w, this.h);
}

/// Where the given box of the picture lies on the page, see [ImageTransform].
///
/// The forward direction: the four corners through [ImageTransform.matrix],
/// which is the very transform the picture itself is drawn with, so a box is
/// turned, scaled and panned exactly as the face it names. The eight
/// orientations are permutations of the two axes, so the bounding rectangle of
/// the turned corners *is* the turned box and nothing is lost by taking it.
///
/// The box is a fraction of the *whole* picture, the frame every face is
/// answered in; where the transform shows a region of it (issue #212) the box
/// is measured against that region first, so a face keeps its place on the
/// picture however it is cropped.
Rect pageRectOfBox(ImageTransform tx, double x, double y, double w, double h) {
  var region = tx.region;
  if (region != null) {
    x = (x - region.left) / region.width;
    y = (y - region.top) / region.height;
    w = w / region.width;
    h = h / region.height;
  }
  var m = tx.matrix;
  var a = m.entry(0, 0), b = m.entry(0, 1), e = m.entry(0, 3);
  var c = m.entry(1, 0), d = m.entry(1, 1), f = m.entry(1, 3);
  var x1 = x * tx.rawWidth, y1 = y * tx.rawHeight;
  var x2 = (x + w) * tx.rawWidth, y2 = (y + h) * tx.rawHeight;
  var px1 = a * x1 + b * y1 + e, py1 = c * x1 + d * y1 + f;
  var px2 = a * x2 + b * y2 + e, py2 = c * x2 + d * y2 + f;
  return Rect.fromLTRB(
    min(px1, px2),
    min(py1, py2),
    max(px1, px2),
    max(py1, py2),
  );
}

/// The rectangle drawn between [one] and [two] on the page, as a box of the
/// picture (issue #147); `null` where it is no rectangle on the picture.
///
/// The inverse of [pageRectOfBox], and the one place the app turns a gesture
/// back into the coordinates the wire speaks: whatever [ImageTransform.matrix]
/// did — the [ImagePart.orientation], the zoom, the pan — is undone here, so a
/// rectangle drawn around a face on a picture turned a quarter arrives at the
/// server as the place of that face on the picture as it is *shown*.
///
/// The rectangle is clamped to the picture, because a drag that started or
/// ended beside it still means the part of it that lies on it; what is left of
/// it after the clamping must still have a width and a height.
MarkedBox? markedBox(ImageTransform tx, Offset one, Offset two) {
  var m = tx.matrix;
  var a = m.entry(0, 0), b = m.entry(0, 1), e = m.entry(0, 3);
  var c = m.entry(1, 0), d = m.entry(1, 1), f = m.entry(1, 3);
  var det = a * d - b * c;
  if (det == 0 || tx.rawWidth <= 0 || tx.rawHeight <= 0) {
    return null;
  }
  List<double> back(Offset page) {
    var px = page.dx - e, py = page.dy - f;
    return [
      (d * px - b * py) / det / tx.rawWidth,
      (-c * px + a * py) / det / tx.rawHeight,
    ];
  }

  var p1 = back(one);
  var p2 = back(two);
  var left = min(p1[0], p2[0]).clamp(0.0, 1.0);
  var top = min(p1[1], p2[1]).clamp(0.0, 1.0);
  var right = max(p1[0], p2[0]).clamp(0.0, 1.0);
  var bottom = max(p1[1], p2[1]).clamp(0.0, 1.0);
  if (right <= left || bottom <= top) {
    // Drawn entirely beside the picture: that is no face of it.
    return null;
  }
  var region = tx.region;
  if (region != null) {
    // Clamped to what is shown, and spoken in the frame of the whole picture
    // the wire speaks (issue #212).
    return MarkedBox(
      region.left + left * region.width,
      region.top + top * region.height,
      (right - left) * region.width,
      (bottom - top) * region.height,
    );
  }
  return MarkedBox(left, top, right - left, bottom - top);
}

/// Where the shown picture lies on the page: the whole picture, or the
/// region of a cropped one (issue #212).
Rect pictureRectOnPage(ImageTransform tx) {
  var region = tx.region;
  return region == null
      ? pageRectOfBox(tx, 0, 0, 1, 1)
      : pageRectOfBox(tx, region.left, region.top, region.width, region.height);
}

/// The rating of the given image, that of its representative for a group.
int ratingOf(AbstractImage image) => ToImage.toImage(image).rating;

/// Whether the given image passes the album's rating filter — and its label
/// filter, so that the viewer pages through what the grid shows (issue #213),
/// and the camera filter of an inbox, so that it pages through what the
/// inbox shows (issue #278).
///
/// A photograph of a collection that is gone (issue #221) is never paged to:
/// there is nothing to show of it.
bool isVisible(AbstractImage image, int minRating) =>
    ratingOf(image) >= minRating &&
    shownByLabelFilter(image) &&
    shownByCameraFilter(image) &&
    !ToImage.toImage(image).missing;

/// The next image passing the rating filter, `null` if there is none.
AbstractImage? nextVisible(AbstractImage image, int minRating) =>
    _navigate(image, minRating, (current) => current.next);

/// The previous image passing the rating filter, `null` if there is none.
AbstractImage? previousVisible(AbstractImage image, int minRating) =>
    _navigate(image, minRating, (current) => current.previous);

/// The first image of the album passing the rating filter.
///
/// Starts at [home] itself (the first image of the album, see [homeOf]) and
/// steps forwards until an image passes the filter.
AbstractImage? firstVisible(AbstractImage home, int minRating) =>
    isVisible(home, minRating) ? home : nextVisible(home, minRating);

/// The last image of the album passing the rating filter.
///
/// Starts at [end] itself (the last image of the album, see [endOf]) and steps
/// backwards until an image passes the filter.
AbstractImage? lastVisible(AbstractImage end, int minRating) =>
    isVisible(end, minRating) ? end : previousVisible(end, minRating);

/// The first image of the album the given image belongs to.
///
/// Uses [AbstractImage.home] if it was initialized, and walks the
/// [AbstractImage.previous] links otherwise.
AbstractImage homeOf(AbstractImage image) {
  var home = image.home;
  if (home != null) {
    return home;
  }
  var result = image;
  for (var previous = result.previous;
      previous != null;
      previous = result.previous) {
    result = previous;
  }
  return result;
}

/// The last image of the album the given image belongs to, see [homeOf].
AbstractImage endOf(AbstractImage image) {
  var end = image.end;
  if (end != null) {
    return end;
  }
  var result = image;
  for (var next = result.next; next != null; next = result.next) {
    result = next;
  }
  return result;
}

AbstractImage? _navigate(
  AbstractImage image,
  int minRating,
  AbstractImage? Function(AbstractImage current) step,
) {
  var current = image;
  while (true) {
    var next = step(current);
    if (next == null) {
      return null;
    }
    if (isVisible(next, minRating)) {
      return next;
    }
    current = next;
  }
}

/// Splits an [ImagePart.comment] into its paragraphs.
///
/// Paragraphs are separated by (whitespace-surrounded) line breaks, empty ones
/// are dropped.
List<String> commentParagraphs(String comment) => comment
    .split(RegExp(r"\s*\r?\n\s*"))
    .map((paragraph) => paragraph.trim())
    .where((paragraph) => paragraph.isNotEmpty)
    .toList();
