/// The camera-roll sync does not bring back what somebody deleted from the
/// library (issue #352): it passes over such a photo and says so. An upload by
/// hand sends it.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:valbum_ui/l10n/app_localizations.dart';
import 'package:valbum_ui/main.dart';

import 'camera_roll_speed_test.dart' hide main;

void main() {
  String hash(Device device, int i) => hashOf(device.contents["IMG_$i.jpg"]!);

  test('a scan from the beginning leaves out what was deleted', () async {
    var device = Device(20);
    var server = Server(device);
    server.known.addAll([for (var i = 0; i < 10; i++) hash(device, i)]);
    server.deleted.addAll([hash(device, 12), hash(device, 19)]);
    var store = freshStore();
    var sync = engine(device, server, store);
    addTearDown(sync.dispose);
    await sync.load();

    await sync.syncNow();

    expect(server.uploads.expand((names) => names).toSet(), {
      for (var i = 10; i < 20; i++)
        if (i != 12 && i != 19) "IMG_$i.jpg"
    });
    expect(sync.status.phase, CameraRollPhase.idle);
    expect(sync.status.lastStored, 8);
    expect(sync.status.lastPresent, 10);
    expect(sync.status.lastDeleted, 2);
    // The position moved past the deleted one at the end.
    var mark = (await store.loadCameraRollConfig()).markOf(device.camera.id);
    expect(mark.since, device.photos[19].takenAt);

    var back = CameraRollStatus.fromWire(sync.status.toWire());
    expect(back.lastDeleted, 2);
  });

  test('nor does it where the uploads ask for themselves', () async {
    var device = Device(5);
    var server = Server(device)..failChecks = 1;
    server.deleted.add(hash(device, 3));
    var sync = engine(device, server, freshStore());
    addTearDown(sync.dispose);
    await sync.load();

    await sync.syncNow();

    expect(server.uploads.expand((names) => names).toSet(),
        {"IMG_0.jpg", "IMG_1.jpg", "IMG_2.jpg", "IMG_4.jpg"});
    expect(sync.status.lastStored, 4);
    expect(sync.status.lastPresent, 0);
    expect(sync.status.lastDeleted, 1);
  });

  test('an upload by hand sends a deleted photo', () async {
    var device = Device(1);
    var server = Server(device)..deleted.add(hash(device, 0));
    var client =
        VAlbumClient(dataUrl: serverDataUrl, httpClient: server.client);

    var summary = await client.uploadNew(["Inbox"], [device.photos[0].upload]);

    expect(server.uploads, [
      ["IMG_0.jpg"],
    ]);
    expect(summary.stored, 1);
    expect(summary.deleted, 0);
  });

  test('the status line says so', () async {
    await initializeDateFormatting();
    var l10n = lookupAppLocalizations(const Locale("en"));
    var status = CameraRollStatus(
      phase: CameraRollPhase.idle,
      lastSuccess: DateTime.utc(2026, 3, 1, 12),
      lastStored: 2,
      lastDeleted: 3,
    );
    expect(cameraRollLine(status, l10n),
        endsWith(" 3 photos deleted earlier were skipped."));
    expect(
        cameraRollLine(
            CameraRollStatus(
                phase: CameraRollPhase.idle, lastSuccess: status.lastSuccess),
            l10n),
        isNot(contains("deleted")));
  });
}
