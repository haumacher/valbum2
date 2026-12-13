/// The uncaught errors of the app (issue #337): written into the diagnostics
/// log, and a part of the page that failed shown as a message with "Reload"
/// instead of the grey box of Flutter's release build.
///
/// Three hooks, installed by `main()` before `runApp` (see
/// [installAppErrorHooks]) and nowhere else: under test the binding owns
/// [FlutterError.onError] and installs its own for every test, and a hook set
/// at import time would swallow what the test wants to see. Each hook keeps
/// the handler it replaces and calls it besides writing the log, so that the
/// console report of a debug build and the failing of a test stay as they
/// were.
///
/// Nothing leaves the device: an entry is a line of the diagnostics log like
/// any other, copied by the user or by nobody.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show DiagnosticsDebugCreator;

import 'diagnostics.dart';
import 'l10n/app_localizations.dart';

/// The headline of every entry of an uncaught error.
const String appErrorHeadline = "The app ran into an error";

/// How far apart two occurrences of the same error may be and still be one
/// entry: an error of a build repeats frame after frame.
const Duration appErrorWindow = Duration(seconds: 10);

/// How many lines of the stack trace an entry keeps.
const int appErrorStackLines = 30;

/// How many lines of the exception's message an entry keeps.
const int appErrorMessageLines = 10;

/// What the [AppErrorBox] says where no [AppLocalizations] are above it.
const String appErrorFallbackText = "Something went wrong here.";

/// What the reload button of the [AppErrorBox] says where no
/// [AppLocalizations] are above it.
const String appErrorFallbackReload = "Reload";

/// The narrowest and the lowest room in which the [AppErrorBox] shows its
/// sentence and its button; in less it shows a warning icon.
const Size appErrorBoxMinimum = Size(240, 140);

/// Installs the three hooks of the app, see the library comment: called by
/// `main()` before `runApp`, and by a test that restores what it replaced.
void installAppErrorHooks() {
  var previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    try {
      if (previousFlutter != null) {
        previousFlutter(details);
      } else {
        FlutterError.presentError(details);
      }
    } finally {
      AppErrors.record(details);
    }
  };
  var previousPlatform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    AppErrors.recordPlain(error, stack);
    // What happened to an unhandled error before: the handler there was
    // decides, and without one the engine reports it as it always did.
    return previousPlatform?.call(error, stack) ?? false;
  };
  ErrorWidget.builder = (details) => AppErrorBox(details: details);
}

/// Where an uncaught error is written: the diagnostics log of the app, and
/// the route the app shows, set by the [AppRestart] around the router's
/// pages while it is mounted.
class AppErrors {
  AppErrors._();

  /// The log errors are written into; `null` while no [AppRestart] is
  /// mounted (the app starting, the first screen).
  static DiagnosticsLog? _log;

  /// The route shown, as a location; `null` where none is known.
  static String? Function()? _route;

  /// Who attached [_log], so that only that one detaches it.
  static Object? _owner;

  /// The entries of errors that came while no log was attached, the first
  /// few, written into the log when one is attached.
  static final List<_Entry> _pending = [];

  /// How many entries are kept while no log is attached.
  static const int _pendingCapacity = 20;

  /// The log errors are written into now.
  static DiagnosticsLog? get log => _log;

  /// Writes errors into [log] from now on, and [route] says the route shown;
  /// what came before any log was attached is written into it first.
  static void attach(
    Object owner,
    DiagnosticsLog? log, {
    String? Function()? route,
  }) {
    _owner = owner;
    _log = log;
    _route = route;
    if (log != null && _pending.isNotEmpty) {
      var pending = [..._pending];
      _pending.clear();
      for (var entry in pending) {
        _write(log, entry);
      }
    }
  }

  /// Stops writing into the log [owner] attached.
  static void detach(Object owner) {
    if (!identical(_owner, owner)) {
      return;
    }
    _owner = null;
    _log = null;
    _route = null;
  }

  /// Forgets the log, the route and what is pending: a test's clean slate.
  @visibleForTesting
  static void reset() {
    _writing = false;
    _owner = null;
    _log = null;
    _route = null;
    _pending.clear();
  }

  /// Records an error the framework reported (a build, a layout, a paint, a
  /// gesture). Never throws.
  static void record(FlutterErrorDetails details) {
    try {
      _add(_Entry.of(
        error: details.exception,
        stack: details.stack,
        library: _safe(() => details.library),
        context: _safe(() => details.context?.toDescription()),
        widget: _widgetOf(details),
        route: _routeShown(),
      ));
    } catch (error) {
      _failed(error);
    }
  }

  /// Records an error no handler caught, outside the framework (a timer, a
  /// future). Never throws.
  static void recordPlain(Object error, StackTrace? stack) {
    try {
      _add(_Entry.of(
        error: error,
        stack: stack,
        context: "outside the widget tree (a timer, a future, a callback)",
        route: _routeShown(),
      ));
    } catch (failure) {
      _failed(failure);
    }
  }

  static void _add(_Entry entry) {
    var log = _log;
    if (log != null) {
      _write(log, entry);
    } else if (_pending.length < _pendingCapacity) {
      _pending.add(entry);
    }
  }

  /// Whether an entry is being written: an error a listener of the log
  /// raises while it is told of the entry is not written again, or the two
  /// would call each other without end.
  static bool _writing = false;

  static void _write(DiagnosticsLog log, _Entry entry) {
    if (_writing) {
      return;
    }
    _writing = true;
    try {
      log.record(
        appErrorHeadline,
        facts: entry.facts,
        cause: entry.cause,
        window: appErrorWindow,
      );
    } catch (error) {
      _failed(error);
    } finally {
      _writing = false;
    }
  }

  /// The route shown: the address of the browser, which carries the token
  /// of a link session as well; off the web the router's location.
  static String? _routeShown() {
    try {
      var route = kIsWeb ? Uri.base.toString() : _route?.call();
      return route == null ? null : maskUrl(route);
    } catch (_) {
      return null;
    }
  }

  /// The widget that threw, where the framework says it: a debug build
  /// names it in the information of a build error.
  static String? _widgetOf(FlutterErrorDetails details) {
    try {
      var collector = details.informationCollector;
      if (collector == null) {
        return null;
      }
      for (var node in collector()) {
        if (node is DiagnosticsDebugCreator) {
          var creator = node.value;
          if (creator is DebugCreator) {
            return creator.element.widget.toStringShort();
          }
        }
      }
    } catch (_) {
      // Not known.
    }
    return null;
  }

  static void _failed(Object error) {
    try {
      debugPrint("Could not record an app error: $error");
    } catch (_) {
      // Nothing is left to tell it with.
    }
  }
}

/// [read]'s answer, or a note that it could not be read; never throws.
String? _safe(String? Function() read) {
  try {
    return read();
  } catch (error) {
    return _unreadable(error);
  }
}

String _unreadable(Object error) {
  try {
    return "(could not be read: ${error.runtimeType})";
  } catch (_) {
    return "(could not be read)";
  }
}

/// One error, as the log writes it.
class _Entry {
  final List<String> facts;
  final String cause;

  _Entry(this.facts, this.cause);

  factory _Entry.of({
    required Object error,
    StackTrace? stack,
    String? library,
    String? context,
    String? widget,
    String? route,
  }) {
    var type = _safe(() => error.runtimeType.toString()) ?? "?";
    var message = _safe(() => error.toString()) ?? "";
    var messageLines = [
      for (var line in message.split("\n"))
        if (line.trim().isNotEmpty) line.trimRight()
    ];
    var stackLines = [
      for (var line in (_safe(() => stack?.toString()) ?? "").split("\n"))
        if (line.trim().isNotEmpty) line.trimRight()
    ];
    var facts = [
      "Exception: $type",
      if (messageLines.isEmpty) "Message: (none)",
      for (var (index, line) in messageLines.take(appErrorMessageLines).indexed)
        index == 0 ? "Message: $line" : "  $line",
      if (library != null) "Library: $library",
      if (context != null) "Context: $context",
      if (widget != null) "Widget: $widget",
      "Route: ${route ?? "(not known)"}",
      if (stackLines.isEmpty) "Stack: (none)",
      if (stackLines.isNotEmpty) "Stack:",
      for (var line in stackLines.take(appErrorStackLines)) "  $line",
    ];
    var top = stackLines.isEmpty ? "" : stackLines.first;
    return _Entry(
      facts,
      "app error | $type | ${messageLines.join(" ")} | $top",
    );
  }
}

/// What a part of the page that failed to build shows instead of the grey
/// box of the release build: centred on the page's background the sentence
/// and "Reload" — or, where the room is too small for both (a tile, a chip),
/// a warning icon with the sentence as its tooltip.
///
/// Builds with nothing above it — no [AppLocalizations], no [Theme], no
/// [Directionality], no [Overlay]: the part that failed may be above them.
/// "Reload" is shown only below an [AppRestart], which it asks.
class AppErrorBox extends StatelessWidget {
  /// The error the part failed with, see [ErrorWidget.builder].
  final FlutterErrorDetails? details;

  const AppErrorBox({super.key, this.details});

  @override
  Widget build(BuildContext context) {
    var texts = AppLocalizations.of(context);
    var sentence = texts?.errorHere ?? appErrorFallbackText;
    var theme = Theme.of(context);
    var restart = AppRestart.maybeOf(context);
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: LayoutBuilder(builder: (context, constraints) {
          var roomy = constraints.maxWidth >= appErrorBoxMinimum.width &&
              constraints.maxHeight >= appErrorBoxMinimum.height;
          if (!roomy) {
            var icon = Icon(
              Icons.warning_amber_rounded,
              key: const Key("error-icon"),
              size: 18,
              color: theme.colorScheme.error,
              semanticLabel: sentence,
            );
            return Center(
              child: Overlay.maybeOf(context) == null
                  ? icon
                  : Tooltip(message: sentence, child: icon),
            );
          }
          return Material(
            type: MaterialType.transparency,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      sentence,
                      key: const Key("error-here"),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                    if (restart != null) ...[
                      const SizedBox(height: 16),
                      FilledButton(
                        key: const Key("error-reload"),
                        onPressed: restart.restart,
                        child: Text(texts?.reload ?? appErrorFallbackReload),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Builds the app's page anew (issue #337): around the router's pages, it
/// holds the key of the page tree below it ([AppRestartBoundary]) and
/// replaces it on [AppRestartState.restart] — after [onRestart] has
/// forgotten what the session loaded for the route — so that every state of
/// a page that failed starts afresh, as a reload of the browser page would,
/// while the sign-in above it stays.
///
/// While mounted it is where [AppErrors] write: into [log], with the route
/// [route] says.
class AppRestart extends StatefulWidget {
  /// Forgets what the session has loaded for the route shown.
  final VoidCallback? onRestart;

  /// The diagnostics log of the app, see [AppErrors.attach].
  final DiagnosticsLog? log;

  /// The route shown, as a location, see [AppErrors.attach].
  final String? Function()? route;

  final Widget child;

  const AppRestart({
    super.key,
    this.onRestart,
    this.log,
    this.route,
    required this.child,
  });

  /// The [AppRestart] above [context], `null` where there is none (the part
  /// that failed is above the router's pages).
  static AppRestartState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_AppRestartScope>()?.state;

  @override
  State<AppRestart> createState() => AppRestartState();
}

class AppRestartState extends State<AppRestart> {
  /// Counts the restarts; the key of the page tree, see
  /// [AppRestartBoundary].
  int _generation = 0;

  /// How often the page was built anew.
  int get generation => _generation;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(AppRestart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _attach();
  }

  @override
  void dispose() {
    AppErrors.detach(this);
    super.dispose();
  }

  void _attach() => AppErrors.attach(this, widget.log, route: widget.route);

  /// Forgets what was loaded for the route and builds the page tree below
  /// anew.
  void restart() {
    widget.onRestart?.call();
    setState(() => _generation++);
  }

  @override
  Widget build(BuildContext context) => _AppRestartScope(
        state: this,
        generation: _generation,
        child: widget.child,
      );
}

class _AppRestartScope extends InheritedWidget {
  final AppRestartState state;
  final int generation;

  const _AppRestartScope({
    required this.state,
    required this.generation,
    required super.child,
  });

  @override
  bool updateShouldNotify(_AppRestartScope oldWidget) =>
      generation != oldWidget.generation;
}

/// The root of one page below an [AppRestart]: keyed by its generation, so
/// that a restart replaces everything below it.
class AppRestartBoundary extends StatelessWidget {
  final Widget child;

  const AppRestartBoundary({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    var scope = context.dependOnInheritedWidgetOfExactType<_AppRestartScope>();
    return KeyedSubtree(
      key: ValueKey(scope?.generation ?? 0),
      child: child,
    );
  }
}
