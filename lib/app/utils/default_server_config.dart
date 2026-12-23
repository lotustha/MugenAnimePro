/// Where Mugen Pro's server config lives in Firestore (project
/// `mugenanime-7482f`): collection, then document.
const String kServerConfigCollection = 'mugenPro';
const String kServerConfigDocument = 'appConfig';

/// Google's published AdMob *test* units. Mugen Pro has no AdMob app of its
/// own yet; these fill with sample ads and earn nothing. Real units go in the
/// Firestore document, which replaces this seed from the next launch.
const String kTestAdmobAppId = 'ca-app-pub-3940256099942544~3347511713';
const String kTestAdmobInterstitialId = 'ca-app-pub-3940256099942544/1033173712';
const String kTestAdmobRewardedId = 'ca-app-pub-3940256099942544/5224354917';

/// Mugen Pro's own AdMob app and units (owner, 2026-12-15).
const String kMugenAdmobAppId = 'ca-app-pub-1368455939381864~6115946233';
const String kMugenAdmobInterstitialId = 'ca-app-pub-1368455939381864/1285079930';
const String kMugenAdmobRewardedId = 'ca-app-pub-1368455939381864/2798683603';

/// The config a first launch starts from before Firestore has answered.
///
/// Kiro waits for its `appConfig` document on a first launch. Mugen Pro's
/// Firebase project has no Firestore database yet, so a first launch would
/// open with no API base URLs at all and show nothing. This seed is written
/// to the `serverConfig` cache when nothing is cached, and the Firestore
/// document, once it exists, overwrites it on the next successful read
/// (cache-first, as in Kiro: a change lands on the launch after the read).
///
/// The values are Kiro's `surajAnime/appConfig` of 2026-12-15, with the Hindi
/// API on its own host name and Google's AdMob test units.
const Map<String, dynamic> kDefaultServerConfig = {
  'anikotoApi': 'https://api.mugenstream.fun/anime/anikoto',
  'animeServer': 'https://api.mugenstream.fun',
  'externalAnimeServer': 'https://anime.mugenstream.fun',
  'externalMangaServer': 'https://mangakakalot.info',
  'externalServer': true,
  'hindiAnimeApi': 'https://hindianime.mugenstream.fun',
  'mangaServer': 'https://www.mangakakalot.gg',
  'userDataServer': 'https://anime.mugenstream.fun',
  'refererHindiAnime': 'https://animesky.top',
  'showAds': true,
  'isAdmob': true,
  'noonMLAdmobID': kMugenAdmobAppId,
  'noonMLAdmobInterstitialID': kMugenAdmobInterstitialId,
  'noonMLAdmobRewardID': kMugenAdmobRewardedId,
  'noonAdmobAppID': kMugenAdmobAppId,
  'noonAdmobInterstitialID': kMugenAdmobInterstitialId,
  'noonAdmobRewardID': kMugenAdmobRewardedId,
  'minSupportedVersionCode': 0,
  'secureScreen': false,
  'watchPartyEnabled': true,
};

/// Google's AdMob publisher id for its sample units.
const String _kTestAdmobPublisher = 'ca-app-pub-3940256099942544';

/// The cached [kDefaultServerConfig] ad keys.
const List<String> _kAdmobKeys = [
  'noonMLAdmobID',
  'noonMLAdmobInterstitialID',
  'noonMLAdmobRewardID',
  'noonAdmobAppID',
  'noonAdmobInterstitialID',
  'noonAdmobRewardID',
];

/// The cached `serverConfig` with Mugen Pro's own AdMob units in place of
/// Google's test ones, or null when there is nothing to change.
///
/// The seed is only written when nothing is cached, so an install that ran
/// the test-ad build kept the test units after updating: it showed "Test Ad"
/// and earned nothing until a Firestore document replaced the cache. Only
/// the ad keys holding a test unit change; every other value stays as cached.
Map<String, dynamic>? upgradeCachedAdUnits(Object? cached) {
  if (cached is! Map) return null;
  final stale = _kAdmobKeys.where((k) {
    final v = cached[k];
    return v is String && v.startsWith(_kTestAdmobPublisher);
  }).toList();
  if (stale.isEmpty) return null;
  final up = Map<String, dynamic>.from(cached);
  for (final k in stale) {
    up[k] = kDefaultServerConfig[k];
  }
  return up;
}
