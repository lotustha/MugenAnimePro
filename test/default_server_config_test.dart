import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/utils/default_server_config.dart';

// Mugen Pro's first launch starts from a bundled config, because its
// Firebase project had no Firestore document to read (see
// default_server_config.dart). These pin what that seed must hold.

void main() {
  test('the seed parses into a usable ServerConfig', () {
    final config = ServerConfig.fromJson(
        Map<String, dynamic>.of(kDefaultServerConfig));
    expect(config.hindiAnimeApi, 'https://hindianime.mugenstream.fun');
    expect(config.anikotoApi, 'https://api.mugenstream.fun/anime/anikoto');
    expect(config.isAdmob, isTrue);
    expect(config.minSupportedVersionCode, 0,
        reason: 'no forced updates in Mugen Pro');
  });

  test('ads in the seed are Mugen Pro\'s own AdMob account', () {
    for (final key in [
      'noonMLAdmobID',
      'noonMLAdmobInterstitialID',
      'noonMLAdmobRewardID',
    ]) {
      expect(kDefaultServerConfig[key], startsWith('ca-app-pub-1368455939381864'),
          reason: key);
    }
  });

  test('the Firestore document is Mugen Pro\'s own', () {
    expect(kServerConfigCollection, 'mugenPro');
    expect(kServerConfigDocument, 'appConfig');
  });

  group('upgradeCachedAdUnits', () {
    const adKeys = [
      'noonMLAdmobID',
      'noonMLAdmobInterstitialID',
      'noonMLAdmobRewardID',
      'noonAdmobAppID',
      'noonAdmobInterstitialID',
      'noonAdmobRewardID',
    ];

    test('a cache from the test-ad build gets the real units, nothing else',
        () {
      final cached = <String, dynamic>{
        'hindiAnimeApi': 'https://cached.example',
        'showAds': false,
        'noonMLAdmobID': kTestAdmobAppId,
        'noonMLAdmobInterstitialID': kTestAdmobInterstitialId,
        'noonMLAdmobRewardID': kTestAdmobRewardedId,
        'noonAdmobAppID': kTestAdmobAppId,
        'noonAdmobInterstitialID': kTestAdmobInterstitialId,
        'noonAdmobRewardID': kTestAdmobRewardedId,
      };
      final up = upgradeCachedAdUnits(cached)!;
      for (final k in adKeys) {
        expect(up[k], kDefaultServerConfig[k], reason: k);
      }
      expect(up['hindiAnimeApi'], 'https://cached.example');
      expect(up['showAds'], isFalse);
      expect(cached['noonMLAdmobID'], kTestAdmobAppId,
          reason: 'the cached map is not changed in place');
    });

    test('a cache with real units, or none at all, is left alone', () {
      expect(upgradeCachedAdUnits(Map<String, dynamic>.of(kDefaultServerConfig)),
          isNull);
      expect(upgradeCachedAdUnits({'noonMLAdmobID': 'ca-app-pub-1/2'}), isNull);
      expect(upgradeCachedAdUnits(null), isNull);
      expect(upgradeCachedAdUnits('not a map'), isNull);
    });
  });
}
