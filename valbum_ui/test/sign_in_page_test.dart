/// The settings are a signed-in device's; somebody who is not signed in gets
/// "Sign in" in the menu and a sign-in page (issue #348).
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/device_code_payload.dart';
import 'package:valbum_ui/first_screen.dart';
import 'package:valbum_ui/load_failure.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/sign_in_form.dart';
import 'package:valbum_ui/sign_in_page.dart';

import 'move_test.dart' show dataUrl, json, openAlbumMenu, treeAnswer;
import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';

/// The app over the tree of `move_test.dart` on a server whose `?type=auth`
/// says [mode], signed in as carol where [token] is given.
class Harness {
  final requests = <http.Request>[];
  late final InMemorySettingsStore store;
  late final ServerSettings settings;
  final String mode;

  Harness({String? token, this.mode = "writes"}) {
    store = token == null
        ? InMemorySettingsStore()
        : InMemorySettingsStore(null, token, "Phone", "carol");
    settings = ServerSettings(store: store, platformDefault: () => dataUrl);
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(VAlbumApp(
      client: VAlbumClient(
        dataUrl: dataUrl,
        httpClient: MockClient(servingThumbnails((request) async {
          requests.add(request);
          var query = request.url.queryParameters;
          if (query["action"] == "pair") {
            return json('{"token": "tok-new", "deviceName": "Phone", '
                '"userName": "carol", "role": "member", "space": ""}');
          }
          if (query["type"] == "auth") {
            var signedIn = request.headers.containsKey("Authorization");
            return json('{"mode": "$mode", "writeAllowed": $signedIn, '
                '"userName": "${signedIn ? "carol" : ""}", '
                '"role": "${signedIn ? "member" : ""}", '
                '"deviceName": "${signedIn ? "Phone" : ""}"}');
          }
          if (query["type"] == "devices") {
            return json('{"devices": [], "backupCodeCreated": ""}');
          }
          return treeAnswer(request);
        })),
      ),
      settings: settings,
    ));
    await tester.pumpAndSettle();
  }
}

/// Takes the app for a browser for the rest of the test.
void inBrowser() {
  signInInBrowser = () => true;
  addTearDown(() => signInInBrowser = () => false);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await withFakeImageHttp(() async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  });
}

/// Signs in on the sign-in page shown with a code.
Future<void> signInWithCode(WidgetTester tester) async {
  await tester.enterText(find.byKey(deviceCodeFieldKey), "ABCD-EFGH");
  await tap(tester, find.widgetWithText(FilledButton, testL10n.signInHeading));
}

/// The words a server refuses a token it does not know with.
const String tokenRefused =
    "This device is no longer signed in at the server. Sign in again with a code.";

/// The app at a server ([mode]) that no longer knows the stored token
/// "dead": as the server does, it answers `?type=auth` as for an anonymous
/// caller and refuses every read with that token; with [servesContent] the
/// tree is still served, which is what the app sees where a read went
/// through before the token was withdrawn.
class RefusedHarness {
  final requests = <http.Request>[];
  final store = InMemorySettingsStore(null, "dead", "Phone", "carol");
  late final ServerSettings settings =
      ServerSettings(store: store, platformDefault: () => dataUrl);
  final String mode;
  final bool servesContent;

  RefusedHarness({this.mode = "all", this.servesContent = false});

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(VAlbumApp(
      client: VAlbumClient(
        dataUrl: dataUrl,
        httpClient: MockClient(servingThumbnails((request) async {
          requests.add(request);
          var query = request.url.queryParameters;
          var bearer = request.headers["Authorization"] ?? "";
          if (query["action"] == "pair") {
            return json('{"token": "tok-new", "deviceName": "Phone", '
                '"userName": "carol", "role": "member", "space": ""}');
          }
          if (query["type"] == "auth") {
            return bearer == "Bearer tok-new"
                ? json('{"mode": "$mode", "writeAllowed": true, '
                    '"userName": "carol", "role": "member", '
                    '"deviceName": "Phone"}')
                : json('{"mode": "$mode", "writeAllowed": false}');
          }
          if (query["type"] == "devices") {
            return json('{"devices": [], "backupCodeCreated": ""}');
          }
          if (bearer == "Bearer dead" && !servesContent) {
            return http.Response(
                '["ErrorInfo",{"message":"$tokenRefused"}]', 401,
                headers: {"content-type": "application/json; charset=utf-8"});
          }
          return treeAnswer(request);
        })),
      ),
      settings: settings,
    ));
    await tester.pumpAndSettle();
  }
}

void main() {
  group('a signed-in device', () {
    testWidgets('has "Settings…" and "Sign out" in the menu', (tester) async {
      await withFakeImageHttp(() => Harness(token: "dev-2").pump(tester));
      await openAlbumMenu(tester);
      expect(find.byKey(settingsMenuKey), findsOneWidget);
      expect(find.text(testL10n.serverMenuEntry), findsOneWidget);
      expect(find.byKey(const Key("sign-out")), findsOneWidget);
      expect(find.byKey(signInMenuKey), findsNothing);
    });

    testWidgets('sees settings without a sign-in form or a sign-out button',
        (tester) async {
      await withFakeImageHttp(() => Harness(token: "dev-2").pump(tester));
      await openAlbumMenu(tester);
      await tap(tester, find.byKey(settingsMenuKey));

      expect(find.byType(ServerSettingsScreen), findsOneWidget);
      // The page is called what the menu calls it.
      expect(
          find.descendant(
              of: find.byType(AppBar),
              matching: find.text(testL10n.serverScreenTitle)),
          findsOneWidget);
      expect(find.byType(SignInForm), findsNothing);
      expect(find.byKey(deviceCodeFieldKey), findsNothing);
      expect(find.text(testL10n.signOut), findsNothing);
      expect(find.text("Signed in as carol"), findsOneWidget);
    });
  });

  group('a device that is not signed in', () {
    testWidgets('has "Sign in" in the menu and no settings', (tester) async {
      await withFakeImageHttp(() => Harness().pump(tester));
      await openAlbumMenu(tester);
      expect(find.byKey(signInMenuKey), findsOneWidget);
      expect(find.text(testL10n.signInHeading), findsOneWidget);
      expect(find.byKey(settingsMenuKey), findsNothing);
      expect(find.byKey(const Key("sign-out")), findsNothing);
    });

    testWidgets(
        'in the app, signs in on the first screen and is back on the start '
        'page, signed in', (tester) async {
      var h = Harness();
      await withFakeImageHttp(() => h.pump(tester));
      await openAlbumMenu(tester);
      await tap(tester, find.byKey(signInMenuKey));

      expect(find.byType(FirstScreen), findsOneWidget);
      // The heading once, with the form; the bar carries no title.
      expect(find.byKey(firstScreenHeadingKey), findsOneWidget);
      expect(
          find.descendant(of: find.byType(AppBar), matching: find.byType(Text)),
          findsNothing);
      // The server the app talks to, and the way to another.
      expect(find.byKey(firstScreenChangeKey), findsOneWidget);

      await signInWithCode(tester);

      expect(h.store.token, "tok-new");
      expect(find.byType(FirstScreen), findsNothing);
      expect(find.text("2021"), findsOneWidget, reason: "the start page");
      await openAlbumMenu(tester);
      expect(find.byKey(settingsMenuKey), findsOneWidget);
    });

    testWidgets(
        'in a browser, signs in on the form alone and is back on the start '
        'page, signed in', (tester) async {
      inBrowser();
      var h = Harness();
      await withFakeImageHttp(() => h.pump(tester));
      await openAlbumMenu(tester);
      await tap(tester, find.byKey(signInMenuKey));

      expect(find.byKey(signInPageKey), findsOneWidget);
      expect(find.byKey(firstScreenFieldKey), findsNothing);
      expect(find.byKey(firstScreenChangeKey), findsNothing);
      expect(
          find.descendant(of: find.byType(AppBar), matching: find.byType(Text)),
          findsNothing);

      await signInWithCode(tester);

      expect(h.store.token, "tok-new");
      expect(find.byKey(signInPageKey), findsNothing);
      expect(find.text("2021"), findsOneWidget);
    });

    testWidgets('is sent to the sign-in wherever the settings were opened',
        (tester) async {
      var settings = ServerSettings(
          store: InMemorySettingsStore(), platformDefault: () => dataUrl);
      await settings.load();
      await tester.pumpWidget(localizedApp(ServerSettingsScope(
        settings: settings,
        clientFor: (dataUrl) => VAlbumClient(
            dataUrl: dataUrl,
            httpClient: MockClient((_) async => json('{"mode": "writes"}'))),
        child: Builder(
          builder: (context) => Scaffold(
            body: Column(children: [
              TextButton(
                key: const Key("plain"),
                onPressed: () => openServerSettings(context),
                child: const Text("plain"),
              ),
              TextButton(
                key: const Key("cameraRoll"),
                onPressed: () => openServerSettings(context,
                    focus: SettingsFocus.cameraRoll),
                child: const Text("cameraRoll"),
              ),
              TextButton(
                key: const Key("spaceSettings"),
                onPressed: () => openServerSettings(context,
                    focus: SettingsFocus.spaceSettings),
                child: const Text("spaceSettings"),
              ),
            ]),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      // The menus, the status page's three buttons and a failed load all
      // open the settings through [openServerSettings].
      for (var caller in ["plain", "cameraRoll", "spaceSettings"]) {
        await tester.tap(find.byKey(Key(caller)));
        await tester.pumpAndSettle();
        expect(find.byType(ServerSettingsScreen), findsNothing, reason: caller);
        expect(find.byType(FirstScreen), findsOneWidget, reason: caller);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });
  });

  group('a server nobody can sign in at', () {
    testWidgets('in a browser, the menu offers neither', (tester) async {
      inBrowser();
      await withFakeImageHttp(() => Harness(mode: "off").pump(tester));
      await openAlbumMenu(tester);
      expect(find.byKey(signInMenuKey), findsNothing);
      expect(find.byKey(settingsMenuKey), findsNothing);
    });

    testWidgets('in a browser, a server with sign-in offers it',
        (tester) async {
      inBrowser();
      await withFakeImageHttp(() => Harness(mode: "writes").pump(tester));
      await openAlbumMenu(tester);
      expect(find.byKey(signInMenuKey), findsOneWidget);
    });

    testWidgets('in the app, "Sign in" stays the way to another server',
        (tester) async {
      var h = Harness(mode: "off");
      await withFakeImageHttp(() => h.pump(tester));
      await openAlbumMenu(tester);
      expect(find.byKey(signInMenuKey), findsOneWidget);
      expect(h.requests.where((r) => r.url.queryParameters["type"] == "auth"),
          isEmpty,
          reason: "the app does not need to ask");
    });
  });

  group('a device whose token the server refused', () {
    for (var mode in ["all", "writes"]) {
      testWidgets(
          'at a server ($mode) sees the sign-in at once and signs in without '
          'signing out', (tester) async {
        var h = RefusedHarness(mode: mode);
        await withFakeImageHttp(() => h.pump(tester));

        // Every read is refused: the sign-in-required page, with the form.
        expect(find.text(tokenRefused), findsOneWidget);
        expect(find.byKey(signInRequiredFormKey), findsOneWidget);

        await signInWithCode(tester);

        expect(h.store.token, "tok-new", reason: "the dead token replaced");
        expect(find.text("2021"), findsOneWidget);
      });
    }

    testWidgets(
        'where the app still sees the albums, the menu offers the sign-in, '
        'not the settings', (tester) async {
      var h = RefusedHarness(mode: "writes", servesContent: true);
      await withFakeImageHttp(() => h.pump(tester));
      expect(h.settings.tokenRefused, isTrue);

      await openAlbumMenu(tester);
      expect(find.byKey(settingsMenuKey), findsNothing);
      await tap(tester, find.byKey(signInMenuKey));
      expect(find.byType(FirstScreen), findsOneWidget);

      await signInWithCode(tester);

      expect(h.store.token, "tok-new");
      expect(h.settings.tokenRefused, isFalse);
      await openAlbumMenu(tester);
      expect(find.byKey(settingsMenuKey), findsOneWidget);
    });

    testWidgets('the settings say "sign in again" with the way right there',
        (tester) async {
      var settings = ServerSettings(
          store: InMemorySettingsStore(dataUrl, "dead", "Phone", "carol"));
      await settings.load();
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ClientFactory clientFor = (dataUrl) => VAlbumClient(
          dataUrl: dataUrl,
          httpClient: MockClient((request) async {
            if (request.url.queryParameters["action"] == "pair") {
              return json('{"token": "tok-new", "deviceName": "Phone", '
                  '"userName": "carol", "role": "member", "space": ""}');
            }
            return json('{"mode": "writes", "writeAllowed": false}');
          }));
      // Around the app, as in `VAlbumApp`: the pages pushed see it too.
      await tester.pumpWidget(ServerSettingsScope(
        settings: settings,
        clientFor: clientFor,
        child: localizedApp(Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => openServerSettings(context),
                    child: const Text("open"))))),
      ));
      await tester.tap(find.text("open"));
      await tester.pumpAndSettle();

      expect(find.text(testL10n.deviceUnknownToServer), findsOneWidget);
      await tap(tester, find.byKey(signInAgainKey));
      expect(find.byType(FirstScreen), findsOneWidget);
      await signInWithCode(tester);

      expect(settings.token, "tok-new");
      expect(find.byType(FirstScreen), findsNothing);
    });
  });

  group('a failed load', () {
    Future<void> pumpFailure(WidgetTester tester, ServerSettings settings) =>
        tester.pumpWidget(localizedApp(ServerSettingsScope(
          settings: settings,
          clientFor: (dataUrl) => VAlbumClient(dataUrl: dataUrl),
          child: LoadFailureView(
            route: const ListingOrAlbumRoute([]),
            error: VAlbumException("down", status: 500),
            onUp: () {},
            onRetry: () {},
            onSettings: () {},
          ),
        )));

    testWidgets('offers the settings to a signed-in device', (tester) async {
      var settings = ServerSettings(
          store: InMemorySettingsStore(dataUrl, "tok", "Phone", "carol"));
      await settings.load();
      await pumpFailure(tester, settings);
      expect(find.text(testL10n.serverSettingsAction), findsOneWidget);
      expect(find.byKey(loadFailureSignInKey), findsNothing);
    });

    testWidgets('offers the sign-in to a device that is not signed in',
        (tester) async {
      var settings = ServerSettings(store: InMemorySettingsStore(dataUrl));
      await settings.load();
      await pumpFailure(tester, settings);
      expect(find.byKey(loadFailureSignInKey), findsOneWidget);
      expect(find.text(testL10n.serverSettingsAction), findsNothing);
    });

    testWidgets('in a browser at a server nobody can sign in at, neither',
        (tester) async {
      inBrowser();
      var settings = ServerSettings(store: InMemorySettingsStore(dataUrl));
      await settings.load();
      settings.authMode = "off";
      await pumpFailure(tester, settings);
      expect(find.byKey(loadFailureSignInKey), findsNothing);
      expect(find.text(testL10n.serverSettingsAction), findsNothing);
    });
  });

  group('a link handed to the settings of a signed-in device', () {
    /// The settings of a device signed in at "server", whose transport also
    /// answers an invitation and a pairing at "other".
    Future<InMemorySettingsStore> pumpSettings(WidgetTester tester) async {
      var store = InMemorySettingsStore(
          "http://server/valbum/", "tok", "Phone", "carol");
      var settings = ServerSettings(store: store);
      await settings.load();
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ClientFactory clientFor = (dataUrl) => VAlbumClient(
          dataUrl: dataUrl,
          httpClient: MockClient((request) async {
            var query = request.url.queryParameters;
            if (query["action"] == "pair") {
              return json('{"token": "tok-other", "deviceName": "Phone", '
                  '"userName": "carol", "role": "member", "space": ""}');
            }
            if (query["type"] == "auth" &&
                request.headers["Authorization"] == "Bearer inv-7") {
              return json('{"mode": "writes", "writeAllowed": false, '
                  '"invitation": {"invitedBy": "alice", "role": "member", '
                  '"note": ""}}');
            }
            return json('{"mode": "writes", "writeAllowed": true, '
                '"userName": "carol", "role": "member", "deviceName": "Phone"}');
          }));
      // Around the app, as in `VAlbumApp`: the pages pushed see it too.
      await tester.pumpWidget(ServerSettingsScope(
        settings: settings,
        clientFor: clientFor,
        child: localizedApp(Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => openServerSettings(context),
                    child: const Text("open"))))),
      ));
      await tester.tap(find.text("open"));
      await tester.pumpAndSettle();
      return store;
    }

    Future<void> enterAndSave(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(serverUrlFieldKey), text);
      await tester.pumpAndSettle();
      await tap(tester, find.text(testL10n.save));
    }

    testWidgets('an invitation link opens its welcome on the first screen',
        (tester) async {
      var store = await pumpSettings(tester);
      await enterAndSave(tester, "http://other/valbum/i/inv-7/");

      expect(find.byType(InvitationWelcomeScreen), findsOneWidget);
      expect(store.value, "http://server/valbum/", reason: "not yet joined");
      expect(store.token, "tok");

      await tester.enterText(find.byKey(invitationUserFieldKey), "carol");
      await tap(tester, find.byKey(const Key("invitation-join")));

      expect(store.value, "http://other/valbum/");
      expect(store.token, "tok-other");
    });

    testWidgets('a code link signs in on the first screen, then stores',
        (tester) async {
      var store = await pumpSettings(tester);
      await enterAndSave(
          tester, encodeDeviceCodePayload("http://other/valbum/", "ABCD2345"));

      expect(find.byType(FirstScreen), findsOneWidget);
      expect(find.byKey(deviceCodeFieldKey), findsOneWidget);
      expect(store.value, "http://server/valbum/", reason: "not yet signed in");
      expect(store.token, "tok");

      await tap(
          tester, find.widgetWithText(FilledButton, testL10n.signInHeading));

      expect(store.token, "tok-other");
      expect(store.value, "http://other/valbum/");
      expect(store.token, "tok-other");
    });

    testWidgets('a plain address saves as before', (tester) async {
      var store = await pumpSettings(tester);
      await enterAndSave(tester, "http://nas.local:8080/valbum/");

      expect(find.byType(FirstScreen), findsNothing);
      expect(store.value, "http://nas.local:8080/valbum/");
    });
  });
}
