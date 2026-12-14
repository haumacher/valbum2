/// Probe of issue #348: one session through the whole cycle — not signed in,
/// signed in by the menu's "Sign in", signed out by the menu, signed in
/// again — in a browser and in the app; at every stage the menu offers what
/// that stage can use and nothing else, and the settings never hold a
/// sign-in form.
library;

import 'package:flutter/material.dart' hide Orientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/first_screen.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/sign_in_form.dart';
import 'package:valbum_ui/sign_in_page.dart';

import 'move_test.dart' show openAlbumMenu;
import 'sign_in_page_test.dart' show Harness, inBrowser, signInWithCode, tap;
import 'util/fake_image_http.dart';
import 'util/l10n.dart';

const Key _signOut = Key("sign-out");

Future<void> closeMenu(WidgetTester tester) async {
  await tester.tapAt(const Offset(5, 5));
  await withFakeImageHttp(() => tester.pumpAndSettle());
}

void main() {
  for (var browser in [true, false]) {
    testWidgets(
        'sign in, sign out, sign in again, ${browser ? "in a browser" : "in the app"}',
        (tester) async {
      if (browser) {
        inBrowser();
      }
      var h = Harness();
      await withFakeImageHttp(() => h.pump(tester));

      Future<void> expectSignedOutMenu() async {
        await openAlbumMenu(tester);
        expect(find.byKey(signInMenuKey), findsOneWidget);
        expect(find.byKey(settingsMenuKey), findsNothing);
        expect(find.byKey(_signOut), findsNothing);
      }

      Future<void> signIn() async {
        await tap(tester, find.byKey(signInMenuKey));
        expect(find.byType(SignInForm), findsOneWidget);
        expect(find.byType(FirstScreen), browser ? findsNothing : findsOneWidget);
        await signInWithCode(tester);
        expect(h.store.token, "tok-new");
        expect(find.byType(SignInForm), findsNothing);
        expect(find.text("2021"), findsOneWidget, reason: "the start page");
      }

      await expectSignedOutMenu();
      await signIn();

      // Signed in: the settings and the way out, no sign-in.
      await openAlbumMenu(tester);
      expect(find.byKey(settingsMenuKey), findsOneWidget);
      expect(find.byKey(_signOut), findsOneWidget);
      expect(find.byKey(signInMenuKey), findsNothing);
      await tap(tester, find.byKey(settingsMenuKey));
      expect(find.byType(ServerSettingsScreen), findsOneWidget);
      expect(find.byType(SignInForm), findsNothing);
      expect(find.text(testL10n.signOut), findsNothing,
          reason: "the way out is the menu's");
      await tester.pageBack();
      await withFakeImageHttp(() => tester.pumpAndSettle());

      // Out by the menu.
      await openAlbumMenu(tester);
      await tap(tester, find.byKey(_signOut));
      // The last device may be asked first.
      for (var confirm in [testL10n.signOut]) {
        var button = find.widgetWithText(FilledButton, confirm);
        if (button.evaluate().isNotEmpty) {
          await tap(tester, button.first);
        }
      }
      expect(h.store.token, isNull);
      expect(find.byType(ServerSettingsScreen), findsNothing);

      await expectSignedOutMenu();
      await signIn();
      await openAlbumMenu(tester);
      expect(find.byKey(settingsMenuKey), findsOneWidget);
      await closeMenu(tester);
    });
  }
}
