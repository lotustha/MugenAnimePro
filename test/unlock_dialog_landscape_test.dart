import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';

/// The watch page's unlock card on a landscape phone (an S25 sideways is
/// 832 x 384 dp): stacked, it is ~430 tall, so `Go VIP` was cut off at the
/// bottom and `Not now` was off the screen. In a short, wide window the
/// buttons now sit beside the text; any window too short even for that
/// scrolls. Portrait keeps the stacked card exactly as it was.
void main() {
  const landscape = Size(915, 412);
  const s25Sideways = Size(832, 384);
  const portrait = Size(412, 915);

  const unlockMessage = 'Watch one short video and every episode is unlocked '
      'for 45 minutes, with no more ads. Or go VIP for no ads ever.';

  RewardedOptInDialog unlock() => const RewardedOptInDialog(
        title: 'Watch ad-free for 45 minutes',
        message: unlockMessage,
        animeTitle: 'Black Clover',
        episodeLabel: 'Season 2 · Episode 11',
        showVipOption: true,
      );

  RewardedOptInDialog download() => const RewardedOptInDialog(
        title: 'Download this episode?',
        message: 'Watch one short video to download it. '
            'Or go VIP for downloads with no ads at all.',
        animeTitle: 'Black Clover',
        episodeLabel: 'Season 2 · Episode 2',
        showVipOption: true,
      );

  RewardedOptInDialog adUnavailable() => const RewardedOptInDialog(
        title: 'Unable to load ads',
        message: 'We could not load an ad. This usually means an ad blocker '
            'or a private DNS is filtering them. Try again, or go VIP to '
            'watch with no ads at all.',
        animeTitle: 'Black Clover',
        episodeLabel: 'Season 2 · Episode 11',
        showVipOption: true,
        primaryLabel: 'Retry',
        primaryChoice: UnlockChoice.retry,
        primaryIcon: Icons.refresh_rounded,
      );

  RewardedOptInDialog optIn() => const RewardedOptInDialog(
        title: 'Watch a short video?',
        message: 'Watch a short video ad to continue. You can cancel anytime.',
        animeTitle: 'Black Clover',
        episodeLabel: 'Season 2 · Episode 11',
      );

  /// Opens [dialog] the way `Get.dialog` does and returns what it popped.
  Future<Object? Function()> open(
    WidgetTester t,
    Size size,
    Widget dialog, {
    double textScale = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Object? result = #none;
    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: darkTheme,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: page!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result = await showDialog<Object>(
                  context: context,
                  builder: (_) => dialog,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull, reason: 'no overflow at $size');
    return () => result;
  }

  Finder button(String label) => find.ancestor(
      of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());

  void expectOnScreen(WidgetTester t, String label, Size size) {
    final r = t.getRect(button(label).first);
    expect(r.top, greaterThanOrEqualTo(0), reason: '$label top at $size');
    expect(r.bottom, lessThanOrEqualTo(size.height),
        reason: '$label bottom at $size');
    expect(r.left, greaterThanOrEqualTo(0), reason: '$label left at $size');
    expect(r.right, lessThanOrEqualTo(size.width),
        reason: '$label right at $size');
    // Its centre is what a tap hits, and nothing covers it there.
    final target = t.renderObject(button(label).first);
    expect(t.hitTestOnBinding(r.center).path.any((e) => e.target == target),
        isTrue,
        reason: '$label hit at $size');
  }

  final choiceDialogs = {
    'unlock': (unlock, 'Watch ad', UnlockChoice.watchAd),
    'download': (download, 'Watch ad', UnlockChoice.watchAd),
    'ad unavailable': (adUnavailable, 'Retry', UnlockChoice.retry),
  };

  for (final MapEntry(key: name, value: (make, primary, primaryChoice))
      in choiceDialogs.entries) {
    group(name, () {
      for (final size in [landscape, s25Sideways]) {
        testWidgets('every button on screen at $size', (t) async {
          await open(t, size, make());
          for (final label in [primary, 'Go VIP', 'Not now']) {
            expectOnScreen(t, label, size);
          }
        });

        for (final (label, choice) in [
          (primary, primaryChoice),
          ('Go VIP', UnlockChoice.goVip),
          ('Not now', UnlockChoice.dismissed),
        ]) {
          testWidgets('$label is tappable at $size', (t) async {
            final result = await open(t, size, make());
            await t.tap(button(label));
            await t.pumpAndSettle();
            expect(result(), choice);
            expect(find.byType(RewardedOptInDialog), findsNothing);
          });
        }
      }

      testWidgets('sideways: the buttons sit beside the text', (t) async {
        await open(t, landscape, make());
        final title = t.getRect(find.text(make().title));
        final vip = t.getRect(button('Go VIP'));
        final notNow = t.getRect(button('Not now'));
        expect(vip.left, greaterThan(title.left + 200));
        expect(notNow.top, greaterThan(vip.bottom - 1));
      });

      testWidgets('portrait keeps the stacked card', (t) async {
        await open(t, portrait, make());
        final card = t.getRect(find.byType(Dialog));
        final primaryRect = t.getRect(button(primary));
        final vip = t.getRect(button('Go VIP'));
        final notNow = t.getRect(button('Not now'));
        final message = t.getRect(find.text(make().message));
        // At most 400 wide, buttons full width under the text, in order.
        expect(
            t
                .getRect(find.descendant(
                    of: find.byType(Dialog),
                    matching: find.byType(SingleChildScrollView)))
                .width,
            lessThanOrEqualTo(400));
        expect(primaryRect.top, greaterThan(message.bottom));
        expect(vip.top, greaterThan(primaryRect.bottom));
        expect(notNow.top, greaterThan(vip.bottom));
        expect(vip.width, closeTo(primaryRect.width, 0.01));
        expect(vip.width, closeTo(notNow.width, 0.01));
        expect(card.width, greaterThan(vip.width));
        // Nothing to scroll: the card is its own height.
        final scrollable = t.state<ScrollableState>(find.descendant(
            of: find.byType(Dialog), matching: find.byType(Scrollable)));
        expect(scrollable.position.maxScrollExtent, 0);
      });

      testWidgets('large text in a short window scrolls to every button',
          (t) async {
        for (final (size, scale) in [
          (landscape, 1.5),
          (landscape, 2.0),
          (const Size(412, 600), 2.0),
        ]) {
          final result = await open(t, size, make(), textScale: scale);
          for (final label in [primary, 'Go VIP', 'Not now']) {
            await t.ensureVisible(button(label));
            await t.pumpAndSettle();
            expectOnScreen(t, label, size);
          }
          await t.tap(button('Not now'));
          await t.pumpAndSettle();
          expect(result(), UnlockChoice.dismissed, reason: '$size x$scale');
        }
      });
    });
  }

  group('opt-in (Watch / Not now)', () {
    for (final size in [landscape, s25Sideways, portrait]) {
      testWidgets('both buttons on screen and tappable at $size', (t) async {
        var result = await open(t, size, optIn());
        expectOnScreen(t, 'Not now', size);
        expect(t.getRect(find.byType(PrimaryButton)).bottom,
            lessThanOrEqualTo(size.height));
        await t.tap(find.byType(PrimaryButton));
        await t.pumpAndSettle();
        expect(result(), true);

        result = await open(t, size, optIn());
        await t.tap(button('Not now'));
        await t.pumpAndSettle();
        expect(result(), false);
      });
    }
  });
}
