/// The uncaught errors of the app (issue #337): written into the diagnostics
/// log, and a part of the page that failed shown as "Something went wrong
/// here." with "Reload" instead of a grey box.
library;

import 'dart:async';
import 'dart:ui' show ErrorCallback, PlatformDispatcher;

import 'package:flutter/foundation.dart' show FlutterExceptionHandler;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/resource.dart';

import 'util/fake_image_http.dart';
import 'util/fixtures.dart';
import 'util/l10n.dart';

/// The three hooks as they were, see [restoreHooks].
typedef Hooks = (
  FlutterExceptionHandler?,
  ErrorCallback?,
  ErrorWidgetBuilder,
);

Hooks saveHooks() => (
      FlutterError.onError,
      PlatformDispatcher.instance.onError,
      ErrorWidget.builder,
    );

void restoreHooks(Hooks hooks) {
  FlutterError.onError = hooks.$1;
  PlatformDispatcher.instance.onError = hooks.$2;
  ErrorWidget.builder = hooks.$3;
  AppErrors.reset();
}

/// Runs [body] with the hooks of `main()` installed over the test binding's,
/// and restores them before the binding looks: it checks
/// [ErrorWidget.builder] at the end of the test body, before any tear-down.
Future<void> withAppErrorHooks(Future<void> Function() body) async {
  var saved = saveHooks();
  installAppErrorHooks();
  try {
    await body();
  } finally {
    restoreHooks(saved);
  }
}

/// A widget that throws in `build` while [throwsLeft] says so.
class Thrower extends StatefulWidget {
  final ValueNotifier<int> throwsLeft;

  const Thrower(this.throwsLeft, {super.key});

  @override
  State<Thrower> createState() => ThrowerState();
}

class ThrowerState extends State<Thrower> {
  @override
  Widget build(BuildContext context) {
    if (widget.throwsLeft.value > 0) {
      widget.throwsLeft.value--;
      throw StateError("the part failed");
    }
    return const Text("shown", textDirection: TextDirection.ltr);
  }
}

/// A listing whose page throws while its client says so.
class ThrowingListing extends ListingInfo {
  final OnceFailingClient owner;

  ThrowingListing(this.owner) : super(title: "Reisen");

  @override
  R visitResource<R, A>(ResourceVisitor<R, A> v, A arg) {
    if (owner.throwsLeft > 0) {
      owner.throwsLeft--;
      throw StateError("the page failed");
    }
    return super.visitResource(v, arg);
  }
}

/// The app's client, answering a [ThrowingListing] for every folder.
class OnceFailingClient extends VAlbumClient {
  int throwsLeft = 1;
  int loads = 0;

  OnceFailingClient(VAlbumClient base)
      : super(
          dataUrl: base.dataUrl,
          token: base.token,
          httpClient: base.httpClient,
          log: base.log,
        );

  @override
  Future<Resource?> loadResource(List<String> path) async {
    loads++;
    return ThrowingListing(this);
  }
}

Widget inApp(Widget child) => MaterialApp(
      localizationsDelegates: testLocalizationsDelegates,
      supportedLocales: testSupportedLocales,
      home: Scaffold(body: child),
    );

Finder get errorText => find.byKey(const Key("error-here"));
Finder get errorReload => find.byKey(const Key("error-reload"));
Finder get errorIcon => find.byKey(const Key("error-icon"));

void main() {
  tearDown(AppErrors.reset);

  group("a part of the page that failed", () {
    testWidgets("shows the message and Reload, and one entry in the log",
        (tester) async {
      var log = DiagnosticsLog();
      var throwsLeft = ValueNotifier(1);
      await withAppErrorHooks(() async {
        await tester.pumpWidget(inApp(AppRestart(
          log: log,
          route: () => "/Reisen/",
          child: AppRestartBoundary(child: Thrower(throwsLeft)),
        )));
        expect(tester.takeException(), isStateError,
            reason: "the test binding still sees the error");

        expect(errorText, findsOneWidget);
        expect(find.text("Something went wrong here."), findsOneWidget);
        expect(errorReload, findsOneWidget);
        expect(find.text("Reload"), findsOneWidget);
        expect(find.byType(ErrorWidget), findsNothing, reason: "no grey box");

        var entry = log.entries.single;
        expect(entry.headline, "The app ran into an error");
        expect(entry.facts, contains("Exception: StateError"));
        expect(entry.facts, contains("Message: Bad state: the part failed"));
        expect(entry.facts, contains("Library: widgets library"));
        expect(entry.facts, contains("Route: /Reisen/"));
        expect(entry.facts.any((fact) => fact.startsWith("Context: ")), isTrue);
        expect(entry.facts, contains("Widget: Thrower"));
        var stack = entry.facts.indexOf("Stack:");
        expect(stack, greaterThan(0));
        expect(entry.facts[stack + 1], contains("ThrowerState.build"));
        expect(entry.facts.length - stack - 1,
            lessThanOrEqualTo(appErrorStackLines));

        // The same error again, as a build repeating it frame after frame.
        throwsLeft.value = 1;
        await tester.pumpWidget(inApp(AppRestart(
          log: log,
          route: () => "/Reisen/",
          child: AppRestartBoundary(child: Thrower(throwsLeft)),
        )));
        expect(tester.takeException(), isStateError);
        expect(log.entries, hasLength(1), reason: "the same error, once");
        expect(log.entries.single.count, 2);
        expect(log.entries.single.message, contains("Repeated: 2 times"));
      });
    });

    testWidgets("is built anew by Reload, with a new state", (tester) async {
      var log = DiagnosticsLog();
      var throwsLeft = ValueNotifier(1);
      var restarts = 0;
      await withAppErrorHooks(() async {
        await tester.pumpWidget(inApp(AppRestart(
          log: log,
          onRestart: () => restarts++,
          child: AppRestartBoundary(child: Thrower(throwsLeft)),
        )));
        expect(tester.takeException(), isStateError);
        var failed = tester.state(find.byType(Thrower));

        await tester.tap(errorReload);
        await tester.pump();

        expect(restarts, 1);
        expect(find.text("shown"), findsOneWidget);
        expect(errorText, findsNothing);
        expect(tester.state(find.byType(Thrower)), isNot(same(failed)));
      });
    });

    testWidgets("as small as a tile shows a warning icon with the sentence",
        (tester) async {
      var throwsLeft = ValueNotifier(1);
      await withAppErrorHooks(() async {
        await tester.pumpWidget(inApp(AppRestart(
          child: Center(
            child: SizedBox(
              width: 100,
              height: 100,
              child: AppRestartBoundary(child: Thrower(throwsLeft)),
            ),
          ),
        )));
        expect(tester.takeException(), isStateError);

        expect(errorIcon, findsOneWidget);
        expect(errorText, findsNothing);
        expect(errorReload, findsNothing);
        expect(
          find.ancestor(of: errorIcon, matching: find.byType(Tooltip)),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Tooltip>(
                  find.ancestor(of: errorIcon, matching: find.byType(Tooltip)))
              .message,
          "Something went wrong here.",
        );
      });
    });

    testWidgets("speaks German in a German app", (tester) async {
      var throwsLeft = ValueNotifier(1);
      await withAppErrorHooks(() async {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale("de"),
          localizationsDelegates: testLocalizationsDelegates,
          supportedLocales: testSupportedLocales,
          home: Scaffold(
            body: AppRestart(
              child: AppRestartBoundary(child: Thrower(throwsLeft)),
            ),
          ),
        ));
        expect(tester.takeException(), isStateError);

        expect(find.text("Hier ist etwas schiefgegangen."), findsOneWidget);
        expect(find.text("Neu laden"), findsOneWidget);
      });
    });
  });

  group("the error box", () {
    testWidgets("builds with nothing above it", (tester) async {
      await tester.pumpWidget(const AppErrorBox());
      expect(find.text("Something went wrong here."), findsOneWidget);
      expect(errorReload, findsNothing, reason: "no AppRestart to ask");
    });

    testWidgets("builds below an AppRestart alone, with its button",
        (tester) async {
      var restarts = 0;
      await tester.pumpWidget(AppRestart(
        onRestart: () => restarts++,
        child: const AppErrorBox(),
      ));
      expect(find.text("Reload"), findsOneWidget);
      await tester.tap(errorReload);
      await tester.pump();
      expect(restarts, 1);
    });

    testWidgets("as small as a chip builds with nothing above it",
        (tester) async {
      await tester.pumpWidget(const Center(
        child: SizedBox(width: 40, height: 20, child: AppErrorBox()),
      ));
      expect(errorIcon, findsOneWidget);
    });
  });

  group("the app's page that failed", () {
    testWidgets("shows Reload, which builds it anew keeping the sign-in",
        (tester) async {
      var log = DiagnosticsLog();
      await withFakeImageHttp(() async {
        await withAppErrorHooks(() async {
          var settings = ServerSettings(
            store: InMemorySettingsStore(),
            platformDefault: () => "http://server/valbum/data",
            token: "t0ken",
            loaded: true,
          );
          await tester.pumpWidget(VAlbumApp(
            client: clientReturning(fixture("listing.json")),
            settings: settings,
            diagnostics: log,
          ));
          await tester.pumpAndSettle();
          var app = tester.state<VAlbumAppState>(find.byType(VAlbumApp));
          var signedIn = app.client!;
          expect(signedIn.token, "t0ken");

          // The page now loads through a client whose listing throws once.
          var failing = OnceFailingClient(signedIn);
          app.router.client = failing;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isStateError);

          expect(errorText, findsOneWidget);
          expect(errorReload, findsOneWidget);
          expect(find.text("Reisen"), findsNothing);
          var entries = [
            for (var entry in log.entries)
              if (entry.headline == appErrorHeadline) entry
          ];
          expect(entries, hasLength(1));
          expect(entries.single.facts,
              contains("Message: Bad state: the page failed"));
          expect(entries.single.facts, contains("Route: /"));
          var stack = entries.single.facts.indexOf("Stack:");
          expect(entries.single.facts[stack + 1],
              contains("ThrowingListing.visitResource"));
          var failedPage = tester.state(find.byType(VAlbumView));
          expect(failing.loads, 1);

          await tester.tap(errorReload);
          await tester.pumpAndSettle();

          expect(errorText, findsNothing);
          expect(find.text("Reisen"), findsWidgets);
          expect(failing.loads, 2, reason: "what was loaded is forgotten");
          expect(tester.state(find.byType(VAlbumView)), isNot(same(failedPage)),
              reason: "the page's state starts afresh");
          // The sign-in stays.
          expect(app.client, same(signedIn));
          expect(app.router.client, same(failing));
          expect(app.settings.token, "t0ken");
          expect(app.client!.token, "t0ken");
        });
      });
    });
  });

  group("the entry", () {
    test("masks a token in the route", () {
      var log = DiagnosticsLog();
      var owner = Object();
      AppErrors.attach(owner, log, route: () => "/s/abcdefghijkl/Reisen/");
      AppErrors.recordPlain(StateError("failed"), StackTrace.current);
      var route = log.entries.single.facts
          .singleWhere((fact) => fact.startsWith("Route: "));
      expect(route, isNot(contains("abcdefghijkl")));
      expect(route, contains("ab••••••••kl"));
    });

    test("is a new one after more than ten seconds", () {
      var now = DateTime.utc(2026, 12, 13, 10);
      var log = DiagnosticsLog(now: () => now);
      AppErrors.attach(Object(), log);
      var stack = StackTrace.current;
      void fail() => AppErrors.record(FlutterErrorDetails(
            exception: StateError("again"),
            stack: stack,
            library: "widgets library",
          ));
      fail();
      now = now.add(const Duration(seconds: 9));
      fail();
      expect(log.entries, hasLength(1));
      expect(log.entries.single.count, 2);
      now = now.add(const Duration(seconds: 11));
      fail();
      expect(log.entries, hasLength(2));
    });

    test("of two different errors are two", () {
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log);
      var stack = StackTrace.current;
      AppErrors.recordPlain(StateError("one"), stack);
      AppErrors.recordPlain(StateError("two"), stack);
      AppErrors.recordPlain(ArgumentError("one"), stack);
      expect(log.entries, hasLength(3));
    });

    test("of an error whose toString throws is written all the same", () {
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log);
      expect(
        () => AppErrors.recordPlain(Unprintable(), StackTrace.current),
        returnsNormally,
      );
      expect(
        () => AppErrors.record(FlutterErrorDetails(exception: Unprintable())),
        returnsNormally,
      );
      expect(log.entries, isNotEmpty);
      expect(log.entries.first.facts, contains("Exception: Unprintable"));
      expect(
        log.entries.first.facts,
        contains("Message: (could not be read: StateError)"),
      );
    });

    test("of an error before the log is there is written once it is", () {
      AppErrors.recordPlain(StateError("early"), StackTrace.current);
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log);
      expect(log.entries.single.facts, contains("Message: Bad state: early"));
    });

    test("stops when the AppRestart that attached the log is gone", () {
      var log = DiagnosticsLog();
      var owner = Object();
      AppErrors.attach(owner, log);
      AppErrors.detach(Object());
      expect(AppErrors.log, same(log), reason: "only its owner detaches it");
      AppErrors.detach(owner);
      expect(AppErrors.log, isNull);
    });
  });

  group("the hooks of main()", () {
    late Hooks saved;
    setUp(() => saved = saveHooks());
    tearDown(() => restoreHooks(saved));

    test("are all three set and call the previous handlers", () {
      var flutterSeen = <FlutterErrorDetails>[];
      var platformSeen = <Object>[];
      FlutterError.onError = flutterSeen.add;
      PlatformDispatcher.instance.onError = (error, stack) {
        platformSeen.add(error);
        return true;
      };
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log);

      installAppErrorHooks();

      var details = FlutterErrorDetails(
        exception: StateError("framework"),
        stack: StackTrace.current,
      );
      FlutterError.onError!(details);
      expect(flutterSeen, [details], reason: "the previous handler still runs");

      var error = StateError("platform");
      expect(
        PlatformDispatcher.instance.onError!(error, StackTrace.current),
        isTrue,
        reason: "what the previous handler answered",
      );
      expect(platformSeen, [error]);

      expect(ErrorWidget.builder(details), isA<AppErrorBox>());
      expect(log.entries, hasLength(2));
    });

    test("write an error of a listener of the log only once", () {
      var reported = <FlutterErrorDetails>[];
      FlutterError.onError = reported.add;
      var log = DiagnosticsLog();
      // A listener that fails on every entry, as a section that rebuilds
      // during a build would: its error is an error of the app as well.
      log.addListener(() => throw StateError("listener failed"));
      AppErrors.attach(Object(), log);
      installAppErrorHooks();

      AppErrors.recordPlain(StateError("first"), StackTrace.current);

      expect(log.entries, hasLength(1));
      expect(reported, hasLength(1), reason: "reported, not written again");
    });

    test("leave an unhandled error unhandled where nothing handled it", () {
      PlatformDispatcher.instance.onError = null;
      installAppErrorHooks();
      expect(
        PlatformDispatcher.instance.onError!(
            StateError("platform"), StackTrace.current),
        isFalse,
      );
    });

    test("write an error of a timer, outside the framework", () async {
      var handled = <Object>[];
      PlatformDispatcher.instance.onError = (error, stack) {
        handled.add(error);
        return true;
      };
      var log = DiagnosticsLog();
      AppErrors.attach(Object(), log);
      installAppErrorHooks();

      // In the app the engine hands an error no zone caught to
      // `PlatformDispatcher.onError`. Under the test runner its own zone
      // catches such an error first, so this zone plays the engine's part.
      runZonedGuarded(() {
        Timer(Duration.zero, () => throw StateError("timer failed"));
      }, (error, stack) {
        if (!PlatformDispatcher.instance.onError!(error, stack)) {
          fail("the error was left unhandled");
        }
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(handled, hasLength(1));
      var entry = log.entries.single;
      expect(entry.facts, contains("Message: Bad state: timer failed"));
      expect(entry.facts.any((fact) => fact.contains("outside the widget")),
          isTrue);
    });
  });
}

/// An error that cannot even say what it is.
class Unprintable {
  @override
  String toString() => throw StateError("cannot print");
}
