import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/download_gate.dart';
import 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart';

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

void main() {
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
