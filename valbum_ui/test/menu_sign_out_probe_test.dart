/// Review probe of "Sign out" in the main menu composed with what lies
/// behind it: a nested listing, and the settings screen the sign-out used to
/// be reached from only.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/first_screen.dart';
import 'package:valbum_ui/main.dart';
import 'package:valbum_ui/sign_in_page.dart';

import 'menu_sign_out_test.dart'
    show Harness, expectSignedOut, oneDevice, tapMenuSignOut;
import 'util/fake_image_http.dart';
import 'util/l10n.dart';

void main() {
  testWidgets(
      'signing out from a nested listing lands on the root, and the menu then '
      'offers the sign-in', (tester) async {
    await withFakeImageHttp(() async {
      var h = Harness();
      await h.pump(tester, devices: oneDevice, route: const ["2021"]);
      expect(find.text("Summer"), findsOneWidget, reason: "inside 2021");
      var before = h.rootGets.length;

      await tapMenuSignOut(tester);
      await tester.tap(find.byKey(const Key("sign-out-confirmed")));
      await tester.pumpAndSettle();

      expectSignedOut(h, before);
      expect(find.text("Summer"), findsNothing, reason: "the root is shown");
      expect(find.text("2021"), findsOneWidget);

      // Not signed in, the menu offers the way in instead of the settings,
      // and it leads to the sign-in (issue #348).
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key("sign-out")), findsNothing);
      expect(find.text(testL10n.serverMenuEntry), findsNothing);
      await tester.tap(find.byKey(signInMenuKey));
      await tester.pumpAndSettle();
      expect(find.byType(ServerSettingsScreen), findsNothing);
      expect(find.byType(FirstScreen), findsOneWidget);
      expect(find.byKey(deviceCodeFieldKey), findsOneWidget);
    });
  });
}
