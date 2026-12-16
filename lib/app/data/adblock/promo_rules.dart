/// Our own creatives ("house ads", `GET /house/next`), and the Home promo
/// banner's rules. These are never Google ads and are never drawn inside an
/// AdMob view.
library;

enum PromoCta { vip, url, play, anime, none }

PromoCta _ctaOf(Object? v) => switch (v) {
      'vip' => PromoCta.vip,
      'url' => PromoCta.url,
      'play' => PromoCta.play,
      'anime' => PromoCta.anime,
      _ => PromoCta.none,
    };

bool _bool(Object? v, bool fallback) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == '1' || v.toLowerCase() == 'true';
  return fallback;
}

int? _intOrNull(Object? v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v);
  return null;
}

class HouseCreative {
  const HouseCreative({
    required this.id,
    required this.slot,
    required this.type,
    required this.title,
    required this.body,
    required this.ctaLabel,
    required this.cta,
    required this.ctaTarget,
    required this.imageUrl,
    required this.imageWidth,
    required this.imageHeight,
    required this.videoUrl,
    required this.dismissible,
    required this.hideForVip,
  });

  final int id;
  final String slot;

  /// `image` or `video`.
  final String type;
  final String title;
  final String body;
  final String ctaLabel;
  final PromoCta cta;
  final String ctaTarget;
  final String imageUrl;
  final int? imageWidth;
  final int? imageHeight;
  final String? videoUrl;
  final bool dismissible;
  final bool hideForVip;

  bool get isVideo => type == 'video' && (videoUrl ?? '').isNotEmpty;

  /// Width over height; the recommended 16:5 when the size is unknown.
  double get aspectRatio {
    final w = imageWidth, h = imageHeight;
    if (w == null || h == null || w <= 0 || h <= 0) return 16 / 5;
    return w / h;
  }

  factory HouseCreative.fromJson(Map<dynamic, dynamic> j) {
    String s(String k) => j[k] is String ? (j[k] as String).trim() : '';
    final video = s('videoUrl');
    return HouseCreative(
      id: _intOrNull(j['id']) ?? 0,
      slot: s('slot'),
      type: s('type').isEmpty ? 'image' : s('type'),
      title: s('title'),
      body: s('body'),
      ctaLabel: s('ctaLabel'),
      cta: _ctaOf(j['ctaAction']),
      ctaTarget: s('ctaTarget'),
      imageUrl: s('imageUrl'),
      imageWidth: _intOrNull(j['imageWidth']),
      imageHeight: _intOrNull(j['imageHeight']),
      videoUrl: video.isEmpty ? null : video,
      dismissible: _bool(j['dismissible'], true),
      hideForVip: _bool(j['hideForVip'], false),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'slot': slot,
        'type': type,
        'title': title,
        'body': body,
        'ctaLabel': ctaLabel,
        'ctaAction': cta == PromoCta.none ? '' : cta.name,
        'ctaTarget': ctaTarget,
        'imageUrl': imageUrl,
        'imageWidth': imageWidth,
        'imageHeight': imageHeight,
        'videoUrl': videoUrl,
        'dismissible': dismissible,
        'hideForVip': hideForVip,
      };
}

/// The creatives Home may show, in the server's order: not dismissed within
/// [dismissDays], not hidden from a VIP, with an image, at most [max].
List<HouseCreative> visiblePromos(
  List<HouseCreative> all, {
  required bool vip,
  required Map<int, DateTime> dismissed,
  required DateTime now,
  int dismissDays = 7,
  int max = 5,
}) {
  final out = <HouseCreative>[];
  for (final c in all) {
    if (c.id <= 0 || c.imageUrl.isEmpty) continue;
    if (vip && c.hideForVip) continue;
    final at = dismissed[c.id];
    if (at != null && now.difference(at) < Duration(days: dismissDays)) {
      continue;
    }
    out.add(c);
    if (out.length >= max) break;
  }
  return out;
}

/// Drops dismissals that no longer hide anything.
Map<int, DateTime> pruneDismissals(
  Map<int, DateTime> d, {
  required DateTime now,
  int dismissDays = 7,
}) =>
    {
      for (final e in d.entries)
        if (now.difference(e.value) < Duration(days: dismissDays))
          e.key: e.value,
    };

Map<String, String> encodeDismissals(Map<int, DateTime> d) =>
    {for (final e in d.entries) '${e.key}': e.value.toIso8601String()};

Map<int, DateTime> decodeDismissals(Object? raw) {
  if (raw is! Map) return {};
  final out = <int, DateTime>{};
  for (final e in raw.entries) {
    final id = int.tryParse('${e.key}');
    final at = e.value is String ? DateTime.tryParse(e.value as String) : null;
    if (id != null && at != null) out[id] = at;
  }
  return out;
}

/// The banner shown after [current], wrapping, for a list of [count].
int nextPromoIndex(int current, int count) {
  // A list that shrank under the index (a dismissal) starts over.
  if (count <= 1 || current >= count - 1) return 0;
  return current + 1;
}

bool promoCacheFresh({
  required DateTime? fetchedAt,
  required int cacheMinutes,
  required DateTime now,
}) {
  if (fetchedAt == null || fetchedAt.isAfter(now)) return false;
  return now.difference(fetchedAt) < Duration(minutes: cacheMinutes);
}

/// The Play listing: the store app first, the website if it is missing.
List<Uri> playStoreUris(String package) => [
      Uri.parse('market://details?id=$package'),
      Uri.parse('https://play.google.com/store/apps/details?id=$package'),
    ];

/// An `anime` target as a detail path this app's API can serve. An absolute
/// url is cut to its path (Dio skips its baseUrl for one, and the detail page
/// then fetches the source site's HTML); a bare slug is a series.
String? animeDetailPathOf(String target) {
  final t = target.trim();
  if (t.isEmpty) return null;
  final path = t.replaceFirst(RegExp(r'^https?://[^/]+'), '');
  if (path.startsWith('/')) return path;
  return '/series/$path/';
}
