/// `GET /unlock/config`: the "Ads are blocked" screen's words, whether the
/// promo fallback is on for this app, and the Home banner's rules. The
/// built-in values below are what the server sends by default, so the screen
/// reads right before the first fetch and when the server cannot be reached.
library;

class BlockedScreenTexts {
  const BlockedScreenTexts({
    required this.title,
    required this.body,
    required this.steps,
    required this.retry,
    required this.vip,
    required this.openSettings,
    required this.house,
  });

  final String title;
  final String body;
  final String steps;
  final String retry;
  final String vip;
  final String openSettings;
  final String house;

  static const en = BlockedScreenTexts(
    title: 'Ads are blocked on your phone',
    body: 'Your Private DNS or ad blocker is stopping the short video that '
        'unlocks this episode. Turn it off for free episodes, or go VIP for '
        'no ads at all.',
    steps: 'Settings → Connections/Network → Private DNS → Off/Automatic',
    retry: 'Try again',
    vip: 'Go VIP',
    openSettings: 'Open settings',
    house: 'Watch a short promo instead',
  );

  static const hi = BlockedScreenTexts(
    title: 'आपके फ़ोन पर ads ब्लॉक हैं',
    body: 'आपका Private DNS या ad blocker वीडियो को रोक रहा है। फ्री एपिसोड के '
        'लिए इसे बंद करें, या बिना ads के लिए VIP लें।',
    steps: 'Settings → Connections/Network → Private DNS → Off/Automatic',
    retry: 'फिर से कोशिश करें',
    vip: 'VIP लें',
    openSettings: 'Settings खोलें',
    house: 'इसके बजाय एक छोटा प्रोमो देखें',
  );

  /// Server values over [base]; a missing or blank key keeps the base text.
  factory BlockedScreenTexts.fromJson(Object? raw, BlockedScreenTexts base) {
    if (raw is! Map) return base;
    String pick(String key, String fallback) {
      final v = raw[key];
      return v is String && v.trim().isNotEmpty ? v : fallback;
    }

    return BlockedScreenTexts(
      title: pick('title', base.title),
      body: pick('body', base.body),
      steps: pick('steps', base.steps),
      retry: pick('retry', base.retry),
      vip: pick('vip', base.vip),
      openSettings: pick('openSettings', base.openSettings),
      house: pick('house', base.house),
    );
  }

  Map<String, String> toJson() => {
        'title': title,
        'body': body,
        'steps': steps,
        'retry': retry,
        'vip': vip,
        'openSettings': openSettings,
        'house': house,
      };
}

class HomeTopRules {
  const HomeTopRules({
    this.cacheMinutes = 30,
    this.rotateSeconds = 6,
    this.dismissDays = 7,
    this.max = 5,
  });

  final int cacheMinutes;
  final int rotateSeconds;
  final int dismissDays;
  final int max;

  factory HomeTopRules.fromJson(Object? raw) {
    if (raw is! Map) return const HomeTopRules();
    return HomeTopRules(
      cacheMinutes: _int(raw['cacheMinutes'], 30).clamp(1, 24 * 60),
      rotateSeconds: _int(raw['rotateSeconds'], 6).clamp(2, 60),
      dismissDays: _int(raw['dismissDays'], 7).clamp(0, 365),
      max: _int(raw['max'], 5).clamp(1, 5),
    );
  }

  Map<String, int> toJson() => {
        'cacheMinutes': cacheMinutes,
        'rotateSeconds': rotateSeconds,
        'dismissDays': dismissDays,
        'max': max,
      };
}

int _int(Object? v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

class UnlockConfig {
  const UnlockConfig({
    required this.en,
    required this.hi,
    required this.fallbackEnabled,
    required this.minSeconds,
    required this.homeTop,
    required this.ttl,
  });

  final BlockedScreenTexts en;
  final BlockedScreenTexts hi;

  /// Whether a promo may stand in for a blocked or unfilled rewarded ad.
  final bool fallbackEnabled;

  /// How long the promo must stay on screen before it pays.
  final int minSeconds;
  final HomeTopRules homeTop;
  final Duration ttl;

  factory UnlockConfig.defaults() => const UnlockConfig(
        en: BlockedScreenTexts.en,
        hi: BlockedScreenTexts.hi,
        fallbackEnabled: true,
        minSeconds: 5,
        homeTop: HomeTopRules(),
        ttl: Duration(hours: 6),
      );

  factory UnlockConfig.fromJson(Map<dynamic, dynamic> json) {
    final screen = json['screen'];
    final fallback = json['fallback'];
    final fb = fallback is Map ? fallback : const {};
    return UnlockConfig(
      en: BlockedScreenTexts.fromJson(
          screen is Map ? screen['en'] : null, BlockedScreenTexts.en),
      hi: BlockedScreenTexts.fromJson(
          screen is Map ? screen['hi'] : null, BlockedScreenTexts.hi),
      fallbackEnabled: fb['enabled'] is bool ? fb['enabled'] as bool : true,
      minSeconds: _int(fb['minSeconds'], 5).clamp(1, 60),
      homeTop: HomeTopRules.fromJson(json['homeTop']),
      ttl: Duration(
          seconds: _int(json['ttlSeconds'], 21600).clamp(60, 7 * 86400)),
    );
  }

  Map<String, dynamic> toJson() => {
        'screen': {'en': en.toJson(), 'hi': hi.toJson()},
        'fallback': {'enabled': fallbackEnabled, 'minSeconds': minSeconds},
        'homeTop': homeTop.toJson(),
        'ttlSeconds': ttl.inSeconds,
      };

  /// Hindi when the app or the device speaks it, otherwise English.
  BlockedScreenTexts textsFor(String? languageCode) =>
      languageCode == 'hi' ? hi : en;
}

/// Whether a cached config should be fetched again. A fetch time in the
/// future (the clock moved) counts as stale.
bool unlockConfigStale({
  required DateTime? fetchedAt,
  required Duration ttl,
  required DateTime now,
}) {
  if (fetchedAt == null) return true;
  if (fetchedAt.isAfter(now)) return true;
  return now.difference(fetchedAt) >= ttl;
}
