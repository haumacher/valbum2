/// Tests of "Select all from this camera" in the inbox (issue #274): the
/// album's tool of #78 on the inbox tile, gathering across the whole inbox,
/// and on a photograph without camera data "Select all without camera data".
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'inbox_view_test.dart'
    show
        inboxTree,
        noon,
        pumpInbox,
        reveal,
        selectedNames,
        tapTileOf,
        tapTileWith;
import 'move_test.dart' show tile;
import 'util/l10n.dart';
import 'util/photo_menu.dart';

const String canon = "Canon EOS 5D";
const String phone = "SAMSUNG SM-G991B";

/// A part of the inbox, taken at noon of the given day.
String part(
  String name,
  DateTime taken, {
  String camera = "",
  String kind = "IMAGE",
  String broken = "",
  int rating = 0,
}) =>
    '["ImagePart", {"kind": "$kind", "name": "$name", '
    '"date": ${taken.millisecondsSinceEpoch}, "width": 2048, '
    '"height": 1536, "orientation": "IDENTITY", "rating": $rating'
    '${camera.isEmpty ? "" : ', "camera": "$camera"'}'
    '${broken.isEmpty ? "" : ', "broken": "$broken"'}}]';

/// An inbox of three days: a camera, a phone's video, WhatsApp images without
/// camera data, a video without any, a broken file and a trashed photograph.
String camerasInbox() =>
    '["AlbumInfo", {"path": "Inbox", "title": "Inbox", "subTitle": "", '
    '"kind": "INBOX", "parts": [${[
      part("cam1.jpg", noon(2026, 3, 2), camera: canon),
      part("phone.mp4", noon(2026, 3, 2), camera: phone, kind: "VIDEO"),
      part("wa1.jpg", noon(2026, 3, 2)),
      part("cam2.jpg", noon(2026, 3, 1), camera: canon),
      part("raw.mp4", noon(2026, 3, 1), kind: "VIDEO"),
      part("wa2.jpg", noon(2026, 3, 1)),
      part("trashed.jpg", noon(2026, 3, 1), rating: -2),
      part("bad.jpg", noon(2026, 2, 10), broken: "Not a JPEG file"),
      part("cam3.jpg", noon(2026, 2, 10), camera: canon),
      part("wa3.jpg", noon(2026, 2, 10)),
    ].join(", ")}]}]';

http.Response serve(http.Request request) =>
    inboxTree(request, album: camerasInbox());

/// The entry gathering the camera in the open photo's menu (issue #322).
Finder get cameraEntry => find.byKey(const Key("inbox-context-same-camera"));

/// Opens the photo's menu of the tile of [name] by its ⋮.
Future<void> openTileMenu(WidgetTester tester, String name) async {
  await reveal(tester, tile(name));
  await openPhotoMenu(tester, tile(name));
}

/// The words of the camera entry of the tile of [name], `null` where its
/// menu has none; the menu is closed again.
Future<String?> cameraLabelOf(WidgetTester tester, String name) async {
  await openTileMenu(tester, name);
  String? label;
  if (cameraEntry.evaluate().isNotEmpty) {
    label = tester
        .widget<Text>(
            find.descendant(of: cameraEntry, matching: find.byType(Text)))
        .data;
  }
  await tester.tapAt(const Offset(1, 1));
  await tester.pumpAndSettle();
  return label;
}

/// Gathers the camera of the tile of [name] from its photo's menu.
Future<void> tapCameraTool(WidgetTester tester, String name) async {
  await openTileMenu(tester, name);
  await tapPhotoMenuEntry(tester, "inbox-context-same-camera");
}

List<String> sorted(List<String> names) => [...names]..sort();

void main() {
  testWidgets('the inbox tile offers it and gathers the camera across days',
      (tester) async {
    await pumpInbox(tester, serve);
    await tapTileOf(tester, "cam1.jpg");

    expect(
        await cameraLabelOf(tester, "cam1.jpg"), testL10n.selectAllFromCamera);

    await tapCameraTool(tester, "cam1.jpg");
    // Every day of the inbox, not only the one the tile stands in.
    expect(sorted(selectedNames(tester)), ["cam1.jpg", "cam2.jpg", "cam3.jpg"]);
  });

  testWidgets('on a photograph without camera data it gathers exactly those',
      (tester) async {
    await pumpInbox(tester, serve);
    await tapTileOf(tester, "wa1.jpg");

    expect(await cameraLabelOf(tester, "wa1.jpg"),
        testL10n.selectAllWithoutCamera);
    await openTileMenu(tester, "wa1.jpg");
    expect(
      find.descendant(
          of: cameraEntry, matching: find.byIcon(Icons.no_photography)),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();

    await tapCameraTool(tester, "wa1.jpg");
    // The camera-less video is among them, the phone's video is not; the
    // trashed photograph is not shown and is not selected unseen.
    var names = sorted(selectedNames(tester));
    expect(names, ["bad.jpg", "raw.mp4", "wa1.jpg", "wa2.jpg", "wa3.jpg"]);
    expect(names, isNot(contains("phone.mp4")));
    expect(names, isNot(contains("trashed.jpg")));
  });

  testWidgets('adds to the selection, never replaces it', (tester) async {
    await pumpInbox(tester, serve);
    await tapTileOf(tester, "phone.mp4");
    await tapTileWith(tester, "cam2.jpg", LogicalKeyboardKey.controlLeft);
    expect(sorted(selectedNames(tester)), ["cam2.jpg", "phone.mp4"]);

    await tapCameraTool(tester, "cam2.jpg");
    expect(sorted(selectedNames(tester)),
        ["cam1.jpg", "cam2.jpg", "cam3.jpg", "phone.mp4"]);

    // A second group on top (the tile shows its tools once selected).
    await tapTileWith(tester, "wa2.jpg", LogicalKeyboardKey.controlLeft);
    await tapCameraTool(tester, "wa2.jpg");
    expect(sorted(selectedNames(tester)), [
      "bad.jpg",
      "cam1.jpg",
      "cam2.jpg",
      "cam3.jpg",
      "phone.mp4",
      "raw.mp4",
      "wa1.jpg",
      "wa2.jpg",
      "wa3.jpg",
    ]);
  });

  testWidgets('says so when there is nothing else to add', (tester) async {
    await pumpInbox(tester, serve);
    await tapTileOf(tester, "phone.mp4");

    // A video carries a camera of its own: the phone took nothing else.
    expect(
        await cameraLabelOf(tester, "phone.mp4"), testL10n.selectAllFromCamera);
    await tapCameraTool(tester, "phone.mp4");
    expect(find.text(testL10n.noOtherImageFromCamera), findsOneWidget);
    expect(selectedNames(tester), ["phone.mp4"]);
  });

  testWidgets('says so for the camera-less group as well', (tester) async {
    await pumpInbox(tester, serve);
    await tapTileOf(tester, "wa1.jpg");
    await tapCameraTool(tester, "wa1.jpg");
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    await tapCameraTool(tester, "wa1.jpg");
    expect(find.text(testL10n.noOtherImageWithoutCamera), findsOneWidget);
  });

  testWidgets('is not offered on a file that cannot be read', (tester) async {
    await pumpInbox(tester, serve);
    await tapTileOf(tester, "bad.jpg");

    expect(selectedNames(tester), ["bad.jpg"]);
    expect(await cameraLabelOf(tester, "bad.jpg"), isNull);
  });
}
