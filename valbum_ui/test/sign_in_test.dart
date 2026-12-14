/// Tests of the sign-in that replaced the pairing of a device (issue #45): the
/// user name on the wire, who the settings say this device is signed in as, the
/// server's own refusals, the sign-in required page and the sign-out.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/sign_in_page.dart' show signInPageKey;

import 'util/device_name.dart';
import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';
import 'util/sign_in_host.dart';

/// The body a refusing server answers with, see `ErrorInfo` in `model.proto`.
String refusal(String message) => '["ErrorInfo",{"message":"$message"}]';

/// The "Sign in" button; the section carries the same title, so the button is
/// addressed by its widget.
final Finder signInButton = find.widgetWithText(FilledButton, "Sign in");

/// Pumps the sign-in page of a device that is not signed in, and the settings
/// once it is (issue #348), talking to the given transport.
Future<void> pumpSettings(
  WidgetTester tester,
  ServerSettings settings,
  http.Client transport,
) async {
  // The screen scrolls; a tall surface builds the sign-in section as well.
  await tester.binding.setSurfaceSize(const Size(800, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: SignInHost(
        settings: settings,
        clientFor: (dataUrl) =>
            VAlbumClient(dataUrl: dataUrl, httpClient: transport),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the widget into view and taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('signing in', () {
    testWidgets('sends the user name and shows who this device is',
        (tester) async {
      var store = InMemorySettingsStore("http://server/valbum/");
      var settings = ServerSettings(store: store);
      await settings.load();

      var requests = <http.Request>[];
      await pumpSettings(
        tester,
        settings,
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"token":"tok-1","deviceName":"Kamera","userName":"haui",'
            '"role":"admin","space":""}',
            200,
          );
        }),
      );

      await tester.enterText(find.byKey(deviceCodeFieldKey), "ABCD-EFGH");
      nameThisDevice("Kamera");
      await tester.pumpAndSettle();
      await tapVisible(tester, signInButton);

      // The management sections of issue #55 ask their own questions once the
      // sign-in named a role; the pairing request is picked out by name.
      var pair = requests
          .where((request) => request.url.query == "action=pair")
          .single;
      expect(pair.url.query, "action=pair");
      expect(
        pair.body,
        '{"secret":"","deviceName":"Kamera","userName":"","invitation":"",'
        '"deviceCode":"ABCD-EFGH","totpCode":""}',
      );
      expect(store.token, "tok-1");
      expect(store.deviceName, "Kamera");
      expect(store.userName, "haui");

      expect(find.text("Signed in as haui"), findsOneWidget);
      expect(find.text("Role: Administrator"), findsOneWidget);
      expect(find.text("Device: Kamera"), findsOneWidget);
      // A server with one library names no space, and the block says
      // nothing about one (issue #85).
      expect(find.textContaining("Space:"), findsNothing);
    });

    testWidgets('a sign-in without a code is refused here', (tester) async {
      // Issue #89: there is one way in and it is a code; an empty field is
      // said here rather than sent to be refused.
      var store = InMemorySettingsStore("http://server/valbum/");
      var settings = ServerSettings(store: store);
      await settings.load();

      var requests = <http.Request>[];
      await pumpSettings(
        tester,
        settings,
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"token":"tok-2","deviceName":"Phone","userName":"",'
            '"role":"admin","space":""}',
            200,
          );
        }),
      );

      await tester.pumpAndSettle();
      await tapVisible(tester, signInButton);

      expect(
        tester.widget<Text>(find.byKey(signInErrorKey)).data,
        codeRequiredRefusal(testL10n),
      );
      // The form asks its server which ways it offers by itself (#347).
      expect(
          requests.where(
              (request) => request.url.queryParameters["type"] != "auth"),
          isEmpty,
          reason: "nothing is sent without a code");
      expect(store.token, isNull);
      expect(find.byKey(signInPageKey), findsOneWidget);
    });

    testWidgets('a refused code shows the server message and stores nothing',
        (tester) async {
      // The server's own words, see AuthService of the image server.
      const refused = "This device code signs in a different user.";
      var store = InMemorySettingsStore("http://server/valbum/");
      var settings = ServerSettings(store: store);
      await settings.load();

      await pumpSettings(
        tester,
        settings,
        MockClient((_) async => http.Response(refusal(refused), 403)),
      );

      await tester.enterText(find.byKey(deviceCodeFieldKey), "ABCD-EFGH");
      await tester.pumpAndSettle();
      await tapVisible(tester, signInButton);

      expect(find.text(refused), findsOneWidget);
      expect(store.token, isNull);
      expect(settings.signedIn, isFalse);
      expect(find.byKey(signInPageKey), findsOneWidget);
    });

    testWidgets('signing out clears the token and asks again', (tester) async {
      var store = InMemorySettingsStore(
        "http://server/valbum/",
        "tok",
        "Phone",
        "alice",
      );
      var settings = ServerSettings(store: store);
      await settings.load();

      await pumpSettings(
        tester,
        settings,
        MockClient(
          (_) async => http.Response(
            '{"mode":"writes","deviceName":"Phone","writeAllowed":true,'
            '"userName":"alice","role":"member","space":"alice"}',
            200,
          ),
        ),
      );

      expect(find.text("Signed in as alice"), findsOneWidget);
      // Signing out is the main menu's (issue #348).
      expect(find.text("Sign out"), findsNothing);

      await settings.signOut();
      await tester.pumpAndSettle();

      expect(store.token, isNull);
      expect(store.userName, isNull);
      expect(settings.signedIn, isFalse);
      expect(find.byKey(signInPageKey), findsOneWidget);
      expect(find.byKey(deviceCodeFieldKey), findsOneWidget);
      // The name is asked for only where the server asks for it (issue #89).
      expect(find.byKey(userNameFieldKey), findsNothing);
    });
  });

  group('the stored sign-in', () {
    testWidgets('shows the user, the role and the space the server reports',
        (tester) async {
      var settings = ServerSettings(
        store: InMemorySettingsStore(
          "http://server/valbum/",
          "tok",
          "Pad",
          "alice",
        ),
      );
      await settings.load();

      var requests = <http.Request>[];
      await pumpSettings(
        tester,
        settings,
        MockClient((request) async {
          requests.add(request);
          return http.Response(
            '{"mode":"writes","deviceName":"Pad","writeAllowed":true,'
            '"userName":"alice","role":"member","space":"alice"}',
            200,
          );
        }),
      );

      // Nothing was entered and no button was pressed: opening the settings is
      // enough to see who this device is.
      // The first question is who this device is; the management sections of
      // issue #55 ask theirs after it.
      expect(requests.first.url.query, "type=auth");
      expect(requests.first.headers["Authorization"], "Bearer tok");
      expect(find.text("Signed in as alice"), findsOneWidget);
      expect(find.text("Role: Editor"), findsOneWidget);
      expect(find.text("Device: Pad"), findsOneWidget);
      expect(find.text("Library: alice"), findsOneWidget);
    });

    testWidgets('a token stored before issue #45 gets its user from the server',
        (tester) async {
      // The store of a device paired when there were no users: a token and a
      // device name, no user name at all.
      var store =
          InMemorySettingsStore("http://server/valbum/", "old", "Phone");
      var settings = ServerSettings(store: store);
      await settings.load();

      expect(settings.token, "old");
      expect(settings.userName, isNull);
      expect(settings.signedIn, isTrue);

      await pumpSettings(
        tester,
        settings,
        MockClient(
          (_) async => http.Response(
            '{"mode":"writes","deviceName":"Phone","writeAllowed":true,'
            '"userName":"haui","role":"admin","space":""}',
            200,
          ),
        ),
      );

      expect(find.text("Signed in as haui"), findsOneWidget);
      expect(find.text("Role: Administrator"), findsOneWidget);
      expect(find.text("Device: Phone"), findsOneWidget);
      // A server with one library names no space, and the block says
      // nothing about one (issue #85).
      expect(find.textContaining("Space:"), findsNothing);
    });
  });

  group('the sign-in required page', () {
    testWidgets('shows the message of a migrated library verbatim',
        (tester) async {
      // The words a migrated library refuses an anonymous caller with.
      const refused = "This library belongs to its users. Sign in on this "
          "device to see your photos, or open a share link you were given.";
      var client = clientReturning(refusal(refused), status: 401);

      await withFakeImageHttp(() async {
        await tester.pumpWidget(VAlbumApp(client: client));
        await tester.pumpAndSettle();
      });

      expect(find.text("Sign-in required"), findsOneWidget);
      expect(find.text(refused), findsOneWidget);
      expect(find.textContaining("Loading failed"), findsNothing);
      // In the app, the way to another server (issue #348).
      expect(find.text(testL10n.anotherServer), findsOneWidget);
    });
  });
}
