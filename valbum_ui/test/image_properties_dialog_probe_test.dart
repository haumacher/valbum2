/// Probe of issue #323: the one properties dialog composed with what was
/// there before — an edit session whose buffer takes description and labels
/// from the viewer, a refused write given up, and an edit begun and
/// cancelled.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'image_properties_labels_test.dart';
import 'photo_menu_test.dart' show albumState, photoIn;
import 'util/l10n.dart';
import 'util/photo_space.dart';

List<String> labelsOf(dynamic image) =>
    [for (var label in image.labels) label.name as String];

void main() {
  testWidgets(
      'in an edit session the viewer\'s dialog fills the buffer, and the '
      'album saved carries it', (tester) async {
    var space = LabelSpace();
    var delegate =
        await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
    await longPressOn(tester, "c.jpg");
    delegate.go(const ImageRoute(["trip"], "a.jpg"));
    await settle(tester);

    await openViewerProperties(tester);
    await tap(tester, "image-properties-edit");
    await tester.enterText(descriptionField(), "Abends");
    await tap(tester, "label-option-Party");
    await tap(tester, "label-option-Day");
    await tap(tester, "image-properties-save");
    expect(space.puts, isEmpty, reason: "Saved with the album.");

    delegate.go(const ListingOrAlbumRoute(["trip"]));
    await settle(tester);
    expect(albumState(tester).dirty, isTrue);
    await tester.tap(find.byTooltip(testL10n.save));
    await settle(tester);

    var saved = photoIn(space.lastWritten, "a.jpg");
    expect(space.puts, hasLength(1));
    expect(saved.comment, "Abends");
    expect(labelsOf(saved), ["Party"]);
    expect(labelsOf(photoIn(space.lastWritten, "b.jpg")), ["Party"]);
  });

  testWidgets('a refused write given up leaves the photo as it was',
      (tester) async {
    var space = LabelSpace(refusal: "The album is read-only.");
    await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
    await openTileProperties(tester, "a.jpg");
    await tap(tester, "image-properties-edit");
    await tester.enterText(descriptionField(), "Anders");
    await tap(tester, "label-option-Day");
    await tap(tester, "image-properties-save");

    expect(space.puts, hasLength(1));
    expect(byKey("image-properties-editing"), findsOneWidget,
        reason: "Back in editing with what was entered.");
    expect(ticked(tester, "Day"), isFalse);
    await tap(tester, "image-properties-cancel");
    expect(find.byType(Dialog), findsNothing);

    await openTileProperties(tester, "a.jpg");
    expect(byKey("image-properties-read-only"), findsOneWidget);
    expect(tester.widget<SelectableText>(byKey("properties-description")).data,
        "Am Meer");
    expect(byKey("properties-label-Day"), findsOneWidget);
    expect(space.puts, hasLength(1));
  });

  testWidgets(
      'an edit begun and cancelled writes nothing and opens reading '
      'again', (tester) async {
    var space = LabelSpace();
    await openSpace(tester, space, const ListingOrAlbumRoute(["trip"]));
    await openTileProperties(tester, "a.jpg");
    await tap(tester, "image-properties-edit");
    await tester.enterText(descriptionField(), "Verworfen");
    await tap(tester, "label-option-Party");
    await tap(tester, "image-properties-cancel");

    expect(space.puts, isEmpty);
    await openTileProperties(tester, "a.jpg");
    expect(byKey("image-properties-read-only"), findsOneWidget);
    expect(tester.widget<SelectableText>(byKey("properties-description")).data,
        "Am Meer");
    expect(byKey("properties-label-Party"), findsNothing);
  });
}
