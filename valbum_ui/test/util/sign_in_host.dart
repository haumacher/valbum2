/// The sign-in page and the settings, as a device sees them (issue #348):
/// the sign-in page while it is not signed in, the settings once it is.
library;

import 'package:flutter/material.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/sign_in_page.dart';

/// Shows [SignInPage] while [settings] is not signed in and the settings once
/// it is, as the app's "Sign in" and "Settings…" lead there.
class SignInHost extends StatelessWidget {
  final ServerSettings settings;
  final ClientFactory clientFor;

  const SignInHost(
      {super.key, required this.settings, required this.clientFor});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) => settings.signedIn
            ? ServerSettingsScreen(settings: settings, clientFor: clientFor)
            : SignInPage(
                settings: settings, clientFor: clientFor, onSignedIn: () {}),
      );
}
