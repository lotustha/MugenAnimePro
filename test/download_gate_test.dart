import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/offline/download_gate.dart';

/// Scripted stand-ins for the dialogs and the ad, recording what was shown.
class _Gate {
  _Gate({
    this.vip = false,
    List<UnlockChoice>? confirms,
    List<bool?>? ads,
    List<UnlockChoice>? unavailable,
    this.buysVip = false,
  })  : _confirms = confirms ?? [],
        _ads = ads ?? [],
        _unavailable = unavailable ?? [];

  bool vip;
  final bool buysVip;
  final List<UnlockChoice> _confirms;
  final List<bool?> _ads;
  final List<UnlockChoice> _unavailable;

  int confirmsShown = 0;
  int adsShown = 0;
  int unavailableShown = 0;
  int vipPageOpened = 0;
  int earned = 0;
  int skipped = 0;

  Future<bool> run() => runDownloadGate(
        adsEnabled: () => !vip,
        confirm: () async => _confirms[confirmsShown++],
        showAd: () async => _ads[adsShown++],
        adUnavailable: () async => _unavailable[unavailableShown++],
        openVip: () async {
          vipPageOpened++;
          if (buysVip) vip = true;
        },
        onEarned: () => earned++,
        onSkipped: () => skipped++,
      );
}

/// The live gate's AdsService with its flags and dialogs scripted: no AdMob,
/// no GetStorage, no dialogs.
class _ScriptedAds extends AdsService {
  _ScriptedAds({required this.vip, required this.inWindow, this.ad});
  final bool vip;
  final bool inWindow;
  final bool? ad;
  int asked = 0;
  int adsShown = 0;

  @override
  // ignore: must_call_super
  void onInit() {}
  @override
  bool get adsEnabled => !vip;
  @override
  bool get adFreeNow => inWindow;
  @override
  bool get vipPurchasable => false;
  @override
  Future<UnlockChoice> showUnlockChoice({
    String title = '',
    String? message,
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
    bool? vipAvailable,
  }) async {
    asked++;
    return UnlockChoice.watchAd;
  }

  @override
  Future<UnlockChoice> showAdUnavailable({
    String title = '',
    String? message,
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
    bool? vipAvailable,
  }) async =>
      UnlockChoice.dismissed;

  @override
  Future<bool?> showRewardedAd({
    bool optIn = true,
    String title = '',
    String message = '',
    String? posterUrl,
    String? animeTitle,
    String? episodeLabel,
  }) async {
    adsShown++;
    return ad;
  }

  @override
  void grantAdFreeWindow() {}
}

void main() {
  group('the live anime gate and the 45-minute window (owner, 2026-12-16)',
      () {
    tearDown(Get.reset);

    test('inside the window a free viewer is still asked for the download',
        () async {
      final ads = _ScriptedAds(vip: false, inWindow: true, ad: true);
      expect(await gateDownloadWithAdOrVip(ads: ads), isTrue);
      expect(ads.asked, 1);
      expect(ads.adsShown, 1);
    });

    test('outside the window a free viewer is asked', () async {
      final ads = _ScriptedAds(vip: false, inWindow: false, ad: true);
      expect(await gateDownloadWithAdOrVip(ads: ads), isTrue);
      expect(ads.asked, 1);
    });

    test('inside the window, an ad that fails is no free download', () async {
      final ads = _ScriptedAds(vip: false, inWindow: true, ad: null);
      expect(await gateDownloadWithAdOrVip(ads: ads), isFalse);
      expect(ads.asked, 1);
      expect(ads.adsShown, 1);
    });

    test('VIP (adsEnabled false) is never asked', () async {
      final ads = _ScriptedAds(vip: true, inWindow: false);
      expect(await gateDownloadWithAdOrVip(ads: ads), isTrue);
      expect(ads.asked, 0);
      expect(ads.adsShown, 0);
    });
  });

  test('a VIP downloads with no confirmation and no video', () async {
    final g = _Gate(vip: true);
    expect(await g.run(), isTrue);
    expect(g.confirmsShown, 0);
    expect(g.adsShown, 0);
  });

  test('a free download is confirmed, then paid for with one video', () async {
    final g = _Gate(confirms: [UnlockChoice.watchAd], ads: [true]);
    expect(await g.run(), isTrue);
    expect(g.confirmsShown, 1);
    expect(g.adsShown, 1);
    expect(g.earned, 1);
  });

  test('every free download asks again: no daily limit, no free ones',
      () async {
    final g = _Gate(
      confirms: List.filled(5, UnlockChoice.watchAd),
      ads: List.filled(5, true),
    );
    for (var i = 0; i < 5; i++) {
      expect(await g.run(), isTrue, reason: 'download ${i + 1}');
    }
    expect(g.confirmsShown, 5);
    expect(g.adsShown, 5);
  });

  test('backing out of the confirmation starts nothing and shows no video',
      () async {
    final g = _Gate(confirms: [UnlockChoice.dismissed]);
    expect(await g.run(), isFalse);
    expect(g.adsShown, 0);
    expect(g.earned, 0);
  });

  test('closing the video early does not start the download', () async {
    final g = _Gate(confirms: [UnlockChoice.watchAd], ads: [false]);
    expect(await g.run(), isFalse);
    expect(g.skipped, 1);
    expect(g.earned, 0);
  });

  test('no ad to show offers a retry, and the retry can earn it', () async {
    final g = _Gate(
      confirms: [UnlockChoice.watchAd],
      ads: [null, true],
      unavailable: [UnlockChoice.retry],
    );
    expect(await g.run(), isTrue);
    expect(g.unavailableShown, 1);
    expect(g.adsShown, 2);
    expect(g.earned, 1);
  });

  test('no ad to show is never a free download', () async {
    final g = _Gate(
      confirms: [UnlockChoice.watchAd],
      ads: [null],
      unavailable: [UnlockChoice.dismissed],
    );
    expect(await g.run(), isFalse);
    expect(g.earned, 0);
  });

  test('choosing VIP downloads only if they actually bought it', () async {
    final looked = _Gate(confirms: [UnlockChoice.goVip]);
    expect(await looked.run(), isFalse);
    expect(looked.vipPageOpened, 1);

    final bought = _Gate(confirms: [UnlockChoice.goVip], buysVip: true);
    expect(await bought.run(), isTrue);
    expect(bought.adsShown, 0);
  });
}
