import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/adblock/ad_env.dart';
import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/app/data/adblock/unlock_config.dart';
import 'package:suraj_anime/app/data/adblock/unlock_fallback.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_promo_banner.dart';
import 'package:suraj_anime/app/views/views/ads_blocked_dialog.dart';
import 'package:suraj_anime/app/views/views/promo_actions.dart';

HouseCreative _cr(int id, {bool dismissible = true}) => HouseCreative.fromJson({
      'id': id,
      'slot': 'home_top',
      'title': 'Promo $id',
      'imageUrl': 'https://x/$id.jpg',
      'imageWidth': 1200,
      'imageHeight': 375,
      'ctaAction': 'vip',
      'dismissible': dismissible,
    });

/// Opens [dialog] from a button and records what it popped.
Future<List<BlockedChoice?>> _open(WidgetTester tester, Widget dialog) async {
  final popped = <BlockedChoice?>[];
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              popped.add(await showDialog<BlockedChoice>(
                  context: ctx, builder: (_) => dialog));
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: the no-fill screen's progress line runs until the
  // promo arrives.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return popped;
}

void main() {
  tearDown(() {
    AdEnvChannel.debugOpenSettings = null;
    promoActionOverride = null;
    HomePromoBanner.debugReset();
  });

  group('the "Ads are blocked" screen', () {
    testWidgets('blocked: DNS advice, Open settings, VIP, Retry; the promo '
        'button grows in when a creative arrives', (tester) async {
      final creative = Completer<HouseCreative?>();
      var settings = 0;
      AdEnvChannel.debugOpenSettings = () async {
        settings++;
        return true;
      };
      final popped = await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.en,
            dnsAdvice: true,
            creative: creative.future,
          ));

      expect(find.text('Ads are blocked on your phone'), findsOneWidget);
      expect(find.textContaining('Private DNS → Off'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);
      expect(find.text('Go VIP'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.byKey(const ValueKey('adsBlockedPromo')), findsNothing);

      // Open settings keeps the screen.
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(settings, 1);
      expect(find.text('Ads are blocked on your phone'), findsOneWidget);

      creative.complete(_cr(1));
      await tester.pumpAndSettle();
      expect(find.text('Watch a short promo instead'), findsOneWidget);

      await tester.tap(find.text('Watch a short promo instead'));
      await tester.pumpAndSettle();
      expect(popped, [BlockedChoice.promo]);
    });

    testWidgets('no promo: Retry and VIP only, and they pop their choice',
        (tester) async {
      final popped = await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.en,
            dnsAdvice: true,
            creative: Future.value(null),
          ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('adsBlockedPromo')), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(popped, [BlockedChoice.retry]);
    });

    testWidgets('no fill: no DNS advice; the promo opens by itself',
        (tester) async {
      final creative = Completer<HouseCreative?>();
      final popped = await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.en,
            dnsAdvice: false,
            creative: creative.future,
            autoPromo: true,
          ));
      expect(find.text('No ad available right now'), findsOneWidget);
      expect(find.text('Open settings'), findsNothing);
      expect(find.textContaining('Private DNS → Off'), findsNothing);
      creative.complete(_cr(2));
      await tester.pumpAndSettle();
      expect(popped, [BlockedChoice.promo]);
    });

    testWidgets('landscape phone: text left, buttons right, nothing cut off',
        (tester) async {
      tester.view.physicalSize = const Size(2400, 1080);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.en,
            dnsAdvice: true,
            creative: Future.value(_cr(1)),
          ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final title = tester.getRect(find.text(BlockedScreenTexts.en.title));
      final retry = tester.getRect(find.text('Try again'));
      expect(retry.left, greaterThan(title.right - 1));
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(retry.bottom, lessThan(screen.height));
      expect(find.byKey(const ValueKey('adsBlockedPromo')).hitTestable(),
          findsOneWidget);
    });

    testWidgets('no VIP button where VIP cannot be bought', (tester) async {
      await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.en,
            dnsAdvice: true,
            creative: Future.value(null),
            offerVip: false,
          ));
      expect(find.text('Go VIP'), findsNothing);
    });

    testWidgets('Hindi texts', (tester) async {
      await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.hi,
            dnsAdvice: true,
            creative: Future.value(null),
            hindi: true,
          ));
      expect(find.text(BlockedScreenTexts.hi.title), findsOneWidget);
      expect(find.text(BlockedScreenTexts.hi.retry), findsOneWidget);
    });

    testWidgets('closing pops dismissed', (tester) async {
      final popped = await _open(
          tester,
          AdsBlockedDialog(
            texts: BlockedScreenTexts.en,
            dnsAdvice: true,
            creative: Future.value(null),
          ));
      await tester.tap(find.byKey(const ValueKey('adsBlockedClose')));
      await tester.pumpAndSettle();
      expect(popped, [BlockedChoice.dismissed]);
    });
  });

  group('the Home promo banner', () {
    Future<void> pump(
      WidgetTester tester, {
      required List<HouseCreative> items,
      Set<int> failing = const {},
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              HomePromoBanner(
                key: UniqueKey(),
                debugLoad: () async => items,
                debugImageReady: (c) async => !failing.contains(c.id),
                debugImage: (c) => ColoredBox(
                    key: ValueKey('img${c.id}'), color: Colors.teal),
                debugRules: const HomeTopRules(rotateSeconds: 6),
              ),
              const SizedBox(key: ValueKey('below'), height: 50),
            ],
          ),
        ),
      ));
      await tester.pump(); // post-frame load
      await tester.pumpAndSettle();
    }

    double bannerHeight(WidgetTester tester) =>
        tester.getSize(find.byType(HomePromoBanner, skipOffstage: false)).height;

    testWidgets('nothing to show (or no picture loads): no space at all',
        (tester) async {
      await pump(tester, items: const []);
      expect(bannerHeight(tester), 0);
      expect(tester.getTopLeft(find.byKey(const ValueKey('below'))).dy, 0);

      await pump(tester, items: [_cr(1)], failing: {1});
      expect(bannerHeight(tester), 0);
    });

    testWidgets('one banner: shown at its shape, no dots, no rotation',
        (tester) async {
      await pump(tester, items: [_cr(1)]);
      expect(find.byKey(const ValueKey('img1')), findsOneWidget);
      expect(find.byKey(const ValueKey('homePromoDots')), findsNothing);
      expect(bannerHeight(tester), greaterThan(0));
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('img1')), findsOneWidget);
    });

    testWidgets('several: dots, and a cross-fade every 6 seconds',
        (tester) async {
      await pump(tester, items: [_cr(1), _cr(2), _cr(3)]);
      expect(find.byKey(const ValueKey('homePromoDots')), findsOneWidget);
      expect(find.byKey(const ValueKey('img1')), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('img2')), findsOneWidget);
      expect(find.byKey(const ValueKey('img1')), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('img3')), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('img1')), findsOneWidget);
    });

    testWidgets('dismissed: the × hides it; the last one leaves no space',
        (tester) async {
      await pump(tester, items: [_cr(1), _cr(2, dismissible: false)]);
      expect(find.byKey(const ValueKey('homePromoDismiss1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('homePromoDismiss1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('img1')), findsNothing);
      expect(find.byKey(const ValueKey('img2')), findsOneWidget);
      expect(find.byKey(const ValueKey('homePromoDots')), findsNothing);
      // Not dismissible: no ×.
      expect(find.byKey(const ValueKey('homePromoDismiss2')), findsNothing);

      await pump(tester, items: [_cr(5)]);
      await tester.tap(find.byKey(const ValueKey('homePromoDismiss5')));
      await tester.pumpAndSettle();
      expect(bannerHeight(tester), 0);
    });

    testWidgets('a tap runs the creative\'s action', (tester) async {
      final tapped = <int>[];
      promoActionOverride = (c) async => tapped.add(c.id);
      await pump(tester, items: [_cr(4)]);
      await tester.tap(find.byKey(const ValueKey('img4')));
      await tester.pumpAndSettle();
      expect(tapped, [4]);
    });
  });

  tearDownAll(Get.reset);
}
