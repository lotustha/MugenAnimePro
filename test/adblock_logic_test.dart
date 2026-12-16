import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/adblock/ad_failure.dart';
import 'package:suraj_anime/app/data/adblock/house_countdown.dart';
import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/app/data/adblock/unlock_config.dart';
import 'package:suraj_anime/app/data/adblock/unlock_fallback.dart';
import 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart';

/// The ad-blocker response's pure rules (backend-admin/ADBLOCK_API.md):
/// the same classification the server uses, where a failed rewarded ad is
/// routed, the promo countdown that pays the reward, and the Home banner's
/// rotation, dismissal and VIP rules.
void main() {
  group('Private DNS provider, mapped on the device', () {
    test('known ad-blocking providers', () {
      expect(dnsProviderOf('dns.adguard-dns.com'), 'adguard');
      expect(dnsProviderOf('dns.adguard.com'), 'adguard');
      expect(dnsProviderOf('unfiltered.adguard-dns.com'), 'adguard_unfiltered');
      expect(dnsProviderOf('abc123.dns.nextdns.io'), 'nextdns');
      expect(dnsProviderOf('p2.freedns.controld.com'), 'controld');
      expect(dnsProviderOf('adblock.dns.mullvad.net'), 'mullvad');
      expect(dnsProviderOf('dns.ahadns.net'), 'ahadns');
      expect(dnsProviderOf('max.rethinkdns.com'), 'rethinkdns');
      expect(dnsProviderOf('dns.blokada.org'), 'blokada');
    });

    test('plain resolvers', () {
      expect(dnsProviderOf('one.one.one.one'), 'cloudflare');
      expect(dnsProviderOf('1dot1dot1dot1.cloudflare-dns.com'), 'cloudflare');
      expect(dnsProviderOf('dns.google'), 'google');
      expect(dnsProviderOf('dns.quad9.net'), 'quad9');
      expect(dnsProviderOf('doh.opendns.com'), 'opendns');
    });

    test('case, scheme, path and a trailing dot are ignored', () {
      expect(dnsProviderOf('  DNS.AdGuard-DNS.com. '), 'adguard');
      expect(dnsProviderOf('https://dns.nextdns.io/abc'), 'nextdns');
    });

    test('anything else is "other"; nothing is null', () {
      expect(dnsProviderOf('dns.example.org'), 'other');
      expect(dnsProviderOf('notadguard.com'), 'other');
      expect(dnsProviderOf(''), isNull);
      expect(dnsProviderOf(null), isNull);
    });

    test('the host sent upstream is the provider\'s public one, never the '
        'user\'s (a NextDNS id is personal)', () {
      expect(publicDnsHostFor('nextdns'), 'dns.nextdns.io');
      expect(dnsProviderOf(publicDnsHostFor('nextdns')), 'nextdns');
      for (final p in kKnownDnsProviders) {
        expect(dnsProviderOf(publicDnsHostFor(p)), p,
            reason: 'the server must map $p back to itself');
      }
      expect(publicDnsHostFor('other'), isNull);
      expect(publicDnsHostFor(null), isNull);
    });

    test('which providers block ads', () {
      expect(dnsProviderBlocksAds('adguard'), isTrue);
      expect(dnsProviderBlocksAds('nextdns'), isTrue);
      expect(dnsProviderBlocksAds('adguard_unfiltered'), isFalse);
      expect(dnsProviderBlocksAds('cloudflare'), isFalse);
      expect(dnsProviderBlocksAds('other'), isFalse);
      expect(dnsProviderBlocksAds(null), isFalse);
    });
  });

  group('classification (the server\'s rule)', () {
    AdFailureClass c(String result,
            {int? code,
            String msg = '',
            String? dns,
            String net = 'wifi',
            bool internetOk = true}) =>
        classifyAdOutcome(
            result: result,
            errorCode: code,
            errorMessage: msg,
            dnsProvider: dns,
            networkType: net,
            internetOk: internetOk);

    test('loaded, shown and earned are ok', () {
      expect(c('loaded'), AdFailureClass.ok);
      expect(c('shown'), AdFailureClass.ok);
      expect(c('earned'), AdFailureClass.ok);
      expect(c('loaded', dns: 'adguard'), AdFailureClass.ok);
    });

    test('a blocking Private DNS is blocked whatever the code', () {
      expect(c('failed', code: 3, dns: 'adguard'), AdFailureClass.blocked);
      expect(c('failed', code: 1, dns: 'nextdns'), AdFailureClass.blocked);
    });

    test('network error while online is blocked', () {
      expect(c('failed', code: 2), AdFailureClass.blocked);
      expect(c('failed', code: 2, net: 'cellular'), AdFailureClass.blocked);
    });

    test('network error while offline is other', () {
      expect(c('failed', code: 2, net: 'none'), AdFailureClass.other);
      expect(c('failed', code: 2, internetOk: false), AdFailureClass.other);
    });

    test('internal error that looks like DNS is blocked', () {
      expect(c('failed', code: 0, msg: 'Unable to resolve host'),
          AdFailureClass.blocked);
      expect(c('failed', code: 0, msg: 'net::ERR_NAME_NOT_RESOLVED'),
          AdFailureClass.blocked);
      expect(c('failed', code: 0, msg: 'Request timed out'),
          AdFailureClass.blocked);
      expect(c('failed', code: 0, msg: 'Internal error.'), AdFailureClass.other);
    });

    test('no fill without a blocking DNS', () {
      expect(c('failed', code: 3), AdFailureClass.noFill);
      expect(c('failed', code: 3, dns: 'cloudflare'), AdFailureClass.noFill);
    });

    test('invalid request is other', () {
      expect(c('failed', code: 1), AdFailureClass.other);
    });
  });

  group('routing a failed rewarded ad', () {
    test('blocked: the blocked screen, with DNS advice', () {
      final r = routeAdFailure(AdFailureClass.blocked);
      expect(r, AdFailureRoute.blockedScreen);
      expect(r.showsDnsAdvice, isTrue);
      expect(r.mayUseHouseAd, isTrue);
    });

    test('no fill: straight to the promo, no DNS advice', () {
      final r = routeAdFailure(AdFailureClass.noFill);
      expect(r, AdFailureRoute.houseFirst);
      expect(r.showsDnsAdvice, isFalse);
      expect(r.mayUseHouseAd, isTrue);
    });

    test('other (and unknown) keep the plain Retry / VIP choice', () {
      expect(routeAdFailure(AdFailureClass.other), AdFailureRoute.plain);
      expect(routeAdFailure(null), AdFailureRoute.plain);
      expect(AdFailureRoute.plain.mayUseHouseAd, isFalse);
    });

    test('ok never routes to a fallback', () {
      expect(routeAdFailure(AdFailureClass.ok), AdFailureRoute.plain);
    });
  });

  group('unlock config', () {
    test('built-in defaults have both languages and the fallback on', () {
      final cfg = UnlockConfig.defaults();
      expect(cfg.textsFor('en').title, 'Ads are blocked on your phone');
      expect(cfg.textsFor('hi').title, contains('ब्लॉक'));
      expect(cfg.fallbackEnabled, isTrue);
      expect(cfg.minSeconds, 5);
      expect(cfg.homeTop.rotateSeconds, 6);
      expect(cfg.homeTop.dismissDays, 7);
      expect(cfg.homeTop.cacheMinutes, 30);
    });

    test('any other language reads English', () {
      expect(UnlockConfig.defaults().textsFor('fr').title,
          'Ads are blocked on your phone');
    });

    test('parses the server answer; missing keys keep the defaults', () {
      final cfg = UnlockConfig.fromJson({
        'success': true,
        'ttlSeconds': 600,
        'screen': {
          'en': {'title': 'Blocked!', 'retry': ''},
        },
        'fallback': {'enabled': false, 'minSeconds': 8},
        'homeTop': {'rotateSeconds': 4},
      });
      expect(cfg.textsFor('en').title, 'Blocked!');
      // An empty string is "not set", not a blank button.
      expect(cfg.textsFor('en').retry, 'Try again');
      expect(cfg.textsFor('en').vip, 'Go VIP');
      expect(cfg.textsFor('hi').title, contains('ब्लॉक'));
      expect(cfg.fallbackEnabled, isFalse);
      expect(cfg.minSeconds, 8);
      expect(cfg.ttl, const Duration(seconds: 600));
      expect(cfg.homeTop.rotateSeconds, 4);
      expect(cfg.homeTop.dismissDays, 7);
    });

    test('silly numbers are clamped', () {
      final cfg = UnlockConfig.fromJson({
        'fallback': {'enabled': true, 'minSeconds': 0},
        'homeTop': {'rotateSeconds': 0, 'max': 99},
      });
      expect(cfg.minSeconds, greaterThanOrEqualTo(1));
      expect(cfg.homeTop.rotateSeconds, greaterThanOrEqualTo(2));
      expect(cfg.homeTop.max, lessThanOrEqualTo(5));
    });

    test('round-trips through storage', () {
      final cfg = UnlockConfig.fromJson({
        'screen': {
          'en': {'title': 'T'}
        },
        'fallback': {'enabled': false, 'minSeconds': 7},
      });
      final back = UnlockConfig.fromJson(cfg.toJson());
      expect(back.textsFor('en').title, 'T');
      expect(back.fallbackEnabled, isFalse);
      expect(back.minSeconds, 7);
    });

    test('is stale after its ttl', () {
      final t = DateTime(2026, 12, 16, 10);
      expect(
          unlockConfigStale(
              fetchedAt: null, ttl: const Duration(hours: 6), now: t),
          isTrue);
      expect(
          unlockConfigStale(
              fetchedAt: t.subtract(const Duration(hours: 1)),
              ttl: const Duration(hours: 6),
              now: t),
          isFalse);
      expect(
          unlockConfigStale(
              fetchedAt: t.subtract(const Duration(hours: 7)),
              ttl: const Duration(hours: 6),
              now: t),
          isTrue);
      // A clock that moved back does not freeze the cache forever.
      expect(
          unlockConfigStale(
              fetchedAt: t.add(const Duration(days: 2)),
              ttl: const Duration(hours: 6),
              now: t),
          isTrue);
    });
  });

  group('promo countdown', () {
    test('grants the reward once, when the time is up', () {
      fakeAsync((clock) {
        var granted = 0;
        final cd = HouseCountdown(seconds: 5, onComplete: () => granted++);
        cd.start();
        expect(cd.remaining.value, 5);
        clock.elapse(const Duration(seconds: 4));
        expect(cd.remaining.value, 1);
        expect(granted, 0);
        clock.elapse(const Duration(seconds: 1));
        expect(cd.remaining.value, 0);
        expect(cd.done, isTrue);
        expect(granted, 1);
        clock.elapse(const Duration(seconds: 10));
        expect(granted, 1, reason: 'never twice');
        cd.dispose();
      });
    });

    test('pauses while the app is in the background', () {
      fakeAsync((clock) {
        var granted = 0;
        final cd = HouseCountdown(seconds: 5, onComplete: () => granted++);
        cd.start();
        clock.elapse(const Duration(seconds: 2));
        cd.pause();
        clock.elapse(const Duration(seconds: 30));
        expect(cd.remaining.value, 3);
        expect(granted, 0);
        cd.resume();
        clock.elapse(const Duration(seconds: 3));
        expect(granted, 1);
        cd.dispose();
      });
    });

    test('a closed promo never grants', () {
      fakeAsync((clock) {
        var granted = 0;
        final cd = HouseCountdown(seconds: 5, onComplete: () => granted++);
        cd.start();
        clock.elapse(const Duration(seconds: 3));
        cd.dispose();
        clock.elapse(const Duration(seconds: 10));
        expect(granted, 0);
      });
    });

    test('a short video caps the countdown at its length', () {
      expect(houseCountdownSeconds(minSeconds: 5, videoSeconds: null), 5);
      expect(houseCountdownSeconds(minSeconds: 5, videoSeconds: 3), 3);
      expect(houseCountdownSeconds(minSeconds: 5, videoSeconds: 30), 5);
      expect(houseCountdownSeconds(minSeconds: 0, videoSeconds: null), 1);
    });
  });

  group('home promo rules', () {
    HouseCreative cr(int id, {bool hideForVip = false, bool dismissible = true}) =>
        HouseCreative.fromJson({
          'id': id,
          'slot': 'home_top',
          'type': 'image',
          'title': 'T$id',
          'imageUrl': 'https://x/$id.jpg',
          'imageWidth': 1200,
          'imageHeight': 375,
          'ctaAction': 'vip',
          'dismissible': dismissible,
          'hideForVip': hideForVip,
        });

    final now = DateTime(2026, 12, 16, 12);

    test('VIP hides creatives marked hide-for-VIP', () {
      final list = [cr(1), cr(2, hideForVip: true), cr(3)];
      expect(visiblePromos(list, vip: false, dismissed: {}, now: now)
          .map((c) => c.id), [1, 2, 3]);
      expect(visiblePromos(list, vip: true, dismissed: {}, now: now)
          .map((c) => c.id), [1, 3]);
    });

    test('a dismissal hides for 7 days, then the creative comes back', () {
      final list = [cr(1), cr(2)];
      final dismissed = {2: now.subtract(const Duration(days: 6))};
      expect(visiblePromos(list, vip: false, dismissed: dismissed, now: now)
          .map((c) => c.id), [1]);
      final old = {2: now.subtract(const Duration(days: 7, minutes: 1))};
      expect(visiblePromos(list, vip: false, dismissed: old, now: now)
          .map((c) => c.id), [1, 2]);
    });

    test('a custom dismiss period is honoured', () {
      final list = [cr(1)];
      final d = {1: now.subtract(const Duration(days: 2))};
      expect(
          visiblePromos(list,
              vip: false, dismissed: d, now: now, dismissDays: 1),
          hasLength(1));
    });

    test('at most max creatives, and ones without an image are dropped', () {
      final noImage = HouseCreative.fromJson({'id': 9, 'imageUrl': ''});
      final list = [for (var i = 1; i <= 7; i++) cr(i), noImage];
      expect(visiblePromos(list, vip: false, dismissed: {}, now: now, max: 5),
          hasLength(5));
      expect(
          visiblePromos([noImage], vip: false, dismissed: {}, now: now),
          isEmpty);
    });

    test('expired dismissals are pruned from storage', () {
      final d = {
        1: now.subtract(const Duration(days: 8)),
        2: now.subtract(const Duration(days: 1)),
      };
      expect(pruneDismissals(d, now: now, dismissDays: 7).keys, [2]);
    });

    test('rotation wraps and copes with a shrinking list', () {
      expect(nextPromoIndex(0, 3), 1);
      expect(nextPromoIndex(2, 3), 0);
      expect(nextPromoIndex(4, 2), 0);
      expect(nextPromoIndex(0, 1), 0);
      expect(nextPromoIndex(0, 0), 0);
    });

    test('dismissal storage round-trips', () {
      final d = {3: DateTime(2026, 12, 10, 8), 5: DateTime(2026, 12, 12)};
      expect(decodeDismissals(encodeDismissals(d)), d);
      expect(decodeDismissals('garbage'), isEmpty);
      expect(decodeDismissals(null), isEmpty);
      expect(decodeDismissals({'x': 'y', '4': 'nope'}), isEmpty);
    });

    test('home cache freshness', () {
      expect(
          promoCacheFresh(
              fetchedAt: now.subtract(const Duration(minutes: 29)),
              cacheMinutes: 30,
              now: now),
          isTrue);
      expect(
          promoCacheFresh(
              fetchedAt: now.subtract(const Duration(minutes: 31)),
              cacheMinutes: 30,
              now: now),
          isFalse);
      expect(promoCacheFresh(fetchedAt: null, cacheMinutes: 30, now: now),
          isFalse);
    });

    test('creative parsing: aspect ratio and the cta', () {
      final c = HouseCreative.fromJson({
        'id': '5',
        'type': 'image',
        'imageUrl': 'https://x/a.jpg',
        'imageWidth': 1200,
        'imageHeight': 375,
        'ctaAction': 'play',
        'ctaTarget': 'com.mugenstream.pro',
        'dismissible': 1,
        'hideForVip': 0,
      });
      expect(c.id, 5);
      expect(c.aspectRatio, closeTo(3.2, 0.001));
      expect(c.cta, PromoCta.play);
      expect(c.dismissible, isTrue);
      expect(c.hideForVip, isFalse);
      expect(HouseCreative.fromJson({'id': 1}).aspectRatio, closeTo(3.2, .01),
          reason: 'no size: the recommended 16:5');
      expect(HouseCreative.fromJson({'id': 1, 'ctaAction': 'zzz'}).cta,
          PromoCta.none);
    });

    test('play links: market first, then the web', () {
      expect(playStoreUris('com.mugenstream.pro').map((u) => u.toString()), [
        'market://details?id=com.mugenstream.pro',
        'https://play.google.com/store/apps/details?id=com.mugenstream.pro',
      ]);
    });

    test('anime targets become site-relative detail paths', () {
      expect(animeDetailPathOf('/series/one-piece/'), '/series/one-piece/');
      expect(animeDetailPathOf('https://animesky.app/series/one-piece/'),
          '/series/one-piece/');
      expect(animeDetailPathOf('one-piece'), '/series/one-piece/');
      expect(animeDetailPathOf('  '), isNull);
    });
  });

  group('the unlock fallback flow', () {
    final promo = HouseCreative.fromJson(
        {'id': 3, 'slot': 'unlock_fallback', 'imageUrl': 'https://x/p.jpg'});

    Future<(UnlockChoice, List<String>)> run({
      required AdFailureRoute route,
      HouseCreative? creative,
      required List<BlockedChoice> screens,
      List<bool> promos = const [],
    }) async {
      final log = <String>[];
      final s = List.of(screens);
      final p = List.of(promos);
      final out = await runUnlockFallback(
        route: route,
        creative: Future.value(creative),
        showScreen: (
            {required dnsAdvice, required creative, required autoPromo}) async {
          log.add('screen(dns:$dnsAdvice,auto:$autoPromo)');
          return s.removeAt(0);
        },
        playPromo: (c) async {
          log.add('promo(${c.id})');
          return p.removeAt(0);
        },
      );
      return (out, log);
    }

    test('blocked: the screen with DNS advice; a finished promo pays',
        () async {
      final (out, log) = await run(
          route: AdFailureRoute.blockedScreen,
          creative: promo,
          screens: [BlockedChoice.promo],
          promos: [true]);
      expect(out, UnlockChoice.promoEarned);
      expect(log, ['screen(dns:true,auto:false)', 'promo(3)']);
    });

    test('a promo closed early pays nothing and returns to the screen',
        () async {
      final (out, log) = await run(
          route: AdFailureRoute.blockedScreen,
          creative: promo,
          screens: [BlockedChoice.promo, BlockedChoice.retry],
          promos: [false]);
      expect(out, UnlockChoice.retry);
      expect(log, [
        'screen(dns:true,auto:false)',
        'promo(3)',
        'screen(dns:true,auto:false)'
      ]);
    });

    test('no fill: no DNS advice, and the promo opens by itself once',
        () async {
      final (out, log) = await run(
          route: AdFailureRoute.houseFirst,
          creative: promo,
          screens: [BlockedChoice.promo, BlockedChoice.vip],
          promos: [false]);
      expect(out, UnlockChoice.goVip);
      expect(log, [
        'screen(dns:false,auto:true)',
        'promo(3)',
        'screen(dns:false,auto:false)',
      ]);
    });

    test('no creative: a promo tap is ignored, Retry / VIP remain', () async {
      final (out, log) = await run(
          route: AdFailureRoute.houseFirst,
          screens: [BlockedChoice.promo, BlockedChoice.dismissed]);
      expect(out, UnlockChoice.dismissed);
      expect(log.where((l) => l.startsWith('promo')), isEmpty);
    });

    test('retry and VIP pass straight through', () async {
      expect((await run(
              route: AdFailureRoute.blockedScreen,
              screens: [BlockedChoice.retry]))
          .$1,
          UnlockChoice.retry);
      expect((await run(
              route: AdFailureRoute.blockedScreen,
              screens: [BlockedChoice.vip]))
          .$1,
          UnlockChoice.goVip);
    });
  });
}
