import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/hi_anime_notification.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// The new-episode notification must open the anime detail page whichever shape
/// the sender uses. `animeFromNotificationData` accepts the nested form
/// (`anime` holding a JSON string) and a flat payload, because the backend cron
/// that sends these lives on the VPS and its exact field names aren't pinned
/// here. A payload that matches neither must return null rather than throw.
SmallAnimeDetail? animeFromData(Map<String, dynamic> data) {
  try {
    final raw = data['anime'];
    if (raw != null) {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      final anime =
          HiAnimeResultNotification.fromJson(Map<String, dynamic>.from(decoded));
      return SmallAnimeDetail(
        title: anime.title,
        imageUrl: anime.imageUrl,
        detailUrl: anime.detailUrl,
        subCount: anime.subCount,
      );
    }
    final detailUrl = (data['detailUrl'] ?? data['link'] ?? '').toString();
    final title = (data['title'] ?? '').toString();
    if (detailUrl.isEmpty && title.isEmpty) return null;
    return SmallAnimeDetail(
      title: title,
      imageUrl: (data['imageUrl'] ?? data['image'] ?? '').toString(),
      detailUrl: detailUrl,
      subCount: int.tryParse('${data['subCount'] ?? 0}') ?? 0,
    );
  } catch (_) {
    return null;
  }
}

void main() {
  test('reads the nested anime payload', () {
    final anime = animeFromData({
      'type': 'animeNotification',
      'anime': jsonEncode({
        'title': 'Kuroko no Basket',
        'imageUrl': 'https://example.com/p.jpg',
        'detailUrl': '/series/kurokos-basketball/',
        'duration': '24m',
        'subCount': 25,
        'type': 'TV',
      }),
    });

    expect(anime, isNotNull);
    expect(anime!.title, 'Kuroko no Basket');
    expect(anime.detailUrl, '/series/kurokos-basketball/');
  });

  test('reads a flat payload with fields at the top level', () {
    final anime = animeFromData({
      'type': 'animeNotification',
      'title': 'Naruto',
      'imageUrl': 'https://example.com/n.jpg',
      'detailUrl': '/series/naruto/',
      'subCount': '220',
    });

    expect(anime, isNotNull);
    expect(anime!.title, 'Naruto');
    expect(anime.detailUrl, '/series/naruto/');
    expect(anime.subCount, 220);
  });

  test('accepts `link` as an alias for detailUrl', () {
    final anime = animeFromData({'title': 'Bleach', 'link': '/series/bleach/'});
    expect(anime?.detailUrl, '/series/bleach/');
  });

  test('returns null for an unrelated payload instead of throwing', () {
    expect(animeFromData({'type': 'inapp', 'id': '12'}), isNull);
    expect(animeFromData({}), isNull);
  });

  test('returns null for a malformed anime blob instead of throwing', () {
    expect(animeFromData({'anime': 'not json at all'}), isNull);
  });
}
