import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// What Home's designed sections need of a title beyond its listing card:
/// the synopsis (Featured premiere), the genres (Trending now's genre line)
/// and the newest episode ("TV · Ep 14"). The listing endpoints carry none of
/// these, so they come from the title's detail page.
class TitleFacts {
  const TitleFacts({
    required this.synopsis,
    required this.genres,
    required this.type,
    required this.latestEpisode,
    required this.fetchedAt,
    this.poster = '',
  });

  final String synopsis;
  final List<String> genres;
  final String type;

  /// The newest episode out (subbed or dubbed), 0 when unknown.
  final int latestEpisode;
  final DateTime fetchedAt;

  /// The portrait poster. A spotlight listing carries a wide banner, which a
  /// 3:4 box crops to a sliver; the detail page has the poster.
  final String poster;

  factory TitleFacts.fromAnime(Anime a, {DateTime? now}) => TitleFacts(
        synopsis: a.synopsis.trim(),
        genres: [
          for (final g in a.genres)
            if (g.trim().isNotEmpty) g.trim()
        ],
        type: a.type.trim(),
        latestEpisode: math.max(a.subbedEpisodes, a.dubbedEpisodes) > 0
            ? math.max(a.subbedEpisodes, a.dubbedEpisodes)
            : a.totalEpisodes,
        fetchedAt: now ?? DateTime.now(),
        poster: a.imageUrl.trim(),
      );

  factory TitleFacts.fromJson(Map<String, dynamic> j) => TitleFacts(
        synopsis: j['synopsis'] as String? ?? '',
        genres: [for (final g in (j['genres'] as List? ?? const [])) '$g'],
        type: j['type'] as String? ?? '',
        latestEpisode: j['latestEpisode'] as int? ?? 0,
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
            j['fetchedAt'] as int? ?? 0),
        poster: j['poster'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'synopsis': synopsis,
        'genres': genres,
        'type': type,
        'latestEpisode': latestEpisode,
        'fetchedAt': fetchedAt.millisecondsSinceEpoch,
        'poster': poster,
      };

  String? get firstGenre => genres.isEmpty ? null : genres.first;
}

/// Facts by detail URL: kept in memory, saved to the box (the newest
/// [maxEntries]), fetched at most [maxInFlight] at a time and once per
/// session per title. A cached fact is shown at once; one older than
/// [staleAfter] is fetched again behind it (the newest episode moves weekly).
class TitleFactsCache {
  TitleFactsCache({
    GetStorage? box,
    Future<TitleFacts> Function(SmallAnimeDetail item)? fetcher,
    this.maxInFlight = 2,
    this.maxEntries = 80,
    this.staleAfter = const Duration(hours: 24),
  })  : _box = box,
        _fetcher = fetcher {
    _load();
  }

  static const storageKey = 'homeTitleFacts';

  final GetStorage? _box;
  final Future<TitleFacts> Function(SmallAnimeDetail item)? _fetcher;
  final int maxInFlight;
  final int maxEntries;
  final Duration staleAfter;

  /// Read inside Obx: a fact landing repaints what shows it.
  final RxMap<String, TitleFacts> facts = <String, TitleFacts>{}.obs;

  /// Titles asked for this session (fetched, queued or failed).
  final Set<String> _asked = {};
  final Queue<SmallAnimeDetail> _queue = Queue();
  int _inFlight = 0;

  /// Titles whose fetch failed this session: the view stops waiting.
  final RxSet<String> failed = <String>{}.obs;

  TitleFacts? operator [](String detailUrl) => facts[detailUrl];

  /// Whether [detailUrl]'s facts may still arrive: none yet and no failure.
  /// Read inside Obx.
  bool pending(String detailUrl) =>
      detailUrl.isNotEmpty &&
      !facts.containsKey(detailUrl) &&
      !failed.contains(detailUrl);

  void _load() {
    final raw = _box?.read<Map<String, dynamic>>(storageKey);
    if (raw == null) return;
    final loaded = <String, TitleFacts>{};
    raw.forEach((k, v) {
      try {
        loaded[k] = TitleFacts.fromJson(Map<String, dynamic>.from(v as Map));
      } catch (_) {}
    });
    facts.addAll(loaded);
  }

  /// Asks for [item]'s facts unless they are fresh or already asked for.
  void want(SmallAnimeDetail item) {
    final key = item.detailUrl;
    if (key.isEmpty || _asked.contains(key)) return;
    final have = facts[key];
    if (have != null && DateTime.now().difference(have.fetchedAt) < staleAfter) {
      return;
    }
    _asked.add(key);
    _queue.add(item);
    _pump();
  }

  void _pump() {
    while (_inFlight < maxInFlight && _queue.isNotEmpty) {
      final item = _queue.removeFirst();
      _inFlight++;
      unawaited(_fetch(item).whenComplete(() {
        _inFlight--;
        _pump();
      }));
    }
  }

  Future<TitleFacts> _defaultFetch(SmallAnimeDetail item) async {
    final bundle =
        await Get.find<Catalogue>().sourceFor(item).details(item.detailUrl);
    return TitleFacts.fromAnime(bundle.anime);
  }

  Future<void> _fetch(SmallAnimeDetail item) async {
    try {
      final f = await (_fetcher ?? _defaultFetch)(item);
      facts[item.detailUrl] = f;
      _save();
    } catch (e) {
      // A stale fact keeps showing; a title with none shows without them.
      if (!facts.containsKey(item.detailUrl)) failed.add(item.detailUrl);
      Get.log('Home facts failed (${item.detailUrl}): $e');
    }
  }

  void _save() {
    final box = _box;
    if (box == null) return;
    final newest = facts.entries.toList()
      ..sort((a, b) => b.value.fetchedAt.compareTo(a.value.fetchedAt));
    WriteBehind.instance.put(box, storageKey, {
      for (final e in newest.take(maxEntries)) e.key: e.value.toJson(),
    });
  }
}
