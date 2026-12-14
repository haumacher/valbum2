/// The application shell: the [VAlbumApp] widget, the router wiring
/// ([VAlbumRouterDelegate], [VAlbumRouteInformationParser], [VAlbumNavigator])
/// and the [VAlbumView] that loads the resource a route lives in and
/// dispatches to the view of that route.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'action_guard.dart';
import 'add_email.dart';
import 'album_model.dart';
import 'album_stacks.dart'
    show isStackGroup, setAlbumStacking, storeStack, syncStacks;
import 'album_view.dart';
import 'app_errors.dart';
import 'background.dart';
import 'caller.dart';
import 'camera_roll.dart';
import 'camera_roll_view.dart';
import 'client.dart';
import 'connectivity.dart';
import 'contact_session.dart';
import 'deep_link.dart';
import 'device_code_scanner.dart';
import 'diagnostics.dart';
import 'duplicates_view.dart';
import 'similar_view.dart';
import 'status.dart';
import 'first_screen.dart';
import 'group_view.dart';
import 'hash_cache.dart';
import 'identify_view.dart';
import 'dialog_style.dart';
import 'image_view.dart';
import 'inbox_view.dart';
import 'invitation.dart';
import 'l10n/app_localizations.dart';
import 'load_failure.dart';
import 'listing_view.dart';
import 'news.dart';
import 'locales.dart';
import 'media_picker.dart';
import 'notices.dart';
import 'offline.dart';
import 'persons_view.dart';
import 'photo_library.dart';
import 'photo_picker_view.dart';
import 'platform.dart';
import 'sync_notifier.dart';
import 'resource.dart';
import 'routes.dart';
import 'search_view.dart';
import 'selectable.dart';
import 'settings.dart';
import 'share_session.dart';
import 'shared_overview.dart';
import 'sign_in_options.dart';
import 'sign_in_form.dart';
import 'sign_in_page.dart';
import 'trash_view.dart';
import 'upload_progress.dart';
import 'upload_target.dart';
import 'upload_target_view.dart';
import 'urls.dart';
import 'wakelock.dart';
import 'page_insets.dart';
import 'not_ready.dart';
import 'page_app_bar.dart';

typedef Action = void Function(BuildContext context);

class VAlbumApp extends StatefulWidget {
  /// The client to talk to the server with.
  ///
  /// Defaults to a client for the server named by the [settings]. Tests inject
  /// a client with a fake transport; that transport is kept when the user
  /// points the app at another server, and the client's data URL becomes the
  /// default while nothing is stored, see [ServerSettings.platformDefault].
  final VAlbumClient? client;

  /// The server the app talks to, and its persistence.
  ///
  /// Defaults to the value stored on the device (`shared_preferences`) over
  /// the platform default: the origin on the web, nothing anywhere else. Tests
  /// inject settings with an [InMemorySettingsStore].
  final ServerSettings? settings;

  /// The route to start at, instead of the location the app was opened with.
  ///
  /// Tests use it to pump the app deep-linked into an album or an image.
  final VAlbumRoute? initialRoute;

  /// What the app has already seen, kept for the times the server is away
  /// (issue #31).
  ///
  /// Defaults to a [FileOfflineCache] under the app's support directory, to a
  /// [MemoryOfflineCache] on the web — and to one in a test, which is what an
  /// injected [client] says this app is, as with the [settings].
  final OfflineCache? cache;

  /// Whether the app is currently showing what the [cache] holds.
  final OfflineState? offlineState;

  /// The problems the app ran into, see [DiagnosticsLog] (issues #58, #184).
  ///
  /// Defaults to a log of this app's own; a test injects one to read what the
  /// app logged.
  final DiagnosticsLog? diagnostics;

  /// The device's photo library, watched by the camera-roll sync (issue #30).
  ///
  /// Defaults to the library of the platform the app runs on — a real one on
  /// Android and iOS, an [UnavailablePhotoLibrary] everywhere else. Tests
  /// inject a [FakePhotoLibrary].
  final PhotoLibrary? photoLibrary;

  /// The platform's periodic background execution (issue #32).
  ///
  /// Defaults to the scheduler of the platform the app runs on — `workmanager`
  /// on Android and iOS, an [UnavailableBackgroundScheduler] everywhere else.
  /// Tests inject a [FakeBackgroundScheduler]; an injected [client] means a
  /// test or an embedder drives this app, so nothing then registers a task
  /// with the device either.
  final BackgroundScheduler? backgroundScheduler;

  /// What keeps the screen awake while an upload runs (issue #63).
  ///
  /// Defaults to the wakelock of the platform — the plugin on a phone, nothing
  /// anywhere else — and to nothing at all where a client is injected, exactly
  /// as with the background scheduler: a widget test must reach no plugin
  /// channel. Tests inject a [RecordingWakelock].
  final Wakelock? wakelock;

  /// What reads a device code off the camera (issue #66).
  ///
  /// Defaults to the scanner of the platform — the plugin on a phone, nothing
  /// anywhere else — and to nothing at all where a client is injected, for the
  /// same reason as [wakelock]: a widget test must reach no camera. Tests
  /// inject a [FakeDeviceCodeScanner].
  final DeviceCodeScanner? deviceCodeScanner;

  /// The token session the app was opened at: a share link (issue #51) or an
  /// invitation (issue #52).
  ///
  /// Defaults to what the app base says on the web (a base ending in
  /// `/s/<token>/` or `/i/<token>/`, see [sessionUrl]) and to `null` everywhere
  /// else: off the web such a URL is opened in a browser, or pasted into the
  /// server field, see `invitation.dart`. Tests inject it.
  final SessionUrl? session;

  /// The overview of everything shared with a contact the app was opened at,
  /// `<context>/shared/` (issue #267).
  ///
  /// Defaults to what the app base says on the web (see [overviewUrl]) and to
  /// `null` everywhere else. Tests inject it.
  final OverviewUrl? overview;

  /// Opens another page keeping this one in the history, see [openPageUrl]:
  /// an album of the overview (issue #267). Tests inject it.
  final void Function(String url)? openPage;

  /// The location the app was opened at, read once at start-up (issue #88).
  ///
  /// Only one thing is read from it, and only on an ordinary start: the
  /// `?invitation=<reason>` a dead invitation address was redirected with, see
  /// [VAlbumAppState._readInvitationNotice]. Defaults to `Uri.base` on the web
  /// and to `null` everywhere else, where there is no document location at
  /// all. Tests inject it.
  final Uri? location;

  /// Rewrites the browser location without loading anything, see
  /// [rewritePageUrl].
  ///
  /// What removes the `?invitation=<reason>` from the location once it has
  /// been said, so that a reload or a bookmark does not repeat it. Tests
  /// inject it to read what the app wrote.
  final void Function(Uri uri)? rewriteLocation;

  /// Leaves the page the app runs in for another URL, see [leaveForUrl].
  ///
  /// The platform's own navigation by default: an accepted invitation leaves
  /// its session base for the ordinary one, and so does the refusal page of an
  /// invitation that died in the meantime (issue #88). Tests inject it.
  final void Function(String url)? openUrl;

  /// Where this browser keeps who it is on a personal share link (issue
  /// #202): `localStorage`/`sessionStorage` on the web, see
  /// `contact_session.dart`. Tests inject one to read what the app stored.
  final ContactCredentialStore? contactStore;

  /// Watchers of the router's [Navigator], beside the app's own.
  ///
  /// Empty in the app; a test installs a `NavigatorObserver` here to see what
  /// a navigation really does to the page stack — which is how it is checked
  /// that stepping to the next image pushes and replaces nothing (issue
  /// #105).
  final List<NavigatorObserver> navigatorObservers;

  /// The web app's offer to open the current place in the Android app
  /// (issue #275). Defaults to the platform's, see [OpenInAppOffer.platform];
  /// tests inject one with an Android browser's user agent.
  final OpenInAppOffer? openInApp;

  const VAlbumApp({
    super.key,
    this.client,
    this.settings,
    this.initialRoute,
    this.cache,
    this.offlineState,
    this.diagnostics,
    this.photoLibrary,
    this.backgroundScheduler,
    this.wakelock,
    this.deviceCodeScanner,
    this.session,
    this.overview,
    this.openPage,
    this.location,
    this.rewriteLocation,
    this.openUrl,
    this.contactStore,
    this.navigatorObservers = const [],
    this.openInApp,
  });

  @override
  State<VAlbumApp> createState() => VAlbumAppState();
}

/// The application state: which server the app talks to, and the router.
///
/// The server URL is the one moving part: the [settings] notify this state,
/// which then builds a new [VAlbumClient] over the same transport, hands it to
/// the [router] (dropping everything loaded from the old server) and publishes
/// it through the [VAlbumScope] the views take their client from. Nothing in
/// the app holds a client across that swap.
class VAlbumAppState extends State<VAlbumApp> {
  /// The server the app talks to, see [VAlbumApp.settings].
  late final ServerSettings settings = widget.settings ?? _defaultSettings();

  /// What this app has already seen, see [VAlbumApp.cache].
  late final OfflineCache cache = widget.cache ?? _defaultCache();

  /// Whether the app is showing a cached copy, see [OfflineState].
  late final OfflineState offlineState = widget.offlineState ?? OfflineState();

  /// The problems this app ran into, see [DiagnosticsLog].
  ///
  /// One per app, handed to every client it builds — a session client
  /// included — so that the diagnostics section of the settings shows all of
  /// it, whichever server a request went to.
  ///
  /// Kept in the store every engine of the app shares (a file on a device,
  /// see [defaultDiagnosticsStore]), so that it shows what a background run
  /// wrote as well — unless a test or an embedder drives this app, see
  /// [_defaultCache].
  late final DiagnosticsLog diagnostics = widget.diagnostics ??
      DiagnosticsLog(
        store: widget.client != null ? null : defaultDiagnosticsStore(),
      );

  /// Whether [offlineState] was created here and must be disposed.
  bool get _ownsOfflineState => widget.offlineState == null;

  /// The device's photo library, see [VAlbumApp.photoLibrary].
  late final PhotoLibrary photoLibrary =
      widget.photoLibrary ?? defaultPhotoLibrary();

  /// What keeps the screen awake while an upload runs, see [VAlbumApp.wakelock].
  late final Wakelock wakelock = widget.wakelock ??
      (widget.client != null ? const NoWakelock() : defaultWakelock());

  /// What reads a device code off the camera, see
  /// [VAlbumApp.deviceCodeScanner].
  late final DeviceCodeScanner deviceCodeScanner = widget.deviceCodeScanner ??
      (widget.client != null
          ? const NoDeviceCodeScanner()
          : defaultDeviceCodeScanner());

  /// The platform's periodic background execution, see
  /// [VAlbumApp.backgroundScheduler].
  late final BackgroundScheduler backgroundScheduler =
      widget.backgroundScheduler ?? _defaultScheduler();

  /// The scheduler used when the app is not told otherwise.
  ///
  /// An injected client means a test or an embedder drives this app; nothing
  /// of it may reach the device then, exactly as with the settings store and
  /// the cache, see [_defaultCache].
  BackgroundScheduler _defaultScheduler() => widget.client != null
      ? const UnavailableBackgroundScheduler(NoBackgroundSyncInApp())
      : defaultBackgroundScheduler();

  /// The camera-roll sync (issue #30), driven by the photo library and the
  /// current client.
  ///
  /// It uses the *current* client (a function, not a value): pointing the app
  /// at another server or signing in on this device swaps the client, and
  /// the next run must go to the new one. Nothing runs until the stored
  /// configuration says the user switched the sync on.
  late final CameraRollSync cameraRoll = CameraRollSync(
    store: settings.store,
    library: photoLibrary,
    clientOf: () => client,
    // Asked afresh before every run: the run uploads into the inbox the server
    // names (issue #226), and a guest has no space of their own to sync into,
    // which the run says instead of uploading (issue #54). Where the server
    // does not answer, the answer of [_syncCaller] stands in.
    callerOf: _askCaller,
    isOffline: () => offlineState.offline,
    scheduler: backgroundScheduler,
    connectivity: connectivity,
    // The same targets the start page and the settings show (issue #240):
    // a run that clears or follows one is seen there at once.
    targets: uploadTargets,
    // A file of the device (issue #299), unless a test or an embedder drives
    // this app, see [_defaultCache].
    hashCache: widget.client != null
        ? MemoryHashCache()
        : defaultHashCache(log: diagnostics),
    // On Android a run is handed to a foreground work, which goes on with the
    // screen off, and every run of the process meets the others in one relay
    // (issue #300); nothing of it where a test or an embedder drives this
    // app, exactly as with the scheduler.
    relay: widget.client != null ? null : defaultSyncRelay(),
    handover: defaultSyncHandover(backgroundScheduler),
    notifier: widget.client != null
        ? const NoSyncNotifier()
        : defaultSyncNotifier(log: diagnostics),
    // Every failure of a run, whichever server the client of the moment
    // talks to — and the one where there is no client at all.
    log: diagnostics,
  );

  /// Where new photos of this device go besides the inbox, per server
  /// (issue #240), kept in the same store as the camera-roll configuration.
  late final UploadTargets uploadTargets = UploadTargets(store: settings.store);

  /// The network the device is on, see [ConnectivitySource] (issue #36).
  ///
  /// An injected client means a test or an embedder drives this app; nothing
  /// of it may reach the device then, exactly as with the scheduler, see
  /// [_defaultScheduler].
  late final ConnectivitySource connectivity = widget.client != null
      ? const UnknownConnectivity()
      : defaultConnectivity(log: diagnostics);

  /// The cache used when the app is not told otherwise.
  ///
  /// An injected client means a test or an embedder drives this app; nothing
  /// of it may reach the device's file system then, exactly as with the
  /// settings store, see [_defaultSettings].
  OfflineCache _defaultCache() =>
      widget.client != null ? MemoryOfflineCache() : defaultOfflineCache();

  /// The transport every client of this app sends its requests over.
  late final http.Client _transport = widget.client?.httpClient ?? _own();

  /// Whether [_transport] was created here and must be closed on [dispose].
  bool _ownsTransport = false;

  http.Client _own() {
    _ownsTransport = true;
    return http.Client();
  }

  /// The client the app talks to the server with, `null` if none is set up.
  VAlbumClient? client;

  /// Where this browser keeps who it is on a personal link, see
  /// [VAlbumApp.contactStore].
  late final ContactCredentialStore contactStore = widget.contactStore ??
      (widget.client != null
          ? ContactCredentialStore.memory()
          : defaultContactCredentialStore());

  /// The contact credential a share session sends beside its token, `null`
  /// where this browser holds none for the link's space (issue #202).
  String? _contactCredential;

  /// What a personal link said it needs before it opens, `null` while it
  /// needs nothing — or the link is no personal one (issue #202).
  IdentifyRequired? _identify;

  /// The server's sentence to show over the identification card: a refusal
  /// that is more than "say who you are", or what a return from a provider
  /// was answered.
  String? _identifyMessage;

  /// Whether the return from a provider's sign-in was looked for: once per
  /// page load, the location being read only then.
  bool _signInReturned = false;

  /// The token session the app was opened at, see [VAlbumApp.session].
  late final SessionUrl? _session =
      widget.session ?? (widget.overview == null ? _detectSession() : null);

  /// The session the app was loaded at, read off the app base on the web.
  ///
  /// Read once, here, for the same reason the origin is (see
  /// [_defaultSettings]): the location changes while the app runs, and only
  /// the app base still says which token this is.
  static SessionUrl? _detectSession() => kIsWeb
      ? sessionUrl(
          Uri.base,
          basePath: appBasePath(
            Uri.base.path,
            WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          ),
        )
      : null;

  /// The overview the app was opened at, see [VAlbumApp.overview].
  late final OverviewUrl? _overviewAt =
      widget.overview ?? (widget.session == null ? _detectOverview() : null);

  /// The overview the app was loaded at, read off the app base on the web.
  static OverviewUrl? _detectOverview() => kIsWeb
      ? overviewUrl(
          Uri.base,
          basePath: appBasePath(
            Uri.base.path,
            WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          ),
        )
      : null;

  /// Whether the server said that the token of [_session] is neither a link
  /// nor an invitation after all, see [_confirmSession].
  bool _sessionAbandoned = false;

  /// The session this app runs in while it runs in one.
  SessionUrl? get session => _sessionAbandoned ? null : _session;

  /// The share link this session runs in, `null` in every other start.
  SessionUrl? get shareLink {
    var current = session;
    // An album of the overview is a link session too (issue #267).
    return current != null && current.isLink ? current : null;
  }

  /// The invitation this session runs in, `null` in every other start.
  SessionUrl? get invitation {
    var current = session;
    return current != null && current.isInvitation ? current : null;
  }

  /// What the server said the link is, `null` until `?type=auth` answered.
  ShareSession? shareSession;

  /// What the server said the invitation offers, `null` until `?type=auth`
  /// answered, see [_confirmSession].
  InvitationInfo? invitationInfo;

  /// Who the app talks to the server as, `null` while nobody said, see
  /// [CallerInfo].
  CallerInfo? caller;

  /// The server and token [caller] was asked about, so that the question is
  /// asked once per client and not once per rebuild.
  String? _callerAsked;

  /// What arrived from others, for a member (issue #268), see [NewsBell].
  final NewsBell newsBell = NewsBell();

  /// What the server is doing and failing at, for the indicator and the
  /// status page of a member (issue #305), see [StatusMonitor].
  late final StatusMonitor statusMonitor = StatusMonitor(store: settings.store);

  /// Whether [_syncNews] is due after the frame.
  bool _newsSyncDue = false;

  /// The client the bell asks: a member's own, never a link's, `null` where
  /// there is no bell (issue #268).
  VAlbumClient? get _newsClient {
    var current = client;
    if (current == null ||
        shareLink != null ||
        shareSession != null ||
        session != null ||
        !_readyForTheRouter ||
        (current.token ?? "").isEmpty ||
        (caller?.userName ?? "").isEmpty) {
      return null;
    }
    return current;
  }

  /// Attaches the bell to the client of a member, after the frame that
  /// changed who that is: attaching notifies the views showing the bell.
  void _syncNews() {
    if (_newsSyncDue) {
      return;
    }
    _newsSyncDue = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _newsSyncDue = false;
      if (mounted) {
        newsBell.attach(_newsClient);
        statusMonitor.attach(_newsClient);
      }
    });
  }

  /// Leaves the page for another URL, see [VAlbumApp.openUrl].
  late final void Function(String url) _openUrl = widget.openUrl ?? leaveForUrl;

  /// Opens a page keeping this one in the history, see [VAlbumApp.openPage].
  late final void Function(String url) _openPage =
      widget.openPage ?? openPageUrl;

  /// Rewrites the location without loading anything, see
  /// [VAlbumApp.rewriteLocation].
  late final void Function(Uri uri) _rewriteLocation =
      widget.rewriteLocation ?? ((uri) => rewritePageUrl(uri.toString()));

  /// The invitation somebody pasted into the first screen, `null` while none
  /// was (issue #91).
  ///
  /// The sibling of [invitation], which is an invitation the app was *opened*
  /// at: off the web there is no address bar to open one at, so it arrives in
  /// the one field of [FirstScreen] — and then does exactly what it does in a
  /// browser, the same welcome screen and the same join.
  ServerLocation? _pastedInvitation;

  /// What the server said the pasted invitation offers.
  InvitationInfo? _pastedInvitationInfo;

  /// The reason a dead invitation address sent this start here, `null` when
  /// none was named, when the reason is one this build does not know, or once
  /// the notice was dismissed (issue #88).
  String? _invitationNotice;

  /// What a member's sign-in with a provider came back with, `null` while
  /// none did or once it was dismissed (issue #233).
  String Function(AppLocalizations l10n)? _memberNotice;

  /// The exchange code a member's sign-in with a provider came back with to
  /// the application itself, `null` where none did (issue #233).
  String? _memberReturnCode;

  /// The name this device is stored under, read for a link session, which
  /// never loads the settings: a proof on the link that names a member signs
  /// this browser in under it, as a code redemption would (issue #233).
  String? _storedDeviceName;

  /// Whether this link session is being left for the member's own, after a
  /// proof on the link named a member (issue #233).
  bool _leavingForMember = false;

  /// Why the session cannot start, `null` while all is well.
  ///
  /// A `410` (expired, withdrawn, used up) is the reason this exists; every
  /// other failure of the start-up probe lands here too, so that a session
  /// never falls back to a page offering the server settings.
  VAlbumException? _shareRefusal;

  /// Whether the router may be built: what the app is waiting for is there.
  ///
  /// Two starts, and they wait for different things — which is the point:
  ///
  ///  * an ordinary start waits for the **device**: the stored server URL and
  ///    the stored token must be read before the first client is built, so it
  ///    waits for [ServerSettings.loaded];
  ///  * a link session waits for the **server**: the link names its own
  ///    server and carries its own token, so nothing of the device takes part
  ///    in it and `settings.loaded` is not asked at all — on a real device it
  ///    would never become true, because a link session never calls
  ///    [ServerSettings.load]. What it waits for is the `?type=auth` answer
  ///    that confirms the link, see [_confirmShareLink].
  ///
  /// A refused link session waits for nothing: it shows the plain page of
  /// [_startupScreen] instead of the app.
  bool get _readyForTheRouter {
    if (_shareRefusal != null || _identify != null) {
      return false;
    }
    if (invitation != null) {
      // An invitation opens no album: it ends in a sign-in and then leaves
      // this app base for the ordinary one, see [InvitationWelcomeScreen].
      return false;
    }
    if (shareLink != null) {
      return shareSession != null;
    }
    return settings.loaded;
  }

  VAlbumRouterDelegate? _router;

  /// The router state: which view the app shows, see [VAlbumRoute].
  ///
  /// Created with the first client; the app shows the settings screen while
  /// there is none.
  VAlbumRouterDelegate get router => _router ??= VAlbumRouterDelegate(
        client: client!,
        initialRoute: widget.initialRoute ?? ListingOrAlbumRoute.root,
        observers: widget.navigatorObservers,
        albumStacking: () => settings.albumStacking,
      );

  /// The settings used when the app is not told otherwise.
  ///
  /// With a client injected (tests, an embedder) that client names the default
  /// server and nothing is stored. Otherwise the value stored on the device
  /// wins over the platform default: on the web the origin the app was loaded
  /// from, on every other platform nothing — there the settings screen opens
  /// first instead of guessing a server.
  ServerSettings _defaultSettings() {
    var injected = widget.client;
    if (injected != null) {
      return ServerSettings(
        store: InMemorySettingsStore(),
        platformDefault: () => injected.dataUrl,
        loaded: true,
      );
    }
    // Derived once, here in `initState`: `Uri.base` is the document location,
    // and the location changes while the app runs (every navigation writes the
    // route into it). Read again later, the "origin" would be whatever album
    // the user is looking at, and the app would ask a data URL that does not
    // exist, see issue #35.
    var origin = kIsWeb ? _originDataUrl() : null;
    return ServerSettings(
      store: const PreferencesSettingsStore(),
      platformDefault: () => origin,
    );
  }

  /// The data URL derived from the origin the web app was loaded from.
  ///
  /// Unlike [VAlbumClient.fromOrigin], the data URL is derived from the app
  /// base rather than from the document location: with the path URL strategy
  /// the location is the *view*, not the directory the app was loaded from,
  /// see [appBasePath].
  static String _originDataUrl() => deriveDataUrl(
        Uri.base,
        isWeb: true,
        basePath: appBasePath(
          Uri.base.path,
          WidgetsBinding.instance.platformDispatcher.defaultRouteName,
        ),
      );

  /// The location the app was opened with, read once at start-up.
  ///
  /// The router app is built only once the stored settings have been read; by
  /// then the deep link the app was opened with must still be the one it
  /// starts at, so it is captured before anything is shown, see
  /// [_routeInformationProvider].
  late final RouteInformation _initialRouteInformation = RouteInformation(
    uri: widget.initialRoute != null
        ? routeToUri(widget.initialRoute!)
        : Uri.parse(
            WidgetsBinding.instance.platformDispatcher.defaultRouteName,
          ),
  );

  /// Hands the router the location the app was opened with, and the locations
  /// the browser's back and forward buttons produce afterwards.
  late final PlatformRouteInformationProvider _routeInformationProvider =
      PlatformRouteInformationProvider(
    // The place of an app link that arrived before the router existed
    // (issue #275), see [_showLinkedRoute].
    initialRouteInformation: _linkStart ?? _initialRouteInformation,
  );

  /// Builds a client for the given data URL over this app's transport.
  ///
  /// The client carries the token this device is signed in with, so
  /// that every request of the app identifies itself, see [ServerSettings].
  VAlbumClient clientFor(String dataUrl) => VAlbumClient(
        dataUrl: dataUrl,
        token: settings.token,
        log: diagnostics,
        // Names the cached copies of this device and is who the share dialog
        // leaves out of the people to share with, see issue #49.
        userName: settings.userName ?? "",
        httpClient: _transport,
        cache: cache,
        offlineState: offlineState,
      );

  @override
  void initState() {
    super.initState();
    // Both are read from the platform and must be read *now*, before anything
    // rewrites the location: the server the app was loaded from and the view
    // it was opened at, see [_defaultSettings] and [_initialRouteInformation].
    settings.addListener(_settingsChanged);
    _initialRouteInformation;
    _receiveAppLinks();
    var overview = _overviewAt;
    if (overview != null) {
      // The overview of what is shared (issue #267) asks the server itself,
      // see [SharedOverviewPage]; of the device it reads only the name a
      // member's proof signs in under, and whether this browser is a member
      // here already, who belongs at the space itself.
      settings.store.loadDeviceName().then((name) {
        if (mounted) {
          setState(() => _storedDeviceName = name);
        }
      }, onError: (_) {});
      var loaded = settings.loaded ? Future<void>.value() : settings.load();
      loaded.then((_) {
        if (mounted &&
            (settings.token ?? "").isNotEmpty &&
            settings.dataUrl == overview.dataUrl) {
          _openUrl(overview.appBase);
        }
      }, onError: (_) {});
      return;
    }
    _readInvitationNotice();
    _readMemberReturn();
    var opened = session;
    if (opened != null && opened.isLink) {
      _contactCredential = contactStore.read(opened.dataUrl);
      settings.store.loadDeviceName().then((name) {
        if (mounted) {
          setState(() => _storedDeviceName = name);
        }
      }, onError: (_) {});
    }
    _syncClient();
    if (session != null) {
      // A link session asks one question before it shows anything: is this
      // token a link, and what does it open? Nothing of the device takes part
      // in it — the settings are never *loaded* (no stored server URL, no
      // stored token), the camera roll never starts, and the router therefore
      // never waits for any of them, see [_readyForTheRouter]. Only a link
      // the server does not know falls back to the ordinary start, which
      // reads the device then, see [_confirmShareLink].
      _confirmSession();
      return;
    }
    // Before the first client is built: until this completes the app shows a
    // splash, see [build].
    var settingsLoaded =
        settings.loaded ? Future<void>.value() : settings.load();
    // App start-up is one of the sync's triggers; `start` does nothing at all
    // while the stored configuration says the sync is off. The sync starts
    // only once the server URL is known: otherwise its first run fails with
    // "no server configured" although one is stored on the device.
    // A run that uploaded something changed what waits in the inbox, and the
    // badge on the start page says how much (issue #226).
    cameraRoll.addListener(_cameraRollChanged);
    // What the engines of the app wrote before it started — a background run
    // while it was closed above all.
    unawaited(diagnostics.reload());
    settingsLoaded.then((_) => _finishMemberSignIn());
    settingsLoaded.then((_) => uploadTargets.load());
    settingsLoaded.then((_) => cameraRoll.load()).then((_) {
      if (mounted) {
        cameraRoll.start();
      }
    });
  }

  /// Reads the `?invitation=<reason>` of a redirected dead invitation address
  /// once, and takes it out of the location again (issue #88).
  ///
  /// Only on an ordinary start: inside a session the app base *is* the
  /// invitation, and nothing was redirected. Off the web there is no document
  /// location, so there is nothing to read and nothing to rewrite.
  ///
  /// The parameter is removed whatever it said — an unknown reason shows no
  /// notice, and leaving it in the location would make a reload or a bookmark
  /// carry a word this build cannot say.
  void _readInvitationNotice() {
    if (session != null) {
      return;
    }
    var location = widget.location ?? (kIsWeb ? Uri.base : null);
    if (location == null) {
      return;
    }
    var reason = location.queryParameters[invitationNoticeParameter];
    if (reason == null) {
      return;
    }
    var rest = Map<String, String>.from(location.queryParameters)
      ..remove(invitationNoticeParameter);
    _rewriteLocation(Uri(
      scheme: location.hasScheme ? location.scheme : null,
      userInfo: location.userInfo.isEmpty ? null : location.userInfo,
      host: location.host.isEmpty ? null : location.host,
      port: location.hasPort ? location.port : null,
      path: location.path,
      queryParameters: rest.isEmpty ? null : rest,
      fragment: location.fragment.isEmpty ? null : location.fragment,
    ));
    if (invitationNoticeText(platformMessages, reason, signedIn: false) !=
        null) {
      _invitationNotice = reason;
    }
  }

  /// Reads the `#oidc=<code>` a member's sign-in with a provider came back
  /// to the application with (issue #233), and takes it out of the location
  /// at once, so that a reload or a bookmark never carries it.
  void _readMemberReturn() {
    if (session != null) {
      return;
    }
    var location = widget.location ?? (kIsWeb ? Uri.base : null);
    var code = location == null ? null : oidcCodeOf(location);
    if (code == null) {
      return;
    }
    _rewriteLocation(withoutFragment(location!));
    _memberReturnCode = code;
  }

  /// Finishes a member's sign-in with a provider (issue #233), once the
  /// stored settings are read: on the sign-in form it signs this device in
  /// as the member, exactly as a redeemed code; in the member's own sign-in
  /// options it added the provider's address. Either is said in a banner, a
  /// refusal in the server's own words.
  Future<void> _finishMemberSignIn() async {
    var code = _memberReturnCode;
    _memberReturnCode = null;
    if (code == null) {
      return;
    }
    var pending = memberSignInStore.memberSignIn();
    memberSignInStore.dropMemberSignIn();
    String Function(AppLocalizations l10n) notice;
    if (pending == null) {
      // Nothing of a start is in this tab: said, never swallowed.
      notice = (l10n) => l10n.providerReturnUnknown;
    } else {
      // Finished at the server it was started at, which need not be the
      // saved one: the sign-in form may sign in at an address only typed.
      var dataUrl = pending.dataUrl;
      var speaker = clientFor(dataUrl);
      try {
        var answer = await (pending.adding ? speaker : speaker.withToken(null))
            .oidcExchange(OidcExchange(
          code: code,
          binding: pending.binding,
          deviceName: pending.deviceName,
        ));
        var member = answer.member;
        if (member != null) {
          if (settings.dataUrl != dataUrl) {
            // The device just became somebody's there: it belongs at that
            // server, as after an invitation.
            await settings.save(appBaseOf(dataUrl));
          }
          await settings.signedInAs(member.token, member.deviceName,
              userName: member.userName);
          notice = (l10n) => l10n.signInSucceeded;
        } else {
          notice = (l10n) => l10n.memberAddressAdded;
        }
      } on VAlbumException catch (refusal) {
        notice = (_) => refusal.message;
      } catch (error) {
        notice = (_) => "$error";
      }
    }
    if (mounted) {
      setState(() => _memberNotice = notice);
    }
  }

  /// The notice of [_invitationNotice] as it reads right now, `null` while
  /// there is none to show.
  ///
  /// Asked on every build rather than computed once: whether this device is
  /// signed in and under which name is answered by the stored settings and by
  /// the one `?type=auth` of [caller], and the latter arrives after the first
  /// frame.
  String? _invitationNoticeTextOf(AppLocalizations l10n) {
    var reason = _invitationNotice;
    if (reason == null) {
      return null;
    }
    var name = caller?.userName ?? "";
    if (name.isEmpty) {
      name = settings.userName ?? "";
    }
    return invitationNoticeText(
      l10n,
      reason,
      signedIn: (settings.token ?? "").isNotEmpty,
      userName: name,
    );
  }

  /// Puts the notice of a dead invitation address above whatever the ordinary
  /// start shows, see [_readInvitationNotice].
  ///
  /// The `builder` of both [MaterialApp]s of this app, so that the album and
  /// the sign-in screen carry it alike — and inside them, so that the banner
  /// is themed and laid out like everything else.
  Widget _withInvitationNotice(BuildContext context, Widget? child) =>
      _withBanners(context, child, emailOffer: false);

  /// The `builder` of the album app: the invitation notice, and in a contact
  /// session the offer "Add your e-mail" (issue #211, see `add_email.dart`).
  Widget _withSessionNotices(BuildContext context, Widget? child) {
    var emailOffer = _emailOfferShown;
    // One offer at a time: the sign-in options (issue #208) once the e-mail
    // address is settled.
    return _withBanners(context, child,
        emailOffer: emailOffer, signInOffer: !emailOffer && _signInOfferShown);
  }

  Widget _withBanners(
    BuildContext context,
    Widget? child, {
    required bool emailOffer,
    bool signInOffer = false,
  }) {
    var text = _invitationNoticeTextOf(AppLocalizations.of(context)!);
    var memberNotice = _memberNotice?.call(AppLocalizations.of(context)!);
    var below = child ?? const SizedBox.shrink();
    var openInApp = _openInAppShown;
    if (text == null &&
        memberNotice == null &&
        !emailOffer &&
        !signInOffer &&
        !openInApp) {
      return below;
    }
    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (text != null)
                MaterialBanner(
                  key: const Key("invitation-notice"),
                  content: Text(text),
                  leading: const Icon(Icons.info_outline),
                  actions: [
                    TextButton(
                      key: const Key("invitation-notice-dismiss"),
                      onPressed: () => setState(() => _invitationNotice = null),
                      child: Text(AppLocalizations.of(context)!.dismiss),
                    ),
                  ],
                ),
              if (memberNotice != null)
                MaterialBanner(
                  key: const Key("member-sign-in-notice"),
                  content: Text(memberNotice),
                  leading: const Icon(Icons.info_outline),
                  actions: [
                    TextButton(
                      key: const Key("member-sign-in-notice-dismiss"),
                      onPressed: () => setState(() => _memberNotice = null),
                      child: Text(AppLocalizations.of(context)!.dismiss),
                    ),
                  ],
                ),
              if (emailOffer)
                AddEmailBanner(
                  onAdd: _addEmail,
                  onDismiss: _dismissEmailOffer,
                ),
              if (signInOffer)
                SignInOfferBanner(
                  onOpen: _openSignInOffer,
                  onDismiss: _dismissSignInOffer,
                ),
              if (openInApp)
                OpenInAppBanner(
                  // The router moves on its own; the browser's back and
                  // forward buttons arrive through the provider.
                  routes: _router == null
                      ? null
                      : Listenable.merge([_router, _routeInformationProvider]),
                  appLink: _currentAppLink,
                  onDismiss: () => setState(_openInApp.dismiss),
                ),
            ],
          ),
        ),
        Expanded(child: below),
      ],
    );
  }

  /// The contact who added an e-mail address in this page load, so that the
  /// offer is gone before the next `?type=auth` says so (issue #211).
  String? _emailAddedFor;

  /// Whether the contact session offers to add an e-mail address: a contact
  /// without one, a server that can mail a code, and an offer this browser
  /// has not dismissed in this space, see [offersAddEmail].
  bool get _emailOfferShown {
    var share = shareSession;
    var link = session;
    var contact = share?.contact;
    return share != null &&
        link != null &&
        contact != null &&
        offersAddEmail(share.info) &&
        _emailAddedFor != contact.id &&
        !contactStore.emailOfferDismissed(link.dataUrl);
  }

  /// Whether the contact session offers its sign-in options (issue #208): a
  /// contact who set up nothing yet, and an offer this browser has not
  /// dismissed in this space, see [offersSignInOptions].
  bool get _signInOfferShown {
    var share = shareSession;
    var link = session;
    return share != null &&
        link != null &&
        offersSignInOptions(share.info) &&
        !contactStore.signInOfferDismissed(link.dataUrl);
  }

  /// "Not now" on the offer of the sign-in options: not shown again here.
  void _dismissSignInOffer() {
    var link = session;
    if (link == null) {
      return;
    }
    setState(() => contactStore.dismissSignInOffer(link.dataUrl));
  }

  /// "Set up" on the offer: the sign-in options, on the album app's own
  /// navigator. Opened once is answered: the offer is not shown again.
  Future<void> _openSignInOffer() async {
    var navigatorContext = router.navigatorKey.currentContext;
    if (navigatorContext == null) {
      return;
    }
    _dismissSignInOffer();
    await _openSignInOptions(navigatorContext);
  }

  /// "Not now": the offer is not shown again in this browser and space.
  void _dismissEmailOffer() {
    var link = session;
    if (link == null) {
      return;
    }
    setState(() => contactStore.dismissEmailOffer(link.dataUrl));
  }

  /// Opens the dialog adding an e-mail address, on the album app's own
  /// navigator: the banner stands above it.
  Future<void> _addEmail() async {
    var navigatorContext = router.navigatorKey.currentContext;
    var sessionClient = client;
    var contact = shareSession?.contact;
    if (navigatorContext == null || sessionClient == null || contact == null) {
      return;
    }
    var answer =
        await addEmail(context: navigatorContext, client: sessionClient);
    if (answer == null || !mounted) {
      return;
    }
    setState(() => _emailAddedFor = contact.id);
    // A recognised contact keeps their credential (the server answers none);
    // should it answer one, it is kept like any other.
    if (answer.credential.isNotEmpty) {
      _credentialArrived(answer);
    }
    if (navigatorContext.mounted) {
      ScaffoldMessenger.maybeOf(navigatorContext)?.showSnackBar(SnackBar(
        key: const Key("add-email-done"),
        content: Text(AppLocalizations.of(navigatorContext)!.addEmailDone),
      ));
    }
  }

  /// Asks the server once what the token in the app base really is.
  ///
  /// `?type=auth` answers an [AuthInfo.share] for a link caller, an
  /// [AuthInfo.invitation] for somebody holding an invitation and nothing for
  /// anybody else, so the one answer decides between three starts:
  ///
  ///  * what the URL said it is — the session is confirmed and the app runs
  ///    inside the link ([ShareSessionScope]) or shows the welcome screen of
  ///    the invitation ([InvitationWelcomeScreen]);
  ///  * neither — the token in the URL is not a session of this server. A
  ///    share link the server does not know — deleted, which since issue #217
  ///    is the same as never made, or of another server — is a link that is
  ///    not valid, and the visitor is told so on the plain page of a gone
  ///    link; an invitation address is abandoned and the app starts as it
  ///    always does, from the settings of this device;
  ///  * a refusal — a `410` for a link or an invitation that expired, was
  ///    withdrawn or was used up, and every other failure, which becomes the
  ///    plain page of [_startupScreen].
  Future<void> _confirmSession() async {
    var link = session!;
    if (link.isLink) {
      await _returnFromSignIn(link);
      if (!mounted || _leavingForMember) {
        return;
      }
    }
    if (_leavingForMember) {
      return;
    }
    var probe = client!;
    AuthInfo answer;
    try {
      answer = await probe.authInfo();
    } on VAlbumException catch (refusal) {
      if (mounted) {
        var needs = refusal.identify;
        setState(() {
          if (needs != null && link.isLink) {
            // A personal link that does not know who is asking: the
            // identification card, see `identify_view.dart` (issue #202).
            _identify = needs;
            // "Say who you are" is what the card itself says; anything more
            // (a link not sent to this contact) in the server's own words.
            _identifyMessage ??= refusal.status == 401 ? null : refusal.message;
          } else {
            _shareRefusal = refusal;
          }
        });
      }
      return;
    } catch (error) {
      if (mounted) {
        setState(() => _shareRefusal = VAlbumException("$error"));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (link.isInvitation) {
      var offered = answer.invitation;
      if (offered == null) {
        _abandonSession();
        return;
      }
      setState(() => invitationInfo = offered);
      return;
    }
    if (answer.overview) {
      // A contact's own link to the overview of what is shared with them,
      // recognised (issue #267): the overview is where it leads.
      _leavingForMember = true;
      _openUrl(link.overviewAddress);
      return;
    }
    var share = answer.share;
    if (share == null) {
      // No link of this server: deleted (issue #217) or never made, which a
      // visitor cannot tell apart and need not. The server says nothing
      // about a token it does not know, so the sentence is the app's own.
      setState(() => _shareRefusal = VAlbumException(
            platformMessages.shareLinkNotValid,
            status: 410,
          ));
      return;
    }
    setState(() {
      _identify = null;
      _identifyMessage = null;
      shareSession = ShareSession(
        url: link,
        info: share,
        writeAllowed: answer.writeAllowed,
        onSwitchPerson: share.contact == null ? null : _signOutAndSwitch,
        onSignOutOthers: share.contact == null ? null : _signOutOthers,
        onSignInOptions: share.contact == null ? null : _openSignInOptions,
        onOverview: share.contact == null ? null : _toOverview,
      );
    });
  }

  /// "All shared with you" (issue #267): the overview of the contact's
  /// space, a page of its own; the browser's back button returns here.
  void _toOverview(BuildContext context) => _openPage(session!.overviewAddress);

  /// "Sign-in options…" (issue #208): the contact of this session sets up or
  /// removes an authenticator app; what changed is kept in the session.
  Future<void> _openSignInOptions(BuildContext context) async {
    var current = shareSession;
    var speaker = client;
    var signIns = current?.info.signIns;
    if (current == null || speaker == null || signIns == null) {
      return;
    }
    var answer = await showSignInOptions(
        context: context, client: speaker, signIns: signIns);
    if (answer == null || !mounted) {
      return;
    }
    current.info.signIns = answer;
    setState(() => shareSession = _sameSession(current));
  }

  /// The same session again, for a change of its [ShareSession.info] to be
  /// seen by the widgets that read it.
  ShareSession _sameSession(ShareSession current) => ShareSession(
        url: current.url,
        info: current.info,
        writeAllowed: current.writeAllowed,
        onSwitchPerson: current.onSwitchPerson,
        onSignOutOthers: current.onSignOutOthers,
        onSignInOptions: current.onSignInOptions,
        onOverview: current.onOverview,
      );

  /// "Also signed in on n other browsers — sign out others" (issue #203):
  /// the contact of this session signs out every other browser, which limits
  /// a forwarded link opened before the real recipient. Said in a snack bar,
  /// a refusal in the server's own words.
  Future<void> _signOutOthers(BuildContext context) async {
    var messenger = ScaffoldMessenger.maybeOf(context);
    var l10n = AppLocalizations.of(context)!;
    var current = shareSession;
    var speaker = client;
    if (current == null || speaker == null) {
      return;
    }
    var done = await writeAction(context, () => speaker.endOtherSessions());
    if (done == null || !mounted) {
      return;
    }
    current.info.otherSessions = 0;
    setState(() => shareSession = _sameSession(current));
    messenger?.showSnackBar(SnackBar(content: Text(l10n.otherSessionsEnded)));
  }

  /// Finishes a sign-in with a provider of OpenID Connect that came back to
  /// this link as `<link base>#oidc=<code>` (issue #200), before the link is
  /// asked who this is.
  ///
  /// The code is taken out of the address at once, so that a reload or a
  /// bookmark never carries it, and exchanged with the binding the start
  /// kept in this tab. A refusal is said over the card the link answers next.
  Future<void> _returnFromSignIn(SessionUrl link) async {
    if (_signInReturned) {
      return;
    }
    _signInReturned = true;
    var location = widget.location ?? (kIsWeb ? Uri.base : null);
    var code = location == null ? null : oidcCodeOf(location);
    if (code == null) {
      return;
    }
    _rewriteLocation(withoutFragment(location!));
    var pending = contactStore.pendingSignIn(link.dataUrl);
    contactStore.dropSignIn(link.dataUrl);
    if (pending == null) {
      return;
    }
    try {
      var answer = await client!.oidcExchange(
        OidcExchange(
          code: code,
          binding: pending.binding,
          // Should the address be a member's, the device they get (#233).
          deviceName: pending.deviceName,
        ),
      );
      _credentialArrived(answer, remember: pending.remember);
    } on VAlbumException catch (refusal) {
      _identifyMessage = refusal.message;
    } catch (error) {
      _identifyMessage = "$error";
    }
  }

  /// Keeps a credential the server answered and asks the link again as that
  /// contact (issue #202).
  void _credentialArrived(ContactCredential answer, {bool? remember}) {
    var member = answer.member;
    if (member != null) {
      _becameMember(member);
      return;
    }
    var link = session!;
    var credential = answer.credential;
    if (credential.isNotEmpty) {
      contactStore.write(link.dataUrl, credential,
          remember: remember ?? answer.remember);
      _contactCredential = credential;
    }
    _syncClient();
  }

  /// The identification card answered a credential: open the link as that
  /// contact.
  void _identified(ContactCredential answer) {
    if (answer.member != null) {
      _credentialArrived(answer);
      return;
    }
    setState(() {
      _identifyMessage = null;
      _credentialArrived(answer);
    });
    _confirmSession();
  }

  /// A proof on the link named a member (issue #233): one identity, so this
  /// browser is signed in as that member — the device stored exactly as a
  /// redeemed code stores it — and leaves the link for the member's own
  /// application, where whatever the link shares is theirs to open as a
  /// member.
  Future<void> _becameMember(PairResponse member) async {
    var link = session!;
    _leavingForMember = true;
    await settings.save(link.appBase);
    await settings.signedInAs(member.token, member.deviceName,
        userName: member.userName);
    _openUrl(link.appBase);
  }

  /// A sign-in through a provider leaves the page: keep what its return
  /// needs, then go (issue #200).
  void _signInStarted(OidcStarted started, bool remember, String deviceName) {
    contactStore.keepSignIn(
      session!.dataUrl,
      PendingSignIn(
          binding: started.binding, remember: remember, deviceName: deviceName),
    );
    _openUrl(started.url);
  }

  /// "Not you? Switch person" in the menu of a contact's session: signs this
  /// browser out on the server, then forgets the credential (issue #202).
  ///
  /// The server first, or the session it keeps for this browser would count
  /// as "another browser" of the contact for as long as it lives, reachable
  /// by nobody. Where the server refuses or cannot be reached, the credential
  /// is forgotten all the same — the visitor is never stuck — and the
  /// refusal is said in the server's own words over the card.
  Future<void> _signOutAndSwitch(BuildContext context) async {
    var speaker = client;
    String? refusal;
    if (speaker != null) {
      try {
        await speaker.endOwnSession();
      } on VAlbumException catch (error) {
        refusal = error.message;
      } catch (error) {
        refusal = "$error";
      }
    }
    if (!mounted) {
      return;
    }
    _switchPerson();
    if (refusal != null) {
      var said = refusal;
      // The card is shown by the app before the router, whose messenger is
      // a different one than the menu's.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _preRouterMessenger.currentState
            ?.showSnackBar(SnackBar(content: Text(said)));
      });
    }
  }

  /// The messenger of the app before the router, see [_beforeTheRouter].
  final GlobalKey<ScaffoldMessengerState> _preRouterMessenger =
      GlobalKey<ScaffoldMessengerState>();

  /// "Not you? Switch person": forgets who this browser is for the link's
  /// space and asks the link again, which then shows the card (issue #202).
  ///
  /// Alone where the server has just refused the credential (the card, the
  /// page of a link that is gone): there is no live session left to end
  /// through this link.
  void _switchPerson() {
    var link = session!;
    contactStore.clear(link.dataUrl);
    setState(() {
      _contactCredential = null;
      shareSession = null;
      _shareRefusal = null;
      _identify = null;
      _identifyMessage = null;
      _syncClient();
    });
    _confirmSession();
  }

  /// The token in the app base is no session of this server: start as usual.
  ///
  /// Without a word — a URL that is not a link and not an invitation is a URL
  /// like any other, and the device's own library is what lies behind it.
  void _abandonSession() {
    setState(() {
      _sessionAbandoned = true;
      _syncClient();
    });
    // The ordinary start, now that this is an ordinary session.
    var settingsLoaded =
        settings.loaded ? Future<void>.value() : settings.load();
    settingsLoaded.then((_) {
      if (mounted) {
        setState(_syncClient);
      }
    });
  }

  /// Stores what the accepted invitation answered: this server, and the token
  /// this device is signed in with from now on, see issue #52.
  ///
  /// Exactly what a sign-in with a code stores, and stored through
  /// the same [ServerSettings]: what came out of an invitation is an ordinary
  /// device token. The invitation token itself is written nowhere.
  Future<void> _invitationAccepted(PairResponse answer) async {
    await settings.save(invitation!.appBase);
    await settings.signedInAs(
      answer.token,
      answer.deviceName,
      userName: answer.userName,
    );
  }

  @override
  void dispose() {
    settings.removeListener(_settingsChanged);
    _appLinks?.dispose();
    cameraRoll.removeListener(_cameraRollChanged);
    cameraRoll.dispose();
    uploadTargets.dispose();
    connectivity.dispose();
    if (widget.photoLibrary == null) {
      photoLibrary.dispose();
    }
    _router?.dispose();
    newsBell.dispose();
    statusMonitor.dispose();
    if (widget.settings == null) {
      settings.dispose();
    }
    if (_ownsTransport) {
      _transport.close();
    }
    if (_ownsOfflineState) {
      offlineState.dispose();
    }
    _routeInformationProvider.dispose();
    _preRouter?.dispose();
    super.dispose();
  }

  /// The server changed: swap the client and reload what is shown.
  ///
  /// Inside a link session [_syncClient] ignores the settings entirely, so a
  /// store that answers late (or a screen that was left open in another tab)
  /// can never take the session's client away from it.
  void _settingsChanged() => setState(() {
        _syncClient();
        _followAppLink();
      });

  // ## Opening an app link (issue #275)

  /// Receives the `valbum:` links of the platform, see [AppLinkReceiver].
  AppLinkReceiver? _appLinks;

  /// The link received and not yet opened, `null` while there is none.
  AppLink? _pendingLink;

  /// Whether the [_pendingLink] was offered — the first screen filled in, or
  /// the question asked: a server saved then that is not the link's is the
  /// person's choice, and the link is let go.
  bool _linkOffered = false;

  /// The page connecting to the server of the [_pendingLink], while open.
  Route<void>? _pairingRoute;

  /// The location of the place of a link opened before the router existed.
  RouteInformation? _linkStart;

  /// Starts receiving links, and takes the one the app was started with —
  /// off the web, where Flutter's deep linking hands it over as the initial
  /// route. A browser is never opened at a `valbum:` link.
  void _receiveAppLinks() {
    if (kIsWeb) {
      return;
    }
    _appLinks = AppLinkReceiver(_appLinkReceived);
    var opened = Uri.tryParse(
        WidgetsBinding.instance.platformDispatcher.defaultRouteName);
    if (opened != null && isAppLink(opened)) {
      _pendingLink = parseAppLink(opened);
      _followAppLink();
    }
  }

  /// A link arrived while the app runs. One that names no server opens
  /// nothing.
  void _appLinkReceived(Uri uri) {
    var link = parseAppLink(uri);
    if (link == null || !mounted) {
      return;
    }
    setState(() {
      _closePairing();
      _pendingLink = link;
      _linkOffered = false;
      _followAppLink();
    });
  }

  /// Opens the [_pendingLink] where the app can: at once on the server it is
  /// connected to; on the first screen, filled in, where it is connected to
  /// none; after the question "Connect to …?" where it is connected to
  /// another one. Never inside a link session, and never before the stored
  /// server is read.
  void _followAppLink() {
    var link = _pendingLink;
    if (link == null || !settings.loaded || session != null) {
      return;
    }
    var dataUrl = settings.dataUrl;
    if (dataUrl != null && sameServer(appBaseOf(dataUrl), link.serverUrl)) {
      _pendingLink = null;
      _linkOffered = false;
      _closePairing();
      _showLinkedRoute(link.route);
      return;
    }
    if (_linkOffered) {
      _pendingLink = null;
      _linkOffered = false;
      return;
    }
    _linkOffered = true;
    if (dataUrl != null) {
      _askToConnect(link, appBaseOf(dataUrl));
    }
  }

  /// Shows [route]: through the router where it exists, as the location it
  /// starts at where it does not yet.
  void _showLinkedRoute(VAlbumRoute route) {
    var current = _router;
    if (current != null) {
      current.go(route);
    } else {
      _linkStart = RouteInformation(uri: routeToUri(route));
    }
  }

  /// "Connect to <host>?", and on "Connect" the sign-in at that server.
  Future<void> _askToConnect(AppLink link, String current) async {
    await WidgetsBinding.instance.endOfFrame;
    var context = _router?.navigatorKey.currentContext ??
        _preRouter?.navigatorKey.currentContext;
    if (context == null || !context.mounted || _pendingLink != link) {
      return;
    }
    var connect = await askToConnect(context, link: link, current: current);
    if (!mounted || !context.mounted || _pendingLink != link) {
      return;
    }
    if (!connect) {
      _pendingLink = null;
      _linkOffered = false;
      return;
    }
    var page = MaterialPageRoute<void>(
      builder: (_) => ServerPairingPage(
        settings: settings,
        clientFor: clientFor,
        server: serverLocationOf(link.serverUrl),
      ),
    );
    _pairingRoute = page;
    Navigator.of(context).push(page).then((_) {
      if (_pairingRoute == page) {
        // Left without connecting: the link is let go.
        _pairingRoute = null;
        if (_pendingLink == link) {
          _pendingLink = null;
          _linkOffered = false;
        }
      }
    });
  }

  /// Takes the page of [_askToConnect] away, once it did its work.
  void _closePairing() {
    var page = _pairingRoute;
    _pairingRoute = null;
    if (page != null && page.isActive) {
      page.navigator?.removeRoute(page);
    }
  }

  /// The offer "Open in app" of this browser, see [VAlbumApp.openInApp].
  late final OpenInAppOffer _openInApp =
      widget.openInApp ?? OpenInAppOffer.platform();

  /// Whether the web app offers "Open in app" now, see [offersOpenInApp]:
  /// never in a link session.
  bool get _openInAppShown =>
      (client?.dataUrl ?? settings.dataUrl) != null &&
      _openInApp.shows(linkSession: session != null || _overviewAt != null);

  /// The `valbum:` link of the place shown now.
  Uri _currentAppLink() => appLinkFor(
        client?.dataUrl ?? settings.dataUrl!,
        _router?.currentConfiguration ??
            parseRoute(_initialRouteInformation.uri),
      );

  void _syncClient() {
    var link = session;
    if (link != null) {
      // A link names its own server: neither the stored server URL nor the
      // stored device token is consulted, and the session's token is never
      // written to the store. Nothing is cached either — a visitor's session
      // leaves nothing on the device it was opened on.
      // An album of the overview carries no token: the link's id beside the
      // contact credential opens it (issue #267).
      var token = link.isSharedAlbum ? null : link.token;
      var shared = link.isSharedAlbum ? link.token : null;
      if (client?.dataUrl == link.dataUrl &&
          client?.token == token &&
          client?.shared == shared &&
          client?.contact == _contactCredential) {
        return;
      }
      var sessionClient = VAlbumClient(
        dataUrl: link.dataUrl,
        token: token,
        shared: shared,
        // Who this browser is on a personal link, beside the link's token and
        // never instead of it, see `contact_session.dart`.
        contact: _contactCredential,
        httpClient: _transport,
        offlineState: offlineState,
        log: diagnostics,
      );
      client = sessionClient;
      _router?.client = sessionClient;
      // Nothing of the device takes part in a session, the caller question
      // included: a link caller is nobody and an invitation holder is not a
      // user yet, see [_syncCaller].
      return;
    }
    var dataUrl = settings.dataUrl;
    if (dataUrl == null) {
      client = null;
      _syncCaller();
      return;
    }
    if (client?.dataUrl == dataUrl && client?.token == settings.token) {
      return;
    }
    var next = clientFor(dataUrl);
    client = next;
    _syncCaller();
    // Drops every resource and scroll offset of the previous server and
    // re-runs the load of the current route.
    _router?.client = next;
    // A server or token that changed is a reason to sync again: what the
    // previous server refused, the new one (or the sign-in) may accept.
    if (cameraRoll.loaded && cameraRoll.config.enabled) {
      cameraRoll.trigger();
    }
  }

  /// Asks the server who this device is signed in as, once per client.
  ///
  /// The rights the server sends with every folder say what may be done
  /// *there*; the role says what this caller is, which is the one thing a
  /// folder answer does not carry — a guest holds every right in their own
  /// root and may still put no photo into it, see [CallerInfo]. One question
  /// per client, never one per folder.
  ///
  /// Only for a signed-in device: an anonymous caller has no role, so nothing
  /// is asked and nothing is published. A server that does not answer leaves
  /// the caller unknown, and the app behaves exactly as it did before the
  /// question existed.
  void _syncCaller() {
    var current = client;
    var token = current?.token ?? "";
    var asked = current == null ? null : "${current.dataUrl}|$token";
    if (asked == _callerAsked) {
      return;
    }
    _callerAsked = asked;
    caller = null;
    settings.forgetAuthMode();
    if (current != null && token.isEmpty && signInInBrowser()) {
      // Whether anybody can sign in here, for the menu's "Sign in" (issue
      // #348): the browser offers none at a server without authentication.
      // The app always offers it, as the way to another server too.
      current.authInfo().then((info) {
        if (mounted && _callerAsked == asked) {
          settings.authMode = info.mode;
        }
      }).catchError((Object _) {
        // Not known: "Sign in" is offered.
      });
    }
    if (current == null || token.isEmpty) {
      return;
    }
    current.authInfo().then((info) {
      if (mounted && _callerAsked == asked) {
        setState(() => caller = CallerInfo.of(info));
        // A token the server does not know is answered as an anonymous
        // caller: the menus then offer the sign-in, which replaces it,
        // rather than settings that can do nothing for it (issue #348).
        settings.tokenRefused = info.deviceName.isEmpty;
      }
    }).catchError((Object _) {
      // The server did not say; the caller stays unknown, see [CallerInfo].
    });
  }

  /// Who the current client is, asked of the server now, for a camera-roll
  /// run (issue #226): the inbox it uploads into is the server's word.
  ///
  /// A signed-in caller's answer is published as well, so the badge follows.
  Future<CallerInfo?> _askCaller() async {
    var current = client;
    if (current == null) {
      return caller;
    }
    try {
      var asked = CallerInfo.of(await current.authInfo());
      if (mounted && current == client && (current.token ?? "").isNotEmpty) {
        if (asked != caller) {
          setState(() => caller = asked);
        }
      }
      return asked;
    } catch (_) {
      return caller;
    }
  }

  /// Asks the server again who this device is, for the count of the inbox
  /// badge (issue #226), see [CallerInfo.refresh].
  ///
  /// Only for a signed-in device, exactly as [_syncCaller]: an anonymous
  /// caller is not named and shows no badge.
  void _refreshCaller() {
    var current = client;
    if (current == null || (current.token ?? "").isEmpty) {
      return;
    }
    var asked = _callerAsked;
    current.authInfo().then((info) {
      if (!mounted || _callerAsked != asked) {
        return;
      }
      var next = CallerInfo.of(info);
      if (next != caller) {
        setState(() => caller = next);
      }
    }).catchError((Object _) {
      // The badge keeps what it said; the next question may be answered.
    });
  }

  /// The camera-roll sync's status changed, see [_refreshCaller].
  DateTime? _lastSyncSeen;

  void _cameraRollChanged() {
    var status = cameraRoll.status;
    var success = status.lastSuccess;
    if (success == null || success == _lastSyncSeen) {
      return;
    }
    _lastSyncSeen = success;
    if (status.lastStored > 0) {
      _refreshCaller();
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncNews();
    return OfflineScope(
      state: offlineState,
      cache: cache,
      child: CameraRollScope(
        sync: cameraRoll,
        child: PhotoLibraryScope(
          library: photoLibrary,
          child: WakelockScope(
            wakelock: wakelock,
            child: DeviceCodeScannerScope(
              scanner: deviceCodeScanner,
              child: ServerSettingsScope(
                settings: settings,
                clientFor: clientFor,
                diagnostics: diagnostics,
                // Published around the whole app: every view asks whether it is
                // inside a link, see [ShareSession.of], and who is calling, see
                // [CallerInfo.maybeOf].
                child: ShareSessionScope(
                  session: shareSession,
                  child: CallerScope(
                    caller: caller,
                    refresh: _refreshCaller,
                    // The bell of a member, see issue #268.
                    child: NewsScope(
                      bell: newsBell,
                      child: StatusScope(
                        monitor: statusMonitor,
                        // A share link never sets a target (issue #240): inside
                        // a session there is no server of the device's own.
                        child: UploadTargetScope(
                          targets: uploadTargets,
                          client: session == null ? client : null,
                          child: _overviewAt != null
                              ? _overviewApp(_overviewAt!)
                              : _readyForTheRouter && client != null
                                  ? _albumApp(client!)
                                  : _beforeTheRouter(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The app before its router exists: the splash, or the server setup.
  ///
  /// A [MaterialApp.router] with a delegate that has no configuration at all,
  /// and that is the point: the root [Navigator] of a plain [MaterialApp]
  /// reports its route to the engine, which on the web rewrites the browser
  /// location to the app base. The deep link the app was opened with would be
  /// gone before the router ever saw it, see issue #35. A delegate whose
  /// `currentConfiguration` is `null` reports nothing, and the screen still
  /// gets a [Navigator] of its own for its dialogs.
  ///
  /// One delegate for both screens, kept across rebuilds: it holds the
  /// [Navigator] the settings screen lives in, and re-creating that would
  /// throw away what the user has typed.
  Widget _beforeTheRouter() => MaterialApp.router(
        scaffoldMessengerKey: _preRouterMessenger,
        onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: resolveAppLocale,
        theme: appTheme(),
        darkTheme: appTheme(brightness: Brightness.dark),
        builder: _withInvitationNotice,
        routerDelegate: _preRouter ??= SilentRouterDelegate(_startupScreen),
      );

  /// The overview of what is shared with a contact (issue #267): a page of its
  /// own, without the album app's router — it has no routes; each album is a
  /// page of its own at `<context>/shared/<link id>/`.
  Widget _overviewApp(OverviewUrl overview) => MaterialApp.router(
        onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        localeListResolutionCallback: resolveAppLocale,
        theme: appTheme(),
        darkTheme: appTheme(brightness: Brightness.dark),
        routerDelegate: _preRouter ??= SilentRouterDelegate(
          (context) => SharedOverviewPage(
            overview: overview,
            clientOf: (credential, shared) => VAlbumClient(
              dataUrl: overview.dataUrl,
              contact: credential,
              shared: shared,
              httpClient: _transport,
              offlineState: offlineState,
              log: diagnostics,
            ),
            contactStore: contactStore,
            openPage: _openPage,
            openUrl: _openUrl,
            onMember: (member) => _overviewMember(overview, member),
            location: widget.location ?? (kIsWeb ? Uri.base : null),
            rewriteLocation: _rewriteLocation,
            deviceName: settings.deviceName ?? _storedDeviceName,
          ),
        ),
      );

  /// A proof at the overview named a member (issue #233): this browser is
  /// signed in as them and leaves for the space's own application.
  Future<void> _overviewMember(
      OverviewUrl overview, PairResponse member) async {
    await settings.save(overview.appBase);
    await settings.signedInAs(member.token, member.deviceName,
        userName: member.userName);
    _openUrl(overview.appBase);
  }

  /// The delegate of the screens shown before the router, see
  /// [_beforeTheRouter].
  SilentRouterDelegate? _preRouter;

  /// The splash while the stored server URL is being read, the server setup
  /// once it turns out that no server is configured.
  Widget _startupScreen(BuildContext context) {
    var needs = _identify;
    var link = shareLink;
    if (needs != null && link != null && client != null) {
      return IdentifyScreen(
        key: ValueKey(needs),
        client: client!,
        session: link,
        identify: needs,
        message: _identifyMessage,
        onCredential: _identified,
        onSignInStarted: _signInStarted,
        onSwitchPerson: _contactCredential == null ? null : _switchPerson,
        deviceName: settings.deviceName ?? _storedDeviceName,
      );
    }
    var refusal = _shareRefusal;
    if (refusal != null) {
      // A link that is gone says so and offers nothing else: there is no
      // server to configure and no device to sign in, see issue #51. An
      // invitation that died between the page load and the probe is the one
      // exception: this browser may be signed in here already, so it is
      // offered the ordinary start page of the very same server (issue #88).
      var invite = invitation;
      return ShareGoneScreen(
        message: refusal.message,
        onContinue: invite == null ? null : () => _openUrl(invite.appBase),
        // A contact shut out, or a link replaced, on a tablet somebody else
        // may be holding: the way to be somebody else (issue #202).
        onSwitchPerson: shareLink != null && _contactCredential != null
            ? _switchPerson
            : null,
        // An album of the overview that is gone leads back to it (#267).
        onOverview: shareLink != null && shareLink!.isSharedAlbum
            ? () => _openUrl(shareLink!.overviewAddress)
            : null,
      );
    }
    var invite = invitation;
    if (invite != null) {
      var offered = invitationInfo;
      if (offered == null) {
        // The invitation is being read; nothing of the device belongs on the
        // screen until the server has said who invited, see [_confirmSession].
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return InvitationWelcomeScreen(
        client: client!,
        info: offered,
        token: invite.token,
        appBase: invite.appBase,
        onJoined: _invitationAccepted,
        openUrl: _openUrl,
        // An invitation that died between the welcome and the "Join" is gone
        // exactly as one that was dead on arrival, and says the same thing.
        onGone: (message) => setState(
          () => _shareRefusal = VAlbumException(message, status: 410),
        ),
      );
    }
    if (shareLink != null) {
      // The link is being confirmed; the device has nothing to say here, so
      // the settings screen is not a possible outcome, see [_readyForTheRouter].
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!settings.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    var pasted = _pastedInvitation;
    if (pasted != null && _pastedInvitationInfo != null) {
      // An invitation typed or pasted into the first screen does what one
      // clicked in a browser does, see [FirstScreen] and issue #91.
      return InvitationWelcomeScreen(
        client: clientFor(pasted.dataUrl).withToken(pasted.invitation),
        info: _pastedInvitationInfo!,
        token: pasted.invitation,
        appBase: pasted.serverUrl,
        onJoined: (answer) => _pastedInvitationAccepted(pasted, answer),
        // There is no page to leave off the web: what "continue" does here is
        // let go of the invitation, and the app runs on with the server and
        // the token the join just stored.
        openUrl: (_) => setState(() {
          _pastedInvitation = null;
          _pastedInvitationInfo = null;
          _syncClient();
        }),
        onGone: (message) => setState(() {
          _pastedInvitation = null;
          _pastedInvitationInfo = null;
          _invitationNotice = message;
        }),
      );
    }
    if (!kIsWeb) {
      // Off the web the app has to be told where the album is, and the one
      // field takes an address, an invitation link or a scanned code
      // (issue #91). A browser never gets here: its origin is its server.
      return FirstScreen(
        // A link to open in the app names its server (issue #275).
        key: ValueKey(_pendingLink?.serverUrl),
        initialServer: _pendingLink?.serverUrl,
        settings: settings,
        clientFor: clientFor,
        onInvited: (location, info) => setState(() {
          _pastedInvitation = location;
          _pastedInvitationInfo = info;
        }),
      );
    }
    return ServerSettingsScreen(
      settings: settings,
      clientFor: clientFor,
      diagnostics: diagnostics,
      closable: false,
    );
  }

  /// Stores what an invitation from the first screen answered (issue #91).
  ///
  /// The same store a link session writes, see [_invitationAccepted]: the
  /// plain server of the invitation, and the device token it handed out.
  Future<void> _pastedInvitationAccepted(
    ServerLocation location,
    PairResponse answer,
  ) async {
    await settings.save(location.serverUrl);
    await settings.signedInAs(
      answer.token,
      answer.deviceName,
      userName: answer.userName,
    );
  }

  Widget _albumApp(VAlbumClient client) => VAlbumScope(
        client: client,
        child: MaterialApp.router(
          onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          localeListResolutionCallback: resolveAppLocale,
          theme: appTheme(),
          darkTheme: appTheme(brightness: Brightness.dark),
          builder: _withSessionNotices,
          routerDelegate: router,
          routeInformationParser: const VAlbumRouteInformationParser(),
          // Always this app's own provider: it carries the location the app
          // was opened with, captured before the splash could rewrite it.
          routeInformationProvider: _routeInformationProvider,
        ),
      );
}

/// A router delegate showing one screen and telling the engine nothing.
///
/// Used for the screens the app shows before its own router exists (the
/// splash, the server setup): they must not touch the browser location, see
/// [VAlbumAppState._beforeTheRouter]. The screen is built through a builder,
/// so that the same delegate — and with it the [Navigator] the screen's
/// dialogs are pushed into — survives every rebuild of the app.
class SilentRouterDelegate extends RouterDelegate<Object> with ChangeNotifier {
  /// Builds the screen shown.
  final WidgetBuilder screen;

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  SilentRouterDelegate(this.screen);

  /// Nothing: this is what keeps the location untouched.
  @override
  Object? get currentConfiguration => null;

  @override
  Future<void> setNewRoutePath(Object configuration) => SynchronousFuture(null);

  /// The system back button closes a dialog, and does nothing else here.
  @override
  Future<bool> popRoute() async {
    var navigator = navigatorKey.currentState;
    return navigator != null && await navigator.maybePop();
  }

  @override
  Widget build(BuildContext context) => Navigator(
        key: navigatorKey,
        pages: [
          MaterialPage<void>(
            key: const ValueKey("valbum:startup"),
            child: SelectableArea(child: Builder(builder: screen)),
          ),
        ],
        onDidRemovePage: (page) {},
      );
}

/// Translates between the browser location and the [VAlbumRoute] shown.
///
/// On the web the location has already been stripped of the `<base href>`
/// directory by the path URL strategy, so the parser works with the default
/// base, see `routes.dart`.
class VAlbumRouteInformationParser extends RouteInformationParser<VAlbumRoute> {
  const VAlbumRouteInformationParser();

  @override
  Future<VAlbumRoute> parseRouteInformation(
    RouteInformation routeInformation,
  ) =>
      SynchronousFuture(parseRoute(routeInformation.uri));

  @override
  RouteInformation restoreRouteInformation(VAlbumRoute configuration) =>
      RouteInformation(uri: routeToUri(configuration));
}

/// The router state of the app: the [route] currently shown.
///
/// Every navigation of the app goes through [go] (or [up]), so that the
/// location always describes the view, the browser history holds every step
/// and a bookmarked URL opens the same view again.
class VAlbumRouterDelegate extends RouterDelegate<VAlbumRoute>
    with ChangeNotifier {
  VAlbumClient _client;

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// The resources loaded so far, keyed by the album path they were loaded
  /// for.
  ///
  /// Returning to a listing already visited (the "up" action, the browser's
  /// back button) therefore shows it without asking the server again; a
  /// [reload] drops the entry.
  final Map<String, Future<Resource?>> _resources = {};

  /// The scroll offset of every album path visited, see [scrollOffset].
  ///
  /// This map, the edit sessions and the leave guards are keyed by the
  /// [statePathOf] of a level, not by the path it shows alone (issue #265).
  final Map<String, double> _scrollOffsets = {};

  /// The edit session of every album being edited, see [editSession].
  final Map<String, AlbumEditSession> _editSessions = {};

  /// The search view of every folder searched below, see [searchSession].
  final Map<String, SearchSession> _searchSessions = {};

  /// The entries of the bell opened, by their key, see [newsSession].
  final Map<String, NewsSession> _newsSessions = {};

  /// The album whose photographs of an entry of the bell are new for this
  /// visit, and their names, see [freshIn]; `null` for none.
  (String, Set<String>)? _fresh;

  /// The album "Show in album" opened and the photo it brings into view and
  /// marks there, see [markIn]; `null` for none.
  (String, String)? _marked;

  /// Counts the calls of [markIn], so that a view reveals each mark once.
  int _markVersion = 0;

  /// The photo whose viewer is to open in the edit-persons mode, see
  /// [editPersonsIn]; `null` for none.
  (String, String)? _editPersons;

  VAlbumRoute _route;

  /// Incremented by [reload], so that the view re-runs its load.
  int _version = 0;

  VAlbumRouterDelegate({
    required VAlbumClient client,
    required VAlbumRoute initialRoute,
    List<NavigatorObserver> observers = const [],
    bool Function()? albumStacking,
  })  : _client = client,
        _route = initialRoute,
        _observers = observers,
        _albumStacking = albumStacking ?? _stacksAlways {
    _route = _arrive(initialRoute);
  }

  /// Whether this device stacks the bursts of its albums, see
  /// [ServerSettings.albumStacking]: an album is linked for the viewer by it
  /// as it is loaded (issue #316).
  final bool Function() _albumStacking;

  static bool _stacksAlways() => true;

  /// Whether this device stacks the bursts of its albums, see
  /// [ServerSettings.albumStacking].
  bool get albumStacking => _albumStacking();

  /// Watchers of the [Navigator] beside [_imperative], see
  /// [VAlbumApp.navigatorObservers].
  final List<NavigatorObserver> _observers;

  /// The transport to the album server.
  VAlbumClient get client => _client;

  /// Talks to another server from now on.
  ///
  /// Everything loaded from the previous server is forgotten — the resources
  /// and the scroll offsets — and the view currently shown re-runs its load
  /// against the new one.
  set client(VAlbumClient value) {
    if (identical(value, _client)) {
      return;
    }
    _client = value;
    _resources.clear();
    _scrollOffsets.clear();
    _editSessions.clear();
    _searchSessions.clear();
    _newsSessions.clear();
    _fresh = null;
    _marked = null;
    _version++;
    notifyListeners();
  }

  /// The view currently shown.
  VAlbumRoute get route => _route;

  /// The view shown, the criteria of the search view included: the location
  /// of a [SearchRoute] carries what is chosen there (issue #243), so that a
  /// reload or a bookmark shows the same search, see [searchChanged].
  @override
  VAlbumRoute get currentConfiguration {
    var route = _route;
    if (route is SearchRoute) {
      return SearchRoute(
        route.albumPath,
        query: _searchSessions[_pathKey(route.albumPath)]?.addressQuery,
      );
    }
    return route;
  }

  /// The route kept for [target]: the criteria a [SearchRoute] carries are
  /// handed to the search of its folder ([SearchSession.adopt]), which runs
  /// it at once, and the route is kept without them — the session holds
  /// them from then on, and [currentConfiguration] writes them back.
  VAlbumRoute _arrive(VAlbumRoute target) {
    target = _keepSearchedFrom(target);
    _forgetSearchOrigins(target);
    var fresh = _fresh;
    if (fresh != null && fresh.$1 != _pathKey(target.albumPath)) {
      // The visit of the album an entry of the bell was opened on is over:
      // its photographs are new no more (issue #268).
      _fresh = null;
    }
    var marked = _marked;
    if (marked != null && marked.$1 != _pathKey(target.albumPath)) {
      // The visit of the album "Show in album" opened is over (#289).
      _marked = null;
    }
    if (target is SearchRoute) {
      var query = target.query;
      if (query == null) {
        return target;
      }
      var path = target.albumPath;
      searchSession(path).adopt(query, _client, path);
      return SearchRoute(path);
    }
    return target;
  }

  /// The listing or album last opened from the albums a search found (issue
  /// #332), as long as the views shown stay inside it, see
  /// [_keepSearchedFrom].
  ListingOrAlbumRoute? _searchedAlbum;

  /// [target], or — where it is the listing or album opened from the albums
  /// a search found, come back to from inside it (a photo of it closed, a
  /// folder below it left, its faces or trash left) — that route again, so
  /// that its way up still leads to the search (issue #332). Leaving it any
  /// other way forgets it.
  VAlbumRoute _keepSearchedFrom(VAlbumRoute target) {
    if (target is ListingOrAlbumRoute && target.searchedFrom != null) {
      _searchedAlbum = target;
      return target;
    }
    var opened = _searchedAlbum;
    if (opened == null) {
      return target;
    }
    var inside = target is! SearchRoute &&
        target.searchedFrom == null &&
        target.albumPath.length >= opened.albumPath.length &&
        listEquals(target.albumPath.sublist(0, opened.albumPath.length),
            opened.albumPath);
    if (!inside) {
      _searchedAlbum = null;
      return target;
    }
    if (target is ListingOrAlbumRoute &&
        listEquals(target.albumPath, opened.albumPath)) {
      return opened;
    }
    return target;
  }

  /// The criteria of the search view shown changed: the location follows
  /// them, replacing its entry of the history rather than adding one, so
  /// that the browser's back button leaves the search instead of stepping
  /// through every criterion chosen (issue #243).
  ///
  /// [context] lies below the app's [Router].
  void searchChanged(BuildContext context) {
    if (_route is! SearchRoute) {
      return;
    }
    if (Router.maybeOf(context) == null) {
      notifyListeners();
      return;
    }
    Router.neglect(context, notifyListeners);
  }

  @override
  Future<void> setNewRoutePath(VAlbumRoute configuration) {
    var may = _mayLeaveFor(configuration);
    if (may is bool) {
      if (may) {
        _route = _arrive(configuration);
      } else {
        // The location has moved on already (a deep link, the browser's
        // history): saying "stay" must put it back where the view is.
        notifyListeners();
      }
      return SynchronousFuture(null);
    }
    // The question is the user's to answer, and the platform is not kept
    // waiting for it: the view stays where it is until the answer arrives,
    // and the location follows it then.
    may.then((leaving) {
      if (leaving) {
        _route = _arrive(configuration);
      }
      notifyListeners();
    });
    return SynchronousFuture(null);
  }

  /// Shows the given view, adding a history entry.
  ///
  /// Leaving an album that is being edited passes the leave guard first, see
  /// [leaveAlbum] (issue #99): the album may ask what is to become of its
  /// unsaved changes, and the view only moves once that is answered.
  void go(VAlbumRoute target) {
    if (target == _route) {
      return;
    }
    var may = _mayLeaveFor(target);
    if (may is bool) {
      if (may) {
        _goNow(target);
      }
      return;
    }
    may.then((leaving) {
      if (leaving) {
        _goNow(target);
      }
    });
  }

  void _goNow(VAlbumRoute target) {
    if (target == _route) {
      return;
    }
    _route = _arrive(target);
    notifyListeners();
  }

  /// Leaves the current view for the one above it, see [VAlbumRoute.up].
  ///
  /// Returns whether there was one — not whether the view actually moved: an
  /// album being edited may still ask, and the answer arrives later, see [go].
  bool goUp() {
    var route = _route;
    // The search view is left to the level it sits on, which is where it was
    // opened from even after it was widened to the whole library (issue
    // #259).
    var target = route is SearchRoute ? _levels(route).first : route.up;
    if (target == null) {
      return false;
    }
    go(target);
    return true;
  }

  /// The album a mounted view offers to end the edit of, see [leaveAlbum].
  final Map<String, Future<bool> Function()> _leaveGuards = {};

  /// The album view at [path] answers from now on what is to become of its
  /// unsaved changes when the app leaves it (issue #99).
  ///
  /// [path] is the view's [statePathOf], so that the results of the album's
  /// search, which stand on the album's path, never take over the album's
  /// guard nor take it away when they close (issue #265).
  ///
  /// The delegate knows no [BuildContext] with a [Navigator] of its own, and
  /// the question is the album's anyway — it is the album that knows what was
  /// changed and how it is written back. The view registers itself while it
  /// is mounted and takes the registration back when it is disposed.
  void registerLeaveGuard(List<String> path, Future<bool> Function() guard) =>
      _leaveGuards[_pathKey(path)] = guard;

  /// Takes back what [registerLeaveGuard] registered, if it is still the one.
  void unregisterLeaveGuard(List<String> path, Future<bool> Function() guard) {
    var key = _pathKey(path);
    if (identical(_leaveGuards[key], guard)) {
      _leaveGuards.remove(key);
    }
  }

  /// The face editor a mounted view offers to end, see [leaveFaces].
  final Map<String, Future<bool> Function()> _personsGuards = {};

  /// The face editor of the album at [path] answers from now on what is to
  /// become of its unsaved decisions when the app leaves it (issue #126).
  ///
  /// The counterpart of [registerLeaveGuard] for the `persons` level: that one
  /// guards the album's own edit session, which lives with this delegate; this
  /// one guards a buffer that lives with the screen, so there is nothing here
  /// to drop when the answer is "discard" — the screen throws its own buffer
  /// away and is disposed with the page.
  void registerPersonsGuard(
    List<String> path,
    Future<bool> Function() guard,
  ) =>
      _personsGuards[_pathKey(path)] = guard;

  /// Takes back what [registerPersonsGuard] registered, if it is still the one.
  void unregisterPersonsGuard(
    List<String> path,
    Future<bool> Function() guard,
  ) {
    var key = _pathKey(path);
    if (identical(_personsGuards[key], guard)) {
      _personsGuards.remove(key);
    }
  }

  /// Whether the app may show [target] now, see [leaveAlbum].
  ///
  /// Staying within the album — descending into one of its images, into the
  /// alternatives of a group and back — is not leaving it: the edit goes on,
  /// as it always has, see [editSession].
  ///
  /// The face editor is a level *inside* the album and is therefore not
  /// covered by that rule: leaving it for anything else — the album beneath
  /// it, an image, another folder, the browser's back button — asks it first
  /// (issue #126), and only then does the album's own guard have its say.
  FutureOr<bool> _mayLeaveFor(VAlbumRoute target) {
    if (_route is PersonsRoute && target != _route) {
      var guard = _personsGuards[_pathKey(_route.albumPath)];
      if (guard != null) {
        return guard().then(
          (leaving) => leaving ? _mayLeaveAlbumFor(target) : false,
        );
      }
    }
    return _mayLeaveAlbumFor(target);
  }

  /// The album left is the one the current route stands on — the lowest of
  /// its levels, see [levelsOf] — and it is left only where [target] does
  /// not stand on it as well: the search of an album, even widened to the
  /// whole library, keeps the album mounted beneath it (issues #259, #265),
  /// while going home from there takes it away, although the search of the
  /// library shares the start page's path.
  FutureOr<bool> _mayLeaveAlbumFor(VAlbumRoute target) {
    var path = _levels(_route).first.albumPath;
    if (listEquals(path, _levels(target).first.albumPath)) {
      return true;
    }
    return leaveAlbum(path);
  }

  /// Ends the edit of the album at [path], asking about unsaved changes.
  ///
  /// This is the one gate every way out of an album passes — the way up, a
  /// listing tile above, the system's or the browser's back button, a deep
  /// link (issue #99). An album that is not being edited lets
  /// the app pass at once. An edit without unsaved changes is simply dropped,
  /// so the album is not in the edit mode when it is next visited. An edit
  /// with unsaved changes is the album's own question: its view asks whether
  /// they are to be saved, discarded, or the trip abandoned. Where no view is
  /// mounted for that path there is nobody to ask, and the session is dropped.
  FutureOr<bool> leaveAlbum(List<String> path) {
    var key = _pathKey(path);
    var session = _editSessions[key];
    if (session == null || !session.editMode) {
      return true;
    }
    var guard = _leaveGuards[key];
    if (!session.dirty || guard == null) {
      _editSessions.remove(key);
      return true;
    }
    return guard().then((leaving) {
      if (leaving) {
        _editSessions.remove(key);
      }
      return leaving;
    });
  }

  /// Re-fetches the resource of the current route from the server.
  void reload() {
    _resources.remove(_pathKey(_route.albumPath));
    _version++;
    notifyListeners();
  }

  /// Forgets the resource loaded for the given path, so that the next view of
  /// it asks the server again (the [reload] of a path not currently shown).
  void forget(List<String> path) => _resources.remove(_pathKey(path));

  /// Forgets the resource at [path] and every resource below it, see #134.
  ///
  /// What a move changes on the server is a whole tree: the album lands in the
  /// folder that was picked — or, where a placement rule files it, in a year
  /// folder *inside* that folder — and the server invalidates the target and
  /// everything under it. Forgetting the picked path alone would leave a year
  /// folder visited earlier in the session showing a listing the move has
  /// already changed.
  ///
  /// The root (an empty [path]) is the whole tree, which is exactly what it
  /// means: a move into the top level changes the top level.
  void forgetTree(List<String> path) {
    var key = _pathKey(path);
    var prefix = key.isEmpty ? "" : "$key/";
    _resources.removeWhere(
      (visited, _) => visited == key || visited.startsWith(prefix),
    );
  }

  /// Changes whenever [reload] dropped a resource, see [VAlbumNavigator].
  int get version => _version;

  /// The resource at the given album path, fetched at most once.
  Future<Resource?> resourceAt(List<String> path) =>
      _resources.putIfAbsent(_pathKey(path), () => _load(path));

  Future<Resource?> _load(List<String> path) async {
    var resource = await client.loadResource(path);
    if (resource is AlbumInfo) {
      // Linked as this device shows it: a viewer opened by its address walks
      // the bursts only where the grid would stack them (issue #316).
      setAlbumStacking(resource, albumStacking);
      AlbumInitializer().init(resource);
    }
    return resource;
  }

  /// The remembered scroll offset of the listing or album at [path].
  double scrollOffset(List<String> path) => _scrollOffsets[_pathKey(path)] ?? 0;

  /// Remembers the scroll offset of the listing or album at [path], so that
  /// returning to it shows the same part of the page again.
  void rememberScrollOffset(List<String> path, double offset) =>
      _scrollOffsets[_pathKey(path)] = offset;

  /// The edit session of the album at [path].
  ///
  /// The album view enters and leaves the edit mode here, not in a widget of
  /// its own: descending from the album into one of its images (or into the
  /// alternatives of a group, to pick the group's representative) disposes
  /// the album view, and the edit — the mode, the selection, the unsaved
  /// changes to the cached model — must survive the trip and be there when
  /// the way up leads back to the album.
  AlbumEditSession editSession(List<String> path) =>
      _editSessions.putIfAbsent(_pathKey(path), AlbumEditSession.new);

  /// The search view below the folder at [path], see issue #227: what was
  /// chosen and what the server found, kept with the router so that a trip
  /// into a photograph and back finds the search as it was left.
  SearchSession searchSession(List<String> path) =>
      _searchSessions.putIfAbsent(_pathKey(path), SearchSession.new);

  static String _pathKey(List<String> path) => path.join("/");

  /// The entry of the bell of [key] as it was opened, see [NewsSession]
  /// (issue #268).
  NewsSession newsSession(String key) =>
      _newsSessions.putIfAbsent(key, () => NewsSession(key));

  /// The names of the photographs of the album at [path] that are new for
  /// this visit — those of the entry of the bell last opened on it, until the
  /// album is left (issue #268); `null` for none.
  Set<String>? freshIn(List<String> path) {
    var fresh = _fresh;
    return fresh != null && fresh.$1 == _pathKey(path) ? fresh.$2 : null;
  }

  /// Marks the photo [name] of the album at [path] as the one "Show in album"
  /// opened that album for (issue #289): the album brings it into view once
  /// and marks its tile for as long as the visit of the album lasts, see
  /// [markedIn].
  void markIn(List<String> path, String name) {
    _marked = (_pathKey(path), name);
    _markVersion++;
  }

  /// The name of the photo of the album at [path] that "Show in album" opened
  /// it for, `null` for none, see [markIn].
  String? markedIn(List<String> path) {
    var marked = _marked;
    return marked != null && marked.$1 == _pathKey(path) ? marked.$2 : null;
  }

  /// Which call of [markIn] the current mark stems from.
  int get markVersion => _markVersion;

  /// Asks the viewer opened next on the photo [name] of the view at [path]
  /// to open in the edit-persons mode — "Edit persons" of a tile's menu
  /// (issue #327), which works on the faces drawn over the photo.
  void editPersonsIn(List<String> path, String name) =>
      _editPersons = (_pathKey(path), name);

  /// Whether the viewer of the photo [name] of the view at [path] is to open
  /// in the edit-persons mode, see [editPersonsIn]; asked once.
  bool takeEditPersons(List<String> path, String name) {
    var asked = _editPersons;
    if (asked == null || asked.$1 != _pathKey(path) || asked.$2 != name) {
      return false;
    }
    _editPersons = null;
    return true;
  }

  /// The album of the view of the entry of the bell of [key] in the album at
  /// [path]: its photographs alone, see [newsAlbumOf]. Marks them as new for
  /// the visit of the album, see [freshIn]. Fails with a sentence where the
  /// server knows no such entry any more.
  Future<Resource?> newsAlbum(
    List<String> path,
    String key,
    AppLocalizations l10n,
  ) async {
    var session = newsSession(key);
    var entry = await session.find(_client);
    var names = session.names;
    if (entry == null || names == null) {
      throw VAlbumException(l10n.newsEntryGone);
    }
    var album = await resourceAt(path);
    if (album is! AlbumInfo) {
      return album;
    }
    if (_route.newsKey == key) {
      _fresh = (_pathKey(path), names.toSet());
    }
    var who = entry.who.trim().isEmpty ? l10n.newsSomebody : entry.who;
    return newsAlbumOf(
      album,
      names,
      subTitle: l10n.newsViewSubtitle(names.length, who),
    );
  }

  /// The path under which a view of [route] keeps its state with this
  /// delegate: its scroll offset, its edit session and selection, its leave
  /// guard, its cached resource (issue #265).
  ///
  /// That is the path of the album or listing the route shows — except for
  /// the search view and a viewer opened from it: the search of an album
  /// stands on the album's own path (issue #249), but what is chosen,
  /// selected and scrolled there is never the album's, so it is kept below
  /// the album, under the search view's own segment, which shadows no folder.
  static List<String> statePathOf(VAlbumRoute route) =>
      route is SearchRoute || route.fromSearch
          ? [...route.albumPath, searchSegment]
          // The view of an entry of the bell and its viewer show a copy of the
          // album, which is not the album's state either (issue #268).
          : route.newsKey != null
              ? [...route.albumPath, newsSegment, route.newsKey!]
              : route.albumPath;

  /// The system back button (and the browser's, on the web) goes up.
  ///
  /// A dialog or another imperatively pushed route is closed first. The pages
  /// of the router itself are *not* popped here: the way up out of a group
  /// leads to the album in one step (issue #79), which is what [goUp]
  /// answers, while popping a page would stop at the alternatives view on the
  /// way. What the pages are for is keeping the levels below alive, see
  /// [levelsOf], not deciding where "up" leads.
  @override
  Future<bool> popRoute() async {
    var navigator = navigatorKey.currentState;
    if (navigator != null && _imperative.onTop && await navigator.maybePop()) {
      return true;
    }
    return goUp();
  }

  /// The route of every level of [route], the outermost first.
  ///
  /// This is what the page stack is built from, and it is derived from the
  /// route's depth alone — one page per level, no special case for the
  /// viewer: an image and the alternatives of a group sit on their album, a
  /// group member sits on the alternatives. Every level therefore stays
  /// mounted while the next one is shown, and ascending is a pop that finds
  /// the level below exactly as it was left — the album's tiles with their
  /// thumbnails held live and its scroll offset untouched, see issue #93.
  ///
  /// The search view, and a viewer opened from it, sit on the folder searched
  /// — or on [searchOrigin] where the search was widened to the whole library
  /// from an album, which stays beneath it, see [searchOriginOf] and issue
  /// #259.
  static List<VAlbumRoute> levelsOf(
    VAlbumRoute route, {
    List<String>? searchOrigin,
  }) =>
      switch (route) {
        // A listing or album opened from the albums a search found sits on
        // the search, as a photo opened from it does (issue #332).
        ListingOrAlbumRoute(searchedFrom: var folder?) => [
            ListingOrAlbumRoute(searchOrigin ?? folder),
            SearchRoute(folder),
            route,
          ],
        ListingOrAlbumRoute() => [route],
        // A viewer opened from the overview of the photographs in several
        // albums sits on the overview, which stays mounted beneath it and is
        // where the way back leads, see issue #228.
        ImageRoute(fromDuplicates: true) => [
            ListingOrAlbumRoute.root,
            const DuplicatesRoute(),
            route,
          ],
        // The same for the overview of the shots of the same scenery (#257).
        ImageRoute(fromSimilar: true) => [
            ListingOrAlbumRoute.root,
            const SimilarRoute(),
            route,
          ],
        // A viewer opened from the search view sits on it, and the search
        // view on its folder, see issue #227.
        ImageRoute(fromSearch: true, albumPath: var folder) => [
            ListingOrAlbumRoute(searchOrigin ?? folder),
            SearchRoute(folder),
            route,
          ],
        // A viewer of an entry of the bell sits on the entry's view, and
        // that on its album, which is where the way back leads (issue #268).
        ImageRoute(news: var key?, albumPath: var album) => [
            ListingOrAlbumRoute(album),
            NewsRoute(album, key),
            route,
          ],
        ImageRoute(albumPath: var album) => [
            ListingOrAlbumRoute(album),
            route,
          ],
        // The alternatives of a group and a member of it, reached from such
        // a viewer, sit on the overview the same way, see issue #231.
        AlternativesRoute(fromDuplicates: true) => [
            ListingOrAlbumRoute.root,
            const DuplicatesRoute(),
            route,
          ],
        MemberRoute(fromDuplicates: true) => [
            ListingOrAlbumRoute.root,
            const DuplicatesRoute(),
            route.alternatives,
            route,
          ],
        AlternativesRoute(fromSimilar: true) => [
            ListingOrAlbumRoute.root,
            const SimilarRoute(),
            route,
          ],
        MemberRoute(fromSimilar: true) => [
            ListingOrAlbumRoute.root,
            const SimilarRoute(),
            route.alternatives,
            route,
          ],
        AlternativesRoute(albumPath: var album) => [
            ListingOrAlbumRoute(album),
            route,
          ],
        MemberRoute(albumPath: var album) => [
            ListingOrAlbumRoute(album),
            route.alternatives,
            route,
          ],
        // The face editor sits on its album exactly as the viewer does, so
        // the album stays mounted beneath it, see issue #126.
        PersonsRoute(albumPath: var album) => [
            ListingOrAlbumRoute(album),
            route,
          ],
        // The trash of an album sits on it the same way, see issue #152.
        TrashRoute(albumPath: var album) => [
            ListingOrAlbumRoute(album),
            route,
          ],
        // The search view sits on the folder it searches, see issue #227.
        SearchRoute(albumPath: var folder) => [
            ListingOrAlbumRoute(searchOrigin ?? folder),
            route,
          ],
        // The view of an entry of the bell sits on its album (issue #268).
        NewsRoute(albumPath: var album) => [
            ListingOrAlbumRoute(album),
            route,
          ],
        // The overview of the photographs in several albums sits on the start
        // page, see issue #220.
        DuplicatesRoute() => [
            ListingOrAlbumRoute.root,
            route,
          ],
        // So does the overview of the shots of the same scenery (#257).
        SimilarRoute() => [
            ListingOrAlbumRoute.root,
            route,
          ],
        // And the status page (#305).
        StatusRoute() => [
            ListingOrAlbumRoute.root,
            route,
          ],
      };

  /// The levels of [route] as this delegate shows them, see [levelsOf].
  List<VAlbumRoute> _levels(VAlbumRoute route) =>
      levelsOf(route, searchOrigin: searchOriginOf(route));

  /// The album or folder the search [route] shows was widened from (issue
  /// #259): it stays beneath the search of the whole library and is where
  /// the search is left to, see [SearchSession.origin]; `null` for any other
  /// route, and for a search entered any other way.
  List<String>? searchOriginOf(VAlbumRoute route) {
    var search = _searchOf(route);
    return search == null ? null : _searchSessions[_pathKey(search)]?.origin;
  }

  /// The folder whose search [route] shows or sits on, `null` for none: the
  /// search view itself, and every view that returns to it
  /// ([VAlbumRoute.searchedFrom]).
  static List<String>? _searchOf(VAlbumRoute route) =>
      route is SearchRoute ? route.albumPath : route.searchedFrom;

  /// Forgets the origin of every widened search that [target] leaves, see
  /// [searchOriginOf]: the search of the library entered anew — from its own
  /// icon on the start page, by the browser's history, by a reload — sits on
  /// the start page again.
  void _forgetSearchOrigins(VAlbumRoute target) {
    var search = _searchOf(target);
    var kept = search == null ? null : _pathKey(search);
    for (var entry in _searchSessions.entries) {
      if (entry.key != kept) {
        entry.value.origin = null;
      }
    }
  }

  /// Watches what sits on top of the pages, see [popRoute].
  final _ImperativeRoutes _imperative = _ImperativeRoutes();

  /// The page showing the given level of the route.
  ///
  /// The key names the *level*, not what it shows: the listing or album by
  /// its path, and everything inside an album — the viewer, the alternatives
  /// of a group, a member of one — by the album it pages through. A step
  /// within one level (the next image in the viewer, reached by a chevron, an
  /// arrow key or a swipe) therefore keeps the very same page and hands the
  /// mounted view its new route, which the viewer picks up in
  /// `ImageViewState.didUpdateWidget`.
  ///
  /// Keying the page by the image instead exchanged the topmost page on every
  /// step, and the `Navigator` ran the platform's page transition between two
  /// viewers — the fade (or the zoom, or the slide) that made the picture
  /// flash instead of changing in place, see issue #105. Descending into an
  /// album's image and ascending from it are different levels and keep their
  /// transitions.
  static Page<void> _pageOf(VAlbumRoute level) => _LevelPage(
        key: ValueKey(_pageKey(level)),
        level: level,
        // Every page's text can be selected, see [SelectableArea]; the
        // gesture surfaces of a page exclude themselves. The boundary is what
        // "Reload" of a failed part replaces, see [restartPage].
        child: AppRestartBoundary(
          child: SelectableArea(child: VAlbumView(route: level)),
        ),
      );

  /// What makes the page of [level] the same page across a step, see
  /// [_pageOf].
  static String _pageKey(VAlbumRoute level) {
    var album = _pathKey(level.albumPath);
    return switch (level) {
      ListingOrAlbumRoute() => "valbum:album:$album",
      ImageRoute(fromDuplicates: true) => "valbum:duplicates-image:$album",
      ImageRoute(fromSimilar: true) => "valbum:similar-image:$album",
      ImageRoute(fromSearch: true) => "valbum:search-image:$album",
      ImageRoute(news: var key?) => "valbum:news-image:$album:$key",
      ImageRoute() => "valbum:image:$album",
      AlternativesRoute(fromDuplicates: true) =>
        "valbum:duplicates-alternatives:$album",
      AlternativesRoute(fromSimilar: true) =>
        "valbum:similar-alternatives:$album",
      AlternativesRoute() => "valbum:alternatives:$album",
      MemberRoute(fromDuplicates: true) => "valbum:duplicates-member:$album",
      MemberRoute(fromSimilar: true) => "valbum:similar-member:$album",
      MemberRoute() => "valbum:member:$album",
      PersonsRoute() => "valbum:persons:$album",
      TrashRoute() => "valbum:trash:$album",
      DuplicatesRoute() => "valbum:duplicates",
      SimilarRoute() => "valbum:similar",
      StatusRoute() => "valbum:status",
      SearchRoute() => "valbum:search:$album",
      NewsRoute(:var key) => "valbum:news:$album:$key",
    };
  }

  /// A page that left the stack: the route falls back to the level beneath it.
  ///
  /// Only a real pop (the back gesture, an imperative `Navigator.pop`) is
  /// meant here. A page that was *replaced* — a descent into another folder,
  /// where the level below is exchanged — is removed as well, and is told
  /// apart by the route having moved on already: the page removed is then no
  /// longer the top level of what is shown. Stepping within a level removes
  /// nothing at all any more, see [_pageOf].
  void _pageRemoved(Page<Object?> page) {
    if (page is! _LevelPage) {
      return;
    }
    var levels = _levels(_route);
    if (levels.length < 2 || levels.last != page.level) {
      return;
    }
    _route = levels[levels.length - 2];
    notifyListeners();
  }

  /// Forgets what the session has loaded for the route shown — the
  /// resources of its levels and the edit of their album — before the
  /// [AppRestart] builds the pages anew (issue #337): "Reload" of a part of
  /// the page that failed. The sign-in, held above the router, stays.
  void restartPage() {
    for (var level in _levels(_route)) {
      forget(level.albumPath);
      _editSessions.remove(_pathKey(statePathOf(level)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppRestart(
      onRestart: restartPage,
      // Where an uncaught error of the app is written, see `app_errors.dart`.
      log: _client.log,
      route: () => routeToUri(currentConfiguration).toString(),
      child: VAlbumNavigator(
        route: _route,
        version: _version,
        delegate: this,
        child: Navigator(
          key: navigatorKey,
          observers: [_imperative, ..._observers],
          pages: [for (var level in _levels(_route)) _pageOf(level)],
          onDidRemovePage: _pageRemoved,
        ),
      ),
    );
  }
}

/// One level of the route, see [VAlbumRouterDelegate.levelsOf].
class _LevelPage extends MaterialPage<void> {
  /// The route this page shows.
  final VAlbumRoute level;

  const _LevelPage({
    required super.key,
    required this.level,
    required super.child,
  });
}

/// Whether something imperative — a dialog, a bottom sheet, a menu — sits on
/// top of the pages the router built.
///
/// The system back button closes that first and only then leaves the view,
/// see [VAlbumRouterDelegate.popRoute]. A page-based route carries its [Page]
/// as its settings, everything else does not.
class _ImperativeRoutes extends NavigatorObserver {
  final List<Route<dynamic>> _stack = [];

  /// Whether the topmost route was pushed imperatively.
  bool get onTop => _stack.isNotEmpty && _stack.last.settings is! Page;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _stack.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    var at = _stack.indexOf(oldRoute!);
    if (at < 0) {
      return;
    }
    if (newRoute == null) {
      _stack.removeAt(at);
    } else {
      _stack[at] = newRoute;
    }
  }
}

/// The navigation API of the app, available to every view.
///
/// The views never talk to the [Navigator]: they ask for a [VAlbumRoute] to be
/// shown, and the router turns that into the view and the location.
class VAlbumNavigator extends InheritedWidget {
  /// The view currently shown.
  final VAlbumRoute route;

  /// The reload counter of the [delegate], see [VAlbumRouterDelegate.version].
  final int version;

  final VAlbumRouterDelegate delegate;

  const VAlbumNavigator({
    super.key,
    required this.route,
    required this.version,
    required this.delegate,
    required super.child,
  });

  /// The navigation API of the enclosing [VAlbumApp], `null` outside its
  /// router (the start screen, a view pumped on its own).
  static VAlbumNavigator? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VAlbumNavigator>();

  /// The navigation API of the enclosing [VAlbumApp].
  static VAlbumNavigator of(BuildContext context) {
    var result = context.dependOnInheritedWidgetOfExactType<VAlbumNavigator>();
    assert(result != null, "no VAlbumNavigator in the widget tree");
    return result!;
  }

  /// Shows the given view.
  void go(VAlbumRoute target) => delegate.go(target);

  /// Shows the view above the current one, see [VAlbumRoute.up].
  void up() => delegate.goUp();

  /// Shows the root listing.
  void home() => delegate.go(ListingOrAlbumRoute.root);

  /// Re-fetches the displayed resource from the server.
  void reload() => delegate.reload();

  @override
  bool updateShouldNotify(VAlbumNavigator oldWidget) =>
      route != oldWidget.route ||
      version != oldWidget.version ||
      delegate != oldWidget.delegate;
}

/// Loads the listing or album a [VAlbumRoute] lives in and shows the view the
/// route names.
class VAlbumView extends StatefulWidget {
  /// The view to show.
  final VAlbumRoute route;

  const VAlbumView({super.key, required this.route});

  @override
  State<VAlbumView> createState() => VAlbumState();
}

class VAlbumState extends State<VAlbumView>
    implements ResourceVisitor<Widget, BuildContext> {
  Future<Resource?>? _resourceFuture;

  /// The transport to the album server, provided by the [VAlbumScope].
  late VAlbumClient client;

  /// The router, see [VAlbumNavigator].
  late VAlbumNavigator navigator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    client = VAlbumScope.of(context);
    navigator = VAlbumNavigator.of(context);
    doLoad();
  }

  void doLoad() {
    if (route is DuplicatesRoute ||
        route is SimilarRoute ||
        route is StatusRoute ||
        route is SearchRoute) {
      // A page of the space that asks the server itself, see issues #220 and
      // #227: the listing it stands on is loaded by the level beneath it.
      return;
    }
    var news = route.newsKey;
    if (news != null) {
      // The photographs of an entry of the bell alone, see issue #268.
      _resourceFuture = navigator.delegate
          .newsAlbum(path, news, AppLocalizations.of(context)!);
      return;
    }
    if (route.fromSearch) {
      // A photograph of the search view pages through what the search found,
      // see issue #227; after a reload nothing was searched yet.
      _resourceFuture = navigator.delegate.searchSession(path).result?.then(
                (album) => album as Resource?,
              ) ??
          Future<Resource?>.value(null);
      return;
    }
    _resourceFuture = navigator.delegate.resourceAt(path);
  }

  /// The view shown, see [VAlbumNavigator.route].
  VAlbumRoute get route => widget.route;

  List<String> get path => widget.route.albumPath;

  /// The path this view's state is kept under with the router, see
  /// [VAlbumRouterDelegate.statePathOf].
  List<String> get statePath => VAlbumRouterDelegate.statePathOf(route);

  String get baseUrl => client.baseUrl(path);

  @override
  Widget build(BuildContext context) {
    if (route is DuplicatesRoute) {
      return DuplicatesView(this);
    }
    if (route is SimilarRoute) {
      return SimilarView(this);
    }
    if (route is StatusRoute) {
      return StatusPage(onUp: navigator.up);
    }
    if (route is SearchRoute) {
      return SearchView(this);
    }
    return FutureBuilder<Resource?>(
      future: _resourceFuture,
      builder: (BuildContext context, AsyncSnapshot<Resource?> snapshot) {
        if (snapshot.hasError) {
          return buildError(snapshot.error);
        } else if (snapshot.hasData) {
          var resource = snapshot.data;
          if (resource == null) {
            return buildError(AppLocalizations.of(context)!.noDataLoaded);
          }
          return resource.visitResource(this, context);
        } else {
          return buildLoading();
        }
      },
    );
  }

  Widget buildLoading() {
    var l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: PageAppBar(title: Text(l10n.appTitle)),
      body: Center(child: Text(l10n.loading)),
    );
  }

  /// The view of a load that failed, in the reader's terms (issue #176).
  ///
  /// Every level of the app is a [VAlbumView], so this is the one place a
  /// failed load of the listing, an album, an inbox, the viewer, a group, the
  /// persons page or the trash page is shown: [LoadFailureView] names the
  /// album or folder of the route and the server as the reader opened it,
  /// quotes the server's own reason, and offers the way up, the server
  /// settings and the retry; the technical address is behind "Details".
  ///
  /// A server refusing a device that is not signed in answers with the reason
  /// it refuses; that reason names a remedy the user reaches from here, so the
  /// view offers the way to the server settings alongside the retry. A refusal
  /// *because* nobody is signed in (401) is not an error of the app at all, so
  /// it gets a page of its own, see [buildSignInRequired].
  Widget buildError(Object? error) {
    var share = ShareSession.of(context);
    if (share != null) {
      return buildShareError(error);
    }
    if (error is VAlbumException && error.status == 401) {
      return buildSignInRequired(error);
    }
    return LoadFailureView(
      route: route,
      error: error,
      onUp: navigator.up,
      onRetry: reload,
      onSettings: () => openServerSettings(context),
    );
  }

  /// The view of a failed load inside a link session, see issue #51.
  ///
  /// Plain pages, all three of them: a visitor of a link has no settings to
  /// open and no device to sign in, so nothing here offers either — and the
  /// sentence on the screen is the server's own, since it is the server that
  /// knows whether the link expired, was withdrawn, or simply does not cover
  /// the path that was asked for.
  ///
  ///  * `410` — the link is gone, and nothing the visitor does brings it
  ///    back, see [ShareGoneScreen];
  ///  * `404` — from inside a link there is nothing outside it, so the only
  ///    way on is the link's own root, see [ShareConfinedScreen];
  ///  * anything else — the server could not be asked; the one button tries
  ///    again.
  Widget buildShareError(Object? error) {
    var refusal = error is VAlbumException ? error : null;
    var l10n = AppLocalizations.of(context)!;
    var message = refusal?.message ?? "${error ?? l10n.noDataLoaded}";
    if (refusal?.status == 410) {
      return ShareGoneScreen(message: message);
    }
    if (refusal?.status == 401 && refusal?.identify == null) {
      // The link was deleted while it was open (issue #217): its token is one
      // the server never issued, refused with words meant for a device.
      return ShareGoneScreen(message: l10n.shareLinkNotValid);
    }
    if (refusal?.status == 404) {
      return ShareConfinedScreen(message: message, onHome: navigator.home);
    }
    return SharePlainPage(
      icon: Icons.cloud_off,
      message: message,
      action: FilledButton.icon(
        key: const Key("share-retry"),
        onPressed: reload,
        icon: const Icon(Icons.refresh),
        label: Text(l10n.tryAgain),
      ),
    );
  }

  /// The view of a server that refuses this device because nobody is signed
  /// in on it — and the form that ends the refusal (issue #91).
  ///
  /// The server says so with a 401 and its own message. Where the app is
  /// already talking to that server — which in a browser is always the case,
  /// the page having been loaded from it — everything needed to sign in is a
  /// code, so the code field is *here*, not two screens away behind a
  /// "Server settings…" button. It is [SignInForm], the same widget the
  /// server screen builds its sign-in section from: the same fields, the same
  /// name prompt when the server answers `NAME_REQUIRED`, and the same stored
  /// token afterwards, upon which the app carries straight on into the album.
  ///
  /// The way to the server screen stays, for the devices, the people, the
  /// cache and the diagnostics — it is simply no longer the way *in*.
  ///
  /// Reaching this page is a normal first contact with a server started with
  /// `--auth all`, or with a library that has been migrated to its users (see
  /// issue #45), not a failure of the app, so it says what to do instead of
  /// quoting an error.
  Widget buildSignInRequired(VAlbumException refusal) {
    var l10n = AppLocalizations.of(context)!;
    var scope = ServerSettingsScope.of(context);
    var dataUrl = scope.settings.dataUrl;
    return Scaffold(
      // The bar is far from the form: the title stands with it, once, and the
      // bar stays empty (the author's decision on #348).
      appBar: const PageAppBar(),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: pagePadding(context, const EdgeInsets.all(24)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.lock_outline, size: 48),
                const SizedBox(height: 16),
                Text(
                  l10n.signInRequiredTitle,
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(refusal.message, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                if (dataUrl != null)
                  SignInForm(
                    key: signInRequiredFormKey,
                    settings: scope.settings,
                    clientFor: scope.clientFor,
                    location: ServerLocation(
                      serverUrl: appBaseOf(dataUrl),
                      dataUrl: dataUrl,
                    ),
                    explain: true,
                    // Nothing more to do here: storing the token notifies the
                    // settings, the app builds a client carrying it, and the
                    // album this page stands in front of loads itself.
                    onSignedIn: (_, __) => reload(),
                  )
                else
                  Text(
                    l10n.signInRequiredNoServer,
                    textAlign: TextAlign.center,
                  ),
                // In the app the sign-in page also changes the server; a
                // browser talks to the server it came from (issue #348).
                if (!signInInBrowser()) ...[
                  const SizedBox(height: 24),
                  TextButton.icon(
                    key: signInRequiredOtherServerKey,
                    onPressed: () => openSignIn(context),
                    icon: const Icon(Icons.edit),
                    label: Text(l10n.anotherServer),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: reload,
        tooltip: 'Reload',
        child: const Icon(Icons.update),
      ),
    );
  }

  /// The error view of a route naming something the album does not contain.
  Widget buildMessage(String message) {
    var l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: PageAppBar(
        title: Text(l10n.appTitle),
        leading: WayBackButton(onPressed: navigator.up),
      ),
      body: Center(child: Text(message)),
    );
  }

  @override
  Widget visitListingInfo(ListingInfo self, BuildContext arg) {
    if (kDebugMode) {
      print("rendering listing ${self.path} / ${self.title}");
    }
    return _remembersScrollOffset(ListingView(this, self));
  }

  @override
  Widget visitAlbumInfo(AlbumInfo self, BuildContext arg) {
    var current = route;
    if (current is PersonsRoute) {
      // The face editor of issue #126: the album's own faces, grouped by the
      // person they are, on a level of its own above the album.
      return PersonsContent(this, self, baseUrl);
    }
    if (current is TrashRoute) {
      // The trash of issue #152: the album's photographs rated as trash, on a
      // level of its own above the album, restored or purged at once.
      return TrashContent(this, self, baseUrl);
    }
    if (current is NewsRoute) {
      // The photographs of an entry of the bell (issue #268), looked at as
      // an album of their own.
      return _remembersScrollOffset(
        AlbumContent(this, self, baseUrl, pushPart),
      );
    }
    if (current is ListingOrAlbumRoute) {
      // An inbox is an album of another kind and is shown by a screen of its
      // own (issues #131, #136): always in the selection mode, nothing
      // buffered, its headings derived from the dates. Everything below this
      // level — the viewer, the group views — is the same for both, an inbox
      // simply never has a group.
      if (self.kind == AlbumKind.inbox) {
        return _remembersScrollOffset(
          InboxContent(this, self, baseUrl, pushPart),
        );
      }
      return _remembersScrollOffset(
        AlbumContent(this, self, baseUrl, pushPart),
      );
    }

    // The viewer and the alternatives walk the bursts the grid would show,
    // as this device stacks them and as the album is filtered at this moment
    // (issue #316); the results of a search or of an entry of the bell are
    // no album of their own.
    syncStacks(
      self,
      stacking: navigator.delegate.albumStacking &&
          !current.fromSearch &&
          current.newsKey == null,
    );
    var name = _imageName(current);
    var image = _imageByName(self)[name];
    if (image == null) {
      return buildMessage(AppLocalizations.of(context)!.noSuchImage(name));
    }

    if (current is ImageRoute) {
      // As in the GWT client: an image belonging to a group is shown as its
      // group, offering the way down to the alternatives.
      return showImageView(image.group ?? image);
    }

    var group = image.group;
    if (group == null) {
      return buildMessage(
        AppLocalizations.of(context)!.noAlternatives(name),
      );
    }

    // The picture of a group is chosen where its alternatives are seen, in
    // the view mode too (issue #314) — by whoever may edit the album.
    var choose = mayChooseRepresentative(self);
    if (current is AlternativesRoute) {
      return GroupView(
        client: client,
        baseUrl: baseUrl,
        group: group,
        onUp: navigator.up,
        onShowDetail: (member) => navigator.go(current.member(member.name)),
        upTooltip: duplicatesUpTooltip,
        onSetRepresentative: choose
            ? (member) => chooseRepresentative(self, group, member)
            : null,
      );
    }

    var memberRoute = current as MemberRoute;
    var memberName = memberRoute.member;
    var members = group.images.where((image) => image.name == memberName);
    if (members.isEmpty) {
      return buildMessage(
        AppLocalizations.of(context)!.noSuchImage(memberName),
      );
    }
    var member = members.first;
    var editing = navigator.delegate.editSession(statePath).editMode;
    return GroupDetailView(
      client: client,
      baseUrl: baseUrl,
      image: member,
      onUp: navigator.up,
      // A member's description is written to the same album as any other
      // image of it, see issue #80.
      editPath: path,
      editing: editing,
      onEdited: () => navigator.delegate.editSession(statePath).dirty = true,
      hasUnsavedEdits: () => navigator.delegate.editSession(statePath).dirty,
      onShowImage: (next) =>
          navigator.go(memberRoute.withMember(next.thumbnailName)),
      upTooltip: duplicatesUpTooltip,
      isRepresentative: identical(group.images[group.representative], member),
      onSetRepresentative:
          choose ? () => chooseRepresentative(self, group, member) : null,
    );
  }

  /// Whether the picture of a group of [album] may be chosen here (issue
  /// #314): in an ordinary album the viewer pages through itself, by a
  /// caller who may edit it — not offered rather than refused (#49), so a
  /// share link without `edit` never sees the choice.
  bool mayChooseRepresentative(AlbumInfo album) =>
      album.kind == AlbumKind.album &&
      !route.fromSearch &&
      route.newsKey == null &&
      rightsOf(context, album).mayEdit;

  /// Makes [member] the picture of [group] of [album] (issue #314).
  ///
  /// The group of a burst ([isStackGroup]) becomes a stored group of its
  /// shots on the way, see [storeStack]. Inside an edit session the choice
  /// goes into the buffer, saved with the album's other edits; outside of
  /// one it is written at once, the whole album as the edit mode's Save
  /// writes it, and a refused write takes it back and says the server's own
  /// reason.
  Future<void> chooseRepresentative(
    AlbumInfo album,
    ImageGroup group,
    ImagePart member,
  ) async {
    var index = group.images.indexWhere((image) => identical(image, member));
    if (index < 0 || index == group.representative && !isStackGroup(group)) {
      return;
    }
    var session = navigator.delegate.editSession(statePath);
    var editing = session.editMode;
    if (!editing && refuseWhileOffline(context)) {
      return;
    }
    var parts = album.parts;
    var representative = group.representative;
    setState(() {
      if (isStackGroup(group)) {
        storeStack(album, group, member);
        AlbumInitializer().init(album);
      } else {
        group.representative = index;
      }
    });
    if (editing) {
      session.dirty = true;
      return;
    }
    var done = await writeAction(context, () => client.saveAlbum(path, album));
    if (done != null) {
      return;
    }
    // Nothing was stored: the album says what the server holds.
    void undo() {
      album.parts = parts;
      group.representative = representative;
      AlbumInitializer().init(album);
    }

    mounted ? setState(undo) : undo();
  }

  /// The name of the image a route inside an album names.
  static String _imageName(VAlbumRoute route) => switch (route) {
        ImageRoute(name: var name) => name,
        AlternativesRoute(name: var name) => name,
        MemberRoute(name: var name) => name,
        ListingOrAlbumRoute() => "",
        PersonsRoute() => "",
        TrashRoute() => "",
        DuplicatesRoute() => "",
        SimilarRoute() => "",
        StatusRoute() => "",
        SearchRoute() => "",
        NewsRoute() => "",
      };

  /// Every image of the album by its file name, group members included.
  ///
  /// The [AlbumInfo.imageByName] of the model is transient and left empty by
  /// the [AlbumInitializer], so the lookup is built here.
  static Map<String, ImagePart> _imageByName(AlbumInfo album) {
    var result = <String, ImagePart>{};
    for (var part in album.parts) {
      if (part is ImagePart) {
        result[part.name] = part;
      } else if (part is ImageGroup) {
        for (var image in part.images) {
          result[image.name] = image;
        }
      }
    }
    return result;
  }

  /// Keeps the scroll offset of the listing or album across a visit to one of
  /// its images.
  Widget _remembersScrollOffset(Widget content) => _ScrollMemory(
        delegate: navigator.delegate,
        path: statePath,
        child: content,
      );

  @override
  Widget visitImagePart(ImagePart self, BuildContext arg) {
    return showImageView(self);
  }

  @override
  Widget visitImageGroup(ImageGroup self, BuildContext arg) {
    return showImageView(self);
  }

  /// The viewer of the given image (a group is shown by its representative).
  ///
  /// If the image is (or belongs to) an [ImageGroup], the viewer offers the
  /// "down" chevron opening the group's alternatives view, see [showGroupView].
  Widget showImageView(AbstractImage self) => ImageView(
        client: client,
        baseUrl: baseUrl,
        image: self,
        onShowImage: showImage,
        onShowGroup: showGroupView,
        onUp: navigator.up,
        // A viewer opened from the overview of the photographs in several
        // albums leads back there, and says so (issue #228).
        upTooltip: duplicatesUpTooltip,
        // Where a photo of one's own can be taken back out of somebody else's
        // album, see issue #53: the album this route names is the folder the
        // move is posted to.
        // Never from a search, saved or not (issue #227): the photograph lies
        // in another album, where it is taken back.
        albumPath: route.fromSearch || self.owner?.kind == AlbumKind.search
            ? null
            : path,
        onTakenBack: takenBack,
        // The sidecar the viewer's album is, written whole with a changed
        // description (issue #80), and whether that goes into the album's
        // editing buffer instead. Not the search view's results, nor the copy
        // of the album an entry of the bell shows (#268): neither is a
        // sidecar, and a description is written into the album the photo
        // lies in instead (#294).
        editPath: route.fromSearch || route.newsKey != null ? null : path,
        // Where the album a photo lies in is found from, which is where the
        // viewer writes: the same photo, the same actions, wherever it was
        // opened from (issue #294).
        folderPath: path,
        editing: !route.fromSearch &&
            route.newsKey == null &&
            navigator.delegate.editSession(statePath).editMode,
        onEdited: () => navigator.delegate.editSession(statePath).dirty = true,
        hasUnsavedEdits: () => navigator.delegate.editSession(statePath).dirty,
        // Where a photo taken back out of this album lands is forgotten, so
        // that the target is fetched anew when it is next shown, see #134.
        delegate: navigator.delegate,
      );

  /// Leaves a photo that was taken back out of this album, see issue #53.
  ///
  /// The photo is gone from where the viewer stands, so the viewer leaves; the
  /// album and the listing showing it by an index picture are both forgotten,
  /// because either may have changed by the move.
  void takenBack() {
    var self = path;
    if (self.isNotEmpty) {
      navigator.delegate.forget(self.sublist(0, self.length - 1));
    }
    navigator.up();
    // After the way up: the album is the route now, and this is what fetches
    // it again, exactly as a move out of the album's edit mode does.
    navigator.reload();
  }

  /// What the way up of a view of an image is called where it leads back to
  /// the overview of the photographs in several albums (issues #228, #231),
  /// `null` where it leads to the album.
  String? get duplicatesUpTooltip => route.fromDuplicates
      ? AppLocalizations.of(context)!.duplicatesBack
      : route.fromSimilar
          ? AppLocalizations.of(context)!.similarBack
          : route.fromSearch
              ? AppLocalizations.of(context)!.searchBack
              : null;

  /// Opens the "alternatives" view listing all images of the given group.
  ///
  /// The way back of a viewer opened from the overview of the photographs in
  /// several albums is kept: the alternatives lead back there too (#231).
  void showGroupView(ImageGroup group) => navigator.go(AlternativesRoute(
        path,
        group.thumbnailName,
        fromDuplicates: route.fromDuplicates,
        fromSimilar: route.fromSimilar,
      ));

  /// An [ErrorInfo] answered with a success status: the server's message is
  /// all there is, shown by the same page as every failed load.
  @override
  Widget visitErrorInfo(ErrorInfo self, BuildContext arg) =>
      buildError(VAlbumException(self.message));

  @override
  Widget visitHeading(Heading self, BuildContext arg) {
    throw UnimplementedError();
  }

  /// Adds photos to the album, asking first where they come from (issue #64).
  ///
  /// Two ways in, and the device decides which of them are offered: the
  /// in-app picker over the phone's own photo library — the way past the
  /// hundred-item cap of the system picker — and the system picker itself.
  /// A platform without a photo library ([PhotoLibrary.available]) is not
  /// asked at all: there is one way to pick a file in a browser, and a menu
  /// with a single entry is worse than no menu.
  void uploadImages() async {
    if (refuseWhileOffline(context)) {
      return;
    }
    var library = PhotoLibraryScope.maybeOf(context);
    if (library == null || !library.available) {
      await uploadFromFiles();
      return;
    }
    var source = await askUploadSource(context);
    if (source == null) {
      // The sheet was dismissed; nothing was asked for, nothing is said.
      return;
    }
    if (!mounted) {
      return;
    }
    if (source == UploadSource.library) {
      await uploadFromLibrary(library);
    } else {
      await uploadFromFiles();
    }
  }

  /// Uploads what the user picks in the in-app picker (issue #64).
  ///
  /// The picked items become [UploadFile]s exactly as the camera-roll sync
  /// makes them, see [PhotoItem.upload]: the contents are opened when they are
  /// transferred, never pulled into memory as a whole.
  Future<void> uploadFromLibrary(PhotoLibrary library) async {
    var picked = await pickFromLibrary(context, library);
    if (picked.isEmpty) {
      return;
    }
    if (!mounted) {
      if (kDebugMode) {
        print("context gone");
      }
      return;
    }
    await uploadPicked([for (var item in picked) item.upload]);
  }

  /// Uploads what the user picks in the system's picker — photographs and
  /// videos alike (issue #197), see [mediaPicker].
  Future<void> uploadFromFiles() async {
    var files = await mediaPicker(AppLocalizations.of(context)!);
    if (kDebugMode) {
      print("files picked ${files.map((e) => e.name)}");
    }

    if (files.isEmpty) {
      return;
    }

    var uploads = await uploadFilesOf(files);

    if (!mounted) {
      if (kDebugMode) {
        print("context gone");
      }
      return;
    }

    await uploadPicked(uploads);
  }

  /// Uploads the given files into the album that is displayed.
  ///
  /// Only contents the album does not hold yet are transferred, see
  /// [VAlbumClient.uploadNew]: an upload retried after a lost connection never
  /// creates a second copy of a photo. What happened is said on the screen —
  /// both what was uploaded and what was already there.
  ///
  /// The dialog stays up until the server has answered (issue #59) and is
  /// closed by this code, never by a value reaching a maximum: a dialog that
  /// ends at 100 % used to vanish while most of the photos were still in
  /// flight on a slow link, leaving the user with an album that showed nothing
  /// and no dialog to explain it. What it shows is one measurement, images,
  /// and the wheel shows the percentage of the transfer, see
  /// [UploadProgressDialog] and issue #70.
  Future<void> uploadPicked(List<UploadFile> uploads) async {
    if (refuseWhileOffline(context)) {
      return;
    }
    // The screen stays on for as long as the upload runs (issue #63): a locked
    // screen is a backgrounded app, and Android's Doze suspends its network
    // and closes the socket under a transfer that takes minutes. Released in
    // the `finally`, on every way out — success, failure and cancellation
    // alike.
    var wakelock = WakelockScope.of(context);
    await wakelock.keepAwake(true);
    try {
      if (!mounted) {
        return;
      }
      await _uploadPicked(uploads);
    } finally {
      await wakelock.keepAwake(false);
    }
  }

  /// The upload itself, see [uploadPicked].
  Future<void> _uploadPicked(List<UploadFile> uploads) async {
    var l10n = AppLocalizations.of(context)!;
    var handle = UploadHandle();
    // What the dialog shows, fed by the one callback of [VAlbumClient.uploadNew]
    // (issue #70): images, and the fraction the wheel draws.
    var progress = ValueNotifier<UploadProgress>(
      UploadProgress.start(uploads.length),
    );
    // The last count the server confirmed, which a failure speaks of, see
    // [interruptedUploadMessage] and issues #64 and #194.
    var shown = 0;
    var navigator = Navigator.of(context, rootNavigator: true);
    var open = true;
    void closeDialog() {
      if (!open) {
        return;
      }
      open = false;
      if (navigator.mounted) {
        navigator.pop();
      }
    }

    unawaited(
      showAppDialog<void>(
        context: context,
        // Only the Cancel button ends this, and only by ending the upload:
        // a tap beside the dialog must not hide a transfer that is running.
        barrierDismissible: false,
        builder: (context) => UploadProgressDialog(
          progress: progress,
          onCancel: () {
            if (kDebugMode) {
              print("upload aborted");
            }
            handle.cancel();
          },
        ),
      ).then((_) => open = false),
    );

    if (kDebugMode) {
      print("upload started");
    }

    var messenger = ScaffoldMessenger.of(context);
    // An upload into the inbox is an upload of new photos, and goes where
    // this device sends them (issue #240): the inbox, or for a while the
    // album chosen instead — with the fallback to the inbox where that album
    // refuses. An upload into any other album goes into that album.
    var route = await _routeOf(path);
    Future<UploadSummary> attempt(List<String> into) => client.uploadNew(
          into,
          uploads,
          onProgress: (report) {
            // Only what the server has confirmed: the preparing phase counts
            // the file it is hashing, which is nothing anybody received, see
            // [UploadProgress.imagesDone]. The dialog counts the images *sent*
            // (issue #194), but a failure speaks of what is on the server —
            // the dialog's "sent" and the failure's "on the server" are two
            // words for two numbers, and only the second one is a promise.
            if (report.phase != UploadPhase.preparing) {
              shown = report.imagesDone;
            }
            progress.value = report;
          },
          handle: handle,
        );
    UploadSummary summary;
    try {
      summary = await (route == null ? attempt(path) : route.send(attempt));
    } catch (error) {
      closeDialog();
      progress.dispose();
      // The server said why it refused, or the transfer was lost after some
      // of the photos had arrived (issue #63) — either way it is a plain
      // sentence, never the raw exception, which is in the diagnostics log.
      var partial = error is UploadInterrupted ? error : null;
      // A lost connection is told in the same plain words, even where not a
      // single photo made it: a `ClientException` about a broken pipe says
      // nothing to the person holding the phone, and the raw text is in the
      // diagnostics log where a bug report can fetch it. The count is the one
      // the server confirmed, see [shown].
      var lost = partial == null && VAlbumClient.isTransportFailure(error)
          ? interruptedUploadMessage(
              l10n,
              cause: uploadConnectionLost(l10n),
              onServer: shown,
              total: uploads.length,
              remaining: uploads.length - shown,
            )
          : null;
      _tell(
        messenger,
        SnackBar(
          content: Text(
            partial?.message ?? lost ?? l10n.uploadFailed("$error"),
          ),
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 8),
        ),
      );
      // What did arrive belongs on the screen: the album is fetched again
      // after a partial failure exactly as after a complete upload.
      if (mounted && (partial?.summary.onServer ?? 0) > 0) {
        reload();
      }
      return;
    }

    closeDialog();
    progress.dispose();

    if (kDebugMode) {
      print("upload complete: ${summary.messageOf(l10n)}");
    }

    var said = summary.messageOf(l10n);
    // Where the photos went, when that is not the inbox the user is looking
    // at, and why, when the album they were meant for refused (issue #240).
    var routeNotice = route?.notice;
    if (routeNotice != null) {
      said = "$said ${noticeText(routeNotice, l10n)}";
    }
    var target = route?.target;
    if (target != null && summary.stored > 0) {
      said = "$said ${l10n.uploadTargetWentTo(target.name)}";
    }
    _tell(
      messenger,
      SnackBar(
        content: Text(said),
        // A file that was not taken is named, which takes longer to read
        // (issue #186), and so is where the photos went.
        duration: Duration(
            seconds: summary.refused.isEmpty && route?.notice == null ? 4 : 10),
      ),
    );

    // The server's background makes the new pictures within a second or two
    // (issue #258): the page showing them asks again soon, see
    // [NotReadyReAsk].
    if (summary.stored > 0) {
      noteUpload();
    }

    // The upload outlives the view it was started from: on a slow link the
    // user is long gone by the time the server answers. Refreshing a view that
    // is no longer there is not worth any machinery — the next visit fetches
    // the album from the server anyway — but it must not throw either.
    if (!mounted) {
      if (kDebugMode) {
        print("album view gone, no reload after upload");
      }
      return;
    }
    reload();
  }

  /// The route an upload into [path] takes, `null` where [path] is not the
  /// inbox of the space (issue #240): only new photos follow the upload
  /// target, and an upload into the inbox is that.
  Future<UploadRoute?> _routeOf(List<String> path) async {
    var scope = UploadTargetScope.maybeOf(context);
    var inbox = CallerInfo.maybeOf(context)?.inboxPath ?? const <String>[];
    if (scope == null ||
        scope.client == null ||
        inbox.isEmpty ||
        !listEquals(inbox, path)) {
      return null;
    }
    return UploadRoute.open(
      targets: scope.targets,
      client: client,
      inbox: inbox,
    );
  }

  /// Shows [bar], unless the messenger is gone with the screen.
  void _tell(ScaffoldMessengerState messenger, SnackBar bar) {
    if (!messenger.mounted) {
      if (kDebugMode) {
        print("no messenger for ${bar.content}");
      }
      return;
    }
    messenger.showSnackBar(bar);
  }

  /// Re-fetches the displayed resource from the server.
  ///
  /// The pictures the server had not made yet are asked for again too (issue
  /// #256), at once; meanwhile a page asks again by itself only while
  /// something is pending, see [NotReadyReAsk] and issue #258.
  void reload() {
    forgetNotReadyImages();
    if (route is SearchRoute) {
      // The search view asks the server again, see issue #227.
      navigator.delegate.searchSession(path).run(client, path);
      return;
    }
    navigator.reload();
  }

  /// Displays the given image (of the album currently loaded).
  ///
  /// Paging keeps where the viewer was opened from: a viewer of the overview
  /// of the photographs in several albums still leads back there (#228).
  void showImage(AbstractImage image) => navigator.go(switch (route) {
        ImageRoute current => current.withName(image.thumbnailName),
        _ => ImageRoute(path, image.thumbnailName,
            fromSearch: route is SearchRoute, news: route.newsKey),
      });

  /// Opens the viewer on the given part of the album — of the results of the
  /// search view, where it is the search view's, see issue #227, and of the
  /// photographs of an entry of the bell, see issue #268.
  Future<void> pushPart(AbstractImage image, String name) async =>
      navigator.go(ImageRoute(path, name,
          fromSearch: route is SearchRoute, news: route.newsKey));

  /// Descends into the child folder of the displayed listing.
  void showElement(String name) =>
      navigator.go(ListingOrAlbumRoute([...path, name]));

  /// Shows the listing or album at the given path.
  ///
  /// The path is relative to the root of the caller's space, not to the view
  /// currently shown: an album created in a folder with a placement rule is
  /// filed somewhere else entirely, and the server says where, see issue #48.
  void showPath(List<String> path) => navigator.go(ListingOrAlbumRoute(path));

  /// Shows the root listing.
  void showRoot() => navigator.home();

  /// Shows the listing containing the displayed one.
  void showParent() => navigator.up();
}

/// The state of editing one album, kept by the [VAlbumRouterDelegate] across
/// the views of the album, see [VAlbumRouterDelegate.editSession].
class AlbumEditSession {
  /// Whether the album is in the edit mode.
  bool editMode = false;

  /// The selected album parts (an [ImageGroup] is selected as a whole).
  final Set<AlbumPart> selection = {};

  /// The part clicked last, the anchor of a shift-click range selection.
  AlbumPart? lastClicked;

  /// Whether the album carries edits that have not been written back yet.
  ///
  /// Set by every edit of the album view, cleared by a successful save. It is
  /// what the "view as" preview of issue #46 asks: the preview reloads the
  /// album from the server, which would throw unsaved edits away, so a dirty
  /// album refuses the switch instead of losing them silently.
  bool dirty = false;
}

/// Restores the scroll offset the listing or album at [path] was left with.
///
/// The scroll views of the listing and the album take their controller from
/// the ambient [PrimaryScrollController], so the offset can be kept here
/// without the views knowing about it.
class _ScrollMemory extends StatefulWidget {
  final VAlbumRouterDelegate delegate;
  final List<String> path;
  final Widget child;

  const _ScrollMemory({
    required this.delegate,
    required this.path,
    required this.child,
  });

  @override
  State<_ScrollMemory> createState() => _ScrollMemoryState();
}

class _ScrollMemoryState extends State<_ScrollMemory> {
  late final ScrollController controller = ScrollController(
    initialScrollOffset: widget.delegate.scrollOffset(widget.path),
  );

  @override
  void initState() {
    super.initState();
    // The offset is remembered while scrolling, not on dispose: the scroll
    // view is disposed before its ancestors, so by then its position is gone.
    controller.addListener(_remember);
  }

  @override
  void dispose() {
    controller.removeListener(_remember);
    controller.dispose();
    super.dispose();
  }

  void _remember() {
    // `controller.offset` throws if more than one scroll view is attached.
    var positions = controller.positions;
    if (positions.length == 1) {
      widget.delegate.rememberScrollOffset(widget.path, positions.first.pixels);
    }
  }

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
        controller: controller,
        // The listing and the album scroll on every platform, not only on the
        // mobile ones the primary controller is inherited on by default.
        automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
        child: widget.child,
      );
}

/// A popup menu of [entries], each an [Action] run on selection.
///
/// [icon] replaces the theme's three dots where the menu stands on a
/// background of its own — the viewer's black, where every other control is a
/// white overlay button (#155).
Widget menu(
  BuildContext context,
  List<PopupMenuEntry<Action>> entries, {
  Widget? icon,
}) =>
    PopupMenuButton<Action>(
      icon: icon,
      itemBuilder: (context) => entries,
      onSelected: (action) => action(context),
    );

/// A menu entry that only tells: a label and, at the other end of the row,
/// the current state the entries below it change.
PopupMenuEntry<Action> menuLabel(String text, String value, {Key? valueKey}) =>
    PopupMenuItem<Action>(
      enabled: false,
      child: Row(
        children: [
          Flexible(child: Text(text)),
          const SizedBox(width: 16),
          Text(value, key: valueKey),
        ],
      ),
    );

PopupMenuItem<Action> menuItem(
  IconData icon,
  String text,
  Action action, {
  bool enabled = true,
}) =>
    PopupMenuItem<Action>(
      value: action,
      enabled: enabled,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Icon(icon, color: enabled ? Colors.blueAccent : Colors.grey),
          ),
          // Wraps instead of overflowing the menu at a long text.
          Flexible(child: Text(text)),
        ],
      ),
    );

/// The look of every screen of the app, one for its three `MaterialApp`s, in
/// the system's light or dark [brightness] (issue #310): the settings and the
/// other forms follow the system, the pages of photographs are black in both,
/// see `page_app_bar.dart`.
///
/// A dialog keeps [DialogSpacing.inset] from the screen's edges, 12 pixels to
/// the sides, not Flutter's 40: on a phone those 40 on each side left a dialog
/// 280 of 360 pixels wide, a narrow column of wrapped lines inside a wide
/// frame. On a wider screen the dialog is as wide as its content asks, and the
/// margin is never seen.
ThemeData appTheme({Brightness brightness = Brightness.light}) => ThemeData(
      brightness: brightness,
      primarySwatch: Colors.blue,
      // The dialogs' own widgets set these too, see `dialog_style.dart`;
      // here they reach the dialogs Flutter builds itself (the about dialog).
      dialogTheme: const DialogThemeData(
        insetPadding: DialogSpacing.inset,
        actionsPadding: DialogSpacing.actions,
      ),
    );
