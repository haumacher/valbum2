/// The way in for a device that is not signed in (issue #348).
///
/// The settings are a signed-in device's: somebody who is not signed in is
/// offered "Sign in" in the menu instead, and every place that sent a person
/// to the settings sends a device that is not signed in here, see
/// `openServerSettings`. In a browser the page is the sign-in form alone —
/// the server is the one the page came from; in the app it is the first
/// screen, whose field also changes the server.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Action;

import 'album_view.dart' show keyedMenuItem;
import 'app.dart' show Action;
import 'first_screen.dart';
import 'invitation.dart';
import 'l10n/app_localizations.dart';
import 'page_app_bar.dart';
import 'page_insets.dart';
import 'resource.dart';
import 'settings.dart';
import 'sign_in_form.dart';
import 'urls.dart';

/// Whether the app runs in a browser; a test replaces it, as `kIsWeb` is
/// false under the test binding.
bool Function() signInInBrowser = () => kIsWeb;

/// The key of the sign-in page of a browser.
const Key signInPageKey = Key("signInPage");

/// The key of the way to another server on the sign-in-required page of the
/// app.
const Key signInRequiredOtherServerKey = Key("signInRequired.otherServer");

/// The key of the menu entry "Sign in".
const Key signInMenuKey = Key("menu.signIn");

/// The key of the menu entry "Settings…".
const Key settingsMenuKey = Key("menu.settings");

/// The entry of a main menu that leads to the settings of a signed-in device
/// or to the sign-in of one that is not (issue #348); `null` where neither is
/// offered: a browser at a server nobody can sign in at.
List<PopupMenuItem<Action>> settingsOrSignInMenuItems(
    BuildContext context, AppLocalizations l10n) {
  var settings = ServerSettingsScope.maybeOf(context)?.settings;
  if (settings == null) {
    return const [];
  }
  // A device whose token the server refused is offered the sign-in that
  // replaces it, see [ServerSettings.tokenRefused].
  if (settings.signedInHere) {
    return [
      keyedMenuItem(settingsMenuKey, Icons.settings, l10n.serverMenuEntry,
          (context) => openServerSettings(context))
    ];
  }
  // In the app "Sign in" is also the way to another server, so it stays even
  // where this one lets nobody in.
  if (signInInBrowser() && !settings.signInPossible) {
    return const [];
  }
  return [
    keyedMenuItem(signInMenuKey, Icons.login, l10n.signInHeading, openSignIn)
  ];
}

/// Opens the sign-in page on top of the view the user is in; once the device
/// is signed in, the view it came from is shown again, signed in.
///
/// [link] is an invitation link or a code link handed over by the settings'
/// address field: the first screen takes it as if it had been typed there,
/// and the stored server changes only once that sign-in or join completes.
///
/// A [ServerSettingsScope] must be in scope, see `VAlbumApp`.
void openSignIn(BuildContext context, {String? link}) {
  var scope = ServerSettingsScope.of(context);
  var navigator = Navigator.of(context);
  void back() => navigator.popUntil((route) => route.isFirst);
  if (signInInBrowser() && link == null) {
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => SignInPage(
        settings: scope.settings,
        clientFor: scope.clientFor,
        onSignedIn: back,
      ),
    ));
    return;
  }
  navigator.push(MaterialPageRoute<void>(
    builder: (context) => FirstScreen(
      settings: scope.settings,
      clientFor: scope.clientFor,
      // The server the app talks to: the sign-in is there, the field one tap
      // away for another.
      initialServer: scope.settings.serverUrl ??
          switch (scope.settings.dataUrl) {
            null => null,
            var dataUrl => appBaseOf(dataUrl),
          },
      asPage: true,
      initialLink: link,
      onDone: back,
      onInvited: (location, info) =>
          _openInvitation(context, scope, location, info, back),
    ),
  ));
}

/// An invitation typed or pasted into the first screen opened as a page: its
/// welcome screen, on top, as the first screen of the start-up shows it.
void _openInvitation(BuildContext context, ServerSettingsScope scope,
    ServerLocation location, InvitationInfo info, VoidCallback back) {
  var navigator = Navigator.of(context);
  var messenger = ScaffoldMessenger.maybeOf(context);
  navigator.push(MaterialPageRoute<void>(
    builder: (_) => InvitationWelcomeScreen(
      client: scope.clientFor(location.dataUrl).withToken(location.invitation),
      info: info,
      token: location.invitation,
      appBase: location.serverUrl,
      onJoined: (answer) async {
        await scope.settings.save(location.serverUrl);
        await scope.settings.signedInAs(answer.token, answer.deviceName,
            userName: answer.userName);
      },
      // There is no page to leave off the web: the app runs on with the
      // server and the token the join just stored.
      openUrl: (_) => back(),
      onGone: (message) {
        navigator.pop();
        messenger?.showSnackBar(SnackBar(content: Text(message)));
      },
    ),
  ));
}

/// The sign-in page of a browser: the heading and the form, at the server
/// the page came from; the bar carries nothing but the way back, the heading
/// stands with the form (the author's decision on #348).
class SignInPage extends StatelessWidget {
  final ServerSettings settings;

  final ClientFactory clientFor;

  /// Called once the device is signed in.
  final VoidCallback onSignedIn;

  const SignInPage({
    super.key,
    required this.settings,
    required this.clientFor,
    required this.onSignedIn,
  });

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    var dataUrl = settings.dataUrl;
    return Scaffold(
      key: signInPageKey,
      appBar: const PageAppBar(),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: pagePadding(context, const EdgeInsets.all(24)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.signInHeading,
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (dataUrl != null)
                  SignInForm(
                    settings: settings,
                    clientFor: clientFor,
                    location: ServerLocation(
                      serverUrl: appBaseOf(dataUrl),
                      dataUrl: dataUrl,
                    ),
                    explain: true,
                    onSignedIn: (_, __) => onSignedIn(),
                  )
                else
                  Text(l10n.signInRequiredNoServer,
                      textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
