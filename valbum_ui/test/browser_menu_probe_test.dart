/// Probe of issue #331: whatever the order in which claims come and go and
/// the browser answers, the browser's menu ends in the state the claims ask
/// for, and never two calls are on their way.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:valbum_ui/main.dart';

import 'browser_menu_claim_test.dart' show ManualBrowserMenuChannel;

void main() {
  late BrowserMenu before;
  setUp(() => before = browserMenu);
  tearDown(() => browserMenu = before);

  for (var seed = 0; seed < 25; seed++) {
    test('claims and answers in any order end as the claims ask (seed $seed)',
        () async {
      var random = Random(seed);
      var channel = ManualBrowserMenuChannel();
      browserMenu = BrowserMenu(channel: channel.channel);
      var claims = [for (var i = 0; i < 3; i++) BrowserMenuClaim()];
      var held = [false, false, false];

      for (var step = 0; step < 200; step++) {
        var i = random.nextInt(3);
        switch (random.nextInt(4)) {
          case 0:
            claims[i].acquire();
            held[i] = true;
          case 1:
            claims[i].release();
            held[i] = false;
          case 2:
            if (channel.inFlight > 0) {
              // Now and then the browser fails a call.
              channel.failNext = random.nextInt(10) == 0;
              await channel.answer();
            }
          case 3:
            await pumpEventQueue();
        }
        expect(channel.inFlight, lessThanOrEqualTo(1));
      }
      // One more wish in the state wanted, as any page gives on its next
      // change, heals a call the browser failed last.
      var wanted = held.any((holds) => holds);
      await channel.answerAll();
      browserMenu.want(disabled: wanted);
      await channel.answerAll();

      expect(channel.mostInFlight, lessThanOrEqualTo(1));
      expect(browserMenu.disabled, wanted);
      for (var claim in claims) {
        claim.release();
      }
      await channel.answerAll();
      expect(BrowserMenuClaim.held, 0);
      expect(browserMenu.disabled, isFalse);
    });
  }
}
