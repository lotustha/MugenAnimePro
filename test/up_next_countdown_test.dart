import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/up_next_offer.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/watch_player.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';

/// The real faces, so the card is measured as a phone lays it out: the test
/// font is a square per letter and wraps lines the app never wraps.
Future<void> _loadFonts() async {
  Future<ByteData> file(String name) async =>
      ByteData.sublistView(await File('assets/fonts/$name.ttf').readAsBytes());
  await (FontLoader('Mulish')
        ..addFont(file('Mulish-Regular'))
        ..addFont(file('Mulish-Bold')))
      .load();
  await (FontLoader('Poppins')
        ..addFont(file('Poppins-SemiBold'))
        ..addFont(file('Poppins-Bold')))
      .load();
}

/// The up-next card plays the next episode by itself after a countdown, but
/// only when starting it will not raise the unlock dialog or show an ad:
/// rewarded ads stay user-initiated.
///
/// The watch controller cannot be built in a test (webview, ads, storage,
/// backend), so the decision and the countdown live in up_next_offer.dart and
/// are tested here; the controller only feeds them its state.
void main() {
  const wait = Duration(seconds: kUpNextCountdownSeconds);

  group('unlockPromptDue (the gate getEpisodeInfo applies)', () {
    test('an ad-supported viewer outside a window is prompted', () {
      expect(
          unlockPromptDue(
              adsEnabled: true, adFreeNow: false, partyPassCovers: false),
          isTrue);
    });

    test('VIP, an ad-free window and a party pass each skip it', () {
      expect(
          unlockPromptDue(
              adsEnabled: false, adFreeNow: false, partyPassCovers: false),
          isFalse);
      expect(
          unlockPromptDue(
              adsEnabled: true, adFreeNow: true, partyPassCovers: false),
          isFalse);
      expect(
          unlockPromptDue(
              adsEnabled: true, adFreeNow: false, partyPassCovers: true),
          isFalse);
    });
  });

  group('upNextAutoAdvances: countdown or tap', () {
    bool auto({
      bool adsEnabled = true,
      Duration adFreeLeft = Duration.zero,
      Duration wait = wait,
      bool seasonJump = false,
      bool inParty = false,
      bool isPartyHost = false,
      bool isVip = false,
    }) =>
        upNextAutoAdvances(
          adsEnabled: adsEnabled,
          adFreeLeft: adFreeLeft,
          wait: wait,
          seasonJump: seasonJump,
          inParty: inParty,
          isPartyHost: isPartyHost,
          isVip: isVip,
        );

    test('VIP: counts down, for an episode and for a season jump', () {
      expect(auto(adsEnabled: false, isVip: true), isTrue);
      expect(auto(adsEnabled: false, isVip: true, seasonJump: true), isTrue);
    });

    test('ad-supported viewer with no window: tap only', () {
      expect(auto(), isFalse);
      expect(auto(seasonJump: true), isFalse);
    });

    test('ad-supported viewer inside the ad-free window: counts down', () {
      expect(auto(adFreeLeft: const Duration(minutes: 44)), isTrue);
      expect(auto(adFreeLeft: const Duration(minutes: 44), seasonJump: true),
          isTrue);
    });

    test('a window that ends before the countdown does: tap only', () {
      expect(auto(adFreeLeft: const Duration(seconds: 8)), isFalse);
      // Exactly the countdown plus the margin is not enough: the gate reads
      // the clock a moment after the countdown ends.
      expect(auto(adFreeLeft: wait + kUpNextEpisodeMargin), isFalse);
      expect(
          auto(
              adFreeLeft:
                  wait + kUpNextEpisodeMargin + const Duration(seconds: 1)),
          isTrue);
    });

    test('a season jump needs the window to outlast the episode-list fetch',
        () {
      expect(
          auto(
              adFreeLeft: wait + const Duration(seconds: 30), seasonJump: true),
          isFalse);
      expect(auto(adFreeLeft: wait + kUpNextSeasonMargin, seasonJump: true),
          isFalse);
      expect(
          auto(
              adFreeLeft:
                  wait + kUpNextSeasonMargin + const Duration(seconds: 1),
              seasonJump: true),
          isTrue);
    });

    test('asked again at zero: only the margin has to be left', () {
      expect(
          auto(adFreeLeft: const Duration(seconds: 6), wait: Duration.zero),
          isTrue);
      expect(
          auto(adFreeLeft: const Duration(seconds: 3), wait: Duration.zero),
          isFalse);
      expect(auto(adFreeLeft: Duration.zero, wait: Duration.zero), isFalse);
    });

    test('party members never advance on their own, VIP or not', () {
      expect(auto(inParty: true, adsEnabled: false, isVip: true), isFalse);
      expect(auto(inParty: true, adFreeLeft: const Duration(minutes: 40)),
          isFalse);
      expect(auto(inParty: true), isFalse);
    });

    test('party hosts: only one who may switch the episode (VIP)', () {
      expect(
          auto(
              inParty: true,
              isPartyHost: true,
              adsEnabled: false,
              isVip: true),
          isTrue);
      // Inside an ad-free window, but moving the room is a VIP perk: the tap
      // gets the "Go VIP" dialog, so nothing starts by itself.
      expect(
          auto(
              inParty: true,
              isPartyHost: true,
              adFreeLeft: const Duration(minutes: 40)),
          isFalse);
      // Ads switched off for everyone does not make a host VIP.
      expect(auto(inParty: true, isPartyHost: true, adsEnabled: false),
          isFalse);
    });
  });

  group('upNextOnHold', () {
    test('counts only while the app is in front on the player page', () {
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed, route: Routes.WATCH_ANIME),
          isFalse);
      expect(upNextOnHold(lifecycle: null, route: Routes.WATCH_ANIME), isFalse,
          reason: 'no lifecycle report yet means the app is in front');
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed,
              route: '${Routes.WATCH_ANIME}?x=1'),
          isFalse);
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed, route: Routes.PARTY_ROOM),
          isFalse);
    });

    test('backgrounded, in any state short of resumed: on hold', () {
      for (final state in AppLifecycleState.values) {
        if (state == AppLifecycleState.resumed) continue;
        expect(upNextOnHold(lifecycle: state, route: Routes.WATCH_ANIME),
            isTrue,
            reason: '$state');
      }
    });

    test('another page on top of the player: on hold', () {
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed, route: Routes.VIP_PAGE),
          isTrue);
      expect(upNextOnHold(lifecycle: AppLifecycleState.resumed, route: ''),
          isTrue);
    });
  });

  group('upNextOnHold: something over the player', () {
    test('a dialog or sheet on top of the player route: on hold', () {
      // Get.currentRoute does not change for a dialog or a sheet, so the
      // route name alone still says "player".
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed,
              route: Routes.WATCH_ANIME,
              playerRouteOnTop: false),
          isTrue);
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed,
              route: Routes.PARTY_ROOM,
              playerRouteOnTop: false),
          isTrue);
      expect(
          upNextOnHold(
              lifecycle: AppLifecycleState.resumed,
              route: Routes.WATCH_ANIME,
              playerRouteOnTop: true),
          isFalse);
    });
  });

  group('episodeGateFor: what the unlock gate does with a start', () {
    test('no prompt due: the episode starts, tapped or automatic', () {
      expect(episodeGateFor(promptDue: false, automatic: false),
          EpisodeGate.open);
      expect(
          episodeGateFor(promptDue: false, automatic: true), EpisodeGate.open);
    });

    test('a tap that needs unlocking gets the dialog', () {
      expect(episodeGateFor(promptDue: true, automatic: false),
          EpisodeGate.prompt);
    });

    test('the countdown never raises the dialog: back to the tap-only card',
        () {
      expect(episodeGateFor(promptDue: true, automatic: true),
          EpisodeGate.waitForTap);
    });
  });

  group('upNextPromptExpected: leave the web fullscreen first?', () {
    final season = UpNext.nextSeason(Season(title: 'Season 2', season: '2'));

    // A season jump is asked the way the page asks it: the countdown's own
    // policy, with nothing left to wait.
    bool expected({
      bool adsEnabled = true,
      bool seasonJump = false,
      bool episodePromptDue = false,
      Duration adFreeLeft = Duration.zero,
      bool inParty = false,
    }) =>
        upNextPromptExpected(
          adsEnabled: adsEnabled,
          seasonJump: seasonJump,
          episodePromptDue: episodePromptDue,
          seasonJumpCleared: seasonJump &&
              upNextMayAutoPlay(
                season,
                adsEnabled: adsEnabled,
                adFreeLeft: adFreeLeft,
                wait: Duration.zero,
                inParty: inParty,
                isPartyHost: false,
                isVip: false,
              ),
        );

    test('VIP: never', () {
      expect(expected(adsEnabled: false), isFalse);
      expect(expected(adsEnabled: false, seasonJump: true), isFalse);
      expect(expected(adsEnabled: false, episodePromptDue: true), isFalse);
    });

    test('an episode follows the gate', () {
      expect(expected(episodePromptDue: true), isTrue);
      expect(
          expected(
              episodePromptDue: false,
              adFreeLeft: const Duration(minutes: 30)),
          isFalse);
    });

    test('a season jump inside a window that outlasts the fetch: no', () {
      expect(
          expected(seasonJump: true, adFreeLeft: const Duration(minutes: 30)),
          isFalse,
          reason: 'the viewer stays sideways, as a VIP does');
      expect(
          expected(
              seasonJump: true,
              adFreeLeft: kUpNextSeasonMargin + const Duration(seconds: 1)),
          isFalse);
    });

    test('a season jump with no window, or one about to end: yes', () {
      expect(expected(seasonJump: true), isTrue);
      expect(expected(seasonJump: true, adFreeLeft: kUpNextSeasonMargin),
          isTrue);
      expect(
          expected(seasonJump: true, adFreeLeft: const Duration(seconds: 20)),
          isTrue);
    });

    test('a season jump a party member taps: yes, their dialog is coming',
        () {
      expect(
          expected(
              seasonJump: true,
              inParty: true,
              adFreeLeft: const Duration(minutes: 30)),
          isTrue);
    });
  });

  group('upNextMayAutoPlay: what the page feeds the policy', () {
    final episode = UpNext.inThisSeason(Episode(order: 2, title: 'Kanojo'));
    final season = UpNext.nextSeason(Season(title: 'Season 2', season: '2'));

    bool may(
      UpNext next, {
      bool adsEnabled = true,
      Duration adFreeLeft = Duration.zero,
      Duration wait = wait,
      bool inParty = false,
      bool isPartyHost = false,
      bool isVip = false,
    }) =>
        upNextMayAutoPlay(
          next,
          adsEnabled: adsEnabled,
          adFreeLeft: adFreeLeft,
          wait: wait,
          inParty: inParty,
          isPartyHost: isPartyHost,
          isVip: isVip,
        );

    test('VIP outside a party: both kinds of jump count down', () {
      expect(may(episode, adsEnabled: false, isVip: true), isTrue);
      expect(may(season, adsEnabled: false, isVip: true), isTrue);
    });

    test('no window: neither counts down', () {
      expect(may(episode), isFalse);
      expect(may(season), isFalse);
    });

    test('a next SEASON is held to the longer margin, an episode is not', () {
      // Enough for an episode (countdown + 5 s), not for a season jump
      // (countdown + 60 s): the only input that differs is the UpNext.
      const left = Duration(seconds: 40);
      expect(may(episode, adFreeLeft: left), isTrue);
      expect(may(season, adFreeLeft: left), isFalse);
      expect(may(season, adFreeLeft: const Duration(minutes: 5)), isTrue);
    });

    test('the wait is passed through: at zero only the margin is needed', () {
      expect(
          may(episode,
              adFreeLeft: const Duration(seconds: 8), wait: Duration.zero),
          isTrue);
      expect(may(episode, adFreeLeft: const Duration(seconds: 8)), isFalse);
    });

    test('party: a member never, a host only as VIP', () {
      expect(
          may(episode, inParty: true, adsEnabled: false, isVip: true), isFalse);
      expect(
          may(episode,
              inParty: true,
              isPartyHost: true,
              adsEnabled: false,
              isVip: true),
          isTrue);
      expect(
          may(episode,
              inParty: true,
              isPartyHost: true,
              adFreeLeft: const Duration(minutes: 40)),
          isFalse);
    });
  });

  group('the button inside the page (web player, HTML5 fullscreen)', () {
    test('draws Play and Not now, each wired to its own handler', () {
      final js = upNextInPageScript('▶  Episode 13 in 7');
      expect(js, contains('"▶  Episode 13 in 7"'));
      expect(js, contains("'Not now'"));
      expect(js, contains("'$kUpNextTapHandler'"));
      expect(js, contains("'$kUpNextDismissHandler'"));
      expect(kUpNextTapHandler, 'onUpNextTap');
      expect(kUpNextDismissHandler, 'onUpNextDismiss');
      expect(kUpNextDismissHandler, isNot(kUpNextTapHandler));
    });

    test('both buttons live in one box, so they go together', () {
      final js = upNextInPageScript('x');
      expect(js, contains("box.id = 'noonUpNext'"));
      expect('appendChild'.allMatches(js).length, 3,
          reason: 'Not now and Play into the box, the box into the page');
      expect(kUpNextInPageRemoveScript,
          "document.getElementById('noonUpNext')?.remove();");
    });

    test('a title with quotes cannot break out of the script', () {
      final js = upNextInPageScript('It\'s "Season 2"');
      expect(js, contains(r'''"It's \"Season 2\""'''));
    });

    test('a tick relabels the button it finds instead of replacing it', () {
      final js = upNextInPageScript('x');
      expect(js, contains('old.parentNode === host'));
      expect(js, contains('textContent = "x"; return;'));
    });
  });

  group('labels', () {
    test('the card line', () {
      expect(upNextCountdownText(10), 'Next episode in 10');
      expect(upNextCountdownText(1), 'Next episode in 1');
    });

    test('the in-page fullscreen button follows the count', () {
      expect(upNextButtonLabel('Episode 13', null), '▶  Episode 13');
      expect(upNextButtonLabel('Episode 13', 7), '▶  Episode 13 in 7');
    });
  });

  group('UpNextOffer', () {
    late List<String> played;
    late bool allowed;
    late bool hold;
    late int changes;

    UpNextOffer<String> offer() => UpNextOffer<String>(
          onPlay: played.add,
          mayAutoPlay: (_, __) => allowed,
          onHold: () => hold,
          onChanged: () => changes++,
        );

    setUp(() {
      played = [];
      allowed = true;
      hold = false;
      changes = 0;
    });

    test('counts 10 to 1, then plays once at 0', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        expect(o.next.value, 'ep2');
        expect(o.secondsLeft.value, 10);
        final seen = <int?>[];
        for (var i = 0; i < 9; i++) {
          async.elapse(const Duration(seconds: 1));
          seen.add(o.secondsLeft.value);
        }
        expect(seen, [9, 8, 7, 6, 5, 4, 3, 2, 1]);
        expect(played, isEmpty, reason: 'not before the count reaches 0');

        async.elapse(const Duration(seconds: 1));
        expect(played, ['ep2']);
        expect(o.next.value, isNull, reason: 'the card closes as it plays');
        expect(o.secondsLeft.value, isNull);

        async.elapse(const Duration(minutes: 1));
        expect(played, ['ep2'], reason: 'once');
        expect(async.periodicTimerCount, 0);
      });
    });

    test('asks the policy for the whole wait when shown', () {
      FakeAsync().run((async) {
        final asked = <Duration>[];
        final o = UpNextOffer<String>(
          onPlay: played.add,
          mayAutoPlay: (_, wait) {
            asked.add(wait);
            return true;
          },
        )..show('ep2');
        expect(asked, [const Duration(seconds: 10)]);
        async.elapse(const Duration(seconds: 10));
        expect(asked, [const Duration(seconds: 10), Duration.zero],
            reason: 'and again, with nothing left to wait, before playing');
        expect(played, ['ep2']);
        o.dispose();
      });
    });

    test('a prompt would show: the card waits for a tap, no countdown', () {
      FakeAsync().run((async) {
        allowed = false;
        final o = offer()..show('ep2');
        expect(o.next.value, 'ep2', reason: 'the card is still offered');
        expect(o.secondsLeft.value, isNull);
        expect(async.periodicTimerCount, 0);
        async.elapse(const Duration(minutes: 5));
        expect(played, isEmpty);
        expect(o.next.value, 'ep2');
      });
    });

    test('the ad-free window ran out during the wait: stays up, tap only',
        () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 9));
        expect(o.secondsLeft.value, 1);
        allowed = false;
        async.elapse(const Duration(seconds: 1));
        expect(played, isEmpty);
        expect(o.next.value, 'ep2');
        expect(o.secondsLeft.value, isNull);
        async.elapse(const Duration(minutes: 1));
        expect(played, isEmpty);
        expect(async.periodicTimerCount, 0);
      });
    });

    test('Not now / Play: take() closes the card and nothing fires later',
        () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 3));
        expect(o.secondsLeft.value, 7);

        expect(o.take(), 'ep2', reason: 'Play starts what the card offered');
        expect(o.next.value, isNull);
        expect(o.secondsLeft.value, isNull);
        expect(async.periodicTimerCount, 0);

        async.elapse(const Duration(minutes: 1));
        expect(played, isEmpty,
            reason: 'the caller plays (or not); the countdown never does');
        expect(o.take(), isNull);
      });
    });

    test('the viewer starts another episode: the count stops', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 4));
        o.waitForTap();
        expect(o.secondsLeft.value, isNull);
        expect(o.next.value, 'ep2',
            reason: 'still offered until that episode is on screen');
        async.elapse(const Duration(minutes: 1));
        expect(played, isEmpty);
        expect(async.periodicTimerCount, 0);
      });
    });

    test('dispose mid-count: nothing plays', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 9));
        o.dispose();
        async.elapse(const Duration(minutes: 1));
        expect(played, isEmpty);
        expect(o.next.value, isNull);
        expect(async.periodicTimerCount, 0);
      });
    });

    test('backgrounded: the count holds, never fires, resumes on return', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 4));
        expect(o.secondsLeft.value, 6);

        hold = true;
        async.elapse(const Duration(minutes: 30));
        expect(o.secondsLeft.value, 6);
        expect(played, isEmpty);

        hold = false;
        async.elapse(const Duration(seconds: 5));
        expect(o.secondsLeft.value, 1);
        expect(played, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(played, ['ep2']);
      });
    });

    test('the episode ending twice does not restart a running count', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 6));
        o.show('ep2');
        expect(o.secondsLeft.value, 4);
        async.elapse(const Duration(seconds: 4));
        expect(played, ['ep2']);
      });
    });

    test('shown again after Not now: a fresh count from 10', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 6));
        o.take();
        o.show('ep2');
        expect(o.secondsLeft.value, 10);
        async.elapse(const Duration(seconds: 9));
        expect(played, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(played, ['ep2']);
      });
    });

    test('playback resumed (a replay in fullscreen): the count stops', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 4));
        expect(o.secondsLeft.value, 6);
        final before = changes;

        o.playbackResumed();
        expect(o.secondsLeft.value, isNull);
        expect(o.next.value, 'ep2', reason: 'still offered, for a tap');
        expect(changes, before + 1, reason: 'the in-page button is relabelled');
        expect(async.periodicTimerCount, 0);

        async.elapse(const Duration(minutes: 1));
        expect(played, isEmpty,
            reason: 'the episode being watched again is not replaced');
      });
    });

    test('playback reports while nothing counts change nothing', () {
      FakeAsync().run((async) {
        final o = offer();
        o.playbackResumed();
        expect(o.next.value, isNull);
        expect(changes, 0);

        allowed = false;
        o.show('ep2');
        final before = changes;
        o.playbackResumed();
        expect(o.next.value, 'ep2');
        expect(changes, before);
      });
    });

    test('showTapOnly: the card goes up and never counts', () {
      FakeAsync().run((async) {
        final o = offer()..showTapOnly('s2e1');
        expect(o.next.value, 's2e1');
        expect(o.secondsLeft.value, isNull,
            reason: 'even though the policy would allow a count');
        expect(changes, 1);
        expect(async.periodicTimerCount, 0);
        async.elapse(const Duration(minutes: 5));
        expect(played, isEmpty);
        expect(o.take(), 's2e1');
      });
    });

    test('showTapOnly over a running count ends the count', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        async.elapse(const Duration(seconds: 3));
        o.showTapOnly('s2e1');
        expect(o.next.value, 's2e1');
        expect(o.secondsLeft.value, isNull);
        expect(async.periodicTimerCount, 0);
        async.elapse(const Duration(minutes: 1));
        expect(played, isEmpty);
      });
    });

    test('after dispose nothing can be offered: no card, no timer', () {
      FakeAsync().run((async) {
        final o = offer()..dispose();
        final before = changes;

        o.show('ep2');
        expect(o.next.value, isNull);
        expect(o.secondsLeft.value, isNull);
        expect(async.periodicTimerCount, 0,
            reason: 'a late "ended" must not arm a timer nobody will cancel');

        o.showTapOnly('ep2');
        expect(o.next.value, isNull);
        expect(changes, before);

        async.elapse(const Duration(minutes: 5));
        expect(played, isEmpty);
      });
    });

    test('tells its owner when the card or the count changes', () {
      FakeAsync().run((async) {
        final o = offer()..show('ep2');
        expect(changes, 1);
        async.elapse(const Duration(seconds: 2));
        expect(changes, 3, reason: 'one per second shown');
        o.waitForTap();
        expect(changes, 4);
        o.waitForTap();
        expect(changes, 4, reason: 'nothing changed the second time');
      });
    });
  });

  group('UpNextCard countdown', () {
    setUpAll(_loadFonts);

    // The 16:9 player box on a 360 dp phone, where the card has to fit.
    const phone = Size(360, 202);
    final next = UpNext.inThisSeason(Episode(order: 2, title: 'Kanojo'));
    final twoLines = UpNext.inThisSeason(Episode(
        order: 12,
        title: 'The Day The Whole Class Went Missing In The Mountains Again'));
    final longSeason = UpNext.nextSeason(Season(
        title: 'Season 2: The Very Long Subtitle Of The Second Cour',
        season: '2'));

    Future<void> pumpCard(
      WidgetTester tester, {
      UpNext? target,
      int? secondsLeft,
      VoidCallback? onPlay,
      VoidCallback? onDismiss,
      VoidCallback? onUnderneath,
      double textScale = 1,
      Size box = phone,
    }) async {
      await tester.binding.setSurfaceSize(box);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        // The app's theme: its body text height (1.5) is what sizes the card.
        theme: darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onUnderneath,
              ),
              UpNextCard(
                next: target ?? next,
                onPlay: onPlay ?? () {},
                onDismiss: onDismiss ?? () {},
                secondsLeft: secondsLeft,
              ),
            ],
          ),
        ),
      ));
    }

    Finder bar() => find.byKey(const ValueKey('upNextCountdownBar'));
    Finder button(String label) => find.widgetWithText(TextButton, label);

    /// How far the card's text can scroll: 0 when all of it is in view.
    double hiddenText(WidgetTester tester) => tester
        .state<ScrollableState>(find.descendant(
            of: find.byType(UpNextCard), matching: find.byType(Scrollable)))
        .position
        .maxScrollExtent;

    void expectInside(WidgetTester tester, Finder finder, Size box,
        {required String what}) {
      final r = tester.getRect(finder);
      expect(r.top, greaterThanOrEqualTo(0), reason: '$what at $r');
      expect(r.bottom, lessThanOrEqualTo(box.height), reason: '$what at $r');
      expect(r.left, greaterThanOrEqualTo(0), reason: '$what at $r');
      expect(r.right, lessThanOrEqualTo(box.width), reason: '$what at $r');
    }

    testWidgets('shows "Next episode in n", a white bar and both buttons',
        (tester) async {
      await pumpCard(tester, secondsLeft: 7);
      expect(tester.takeException(), isNull);
      expect(find.text('Episode 2 · Kanojo'), findsOneWidget);
      expect(find.text('Next episode in 7'), findsOneWidget);
      // The count takes the heading's line: a line of its own made the card
      // taller than the player box it is drawn in.
      expect(find.text('UP NEXT'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);

      expect(bar(), findsOneWidget);
      // Fills over the second it stands for: 3 of 10 gone, the 4th running.
      expect(tester.widget<LinearProgressIndicator>(bar()).value,
          closeTo(0.3, 0.001));
      await tester.pump(const Duration(seconds: 1));
      final indicator = tester.widget<LinearProgressIndicator>(bar());
      expect(indicator.value, closeTo(0.4, 0.001));
      expect(indicator.valueColor!.value, AppColors.text);
      expect(indicator.backgroundColor, AppColors.border);
      expect(tester.getSize(bar()).height, 2);
    });

    testWidgets('no countdown: the tap-only card, as before', (tester) async {
      await pumpCard(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.textContaining('Next episode in'), findsNothing);
      expect(bar(), findsNothing);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('counting costs the card no height', (tester) async {
      await pumpCard(tester, target: longSeason);
      final waiting = tester.getRect(button('Play'));
      await pumpCard(tester, target: longSeason, secondsLeft: 7);
      final counting = tester.getRect(button('Play'));
      expect(counting.bottom - waiting.bottom, lessThanOrEqualTo(2),
          reason: 'the count shares the heading line, the bar the gap');
    });

    testWidgets('Play and Not now work while it counts', (tester) async {
      var plays = 0, dismisses = 0;
      await pumpCard(tester,
          secondsLeft: 4,
          onPlay: () => plays++,
          onDismiss: () => dismisses++);
      await tester.tap(find.text('Play'));
      await tester.pump();
      expect((plays, dismisses), (1, 0));
      await tester.tap(find.text('Not now'));
      await tester.pump();
      expect((plays, dismisses), (1, 1));
    });

    testWidgets('tapping outside the card does nothing', (tester) async {
      var plays = 0, dismisses = 0, underneath = 0;
      await pumpCard(tester,
          secondsLeft: 4,
          onPlay: () => plays++,
          onDismiss: () => dismisses++,
          onUnderneath: () => underneath++);
      await tester.tapAt(const Offset(4, 4));
      await tester.tapAt(const Offset(356, 198));
      await tester.pump();
      expect((plays, dismisses, underneath), (0, 0, 0));
      expect(find.text('Next episode in 4'), findsOneWidget);
    });

    // The card is drawn inside the player box. A count the viewer cannot
    // call off because `Not now` is below the edge is worse than no count.
    for (final (name, target, scale, box) in [
      ('a one-line episode', next, 1.0, phone),
      ('a two-line episode title', twoLines, 1.0, phone),
      ('a season jump with a two-line name', longSeason, 1.0, phone),
      ('a two-line episode title at text scale 1.3', twoLines, 1.3, phone),
      ('a season jump at text scale 1.3', longSeason, 1.3, phone),
      ('a season jump on a 320 dp phone', longSeason, 1.0,
          const Size(320, 180)),
      ('a season jump at 1.3 on a 320 dp phone', longSeason, 1.3,
          const Size(320, 180)),
      ('a season jump in a short two-pane player', longSeason, 1.3,
          const Size(420, 150)),
    ]) {
      testWidgets('$name: the count and both buttons are inside the box',
          (tester) async {
        var plays = 0, dismisses = 0;
        await pumpCard(tester,
            target: target,
            secondsLeft: 7,
            textScale: scale,
            box: box,
            onPlay: () => plays++,
            onDismiss: () => dismisses++);
        expect(tester.takeException(), isNull);

        expectInside(tester, button('Not now'), box, what: 'Not now');
        expectInside(tester, button('Play'), box, what: 'Play');
        expectInside(tester, find.text('Next episode in 7'), box,
            what: 'the count');
        expectInside(tester, bar(), box, what: 'the bar');

        await tester.tap(find.text('Not now'));
        await tester.tap(find.text('Play'));
        expect((plays, dismisses), (1, 1));
      });
    }

    for (final (name, target, scale) in [
      ('a one-line episode', next, 1.0),
      ('a two-line episode title', twoLines, 1.0),
      ('a season jump with a two-line name', longSeason, 1.0),
      ('a two-line episode title at text scale 1.3', twoLines, 1.3),
    ]) {
      testWidgets('$name: nothing of the card is cut off on a 360 dp phone',
          (tester) async {
        await pumpCard(tester,
            target: target, secondsLeft: 7, textScale: scale);
        expect(tester.takeException(), isNull);
        expect(hiddenText(tester), 0);
        expectInside(tester, find.byKey(const ValueKey('upNextCard')), phone,
            what: 'the card');
      });
    }

    testWidgets(
        'a two-line season name at text scale 1.3: only the note gives way',
        (tester) async {
      // The one case that does not fit 202 px whole. The text scrolls by
      // less than the note's own line; the count stays at the top and the
      // buttons stay put (the test above).
      await pumpCard(tester,
          target: longSeason, secondsLeft: 7, textScale: 1.3);
      expect(hiddenText(tester), lessThan(12));
      expectInside(tester, find.text(longSeason.season!.title!), phone,
          what: 'the season name');
    });

    testWidgets('the tap-only card fits the same box', (tester) async {
      await pumpCard(tester, target: longSeason);
      expect(tester.takeException(), isNull);
      expect(hiddenText(tester), 0);
      expectInside(tester, button('Not now'), phone, what: 'Not now');
      expectInside(tester, button('Play'), phone, what: 'Play');
      expect(find.text('Starts from the first episode'), findsOneWidget);
    });

    testWidgets('a box too short for anything still lays out', (tester) async {
      const tiny = Size(360, 80);
      await pumpCard(tester,
          target: longSeason, secondsLeft: 7, textScale: 1.3, box: tiny);
      expect(tester.takeException(), isNull);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('a roomy box keeps the card its full padding', (tester) async {
      const tablet = Size(800, 450);
      await pumpCard(tester, secondsLeft: 7, box: tablet);
      final card = tester.getRect(find.byKey(const ValueKey('upNextCard')));
      final count = tester.getRect(find.text('Next episode in 7'));
      expect(count.top - card.top, 20);
      await pumpCard(tester, secondsLeft: 7);
      final tightCard =
          tester.getRect(find.byKey(const ValueKey('upNextCard')));
      final tightCount = tester.getRect(find.text('Next episode in 7'));
      expect(tightCount.top - tightCard.top, 12);
    });
  });

  // The slot the player draws the card in, over a real offer.
  group('UpNextSlot', () {
    final next = UpNext.inThisSeason(Episode(order: 2, title: 'Kanojo'));
    ModalRoute<dynamic>? route;

    setUp(() => route = null);

    Future<UpNextOffer<UpNext>> pumpSlot(
      WidgetTester tester,
      List<UpNext> played, {
      bool Function()? allowed,
      bool Function()? hidden,
    }) async {
      late final UpNextOffer<UpNext> offer;
      offer = UpNextOffer<UpNext>(
        onPlay: played.add,
        mayAutoPlay: (_, __) => allowed?.call() ?? true,
        // As the page asks it, with the route the slot handed over.
        onHold: () => upNextOnHold(
          lifecycle: AppLifecycleState.resumed,
          route: Routes.WATCH_ANIME,
          playerRouteOnTop: route?.isCurrent ?? true,
        ),
      );
      addTearDown(offer.dispose);
      await tester.binding.setSurfaceSize(const Size(360, 202));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              UpNextSlot(
                next: offer.next,
                secondsLeft: offer.secondsLeft,
                hidden: hidden,
                onRoute: (r) => route = r,
                onPlay: () {
                  final taken = offer.take();
                  if (taken != null) played.add(taken);
                },
                onDismiss: offer.take,
              ),
            ],
          ),
        ),
      ));
      return offer;
    }

    testWidgets('nothing offered: no card', (tester) async {
      await pumpSlot(tester, []);
      expect(find.byType(UpNextCard), findsNothing);
    });

    testWidgets('counts down on screen and plays once at 0', (tester) async {
      final played = <UpNext>[];
      final offer = await pumpSlot(tester, played);
      offer.show(next);
      await tester.pump();
      expect(find.text('Next episode in 10'), findsOneWidget);
      for (var left = 9; left >= 1; left--) {
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Next episode in $left'), findsOneWidget);
        expect(played, isEmpty);
      }
      await tester.pump(const Duration(seconds: 1));
      expect(played, [next]);
      expect(find.byType(UpNextCard), findsNothing);
      await tester.pump(const Duration(seconds: 30));
      expect(played, [next]);
    });

    testWidgets('Not now closes the card and nothing plays', (tester) async {
      final played = <UpNext>[];
      final offer = await pumpSlot(tester, played);
      offer.show(next);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.text('Not now'));
      await tester.pump();
      expect(find.byType(UpNextCard), findsNothing);
      await tester.pump(const Duration(seconds: 30));
      expect(played, isEmpty);
    });

    testWidgets('Play skips the wait and plays once', (tester) async {
      final played = <UpNext>[];
      final offer = await pumpSlot(tester, played);
      offer.show(next);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Play'));
      await tester.pump();
      expect(played, [next]);
      expect(find.byType(UpNextCard), findsNothing);
      await tester.pump(const Duration(seconds: 30));
      expect(played, [next]);
    });

    testWidgets('a prompt is due: no countdown on the card, waits for a tap',
        (tester) async {
      final played = <UpNext>[];
      final offer = await pumpSlot(tester, played, allowed: () => false);
      offer.show(next);
      await tester.pump();
      expect(find.byType(UpNextCard), findsOneWidget);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.textContaining('Next episode in'), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      expect(played, isEmpty);
      expect(find.byType(UpNextCard), findsOneWidget);
    });

    testWidgets('playback resumed: the card stays, the count leaves it',
        (tester) async {
      final played = <UpNext>[];
      final offer = await pumpSlot(tester, played);
      offer.show(next);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      offer.playbackResumed();
      await tester.pump();
      expect(find.byType(UpNextCard), findsOneWidget);
      expect(find.textContaining('Next episode in'), findsNothing);
      await tester.pump(const Duration(seconds: 30));
      expect(played, isEmpty);
    });

    testWidgets('hidden (web player fullscreen): the card is not drawn',
        (tester) async {
      final fullscreen = true.obs;
      final offer =
          await pumpSlot(tester, [], hidden: () => fullscreen.value);
      offer.show(next);
      await tester.pump();
      expect(find.byType(UpNextCard), findsNothing);

      fullscreen.value = false;
      await tester.pump();
      expect(find.byType(UpNextCard), findsOneWidget);
      expect(find.text('Next episode in 10'), findsOneWidget,
          reason: 'the count ran on underneath, held by nothing');
      offer.take();
    });

    testWidgets('hands the page the route the player is on', (tester) async {
      await pumpSlot(tester, []);
      expect(route, isNotNull);
      expect(route!.isCurrent, isTrue);
    });

    testWidgets('a dialog over the player holds the count until it closes',
        (tester) async {
      final played = <UpNext>[];
      final offer = await pumpSlot(tester, played);
      offer.show(next);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(offer.secondsLeft.value, 7);

      final context = tester.element(find.byType(UpNextSlot));
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(title: Text('Rate this anime')),
      );
      await tester.pump();
      expect(find.text('Rate this anime'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(offer.secondsLeft.value, 7);
      expect(played, isEmpty,
          reason: 'the next episode must not start underneath a dialog');

      Navigator.of(context, rootNavigator: true).pop();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Rate this anime'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      expect(played, [next]);
    });
  });
}
