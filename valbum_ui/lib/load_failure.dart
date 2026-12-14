/// The page of a view that could not be loaded, in the reader's terms (issue
/// #176).
///
/// Every level of the app — the listing, an album, an inbox, the viewer, a
/// group, the persons page and the trash page — is a `VAlbumView` loading the
/// listing or album its route lives in, and every one of them shows a failed
/// load through [LoadFailureView]. The page names what the reader asked for —
/// the album or folder the route's path names — and quotes the server's own
/// reason where it gave one. The server and the address of the JSON API are
/// technical details: they stand in the expandable [detailsKey] line and in
/// the diagnostics log, never in the headline (issue #321).
///
/// Only an *answer* of the server gets that headline. Where no answer came —
/// the server could not be reached and nothing is cached, or what answered is
/// no album server at all — the sentence the client composed says it best and
/// is shown as before, see [VAlbumException.status].
library;

import 'package:flutter/material.dart';

import 'client.dart';
import 'l10n/app_localizations.dart';
import 'page_app_bar.dart';
import 'routes.dart';
import 'settings.dart' show ServerSettingsScope;
import 'sign_in_page.dart' show signInInBrowser;

/// The key of the way up, the leading arrow of the page's bar: the way out of
/// the page where there is somewhere to go up to (issue #309 took the home
/// button away).
const Key loadFailureUpKey = Key("load-failure-up");

/// The key of the expandable line carrying the technical address.
const Key detailsKey = Key("load-failure-details");

/// The key of the headline.
const Key headlineKey = Key("load-failure-headline");

/// What a failed load of [route] says as its headline.
///
/// An album-only
/// level (the viewer, a group, the persons and the trash page) names an
/// album; a listing-or-album route cannot know which of the two its path
/// named, so it says both; the root is the start page.
String loadFailureHeadline(
  AppLocalizations l10n,
  VAlbumRoute route,
  Object? error,
) {
  var refusal = error is VAlbumException ? error : null;
  if (refusal?.status == null) {
    return l10n.loadingFailed("${error ?? l10n.noDataLoaded}");
  }
  var notFound = refusal!.status == 404;
  var path = route.albumPath;
  if (path.isEmpty) {
    return notFound ? l10n.loadNotFoundStart : l10n.loadFailedStart;
  }
  var name = path.last;
  if (route is ListingOrAlbumRoute) {
    return notFound ? l10n.loadNotFoundEntry(name) : l10n.loadFailedEntry(name);
  }
  return notFound ? l10n.loadNotFoundAlbum(name) : l10n.loadFailedAlbum(name);
}

/// The page of a failed load, see the library comment.
class LoadFailureView extends StatelessWidget {
  /// The view that could not be loaded.
  final VAlbumRoute route;

  /// What went wrong: normally a [VAlbumException].
  final Object? error;

  /// Goes up from the view that failed, see [loadFailureUpKey]; not offered
  /// where the root is what failed.
  final VoidCallback onUp;

  /// Loads the view again.
  final VoidCallback onRetry;

  /// Opens the server settings.
  final VoidCallback onSettings;

  const LoadFailureView({
    super.key,
    required this.route,
    required this.error,
    required this.onUp,
    required this.onRetry,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    var l10n = AppLocalizations.of(context)!;
    var refusal = error is VAlbumException ? error as VAlbumException : null;
    var answered = refusal?.status != null;
    var reason = answered ? refusal!.reason : null;
    var url = answered ? refusal!.url : null;
    return Scaffold(
      appBar: PageAppBar(
        // The way out: up, at the left like on every page (issue #309).
        leading: route.albumPath.isEmpty
            ? null
            : WayBackButton(key: loadFailureUpKey, onPressed: onUp),
        automaticallyImplyLeading: false,
        title: Text(l10n.appTitle),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  loadFailureHeadline(l10n, route, error),
                  key: headlineKey,
                  textAlign: TextAlign.center,
                  style:
                      answered ? Theme.of(context).textTheme.titleMedium : null,
                ),
                if (reason != null) ...[
                  const SizedBox(height: 8),
                  Text(reason, textAlign: TextAlign.center),
                ],
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    ..._settingsOrSignInButton(context, l10n, onSettings),
                  ],
                ),
                if (url != null) ...[
                  const SizedBox(height: 16),
                  ExpansionTile(
                    key: detailsKey,
                    title: Text(l10n.loadFailureDetails),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    expandedAlignment: Alignment.centerLeft,
                    children: [
                      // Selectable like the whole page, see [SelectableArea].
                      Text(l10n.loadFailureTechnical(url, refusal!.status!)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: onRetry,
        tooltip: l10n.reload,
        child: const Icon(Icons.update),
      ),
    );
  }
}

/// The way on from a failed load (issue #348), as the menus offer it: the
/// settings of a signed-in device, "Sign in" for one that is not — or whose
/// token the server refused — and nothing in a browser at a server nobody
/// can sign in at. [onSettings] opens the settings, which send a device that
/// is not signed in to the sign-in page.
List<Widget> _settingsOrSignInButton(
    BuildContext context, AppLocalizations l10n, VoidCallback onSettings) {
  var settings = ServerSettingsScope.maybeOf(context)?.settings;
  if (settings == null || settings.signedInHere) {
    return [
      OutlinedButton.icon(
        onPressed: onSettings,
        icon: const Icon(Icons.settings),
        label: Text(l10n.serverSettingsAction),
      ),
    ];
  }
  if (signInInBrowser() && !settings.signInPossible) {
    return const [];
  }
  return [
    OutlinedButton.icon(
      key: loadFailureSignInKey,
      onPressed: onSettings,
      icon: const Icon(Icons.login),
      label: Text(l10n.signInHeading),
    ),
  ];
}

/// The key of "Sign in" on a failed load, see [LoadFailureView].
const Key loadFailureSignInKey = Key("loadFailure.signIn");
