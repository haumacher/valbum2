/// The counted claim on the browser's context menu (issue #290): every page
/// whose tiles have a menu of their own holds a [BrowserMenuClaim], the menu
/// is taken away by the first claim and given back by the last. A page that
/// leaves therefore never gives it back while the page it went to — built
/// before the old one is disposed — still needs it.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:valbum_ui/main.dart';

import 'persons_not_a_face_test.dart' show RecordingBrowserMenu;
import 'persons_view_test.dart'
    show albumOf, authOf, editorClient, openMenu, pumpAlbum;
import 'util/fake_image_http.dart';
import 'util/photo_space.dart';

/// Clicks the tile of the folder `trip` with the secondary mouse button.
Future<void> rightClickFolder(WidgetTester tester) async {
  await tester.tapAt(tester.getCenter(find.byKey(const ValueKey("tile-trip"))),
      buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
  await settle(tester);
}

void main() {
  late RecordingBrowserMenu browser;
  late BrowserMenu before;

  setUp(() {
    before = browserMenu;
    browser = RecordingBrowserMenu();
    browserMenu = browser;
  });

  tearDown(() => browserMenu = before);

  test('the first claim takes the menu, the last gives it back', () async {
    var a = BrowserMenuClaim();
    var b = BrowserMenuClaim();
    a.acquire();
    a.acquire();
    b.hold(true);
    expect(browser.calls, ["disable"]);
    a.release();
    a.release();
    expect(browser.calls, ["disable"], reason: "b still holds it");
    b.hold(false);
    await pumpEventQueue();
    expect(browser.calls, ["disable", "enable"]);
    expect(BrowserMenuClaim.held, 0);
  });

  /// A mouse resting on the tile of the folder `trip`.
  Future<TestGesture> mouseOnTrip(WidgetTester tester) async {
    var mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(
        location: tester.getCenter(find.byKey(const ValueKey("tile-trip"))));
    await settle(tester);
    return mouse;
  }

  group('a channel that answers late (issue #331)', () {
    late ManualBrowserMenuChannel channel;

    setUp(() {
      channel = ManualBrowserMenuChannel();
      browserMenu = BrowserMenu(channel: channel.channel);
    });

    /// A claim given back when the test ends, whatever it asserted.
    BrowserMenuClaim claim() {
      var result = BrowserMenuClaim();
      addTearDown(result.release);
      return result;
    }

    test('release then acquire while the enable is in flight ends disabled',
        () async {
      var a = claim();
      var b = claim();
      a.acquire();
      await channel.answerAll();
      expect(channel.calls, ["disable"]);

      a.release();
      expect(channel.inFlight, 1, reason: "The enable is on its way.");
      b.acquire();
      await channel.answerAll();
      expect(channel.calls.last, "disable",
          reason: "b holds a claim: the browser's menu must be off.");
      expect(browserMenu.disabled, isTrue);
    });

    test('acquire then release while the disable is in flight ends enabled',
        () async {
      var a = claim();
      a.acquire();
      expect(channel.inFlight, 1, reason: "The disable is on its way.");
      a.release();
      await channel.answerAll();
      expect(channel.calls, ["disable", "enable"]);
      expect(browserMenu.disabled, isFalse,
          reason: "No claim is held: a text field keeps the browser's menu.");
    });

    test('a burst of changes ends in the last one, one call at a time',
        () async {
      var a = claim();
      for (var change = 0; change < 10; change++) {
        a.hold(change.isEven);
        if (change % 3 == 0 && channel.inFlight > 0) {
          await channel.answer();
        }
      }
      await channel.answerAll();
      expect(a.holds, isFalse, reason: "The last change gave it back.");
      expect(browserMenu.disabled, isFalse);
      expect(channel.calls.last, "enable");
      expect(channel.mostInFlight, 1);

      // All ten while nothing is answered: a single call is on its way.
      for (var change = 0; change < 10; change++) {
        a.hold(change.isOdd);
      }
      await channel.answerAll();
      expect(a.holds, isTrue);
      expect(browserMenu.disabled, isTrue);
      expect(channel.calls.last, "disable");
      expect(channel.mostInFlight, 1);
    });

    test('a call that throws leaves the next wish to be applied', () async {
      var a = claim();
      channel.failNext = true;
      a.acquire();
      await channel.answerAll();
      expect(browserMenu.disabled, isFalse,
          reason: "The disable did not get through.");

      a.release();
      a.acquire();
      await channel.answerAll();
      expect(channel.calls, ["disable", "disable"]);
      expect(browserMenu.disabled, isTrue);
    });

    testWidgets('a holder disposed while the disable is on its way gives back',
        (tester) async {
      channel.flush = () => tester.pump();
      await tester.pumpWidget(const BrowserMenuHold(child: SizedBox()));
      expect(channel.calls, ["disable"]);
      expect(channel.inFlight, 1);

      await tester.pumpWidget(const SizedBox());
      expect(BrowserMenuClaim.held, 0);
      await channel.answerAll();
      expect(channel.calls, ["disable", "enable"]);
      expect(browserMenu.disabled, isFalse);
    });

    testWidgets(
        'straight from one folder onto its neighbour, then a right click',
        (tester) async {
      channel.flush = () => tester.pump();
      await openSpace(tester, _TwoFolders(), ListingOrAlbumRoute.root);
      var mouse = await mouseOnTrip(tester);
      await channel.answerAll();
      expect(browserMenu.disabled, isTrue);

      // Out of one tile and into the next in a single move: the enable for
      // leaving is still on its way when the next tile takes the claim.
      await mouse
          .moveTo(tester.getCenter(find.byKey(const ValueKey("tile-beach"))));
      await tester.pump();
      expect(BrowserMenuClaim.held, 1);
      expect(channel.calls.last, "enable");
      await channel.answerAll();
      expect(browserMenu.disabled, isTrue,
          reason: "The browser's menu is off under the pointer.");

      await tester.tapAt(
          tester.getCenter(find.byKey(const ValueKey("tile-beach"))),
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(menuOpen(), isTrue);
      await channel.answerAll();
    });

    testWidgets(
        'the tile\'s menu closed with the pointer on the tile: off again',
        (tester) async {
      channel.flush = () => tester.pump();
      await openSpace(tester, PhotoSpace(), ListingOrAlbumRoute.root);
      await mouseOnTrip(tester);
      await channel.answerAll();
      await rightClickFolder(tester);
      expect(menuOpen(), isTrue);
      expect(channel.calls.last, "enable",
          reason: "The menu covers the tile, whose claim is given back.");
      expect(channel.inFlight, 1, reason: "The enable is still on its way.");

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(menuOpen(), isFalse);
      expect(BrowserMenuClaim.held, 1,
          reason: "The pointer rests on the tile.");
      await channel.answerAll();
      expect(channel.calls.last, "disable");
      expect(browserMenu.disabled, isTrue);
    });
  });

  // A folder of folders: the tile of an album offers its properties to
  // everybody (issue #295), so has a menu for a member who may only look.
  testWidgets('a folder tile without a menu keeps the browser\'s',
      (tester) async {
    await openSpace(tester, _FolderOfFolders(), ListingOrAlbumRoute.root);
    await mouseOnTrip(tester);
    await rightClickFolder(tester);
    expect(menuOpen(), isFalse, reason: "Nothing this member may do here.");
    expect(BrowserMenuClaim.held, 0);
    expect(browser.calls, isEmpty, reason: "The browser's menu stays.");
  });

  testWidgets('a folder tile with a menu takes the browser\'s', (tester) async {
    await openSpace(tester, PhotoSpace(), ListingOrAlbumRoute.root);
    expect(browser.calls, isEmpty, reason: "Not before the pointer is there.");
    await mouseOnTrip(tester);
    expect(browser.calls, ["disable"]);
    await rightClickFolder(tester);
    expect(menuOpen(), isTrue);
    // The open menu covers the tile: the pointer is on the app's menu now,
    // and the claim of the tile under it is given back.
    expect(browser.calls, ["disable", "enable"]);
  });

  testWidgets('listing, album, back, leave: off throughout, back once',
      (tester) async {
    var delegate =
        await openSpace(tester, PhotoSpace(), ListingOrAlbumRoute.root);
    var mouse = await mouseOnTrip(tester);
    expect(browser.calls, ["disable"],
        reason: "The tile under the pointer holds it.");

    await withFakeImageHttp(() async {
      await mouse
          .down(tester.getCenter(find.byKey(const ValueKey("tile-trip"))));
      await mouse.up();
    });
    await settle(tester);
    expect(routeOf(tester), const ListingOrAlbumRoute(["trip"]));
    expect(browser.calls, ["disable"],
        reason: "Into the album: never given back in between.");

    delegate.goUp();
    await settle(tester);
    expect(routeOf(tester), ListingOrAlbumRoute.root);
    expect(browser.calls, ["disable"],
        reason: "Back to the listing: never given back in between.");
    expect(browser.enabled, isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(browser.calls, ["disable", "enable"]);
    expect(browser.enabled, isTrue);
  });

  testWidgets('album edit, persons editor, back: off throughout, back once',
      (tester) async {
    var requests = <http.Request>[];
    await pumpAlbum(
        tester, editorClient(requests, auth: authOf(), album: albumOf()));
    await withFakeImageHttp(() async {
      await tester.longPress(find.byType(Image).first);
      await tester.pumpAndSettle();
    });
    expect(find.byKey(const Key("edit-cancel")), findsOneWidget);
    expect(browser.calls, ["disable"]);

    await openMenu(tester);
    await withFakeImageHttp(() async {
      await tester.ensureVisible(find.byKey(const Key("persons")));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key("persons")));
      await tester.pumpAndSettle();
    });
    expect(find.byType(PersonsContent), findsOneWidget);
    expect(browser.calls, ["disable"],
        reason: "Into the editor: never given back in between.");

    await withFakeImageHttp(() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });
    expect(find.byType(PersonsContent), findsNothing);
    expect(find.byKey(const Key("edit-cancel")), findsOneWidget,
        reason: "Back in the album's edit mode.");
    expect(browser.calls, ["disable"],
        reason: "Out of the editor: never given back in between.");

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(browser.calls, ["disable", "enable"]);
  });
}

/// A [BrowserMenuChannel] whose calls stay on their way until the test
/// answers them.
class ManualBrowserMenuChannel {
  /// The calls that reached the channel, in order.
  final List<String> calls = [];

  /// The calls still on their way, oldest first.
  final List<Completer<void>> _open = [];

  /// The most calls that were ever on their way at once.
  int mostInFlight = 0;

  /// Whether the next call throws instead of being answered.
  bool failNext = false;

  /// Lets an answer take effect; a widget test pumps instead.
  Future<void> Function() flush = pumpEventQueue;

  int get inFlight => _open.length;

  late final BrowserMenuChannel channel = BrowserMenuChannel(
      disable: () => _call("disable"), enable: () => _call("enable"));

  Future<void> _call(String name) {
    calls.add(name);
    var completer = Completer<void>();
    _open.add(completer);
    mostInFlight = max(mostInFlight, _open.length);
    return completer.future;
  }

  /// Answers the oldest call on its way.
  Future<void> answer() async {
    var completer = _open.removeAt(0);
    if (failNext) {
      failNext = false;
      completer.completeError(StateError("the channel broke"));
    } else {
      completer.complete();
    }
    await flush();
  }

  /// Answers every call, also those the answers lead to.
  Future<void> answerAll() async {
    while (_open.isNotEmpty) {
      await answer();
    }
  }
}

/// A root of two folders side by side, `trip` and `beach`.
class _TwoFolders extends PhotoSpace {
  @override
  http.Response answer(http.Request request) {
    if (Uri.decodeFull(request.url.path) == "/valbum/data/" &&
        request.url.queryParameters["type"] == "json") {
      return json('["ListingInfo", {"path": "", "title": "Library", '
          '"folders": [{"name": "trip", "title": "Trip"}, '
          '{"name": "beach", "title": "Beach"}]}]');
    }
    return super.answer(request);
  }
}

/// A member who may only look, at a root whose `trip` is a folder of
/// folders.
class _FolderOfFolders extends PhotoSpace {
  _FolderOfFolders() : super(role: "view", rights: const ["view"]);

  @override
  http.Response answer(http.Request request) {
    if (Uri.decodeFull(request.url.path) == "/valbum/data/" &&
        request.url.queryParameters["type"] == "json") {
      return json('["ListingInfo", {"path": "", "title": "Library", '
          '"folders": [{"name": "trip", "title": "Trip", "kind": "FOLDER"}]}]');
    }
    return super.answer(request);
  }
}
