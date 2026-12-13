/// The sign-in form shows every way to sign in the server offers, without
/// "Other ways to sign in…" (issue #347).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/passkeys.dart';
import 'package:valbum_ui/sign_in_form.dart';
import 'package:valbum_ui/urls.dart';

import 'passkeys_test.dart' show FakePasskeys;
import 'sign_in_test.dart' show pumpSettings;
import 'util/l10n.dart';

/// What a server answers `?type=auth` with: the ways it offers.
http.Response authWith(List<String> methods) => http.Response(
    jsonEncode({
      "mode": "writes",
      "signInMethods": [
        for (var method in methods)
          {"name": method, "label": method.startsWith("oidc:") ? "Google" : ""},
      ],
    }),
    200,
    headers: {"content-type": "application/json; charset=utf-8"});

/// Whether [request] asks which ways the server offers.
bool asksWays(http.Request request) =>
    request.url.queryParameters["type"] == "auth";

/// The keys of the buttons of the ways besides a code.
const List<String> wayKeys = [
  "signIn.way.totp",
  "signIn.way.email",
  "signIn.way.passkey",
  "signIn.way.oidc:google",
];

/// The location of the server at [host].
ServerLocation serverAt(String host, {String invitation = ""}) =>
    ServerLocation(
      serverUrl: "http://$host/valbum/",
      dataUrl: "http://$host/valbum/data",
      invitation: invitation,
    );

/// Holds a sign-in form whose server a test changes.
class FormHost extends StatefulWidget {
  final ServerSettings settings;
  final http.Client transport;
  final ServerLocation initial;

  const FormHost(
      {super.key,
      required this.settings,
      required this.transport,
      required this.initial});

  @override
  State<FormHost> createState() => FormHostState();
}

class FormHostState extends State<FormHost> {
  late ServerLocation location = widget.initial;

  void show(ServerLocation next) => setState(() => location = next);

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: SignInForm(
            settings: widget.settings,
            clientFor: (dataUrl) =>
                VAlbumClient(dataUrl: dataUrl, httpClient: widget.transport),
            location: location,
          ),
        ),
      );
}

/// Pumps a lone sign-in form at [location], asking over [transport].
Future<FormHostState> pumpForm(WidgetTester tester, http.Client transport,
    {ServerLocation? location}) async {
  var settings = ServerSettings(store: InMemorySettingsStore());
  await settings.load();
  await tester.pumpWidget(localizedApp(FormHost(
    settings: settings,
    transport: transport,
    initial: location ?? serverAt("server"),
  )));
  await tester.pumpAndSettle();
  return tester.state<FormHostState>(find.byType(FormHost));
}

/// Lets the form ask its server.
Future<void> waitForWays(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(signInWaysDelay);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    passkeyAuthenticator = FakePasskeys();
    var page = pageLocation;
    pageLocation = () => Uri.parse("http://server/valbum/");
    addTearDown(() {
      passkeyAuthenticator = null;
      pageLocation = page;
    });
  });

  testWidgets('shows the ways the server answers without a tap',
      (tester) async {
    await pumpForm(
        tester,
        MockClient((request) async =>
            authWith(const ["totp", "mail-code", "passkey", "oidc:google"])));
    await waitForWays(tester);
    for (var key in wayKeys) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.byKey(deviceCodeFieldKey), findsOneWidget,
        reason: "the code stays the way the form opens with");
  });

  testWidgets('a server offering none: the code field alone, no text',
      (tester) async {
    await pumpForm(tester, MockClient((request) async => authWith(const [])));
    var before = find.byType(Text).evaluate().length;
    await waitForWays(tester);
    for (var key in wayKeys) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
    expect(find.byType(Text).evaluate().length, before,
        reason: "nothing said about the ways it does not offer");
    expect(find.byKey(signInErrorKey), findsNothing);
  });

  testWidgets('an unreachable server: the code field alone, no error',
      (tester) async {
    await pumpForm(
        tester,
        MockClient((request) async =>
            throw http.ClientException("Connection refused", request.url)));
    var before = find.byType(Text).evaluate().length;
    await waitForWays(tester);
    for (var key in wayKeys) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
    expect(find.byType(Text).evaluate().length, before);
    expect(find.byKey(signInErrorKey), findsNothing);
  });

  testWidgets(
      'another server is asked again; the old one\'s late answer '
      'changes nothing', (tester) async {
    var old = Completer<http.Response>();
    var asked = <String>[];
    var host = await pumpForm(tester, MockClient((request) {
      if (asksWays(request)) {
        asked.add(request.url.host);
      }
      return request.url.host == "old"
          ? old.future
          : Future.value(authWith(const ["totp"]));
    }), location: serverAt("old"));
    await tester.pump(signInWaysDelay);
    expect(asked, ["old"], reason: "the old server is being asked");

    host.show(serverAt("new"));
    await waitForWays(tester);
    expect(asked, ["old", "new"]);
    expect(find.byKey(const Key("signIn.way.totp")), findsOneWidget);

    old.complete(authWith(const ["mail-code"]));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("signIn.way.email")), findsNothing);
    expect(find.byKey(const Key("signIn.way.totp")), findsOneWidget);
  });

  testWidgets('asks once per server shown, not on every rebuild',
      (tester) async {
    var requests = <http.Request>[];
    var host = await pumpForm(tester, MockClient((request) async {
      requests.add(request);
      return authWith(const ["totp"]);
    }));
    await waitForWays(tester);
    for (var n = 0; n < 3; n++) {
      host.show(serverAt("server"));
      await waitForWays(tester);
    }
    expect(requests.where(asksWays), hasLength(1));

    host.show(serverAt("other"));
    await waitForWays(tester);
    expect(requests.where(asksWays).map((request) => request.url.host),
        ["server", "other"]);
  });

  testWidgets('a server address being typed is asked once it rests',
      (tester) async {
    var settings = ServerSettings(store: InMemorySettingsStore());
    await settings.load();
    var requests = <http.Request>[];
    await pumpSettings(tester, settings, MockClient((request) async {
      requests.add(request);
      return authWith(const ["totp"]);
    }));
    const typed = "http://homepi:8082/valbum/";
    for (var end = 8; end <= typed.length; end++) {
      await tester.enterText(
          find.byKey(serverUrlFieldKey), typed.substring(0, end));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(requests.where(asksWays), isEmpty,
        reason: "no request per keystroke");
    await waitForWays(tester);
    expect(requests.where(asksWays).map((request) => request.url.toString()),
        ["http://homepi:8082/valbum/data/?type=auth"]);
    expect(find.byKey(const Key("signIn.way.totp")), findsOneWidget);
  });

  testWidgets('an invitation asks nothing', (tester) async {
    var requests = <http.Request>[];
    await pumpForm(tester, MockClient((request) async {
      requests.add(request);
      return authWith(const ["totp"]);
    }), location: serverAt("server", invitation: "inv-1"));
    await waitForWays(tester);
    expect(requests, isEmpty);
    expect(find.byKey(const Key("signIn.way.totp")), findsNothing);
  });
}
