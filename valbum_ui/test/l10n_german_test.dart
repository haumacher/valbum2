/// The German smoke test of issue #108: the server settings screen pumped in
/// a `de` locale speaks German.
///
/// One screen, the whole of it — the app bar, the address section, the
/// sign-in, the devices, the cache and the diagnostics — because the point of
/// the slice is that a screen is converted *completely*: a single English
/// heading left behind is exactly what this would miss if it only checked one
/// word. What it asserts against is the generated `AppLocalizations` of the
/// German locale, never a German string typed here: the words are the ARB's,
/// and a retranslation must not break this test.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/photo_picker_view.dart';
import 'package:valbum_ui/resource.dart';
import 'package:valbum_ui/video_view.dart';

import 'package:valbum_ui/add_email.dart';
import 'package:valbum_ui/downloads.dart';
import 'package:valbum_ui/select_mode.dart';
import 'package:valbum_ui/passkeys.dart';
import 'package:valbum_ui/sign_in_options.dart';
import 'package:valbum_ui/album_view.dart';
import 'package:valbum_ui/camera_roll.dart';
import 'package:valbum_ui/camera_roll_view.dart';
import 'package:valbum_ui/identify_view.dart';
import 'package:valbum_ui/image_properties.dart';
import 'package:valbum_ui/inbox_view.dart';
import 'package:valbum_ui/manage_view.dart';
import 'package:valbum_ui/move_view.dart';
import 'package:valbum_ui/notices.dart';

import 'album_menu_actions_test.dart' show pumpAlbum;
import 'camera_roll_test.dart' show Harness;
import 'devices_test.dart'
    show authOfUser, json, signedIn, storeSignedIn, threeDevices;
import 'inbox_view_test.dart' show inboxTree, pumpInbox;
import 'load_failure_test.dart' as load;
import 'move_test.dart' show recordingClient, treeAnswer;
import 'persons_view_test.dart'
    show albumOf, authOf, editorClient, pumpEditor, selectFace;
import 'photo_picker_test.dart' show twoAlbums;
import 'trash_view_test.dart' as trash;
import 'duplicates_view_test.dart' as duplicates;
import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';

/// The German strings, as the app would show them.
final AppLocalizations de = l10nOf(const Locale("de"));

/// Pumps the settings screen in [locale].
Future<void> pumpIn(
  WidgetTester tester,
  Locale locale, {
  ServerSettings? settings,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 3600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  var store = storeSignedIn();
  var transport = MockClient((request) async {
    var query = request.url.queryParameters;
    if (query["type"] == "auth") {
      return json(authOfUser("admin"));
    }
    if (query["type"] == "devices") {
      return json(threeDevices());
    }
    // One member, one administrator and one invitation nobody accepted yet,
    // which both lists answer and the members section shows once (#218).
    if (query["type"] == "invitations") {
      return json('{"invitations": [{"id": "i1", "role": "view", '
          '"clearance": "public", "recipient": "Oma", "invitedBy": "haui", '
          '"expires": "2099-12-24T17:00:00Z"}]}');
    }
    return json('{"users": ['
        '{"name": "haui", "role": "admin", "devices": 1}, '
        '{"name": "bob", "role": "edit", "clearance": "all", '
        '"mayShare": true, "devices": 1}, '
        '{"name": "", "role": "view", "clearance": "public", '
        '"pending": true, "recipient": "Oma", "invitedBy": "haui", '
        '"invitation": "i1", "devices": 0}]}');
  });
  await tester.pumpWidget(
    localizedApp(
      ServerSettingsScreen(
        settings: settings ?? await signedIn(store),
        clientFor: (dataUrl) =>
            VAlbumClient(dataUrl: dataUrl, httpClient: transport),
      ),
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the settings screen is German in a German locale',
      (tester) async {
    await pumpIn(tester, const Locale("de"));

    // The app bar, the address section and its buttons.
    expect(find.text(de.serverScreenTitle), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(serverUrlHelpKey)).data,
      de.serverUrlHelp,
    );
    expect(find.text(de.save), findsOneWidget);
    expect(find.text(de.testConnection), findsOneWidget);

    // The sign-in section.
    expect(find.text(de.signInHeading), findsWidgets);
    expect(find.text(de.signInCodeExplanation), findsOneWidget);
    expect(find.text(de.signOut), findsOneWidget);
    expect(find.text(de.deviceNameLabel), findsOneWidget);
    expect(find.text(de.signInCodeLabel), findsOneWidget);

    // The devices, the people, the cache and the diagnostics.
    expect(find.text(de.devicesHeading), findsOneWidget);
    expect(find.text(de.addDevice), findsOneWidget);
    expect(find.text(de.peopleHeading), findsOneWidget);
    expect(find.text(de.usersLead), findsOneWidget);
    expect(find.text(de.inviteAction), findsOneWidget);
    // The members section (issue #218): short role names, a short line of
    // what is seen and whether links may be shared, the invitation once.
    expect(find.text(de.roleLine(de.roleWordAdmin)), findsOneWidget);
    expect(
      find.text("${de.roleWordEdit} · ${de.permissionSeeingAll} · "
          "${de.permissionSharingMay}"),
      findsOneWidget,
    );
    expect(
      find.text("${de.roleWordView} · ${de.permissionSeeingPublic} · "
          "${de.permissionSharingMayNot}"),
      findsOneWidget,
    );
    expect(find.text(de.invitedForPending("Oma")), findsOneWidget);
    expect(find.text(de.diagnosticsHeading), findsOneWidget);
    // The log itself is on the status page since issue #305; the line leads
    // there.
    expect(find.text(de.statusLinkSubtitle), findsOneWidget);

    // And nothing English is left standing where German belongs.
    var en = l10nOf(const Locale("en"));
    expect(find.text(en.serverScreenTitle), findsNothing);
    expect(find.text(en.devicesHeading), findsNothing);
    expect(find.text(en.diagnosticsHeading), findsNothing);
  });

  testWidgets('the same screen is English in an English locale',
      (tester) async {
    await pumpIn(tester, const Locale("en"));
    var en = l10nOf(const Locale("en"));
    expect(find.text(en.serverScreenTitle), findsOneWidget);
    expect(find.text(en.devicesHeading), findsOneWidget);
    expect(find.text(de.serverScreenTitle), findsNothing);
  });

  test('the German strings are not the English ones', () {
    var en = l10nOf(const Locale("en"));
    expect(de.serverScreenTitle, isNot(en.serverScreenTitle));
    expect(de.devicesHeading, isNot(en.devicesHeading));
  });

  sliceTwo();
  sliceThree();
}

/// Shows the app in German for the length of one test.
///
/// The app has no language switch — the platform locale decides, see
/// `locales.dart` — so a screen pumped through [VAlbumApp] is put into German
/// by telling the test binding which language the device asks for.
void speakGerman(WidgetTester tester) {
  tester.platformDispatcher.localesTestValue = const [Locale("de")];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
}

/// The screens of slice 3, each pumped in a German locale.
///
/// The same rule as [sliceTwo]: one block per screen, always against the
/// generated `AppLocalizations` of German, never against a German string
/// typed here. Slice 3 is the rest of the app — the album page, the listing,
/// the move picker, the image properties, the inbox and the camera-roll
/// status line — so what these hold is that the app, all of it, speaks the
/// language of the device.
void sliceThree() {
  group('slice 3 speaks German', () {
    testWidgets('the album page and its menu', (tester) async {
      speakGerman(tester);
      await withFakeImageHttp(() async {
        await pumpAlbum(tester, treeAnswer);
        await tester.tap(find.byIcon(Icons.more_vert).last);
        await tester.pumpAndSettle();
      });

      expect(find.text(de.albumProperties), findsOneWidget);
      expect(find.text(de.moveAlbumTo), findsOneWidget);
      expect(find.text(de.deleteAlbumAction), findsOneWidget);
      expect(find.text(de.minRatingLabel), findsOneWidget);
      expect(find.byTooltip(de.ratingUnrated), findsOneWidget);
      expect(find.text(de.reload), findsOneWidget);
      // Re-reading the photo details, issue #161.
      expect(find.text(de.reanalyze), findsOneWidget);
      // And the recording times it corrected, issue #183.
      expect(de.reanalyzeDatesCorrected(1),
          "Die Aufnahmezeit von 1 Foto wurde korrigiert.");
      expect(de.reanalyzeDatesCorrected(3),
          "Die Aufnahmezeiten von 3 Fotos wurden korrigiert.");

      var en = l10nOf(const Locale("en"));
      expect(find.text(en.albumProperties), findsNothing);
    });

    testWidgets('the context menu of an edit-mode tile (issue #156)',
        (tester) async {
      speakGerman(tester);
      await withFakeImageHttp(() async {
        await pumpAlbum(tester, treeAnswer);
        await tester.longPress(find.byType(Image).first);
        await tester.pumpAndSettle();
        var box = tester.getRect(find.byKey(const ValueKey("b.jpg")));
        await tester.tapAt(
          Offset(box.left + 8, box.center.dy),
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
      });

      expect(find.text(de.moveSubjectTo(const ImageSubject(1).asked(de))),
          findsOneWidget);
      expect(find.text(de.imageProperties), findsOneWidget);
    });

    testWidgets('the edit mode\'s menu appends a heading (issue #158)',
        (tester) async {
      speakGerman(tester);
      await withFakeImageHttp(() async {
        await pumpAlbum(tester, treeAnswer);
        await tester.longPress(find.byType(Image).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.more_vert).last);
        await tester.pumpAndSettle();
      });

      expect(find.text(de.addHeading), findsOneWidget);
      expect(find.text(l10nOf(const Locale("en")).addHeading), findsNothing);
    });

    testWidgets('the heading dialog and its two levels (issue #158)',
        (tester) async {
      speakGerman(tester);
      await tester.pumpWidget(
        localizedApp(
          const HeadingDialog(
            title: "Titel",
            text: "Mai",
            level: headingSection,
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.headingLabel), findsOneWidget);
      expect(find.text(de.headingLevelSection), findsOneWidget);
      expect(find.text(de.headingLevelSubsection), findsOneWidget);
      expect(de.headingLevelSubsection,
          isNot(l10nOf(const Locale("en")).headingLevelSubsection));
    });

    testWidgets('the words of a reference (issues #221, #307)', (tester) async {
      var en = l10nOf(const Locale("en"));
      expect(de.addToAlbumAsReference, "Zum Album hinzufügen (als Verweis)…");
      expect(de.removeReferencesExplanation,
          isNot(en.removeReferencesExplanation));
      expect(de.referenceMark, isNot(en.referenceMark));
      expect(de.addCountToAlbumAsReference(2), contains("als Verweis"));
    });

    testWidgets('the album properties dialog', (tester) async {
      speakGerman(tester);
      await tester.pumpWidget(
        localizedApp(
          const AlbumPropertiesDialog(
            AlbumProperties(title: "Zoo", subTitle: ""),
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.albumProperties), findsOneWidget);
      expect(find.text(de.titleLabel), findsOneWidget);
      expect(find.text(de.subtitleLabel), findsOneWidget);
      expect(find.text(de.dateNone), findsOneWidget);
      expect(find.text(de.noAlbumPictureHint), findsOneWidget);
      expect(find.text(de.cancel), findsOneWidget);
      expect(find.text(de.apply), findsOneWidget);
    });

    testWidgets('the listing and the dialog making an album', (tester) async {
      speakGerman(tester);
      await pumpListingIn(tester);
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();

      expect(find.text(de.createAlbum), findsOneWidget);
      expect(find.text(de.createFolder), findsOneWidget);
      expect(find.text(de.folderProperties), findsOneWidget);

      await tester.tap(find.text(de.createAlbum));
      await tester.pumpAndSettle();

      expect(find.text(de.newAlbumTitle), findsOneWidget);
      expect(find.text(de.createAlbumUndatedHint), findsOneWidget);
      expect(find.text(de.titleLabel), findsOneWidget);
      expect(find.text(de.create), findsOneWidget);
    });

    testWidgets('the move picker', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          FolderPicker(
            client: recordingClient(treeAnswer, []),
            initialPath: const [],
            confirmLabel: (path) => "move",
            mayCreateAlbum: true,
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.moveToAction), findsOneWidget);
      expect(find.text(de.pickerTopLevel), findsOneWidget);
      // The album to move into may be created at the level shown.
      expect(find.text(de.createNewAlbum), findsOneWidget);
      expect(find.text(de.cancel), findsOneWidget);
    });

    testWidgets('the image properties of the viewer', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          ImagePropertiesDialog(
            ImagePart(
              name: "a.jpg",
              date: DateTime.utc(2026, 3, 1, 12).millisecondsSinceEpoch,
              camera: "Pentax K-3",
              location: GeoLocation(latitude: 48.123456, longitude: 8.654321),
              labels: [LabelName(name: "Urlaub")],
            ),
            mayEdit: true,
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.imageProperties), findsOneWidget);
      // Reading, with the switch to editing (#323).
      expect(find.text(de.imagePropertiesEdit), findsOneWidget);
      expect(de.imagePropertiesEdit, "Bearbeiten");
      expect(find.text(de.imagePropertiesLabels), findsOneWidget);
      expect(de.imagePropertiesLabels, "Labels");
      expect(find.text(de.propertyFile("a.jpg")), findsOneWidget);
      expect(find.text(de.propertyCamera("Pentax K-3")), findsOneWidget);
      expect(
        find.text(de.propertyLocation("48.123456", "8.654321")),
        findsOneWidget,
      );
      expect(find.byTooltip(de.showOnMap), findsOneWidget);
    });

    testWidgets('the place of an image (issue #234)', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          ImagePropertiesDialog(
            ImagePart(
              name: "a.jpg",
              location: GeoLocation(latitude: 48.137, longitude: 11.575),
              places: PlaceInfo(tags: [
                PlaceTag(kind: PlaceKind.country, name: "Deutschland"),
                PlaceTag(kind: PlaceKind.adm1, name: "Bayern"),
                PlaceTag(kind: PlaceKind.place, name: "München"),
              ]),
            ),
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.propertyPlace("München · Bayern, Deutschland")),
          findsOneWidget);
      expect(find.byTooltip(de.showOnMap), findsOneWidget);
      expect(find.text(de.propertyLocation("48.137000", "11.575000")),
          findsNothing);
      expect(de.propertyPlace("x"), isNot(l10nOf().propertyPlace("x")));
    });

    testWidgets('the inbox screen', (tester) async {
      speakGerman(tester);
      await pumpInbox(tester, inboxTree);
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();

      expect(find.text(de.albumProperties), findsOneWidget);
      expect(find.text(de.reload), findsOneWidget);
      expect(find.text(de.serverMenuEntry), findsOneWidget);
      // The day headings are the locale's own, which is why they go through
      // `DateFormat` rather than through a table of names. The newest day
      // stands at the top and is the one that is built without a scroll.
      expect(
        find.text(inboxDayFormat(de).format(DateTime(2026, 4, 5))),
        findsOneWidget,
      );
      expect(
        inboxDayFormat(de).format(DateTime(2026, 3, 1)),
        isNot(inboxDayFormat(l10nOf(const Locale("en")))
            .format(DateTime(2026, 3, 1))),
      );
    });

    testWidgets('the page of a load that failed (issue #176)', (tester) async {
      speakGerman(tester);
      await load.pumpAt(
        tester,
        const ListingOrAlbumRoute(["valbum"]),
        load.serverKnowingOnlyTheRoot(),
      );

      expect(
        find.text(de.loadNotFoundEntry("valbum")),
        findsOneWidget,
      );
      expect(
        find.text("Das Album oder der Ordner „valbum“ wurde nicht gefunden."),
        findsOneWidget,
      );
      // The way out is the way up, its tooltip German (issue #309).
      expect(find.byTooltip(de.up), findsOneWidget);
      expect(find.text(de.loadFailureDetails), findsOneWidget);
      expect(
        find.text(l10nOf(const Locale("en")).loadNotFoundEntry("valbum")),
        findsNothing,
      );
    });

    test('the camera-roll status line', () {
      var status = CameraRollStatus(
        phase: CameraRollPhase.idle,
        lastSuccess: DateTime.utc(2026, 3, 1, 12),
        lastStored: 2,
        lastPresent: 1,
      );
      // The hour is the reader's local one, whatever zone the test runs in.
      var hour =
          DateFormat.Hm(de.localeName).format(status.lastSuccess!.toLocal());
      expect(cameraRollLine(status, de), de.cameraRollSynced(2, 3, hour, 1));
      expect(
        cameraRollLine(const CameraRollStatus(), de),
        de.cameraRollOff,
      );
      expect(
        cameraRollLine(
          const CameraRollStatus(
            phase: CameraRollPhase.failed,
            notice: NoWifiMobile(),
          ),
          de,
        ),
        de.cameraRollFailed(de.noticeNoWifiMobile),
      );
      expect(de.cameraRollOff, isNot(l10nOf(const Locale("en")).cameraRollOff));
    });
  });

  test('the words of the upload target are German (issue #240)', () {
    var en = l10nOf(const Locale("en"));
    var day = DateTime(2026, 10, 14);
    expect(uploadTargetDay(day, de), isNot(uploadTargetDay(day, en)),
        reason: "the end date is written in the app's locale");
    for (var (german, english) in [
      (de.uploadTargetHeading, en.uploadTargetHeading),
      (de.uploadTargetChoose, en.uploadTargetChoose),
      (de.uploadTargetBackToInbox, en.uploadTargetBackToInbox),
      (de.uploadTargetLineUntil("M", "D"), en.uploadTargetLineUntil("M", "D")),
      (
        noticeText(UploadTargetExpired("M", day), de),
        noticeText(UploadTargetExpired("M", day), en)
      ),
      (
        noticeText(const UploadTargetGone("M"), de),
        noticeText(const UploadTargetGone("M"), en)
      ),
    ]) {
      expect(german, isNot(english));
    }
    expect(de.uploadTargetLineUntil("Mallorca", "Mi., 14. Okt."),
        allOf(contains("Mallorca"), contains("Mi., 14. Okt.")));
  });

  test('the German words of slice 3 are not the English ones', () {
    var en = l10nOf(const Locale("en"));
    expect(de.albumProperties, isNot(en.albumProperties));
    expect(de.createAlbum, isNot(en.createAlbum));
    expect(de.moveToAction, isNot(en.moveToAction));
    expect(de.imageProperties, isNot(en.imageProperties));
    expect(de.inboxEmptyNotice, isNot(en.inboxEmptyNotice));
  });
}

/// Pumps the root listing of the move fixtures.
Future<void> pumpListingIn(WidgetTester tester) async {
  await withFakeImageHttp(() async {
    await tester.pumpWidget(
      VAlbumApp(client: recordingClient(treeAnswer, [])),
    );
    await tester.pumpAndSettle();
  });
}

/// The screens of slice 2, each pumped in a German locale.
///
/// One assertion block per screen, and always against the generated
/// `AppLocalizations` of German — never against a German string typed here,
/// so that a retranslation cannot break these tests. What they hold is the
/// same thing the settings screen holds above: a screen that was converted
/// speaks the language of the device, all of it.
void sliceTwo() {
  group('the face editor speaks German', () {
    testWidgets('its groups, its banners and its menu entry', (tester) async {
      speakGerman(tester);
      var requests = <http.Request>[];
      await pumpEditor(
        tester,
        editorClient(
          requests,
          auth: authOf(),
          album: albumOf(pending: true),
        ),
      );

      expect(find.text(de.personsTitle), findsOneWidget);
      // An unknown group is headed by "Person benennen…" (issue #340).
      expect(find.text(de.personsNameEntry), findsOneWidget);
      expect(find.text(de.personsNotAFaceGroup), findsOneWidget);
      expect(find.text("Ignoriert"), findsOneWidget);
      expect(find.text(de.personsNewGroup), findsOneWidget);
      expect(find.text(de.personsPendingNotice), findsOneWidget);
      // The way back out of a decision, issue #138.
      expect(find.text(de.personsForgetTarget), findsOneWidget);

      var en = l10nOf(const Locale("en"));
      expect(find.text(en.personsNotAFaceGroup), findsNothing);
      expect(find.text(en.personsForgetTarget), findsNothing);
    });

    testWidgets('the actions offered on a selection (issue #139)',
        (tester) async {
      speakGerman(tester);
      var requests = <http.Request>[];
      await pumpEditor(
        tester,
        editorClient(requests, auth: authOf(), album: albumOf()),
      );

      await selectFace(tester, "a.jpg#0");
      await withFakeImageHttp(() async {
        await tester.tap(find.byKey(const Key("persons-selection-menu")));
        await tester.pumpAndSettle();
      });

      expect(
        find.descendant(
          of: find.byKey(const Key("persons-name")),
          matching: find.text(de.personsNameEntry),
        ),
        findsOneWidget,
      );
      expect(find.text(de.personsDeferEntry), findsOneWidget);
      // "Ignorieren" (issues #144, #340), asked for by its key.
      expect(
        find.descendant(
          of: find.byKey(const Key("persons-not-a-face")),
          matching: find.text(de.personsNotAFaceEntry),
        ),
        findsOneWidget,
      );

      var en = l10nOf(const Locale("en"));
      expect(find.text(en.personsNameEntry), findsNothing);
      expect(find.text(en.personsDeferEntry), findsNothing);
      expect(find.text(en.personsNotAFaceEntry), findsNothing);
    });

    testWidgets('the entries linking a person to a member', (tester) async {
      speakGerman(tester);
      var requests = <http.Request>[];
      await pumpEditor(
        tester,
        editorClient(requests, auth: authOf(), album: albumOf()),
      );

      await tester.tap(find.byKey(const Key("persons-menu-p-anna")));
      await tester.pumpAndSettle();

      expect(find.text(de.personsLinkMeEntry), findsOneWidget);
      expect(find.text(de.personsRenameEntry), findsOneWidget);
      var en = l10nOf(const Locale("en"));
      expect(find.text(en.personsLinkMeEntry), findsNothing);
    });

    testWidgets('the inbox of the start page and of the camera roll',
        (tester) async {
      await tester.pumpWidget(localizedApp(
        Scaffold(
          appBar: AppBar(actions: [InboxButton(count: 12, onPressed: () {})]),
        ),
        locale: const Locale("de"),
      ));
      await tester.pumpAndSettle();

      var en = l10nOf(const Locale("en"));
      expect(find.byTooltip(de.inboxTooltip(12)), findsOneWidget);
      expect(de.inboxTooltip(12), isNot(en.inboxTooltip(12)));
      expect(de.inboxMenuEntry(12), isNot(en.inboxMenuEntry(12)));
      expect(de.cameraRollInboxTarget("Inbox"), contains("Inbox"),
          reason: "The folder name on disk stays what it is.");
      expect(noticeText(const NoInboxForCaller(), de),
          isNot(noticeText(const NoInboxForCaller(), en)));
    });

    testWidgets('the person a member is, in the users list', (tester) async {
      await tester.pumpWidget(localizedApp(
        Scaffold(
          body: PeopleSection(
            isAdmin: true,
            onInvite: () {},
            client: VAlbumClient(
              dataUrl: "http://server/valbum/data",
              httpClient: MockClient((request) async =>
                  request.url.queryParameters["type"] == "invitations"
                      ? json('{"invitations": []}')
                      : json(
                          '{"users": [{"name": "haui", "role": "admin", '
                          '"devices": 1, "person": "p-anna", '
                          '"personName": "Anna"}]}',
                        )),
            ),
          ),
        ),
        locale: const Locale("de"),
      ));
      await tester.pumpAndSettle();

      expect(find.text(de.appearsInPhotosAs("Anna")), findsOneWidget);
      var en = l10nOf(const Locale("en"));
      expect(find.text(en.appearsInPhotosAs("Anna")), findsNothing);
    });
  });

  group('the download speaks German (issue #209)', () {
    testWidgets('the bar of the select mode', (tester) async {
      await tester.pumpWidget(localizedApp(
        Builder(
          builder: (context) => Scaffold(
            appBar: selectModeAppBar(
              l10n: AppLocalizations.of(context)!,
              count: 3,
              onLeave: () {},
              onDownload: () {},
            ),
          ),
        ),
        locale: const Locale("de"),
      ));

      expect(find.text(de.selectedCount(3)), findsOneWidget);
      expect(find.text(de.downloadSelection(3)), findsOneWidget);
      expect(find.byTooltip(de.selectModeLeave), findsOneWidget);
    });

    testWidgets('the line of a download in progress', (tester) async {
      var progress = DownloadProgress()
        ..startFile(2, 3)
        ..announce(4096)
        ..add(2048);
      await tester.pumpWidget(localizedApp(
        Scaffold(body: DownloadProgressLine(progress)),
        locale: const Locale("de"),
      ));

      expect(
          find.text(de.downloadProgressOf(
              2, formatBytes(4096), 3, formatBytes(2048))),
          findsOneWidget);
      expect(de.selectPhotos, isNot(l10nOf(const Locale("en")).selectPhotos));
    });
  });

  group('the trash page speaks German (issue #152)', () {
    testWidgets('its title, its tools and the purge question', (tester) async {
      speakGerman(tester);
      await withFakeImageHttp(() async {
        await tester.pumpWidget(VAlbumApp(
          client: trash.server(requests: []),
          initialRoute: const TrashRoute(["Zoo"]),
          settings: ServerSettings(
            store: InMemorySettingsStore(),
            platformDefault: () => trash.dataUrl,
            token: "dev-9",
            userName: "carol",
            loaded: true,
          ),
        ));
        await tester.pumpAndSettle();
      });

      expect(find.text(de.trashPageTitle), findsOneWidget);
      expect(find.text(de.trashPurgeAction), findsOneWidget);
      expect(find.byTooltip(de.trashRestore), findsNWidgets(2));

      await withFakeImageHttp(() async {
        await tester.tap(find.byKey(const Key("trash-purge")));
        await tester.pumpAndSettle();
      });
      expect(find.text(de.trashPurgeTitle), findsOneWidget);
      expect(find.text(de.trashPurgeMessage), findsOneWidget);
      expect(find.text(de.trashPurgeConfirm), findsOneWidget);

      var en = l10nOf(const Locale("en"));
      expect(find.text(en.trashPageTitle), findsNothing);
      expect(find.text(en.trashPurgeMessage), findsNothing);
    });
  });

  group('the photos in several albums speak German (issue #220)', () {
    testWidgets('the title, a group and the empty page', (tester) async {
      speakGerman(tester);
      await withFakeImageHttp(() async {
        await duplicates.pump(tester, duplicates.server(requests: []));
      });

      expect(find.text(de.duplicatesPageTitle(2)), findsOneWidget);
      expect(find.textContaining(de.duplicatesCopies(3)), findsOneWidget);
      expect(find.text(de.duplicatesSpaceRoot), findsOneWidget);
      var en = l10nOf(const Locale("en"));
      expect(find.text(en.duplicatesPageTitle(2)), findsNothing);
      expect(de.duplicatesEmpty, isNot(en.duplicatesEmpty));
      expect(de.duplicatesIndexing(10, 3), contains("3"));
    });

    testWidgets('the delete of a copy (issue #228)', (tester) async {
      speakGerman(tester);
      await withFakeImageHttp(() async {
        await duplicates.pump(tester, duplicates.server(requests: []));
      });

      expect(find.byTooltip(de.duplicatesDeleteTooltip), findsWidgets);
      await tester.tap(find.byKey(
          const ValueKey("duplicates-delete-2023-07-01 Trip/IMG_1.jpg")));
      await tester.pumpAndSettle();

      expect(find.text(de.duplicatesDeleteTitle), findsOneWidget);
      expect(find.text(de.duplicatesDeleteQuestion("Trip", "IMG_1.jpg")),
          findsOneWidget);
      expect(de.duplicatesDeleteQuestion("Trip", "IMG_1.jpg"),
          contains("Papierkorb"));
      expect(find.text(de.duplicatesDeleteConfirm), findsOneWidget);
      var en = l10nOf(const Locale("en"));
      expect(find.text(en.duplicatesDeleteTitle), findsNothing);
      expect(de.duplicatesDeleted("Trip", "IMG_1.jpg"), contains("„Trip“"));
      expect(de.duplicatesBack, isNot(en.duplicatesBack));
    });
  });

  group('slice 2 speaks German', () {
    testWidgets('the upload dialog', (tester) async {
      var progress = ValueNotifier<UploadProgress>(
        const UploadProgress(
          phase: UploadPhase.preparing,
          imagesDone: 0,
          imagesTotal: 3,
        ),
      );
      addTearDown(progress.dispose);
      await tester.pumpWidget(
        localizedApp(
          UploadProgressDialog(progress: progress, onCancel: () {}),
          locale: const Locale("de"),
        ),
      );
      await tester.pump();

      expect(find.text(de.uploadProgressTitle), findsOneWidget);
      expect(find.text(de.cancel), findsOneWidget);
    });

    testWidgets('the pages of a link that is gone or confined', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          ShareGoneScreen(message: "Der Link ist weg.", onContinue: () {}),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(de.shareContinueToStart), findsOneWidget);
      // The way to the About dialog a stranger is offered there (#187), and
      // the dialog itself.
      expect(find.text(de.aboutMenuEntry), findsOneWidget);
      await tester.tap(find.byKey(const Key("about")));
      await tester.pumpAndSettle();
      expect(find.text(de.aboutDescription), findsOneWidget);
      expect(find.text(de.aboutSourceCode), findsOneWidget);

      await tester.pumpWidget(
        localizedApp(
          ShareConfinedScreen(message: "Nicht hier.", onHome: () {}),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(de.shareBackToAlbum), findsOneWidget);
    });

    testWidgets('the card of a personal link (#202)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // The cover is a network image: fetched through the fake, so that the
      // shared client of `NetworkImage` is the fake for the tests after it.
      await withFakeImageHttp(() async {
        await tester.pumpWidget(
          localizedApp(
            IdentifyScreen(
              client: clientReturning("{}"),
              session: const SessionUrl(
                kind: SessionKind.share,
                token: "t",
                dataUrl: "http://server/valbum/data",
                basePath: "/valbum/s/t/",
              ),
              identify: IdentifyRequired(
                addresses: [
                  MaskedAddress(kind: AddressKind.email, masked: "p•••@gmx.de"),
                ],
                methods: [
                  ProofMethod(name: "mail-code"),
                  ProofMethod(name: "oidc:google", label: "Google"),
                  ProofMethod(name: "totp"),
                ],
                contact: ContactInfo(id: "c1", displayName: "Petra"),
                sharedBy: "Alice",
                label: "Sommerfest",
              ),
              onCredential: (_) {},
              onSignInStarted: (_, __, ___) {},
            ),
            locale: const Locale("de"),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(de.identifyWhoTitle), findsOneWidget);
        expect(find.text(de.identifySharedBy("Alice")), findsOneWidget);
        expect(find.text(de.identifySendCodeTo("p•••@gmx.de")), findsOneWidget);
        expect(find.text(de.identifyContinueWith("Google")), findsOneWidget);
        expect(find.text(de.identifyRemember), findsOneWidget);
        expect(find.text(de.identifyTotp), findsOneWidget);
      });
    });

    testWidgets('the passkeys of the sign-in options (#204)', (tester) async {
      passkeyAuthenticator = _NoPasskeys();
      addTearDown(() => passkeyAuthenticator = null);
      await tester.pumpWidget(localizedApp(
        Scaffold(
          body: SignInOptionsDialog(
            client: clientReturning("{}"),
            signIns: ContactSignIns(passkeysOffered: true, passkeys: [
              ContactPasskey(id: "p1", created: "2026-10-01T10:00:00Z"),
            ]),
          ),
        ),
        locale: const Locale("de"),
      ));
      await tester.pumpAndSettle();
      expect(find.text(de.passkeysHeading), findsOneWidget);
      expect(find.text("Mich auf meinen anderen Geräten erkennen"),
          findsOneWidget);
      expect(find.textContaining("Passkey vom"), findsOneWidget);
      expect(find.text(de.authenticatorSetUp), findsOneWidget);
    });

    testWidgets('the setup of an authenticator app (#208)', (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var code = TextEditingController();
      addTearDown(code.dispose);
      await tester.pumpWidget(localizedApp(
        Scaffold(
          body: SingleChildScrollView(
            child: TotpSetupView(
              setup: TotpSetup(secret: "ABCDEFGH", uri: "otpauth://totp/x"),
              code: code,
              busy: false,
              onConfirm: () {},
            ),
          ),
        ),
        locale: const Locale("de"),
      ));
      await tester.pumpAndSettle();
      expect(find.text("Zur Authenticator-App hinzufügen"), findsOneWidget);
      expect(find.text(de.totpOnThisPhone), findsOneWidget);
      expect(find.text(de.totpShowKey), findsOneWidget);
      expect(find.text(de.totpEnterCode), findsOneWidget);
    });

    testWidgets('the offer "Add your e-mail" (#211)', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  AddEmailBanner(
                    onAdd: () => addEmail(
                      context: context,
                      client: clientReturning("{}"),
                    ),
                    onDismiss: () {},
                  ),
                ],
              ),
            ),
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(de.addEmailOffer), findsOneWidget);
      expect(find.text(de.addEmailNotNow), findsOneWidget);
      expect(find.text(de.addEmailOpen), findsOneWidget);

      await tester.tap(find.byKey(const Key("add-email-open")));
      await tester.pumpAndSettle();
      expect(find.text(de.addEmailTitle), findsOneWidget);
      expect(find.text(de.addEmailExplanation), findsOneWidget);
      expect(find.text(de.identifyAddressLabel), findsOneWidget);
      expect(find.text(de.identifySendCode), findsOneWidget);
    });

    testWidgets('the share-link dialog', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var client = clientReturning('{"links": []}');
      await tester.pumpWidget(
        localizedApp(
          ShareLinkDialog(client: client, path: const ["Trip"]),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.shareDialogTitle("'Trip'")), findsOneWidget);
      expect(find.text(de.linksHeading), findsOneWidget);
      expect(find.text(de.noLinksYet), findsOneWidget);
      expect(find.text(de.newLinkTile), findsOneWidget);
      expect(find.text(de.close), findsOneWidget);

      await tester.tap(find.byKey(const Key("new-link")));
      await tester.pumpAndSettle();
      expect(find.text(de.newLinkHeading), findsOneWidget);
      expect(find.text(de.expiresHeading), findsOneWidget);
      // `findsWidgets`: German spells the heading "Shows" and the right
      // "View" with the same word, and the dialog carries both.
      expect(find.text(de.showsHeading), findsWidgets);
      expect(find.text(de.lowestRatingHeading), findsOneWidget);
      expect(find.text(de.privacyMembersNote), findsOneWidget);
      // The compact form of issue #205, its defaults in German.
      expect(find.text(de.expiryNever), findsOneWidget);
      expect(find.text(de.privacyPublicOnly), findsOneWidget);
      expect(find.text(de.linkRatingAllButTrash), findsOneWidget);
      expect(find.text(de.linkRightsHelp), findsOneWidget);
      // Who may open it (issues #201/#202), the anonymous link the default.
      expect(find.text(de.linkTypeHeading), findsOneWidget);
      expect(find.text(de.linkTypeAnonymous), findsWidgets);
      // One bar, set from the state (issue #206): Cancel and Create.
      expect(find.text(de.cancel), findsOneWidget);
      expect(find.text(de.createLink), findsOneWidget);
      expect(find.text(de.close), findsNothing);
    });

    testWidgets('the welcome screen of an invitation', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          InvitationWelcomeScreen(
            client: clientReturning("{}"),
            info: InvitationInfo(role: roleView, invitedBy: "alice"),
            token: "inv-1",
            appBase: "http://server/valbum/",
            onJoined: (_) async {},
            onGone: (_) {},
            openUrl: (_) {},
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.yourName), findsOneWidget);
      expect(find.text(de.yourNameHelp), findsOneWidget);
      expect(find.text(de.deviceNameLabel), findsOneWidget);
      expect(find.text(de.deviceNameHelp), findsOneWidget);
      expect(find.text(de.joinAction), findsOneWidget);
    });

    testWidgets('the dialog issuing an invitation', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        localizedApp(
          InviteDialog(client: clientReturning("{}")),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.inviteDialogTitle), findsOneWidget);
      expect(find.text(de.inviteRecipientLabel), findsOneWidget);
      expect(find.text(de.inviteNoteLabel), findsOneWidget);
      expect(find.text(de.expiresHeading), findsOneWidget);
      expect(find.text(de.createInvitation), findsOneWidget);
      // One bar, set from the state (issue #206): Cancel beside Create.
      expect(find.text(de.cancel), findsOneWidget);
      expect(find.text(de.close), findsNothing);
    });

    testWidgets('the camera-roll section', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var harness = Harness();
      addTearDown(harness.dispose);
      await tester.pumpWidget(
        localizedApp(
          CameraRollScope(
            sync: harness.sync,
            child: const Scaffold(
              body: SingleChildScrollView(child: CameraRollSection()),
            ),
          ),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.cameraRollHeading), findsOneWidget);
      expect(find.text(de.cameraRollExplanation), findsOneWidget);
      expect(find.text(de.cameraRollUploadNew), findsOneWidget);
      expect(find.text(de.onlyOverWifi), findsOneWidget);
      expect(find.text(de.onlyOverWifiExplanation), findsOneWidget);
      expect(find.text(de.syncNow), findsOneWidget);
    });

    testWidgets('the alternatives view of a group', (tester) async {
      var group = ImageGroup(
        representative: 0,
        images: [
          ImagePart(name: "a.jpg", width: 2000, height: 1000),
          ImagePart(name: "b.jpg", width: 2000, height: 1000),
        ],
      );
      AlbumInitializer().init(AlbumInfo(title: "Album", parts: [group]));
      await withFakeImageHttp(() async {
        await tester.pumpWidget(
          localizedApp(
            GroupView(
              client: clientReturning("{}"),
              baseUrl: "http://server/valbum/data/album",
              group: group,
              onUp: () {},
              onShowDetail: (_) {},
            ),
            locale: const Locale("de"),
          ),
        );
        await tester.pumpAndSettle();
      });

      expect(find.byTooltip(de.backToAlbum), findsOneWidget);
      expect(find.byTooltip(de.groupPicture), findsOneWidget);
    });

    testWidgets('the video that cannot be played', (tester) async {
      await withFakeImageHttp(() async {
        await tester.pumpWidget(
          localizedApp(
            VideoView(
              videoUrl: "http://server/valbum/data/album/clip.mp4",
              posterUrl: "http://server/valbum/data/album/clip.mp4?type=tn",
              createController: (
                url, {
                Map<String, String> headers = const {},
              }) =>
                  throw StateError("Source error"),
            ),
            locale: const Locale("de"),
          ),
        );
        await tester.pumpAndSettle();
      });

      expect(find.text(de.videoCannotPlay), findsOneWidget);
      expect(find.text(de.videoNetworkHint), findsOneWidget);
      expect(find.text(de.videoDiagnosticsHint), findsOneWidget);
    });

    testWidgets('the video still being made, and the one never ready (#184)',
        (tester) async {
      Future<RenditionState> pending(String url) async => const RenditionState(
            RenditionStatus.pending,
            retryAfter: Duration(seconds: 10),
            answer: SourceAnswer(status: 202),
          );
      await withFakeImageHttp(() async {
        await tester.pumpWidget(
          localizedApp(
            VideoView(
              videoUrl: "http://server/valbum/data/album/clip.mp4",
              renditionUrl:
                  "http://server/valbum/data/album/clip.mp4?type=video",
              probeRendition: pending,
              posterUrl: "http://server/valbum/data/album/clip.mp4?type=tn",
              wait: (delay) => Completer<void>().future,
            ),
            locale: const Locale("de"),
          ),
        );
        await tester.pump();
        await tester.pump();
      });

      expect(find.text(de.videoPreparing), findsOneWidget);
      expect(find.text(de.videoPreparingRetry(10, 2, 6)), findsOneWidget);
      expect(
        de.videoPreparingRetry(10, 2, 6),
        "Erneute Anfrage in 10 Sekunden (2 von 6).",
      );
      expect(find.text(de.videoPlayOriginal), findsOneWidget);

      // And the sentences a failure is told in.
      expect(de.videoPendingGaveUp, contains("in einer Minute"));
      expect(de.videoDidNotStart(10), contains("10 Sekunden"));
      expect(
        de.videoFormatRefused("video/mp4"),
        "Dieser Browser oder dieses Gerät kann dieses Format nicht "
        "wiedergeben (video/mp4).",
      );
      expect(de.videoConversionFailed("x"), startsWith("Der Server konnte"));
      expect(de.diagnosticsEmpty, "Keine Probleme aufgezeichnet.");
    });

    testWidgets('the video format the device refuses (#184)', (tester) async {
      Future<RenditionState> ready(String url) async => const RenditionState(
            RenditionStatus.ready,
            answer: SourceAnswer(status: 206, contentType: "video/mp4"),
          );
      await withFakeImageHttp(() async {
        await tester.pumpWidget(
          localizedApp(
            VideoView(
              videoUrl: "http://server/valbum/data/album/clip.mp4",
              renditionUrl:
                  "http://server/valbum/data/album/clip.mp4?type=video",
              probeRendition: ready,
              posterUrl: "http://server/valbum/data/album/clip.mp4?type=tn",
              createController: (
                url, {
                Map<String, String> headers = const {},
              }) =>
                  throw StateError("MEDIA_ERR_SRC_NOT_SUPPORTED"),
            ),
            locale: const Locale("de"),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump();
        }
      });

      expect(find.text(de.videoFormatRefused("video/mp4")), findsOneWidget);
      expect(find.text(de.videoDiagnosticsHint), findsOneWidget);
      expect(find.text(testL10n.videoFormatRefused("video/mp4")), findsNothing);
    });

    testWidgets('the in-app photo picker', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          PhotoPickerScreen(library: twoAlbums()),
          locale: const Locale("de"),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(de.photoLibraryTitle), findsOneWidget);
      expect(find.text(de.photoCount(3)), findsOneWidget);
      expect(find.text(de.photoPickerSelected(0)), findsOneWidget);
      expect(find.text(de.photoPickerUpload(0)), findsOneWidget);

      // And the month a photo was taken in is the locale's own month name,
      // which is why `monthLabel` asks `intl` instead of holding a table.
      await tester.tap(find.byKey(photoAlbumKey("Camera")));
      await tester.pumpAndSettle();
      expect(
        find.text("${monthLabel("2024-03", "de")} (2)"),
        findsOneWidget,
      );
      expect(monthLabel("2024-03", "de"), isNot(monthLabel("2024-03", "en")));
    });
  });

  test('the viewer names its faces in German too (issues #147 and #150)', () {
    var en = l10nOf(const Locale("en"));
    expect(de.viewerEditPersons, "Personen bearbeiten");
    expect(de.viewerMarkFace, isNot(en.viewerMarkFace));
    expect(de.personsNotAFaceEntry, "Ignorieren");
    expect(de.personsNotAFaceGroup, "Ignoriert");
    expect(de.viewerEditPersonsDone, isNot(en.viewerEditPersonsDone));
    // Moving and resizing a face box, issue #157.
    expect(de.viewerAdjustFaceHint, isNot(en.viewerAdjustFaceHint));
    expect(de.personsChooserInAlbum, "In diesem Album");
    expect(de.personsChooserAll, isNot(en.personsChooserAll));
  });

  test('the download of an original speaks German too (issue #164)', () {
    var en = l10nOf(const Locale("en"));
    expect(de.viewerDownload, "Original herunterladen");
    expect(de.downloadSelection(2), isNot(en.downloadSelection(2)));
    expect(de.downloadSelection(1), isNot(de.downloadSelection(2)));
    expect(de.downloadSaved("a.jpg"), contains("a.jpg"));
    expect(de.downloadSaved("a.jpg"), isNot(en.downloadSaved("a.jpg")));
    expect(de.downloadSavedCount(3), isNot(en.downloadSavedCount(3)));
    expect(de.downloadFailed("x"), isNot(en.downloadFailed("x")));
  });

  test('the German words of slice 2 are not the English ones', () {
    var en = l10nOf(const Locale("en"));
    expect(de.cameraRollHeading, isNot(en.cameraRollHeading));
    expect(de.videoCannotPlay, isNot(en.videoCannotPlay));
    expect(de.inviteDialogTitle, isNot(en.inviteDialogTitle));
    expect(de.photoLibraryTitle, isNot(en.photoLibraryTitle));
  });
}

/// A browser with passkeys that never makes one: the German test reads the
/// words only.
class _NoPasskeys extends PasskeyAuthenticator {
  @override
  Future<String> create(String options) async => throw const PasskeyCancelled();

  @override
  Future<String> get(String options) async => throw const PasskeyCancelled();
}
