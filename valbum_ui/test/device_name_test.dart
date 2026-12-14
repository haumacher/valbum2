/// The device names itself when it signs in (issue #346): the naming of a
/// browser, of an Android phone and of a computer, and the forms that no
/// longer ask for a name and send the device's own.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/device_name.dart';
import 'package:valbum_ui/contact_session.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';
import 'package:valbum_ui/sign_in_form.dart'
    show leaveForProvider, memberSignInStore, pageLocation;
import 'package:valbum_ui/sign_in_options.dart';

import 'invitation_test.dart' show liveInvitation, pumpInvitation;
import 'personal_link_open_test.dart'
    show Harness, credential, identifyRefusal, personalServer, tapKey;
import 'sign_in_test.dart' show pumpSettings, signInButton, tapVisible;
import 'util/device_name.dart';
import 'util/l10n.dart';

/// Real user agents, and the name each browser gives itself.
const Map<String, String> browsers = {
  // Chrome: Windows, macOS, Linux, Android (the reduced agent), iPhone, iPad.
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36":
      "Chrome (Windows)",
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36":
      "Chrome (Mac)",
  "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36":
      "Chrome (Linux)",
  "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36":
      "Chrome (Android)",
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0.6778.73 Mobile/15E148 Safari/604.1":
      "Chrome (iPhone)",
  "Mozilla/5.0 (iPad; CPU OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0.6778.73 Mobile/15E148 Safari/604.1":
      "Chrome (iPad)",
  "Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36":
      "Chrome (ChromeOS)",
  // Edge, which says "Chrome" and "Safari" too.
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.2903.70":
      "Edge (Windows)",
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.2903.70":
      "Edge (Mac)",
  "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.2903.70":
      "Edge (Linux)",
  "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 EdgA/131.0.2903.87":
      "Edge (Android)",
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 EdgiOS/131.2903.80 Mobile/15E148 Safari/605.1.15":
      "Edge (iPhone)",
  "Mozilla/5.0 (iPad; CPU OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 EdgiOS/131.2903.80 Mobile/15E148 Safari/605.1.15":
      "Edge (iPad)",
  // Firefox.
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0":
      "Firefox (Windows)",
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:133.0) Gecko/20100101 Firefox/133.0":
      "Firefox (Mac)",
  "Mozilla/5.0 (X11; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0":
      "Firefox (Linux)",
  "Mozilla/5.0 (X11; Ubuntu; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0":
      "Firefox (Linux)",
  "Mozilla/5.0 (Android 14; Mobile; rv:133.0) Gecko/133.0 Firefox/133.0":
      "Firefox (Android)",
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/133.0 Mobile/15E148 Safari/605.1.15":
      "Firefox (iPhone)",
  "Mozilla/5.0 (iPad; CPU OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/133.0 Mobile/15E148 Safari/605.1.15":
      "Firefox (iPad)",
  // Safari: macOS, iPhone, iPad (the old agent naming the iPad).
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15":
      "Safari (Mac)",
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1":
      "Safari (iPhone)",
  "Mozilla/5.0 (iPad; CPU OS 12_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1":
      "Safari (iPad)",
  // Opera.
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 OPR/115.0.0.0":
      "Opera (Windows)",
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 OPR/115.0.0.0":
      "Opera (Mac)",
  "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 OPR/115.0.0.0":
      "Opera (Linux)",
  "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36 OPR/86.0.0.0":
      "Opera (Android)",
  "Mozilla/5.0 (iPhone; CPU iPhone OS 17_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1 OPT/5.0.6":
      "Opera (iPhone)",
  // Samsung Internet, on Android only.
  "Mozilla/5.0 (Linux; Android 14; SAMSUNG SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/26.0 Chrome/122.0.0.0 Mobile Safari/537.36":
      "Samsung Internet (Android)",
};

void main() {
  group('a browser names itself by browser and system', () {
    browsers.forEach((agent, name) {
      test(name, () => expect(browserDeviceName(agent), name, reason: agent));
    });

    test('Safari on an iPad, which says "Macintosh", by its touch screen', () {
      const agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
          "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 "
          "Safari/605.1.15";
      expect(browserDeviceName(agent, touchPoints: 5), "Safari (iPad)");
      expect(browserDeviceName(agent, touchPoints: 0), "Safari (Mac)");
    });

    test('the system from the platform where the agent names none', () {
      const agent = "Mozilla/5.0 AppleWebKit/537.36 (KHTML, like Gecko) "
          "Chrome/131.0.0.0 Safari/537.36";
      expect(browserDeviceName(agent, platform: "macOS"), "Chrome (Mac)");
      expect(browserDeviceName(agent), "Chrome");
    });

    test('nothing where the browser is unknown', () {
      expect(browserDeviceName(""), isNull);
      expect(browserDeviceName("curl/8.5.0"), isNull);
      expect(browserDeviceName("garbage (Windows NT)"), isNull);
      // "Safari" outside Apple's systems is no Safari.
      expect(
          browserDeviceName("Mozilla/5.0 (Linux; U; Android 4.0.3) "
              "AppleWebKit/534.30 (KHTML, like Gecko) Version/4.0 Mobile "
              "Safari/534.30"),
          isNull);
    });
  });

  group('an Android phone names itself by maker and model', () {
    test('the maker in front unless the model starts with it', () {
      expect(androidDeviceName("Google", "Pixel 8"), "Google Pixel 8");
      expect(androidDeviceName("samsung", "SM-G991B"), "Samsung SM-G991B");
      expect(androidDeviceName("Xiaomi", "Xiaomi 13"), "Xiaomi 13");
      expect(androidDeviceName("OnePlus", "oneplus 12"), "oneplus 12");
    });

    test('what the phone does not know is dropped', () {
      expect(androidDeviceName("unknown", "Pixel 8"), "Pixel 8");
      expect(androidDeviceName("samsung", ""), "Samsung");
      expect(androidDeviceName("", " "), isNull);
      expect(androidDeviceName("Unknown", "unknown"), isNull);
    });
  });

  group('a computer names itself by its host name', () {
    test('without its domain', () {
      expect(computerName("haui-desktop"), "haui-desktop");
      expect(
          computerName("Bernhards-MacBook-Pro.local"), "Bernhards-MacBook-Pro");
    });

    test('nothing where it has no name', () {
      expect(computerName(""), isNull);
      expect(computerName("localhost"), isNull);
      expect(computerName("192.168.1.5"), isNull);
    });
  });

  group('the name a device signs in under', () {
    testWidgets('is the stored one, else its own, else the generic one',
        (tester) async {
      nameThisDevice("Firefox (Windows)");
      expect(await thisDeviceName(testL10n, stored: " Kamera "), "Kamera");
      expect(await thisDeviceName(testL10n), "Firefox (Windows)");
      expect(await thisDeviceName(testL10n, stored: ""), "Firefox (Windows)");
      // What the name field was pre-filled with before #346, in any
      // language, is no name of the device's own.
      for (var generic in ["This browser", "Dieser Browser", "Android phone"]) {
        expect(await thisDeviceName(testL10n, stored: generic),
            "Firefox (Windows)",
            reason: generic);
      }

      nameThisDevice(null);
      expect(await thisDeviceName(testL10n), testL10n.deviceNameAndroid);

      deviceNameReader = () => throw StateError("no plugin");
      expect(await thisDeviceName(testL10n), testL10n.deviceNameAndroid);
    });

    testWidgets('is read once and kept', (tester) async {
      var reads = 0;
      var before = deviceNameReader;
      addTearDown(() => deviceNameReader = before);
      deviceNameReader = () async {
        reads++;
        return "Pixel 8";
      };
      expect(await thisDeviceName(testL10n), "Pixel 8");
      expect(await thisDeviceName(testL10n), "Pixel 8");
      expect(reads, 1);
    });
  });

  group('the sign-in form', () {
    /// Pumps the settings screen at a server and signs in with a code;
    /// answers the pairing request's body.
    Future<Map<String, dynamic>> signIn(WidgetTester tester,
        {String storedName = ""}) async {
      var store = InMemorySettingsStore(
          "http://server/valbum/", "", storedName.isEmpty ? null : storedName);
      var settings = ServerSettings(store: store);
      await settings.load();
      var requests = <http.Request>[];
      await pumpSettings(
        tester,
        settings,
        MockClient((request) async {
          requests.add(request);
          return http.Response(
              '{"token":"tok-1","deviceName":"x","userName":"haui",'
              '"role":"admin","space":""}',
              200);
        }),
      );
      expect(find.byKey(const Key("settings.deviceName")), findsNothing);
      expect(find.text("Device name"), findsNothing);
      await tester.enterText(find.byKey(deviceCodeFieldKey), "ABCD-EFGH");
      await tester.pumpAndSettle();
      await tapVisible(tester, signInButton);
      var pair = requests
          .where((request) => request.url.queryParameters["action"] == "pair")
          .single;
      return jsonDecode(pair.body) as Map<String, dynamic>;
    }

    testWidgets('asks for no name and sends the device\'s own', (tester) async {
      nameThisDevice("Firefox (Windows)");
      expect((await signIn(tester))["deviceName"], "Firefox (Windows)");
    });

    testWidgets('sends the name a device stored', (tester) async {
      nameThisDevice("Firefox (Windows)");
      expect(
          (await signIn(tester, storedName: "Kamera"))["deviceName"], "Kamera");
    });

    testWidgets('sends the generic name where the device says nothing',
        (tester) async {
      nameThisDevice(null);
      expect((await signIn(tester))["deviceName"], testL10n.deviceNameAndroid);
    });
  });

  group('the invitation page', () {
    testWidgets('asks for no name and sends the device\'s own', (tester) async {
      nameThisDevice("Chrome (Android)");
      var session = await pumpInvitation(tester, liveInvitation());
      expect(find.byKey(const Key("invitation.deviceName")), findsNothing);
      expect(find.text("Device name"), findsNothing);
      await tester.enterText(find.byKey(invitationUserFieldKey), "carol");
      // Enter in the one field left accepts the invitation.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      var pair = session.requests.lastWhere(
          (request) => request.url.queryParameters["action"] == "pair");
      expect(jsonDecode(pair.body)["deviceName"], "Chrome (Android)");
      expect(jsonDecode(pair.body)["userName"], "carol");
    });
  });

  group('the identification card of a shared link', () {
    testWidgets('sends the device\'s own name with a member\'s code',
        (tester) async {
      nameThisDevice("Safari (iPhone)");
      var h = Harness();
      await h.pump(
        tester,
        personalServer(
          admitted: "cred-2",
          refusal: () => identifyRefusal(
            masked: const ["+49•••67"],
            methods: const ["totp"],
          ),
          actions: {"totp-verify": (_) => credential("cred-2")},
        ),
      );
      await tapKey(tester, "identify-totp");
      await tester.enterText(
          find.byKey(const Key("identify-totp-code")), "123456");
      await tapKey(tester, "identify-totp-verify");
      expect(h.bodyOf("totp-verify")["deviceName"], "Safari (iPhone)");
    });
  });

  group('a member\'s own sign-in options', () {
    testWidgets('link a provider under the device\'s own name',
        (tester) async {
      nameThisDevice("Edge (Windows)");
      var pending = ContactCredentialStore.memory();
      var store = memberSignInStore;
      memberSignInStore = pending;
      addTearDown(() => memberSignInStore = store);
      var page = pageLocation;
      pageLocation = () => Uri.parse("http://server/valbum/");
      addTearDown(() => pageLocation = page);
      var leave = leaveForProvider;
      var left = <String>[];
      leaveForProvider = left.add;
      addTearDown(() => leaveForProvider = leave);

      await tester.pumpWidget(localizedApp(Scaffold(
        body: SingleChildScrollView(
          child: SignInOptionsDialog(
            client: VAlbumClient(
              dataUrl: "http://server/valbum/data",
              httpClient: MockClient((request) async => http.Response(
                  '{"url": "https://accounts.example/auth", '
                  '"binding": "bind-3", "expires": "2027-01-01T00:00:00Z", '
                  '"returnUrl": "http://server/valbum/"}',
                  200)),
            ),
            signIns: ContactSignIns(),
            member: true,
            proofMethods: [ProofMethod(name: "oidc:google", label: "Google")],
          ),
        ),
      )));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key("sign-in-link-oidc:google")));

      expect(left, ["https://accounts.example/auth"]);
      var kept = pending.memberSignIn()!;
      expect(kept.adding, isTrue);
      expect(kept.deviceName, "Edge (Windows)");
    });
  });
}
