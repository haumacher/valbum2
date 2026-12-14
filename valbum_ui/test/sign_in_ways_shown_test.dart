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

import 'passkeys_test.dart' show FakePasskeys;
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

/// Lets the form ask its server: at once, with no timer (issues #347, #348).
Future<void> waitForWays(WidgetTester tester) async {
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

  /// Pumps a form whose server answers [answer] once the test lets it,
  /// counting the texts on screen while it is being asked.
  Future<int> textsWhileAsking(
    WidgetTester tester,
    Completer<http.Response> answer,
  ) async {
    await pumpForm(tester, MockClient((request) => answer.future));
    return find.byType(Text).evaluate().length;
  }

  testWidgets('a server offering none: the code field alone, no text', (
    tester,
  ) async {
    var answer = Completer<http.Response>();
    var before = await textsWhileAsking(tester, answer);
    answer.complete(authWith(const []));
    await tester.pumpAndSettle();
    for (var key in wayKeys) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
    expect(find.byType(Text).evaluate().length, before,
        reason: "nothing said about the ways it does not offer");
    expect(find.byKey(signInErrorKey), findsNothing);
  });

  testWidgets('an unreachable server: the code field alone, no error', (
    tester,
  ) async {
    var answer = Completer<http.Response>();
    var before = await textsWhileAsking(tester, answer);
    answer.completeError(http.ClientException("Connection refused"));
    await tester.pumpAndSettle();
    for (var key in wayKeys) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
    expect(find.byType(Text).evaluate().length, before);
    expect(find.byKey(signInErrorKey), findsNothing);
  });

  testWidgets('an unreachable server writes nothing into the diagnostics log', (
    tester,
  ) async {
    var log = DiagnosticsLog();
    var settings = ServerSettings(store: InMemorySettingsStore());
    await settings.load();
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: SignInForm(
            settings: settings,
            clientFor: (dataUrl) => VAlbumClient(
              dataUrl: dataUrl,
              log: log,
              httpClient: MockClient(
                (request) async => throw http.ClientException(
                  "Connection refused",
                  request.url,
                ),
              ),
            ),
            location: serverAt("server"),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The sign-in itself says what fails (issue #348's decision).
    expect(log.entries, isEmpty);
  });

  testWidgets('the ways are there in the first frame after the answer', (
    tester,
  ) async {
    var answer = Completer<http.Response>();
    await pumpForm(tester, MockClient((request) => answer.future));
    expect(find.byKey(const Key("signIn.way.totp")), findsNothing);
    answer.complete(authWith(const ["totp"]));
    // The answer is read while this frame is drawn; the next one shows it.
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key("signIn.way.totp")), findsOneWidget);
    // No timer: the test binding fails a test that ends with one pending.
  });

  testWidgets('another server is asked again; the old one\'s late answer '
      'changes nothing', (tester) async {
    var old = Completer<http.Response>();
    var asked = <String>[];
    var host = await pumpForm(
      tester,
      MockClient((request) {
        if (asksWays(request)) {
          asked.add(request.url.host);
        }
        return request.url.host == "old"
            ? old.future
            : Future.value(authWith(const ["totp"]));
      }),
      location: serverAt("old"),
    );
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
