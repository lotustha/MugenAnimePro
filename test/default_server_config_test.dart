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

  test('ads in the seed are Google test units, never a real account', () {
    for (final key in [
      'noonMLAdmobID',
      'noonMLAdmobInterstitialID',
      'noonMLAdmobRewardID',
    ]) {
      expect(kDefaultServerConfig[key], startsWith('ca-app-pub-3940256099942544'),
          reason: key);
    }
  });

  test('the Firestore document is Mugen Pro\'s own', () {
    expect(kServerConfigCollection, 'mugenPro');
    expect(kServerConfigDocument, 'appConfig');
  });
}
