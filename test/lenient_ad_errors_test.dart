import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:suraj_anime/app/utils/lenient_ad_errors.dart';

// Some Huawei devices report a failed ad with no domain. The plugin threw on
// it and the app never heard that the ad had failed.

const _channel = 'plugins.flutter.io/google_mobile_ads';

/// `onAdFailedToLoad` for ad [id], byte for byte as Android writes it.
ByteData _failed(int id, {String? domain, String? message}) {
  const codec = StandardMessageCodec();
  final b = WriteBuffer();
  codec.writeValue(b, 'onAdEvent');
  b.putUint8(13); // a map of three
  b.putUint8(3);
  codec.writeValue(b, 'adId');
  codec.writeValue(b, id);
  codec.writeValue(b, 'eventName');
  codec.writeValue(b, 'onAdFailedToLoad');
  codec.writeValue(b, 'loadAdError');
  b.putUint8(133);
  codec.writeValue(b, 3);
  codec.writeValue(b, domain);
  codec.writeValue(b, message);
  codec.writeValue(b, null);
  return b.done();
}

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized()
      .defaultBinaryMessenger;

  /// Loads a rewarded ad, has Android fail it, and gives what the app heard.
  Future<LoadAdError?> load({String? domain, String? message}) async {
    int? id;
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'loadRewardedAd') id = call.arguments['adId'] as int;
      return null;
    });
    LoadAdError? heard;
    await RewardedAd.load(
      adUnitId: 'unit',
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (_) {},
        onAdFailedToLoad: (e) => heard = e,
      ),
    );
    await messenger.handlePlatformMessage(
        _channel, _failed(id!, domain: domain, message: message), (_) {});
    return heard;
  }

  setUp(useLenientAdErrors);

  test('a failure with no domain or message is still heard', () async {
    final e = await load();
    expect(e, isNotNull);
    expect((e!.code, e.domain, e.message), (3, '', ''));
  });

  test('an ordinary failure reads as before', () async {
    final e = await load(domain: 'com.google.android.gms.ads', message: 'No fill');
    expect((e!.code, e.domain, e.message),
        (3, 'com.google.android.gms.ads', 'No fill'));
  });

  test('an ad error with no text, and one inside other values', () {
    final codec = LenientAdMessageCodec();
    final b = WriteBuffer();
    b.putUint8(12); // a list of two
    b.putUint8(2);
    b.putUint8(139);
    codec.writeValue(b, 1);
    codec.writeValue(b, null);
    codec.writeValue(b, null);
    codec.writeValue(b, 'after');
    final list = codec.decodeMessage(b.done()) as List;
    final e = list.first as AdError;
    expect((e.code, e.domain, e.message), (1, '', ''));
    expect(list.last, 'after');
  });

  test('installing it twice keeps the ads already loading', () {
    final first = instanceManager;
    useLenientAdErrors();
    expect(identical(instanceManager, first), isTrue);
  });
}
