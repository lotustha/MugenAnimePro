import 'package:dio/dio.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/episode_answer.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

/// The Sub/Dub catalogue: the anikoto provider of the Cooren/Mugen API.
///
/// JSON throughout, so this is a mapping onto the app's models rather than a
/// scraper. Identifiers, so the models keep their shape:
///
///  * `SmallAnimeDetail.detailUrl` and `Anime.watchUrl` hold the series id
///    (`grand-blue-season-3`). No leading slash -- that is also how
///    [Catalogue] tells an anikoto id from a Hindi path when a tag is missing.
///  * `Episode.episodeLink` holds the episode id
///    (`grand-blue-season-3$ep=1$id=8862`); `id` and `order` are the number.
///  * `Server.serverId` is the embed URL and `Server.id` its label -- the same
///    way round as the Hindi API, so `getEpisodeLink` needs no branch.
///
/// Endpoints: `/spotlight`, `/recent-episodes`, `/recent-added`,
/// `/search/{kw}`, `/genre/{g}`, `/info/{id}`, `/watch/{ep}?type=softsub|dub`.
/// The mapping was carried over from the previous Suraj codebase
/// (`legacy/v4`) and is exposed as pure functions so the fixtures can be
/// tested without a network.
class AnikotoSource implements CatalogueSource {
  AnikotoSource({required String baseUrl, Dio? dio, AdultTitles? adultTitles})
      : _adultTitles = adultTitles,
        _dio = dio ??
            apiDio(BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 20),
              // `/watch` resolves and decrypts upstream embeds; it can take
              // a while.
              receiveTimeout: const Duration(seconds: 60),
              headers: {'accept': 'application/json', 'user-agent': _userAgent},
            ));

  final Dio _dio;

  /// Where [details] records which titles are 18+; the app's own when null.
  final AdultTitles? _adultTitles;

  static const String defaultBaseUrl =
      'https://api.mugenstream.fun/anime/anikoto';
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

  /// Episodes arrive with `/info`, so a detail page visit already holds the
  /// list the player needs. Keyed by series id.
  final Map<String, List<Episode>> _episodeCache = {};

  @override
  CatalogueId get id => CatalogueId.anikoto;

  @override
  String get referer => 'https://anikoto.cz/';

  /// The API's own direct stream is downloaded (anikoto_download.dart).
  @override
  bool get supportsDownloads => true;

  // ------------------------------------------------------------------ lists

  @override
  Future<HomeFeed> home() async {
    final responses = await Future.wait([
      _dio.get('/spotlight'),
      _dio.get('/recent-episodes'),
      _dio.get('/recent-added'),
    ]);
    return [
      anikotoResults(responses[0].data).map(anikotoSpotlight).toList(),
      anikotoResults(responses[1].data).map(anikotoCard).toList(),
      anikotoResults(responses[2].data).map(anikotoCard).toList(),
      const [], // no "upcoming" listing on this provider
    ];
  }

  @override
  Future<List<SmallAnimeDetail>> browse(String api, int page) async {
    final response = await _dio.get(api, queryParameters: {'page': page});
    return anikotoResults(response.data).map(anikotoCard).toList();
  }

  @override
  Future<List<SmallAnimeDetail>> search(String query,
      {String filterList = '', required int page}) async {
    final keyword = query.trim();
    final genre = anikotoGenreFromFilter(filterList);
    final String path;
    if (keyword.isNotEmpty) {
      path = '/search/${Uri.encodeComponent(keyword)}';
    } else if (genre.isNotEmpty) {
      path = '/genre/$genre';
    } else {
      return const [];
    }
    final response = await _dio.get(path, queryParameters: {'page': page});
    return anikotoResults(response.data).map(anikotoCard).toList();
  }

  @override
  String? searchFilterFor(String genreSlug) {
    final slug = genreSlug.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');
    return _anikotoGenres.contains(slug) ? 'genres=$slug' : null;
  }

  // ---------------------------------------------------------------- details

  @override
  Future<AnimeDetailBundle> details(String seriesId) async {
    final response = await _dio.get('/info/${Uri.encodeComponent(seriesId)}');
    final bundle = anikotoDetails(response.data, fallbackId: seriesId);
    _episodeCache[seriesId] =
        bundle.anime.watchedEpisode?.whereType<Episode>().toList() ?? const [];
    _recordAdult(seriesId, bundle.anime, response.data);
    return bundle;
  }

  /// Remembers what `/info` said about the title being 18+, under the id
  /// that was asked for and the id the answer carries, whichever mode is on.
  /// Every Sub/Dub details fetch passes through [details], so places that
  /// hold only an id (downloads, the continue-watching tile, a party) can
  /// keep the title closed later. An answer that is not a title at all (an
  /// error body) records nothing: only a real answer may clear a title.
  void _recordAdult(String seriesId, Anime anime, dynamic data) {
    if (data is! Map || data['id'] == null && data['title'] == null) return;
    final titles = _adultTitles ?? AdultTitles.loaded;
    if (titles == null) return;
    titles.mark(seriesId, adult: anime.isAdult);
    if (anime.watchUrl != seriesId) {
      titles.mark(anime.watchUrl, adult: anime.isAdult);
    }
  }

  @override
  Future<List<Episode>> episodes(String seriesId) async {
    final cached = _episodeCache[seriesId];
    if (cached != null) return List.of(cached);
    await details(seriesId);
    return List.of(_episodeCache[seriesId] ?? const []);
  }

  // --------------------------------------------------------------- playback

  @override
  Future<EpisodeInfo> servers(Episode episode) async {
    final episodeId = episode.episodeLink ?? '';
    if (episodeId.isEmpty) return EpisodeInfo.unavailable();
    final groups = await Future.wait([
      _watch(episodeId, 'softsub'),
      _watch(episodeId, 'dub'),
    ]);
    final match = RegExp(r'\$ep=(\d+)').firstMatch(episodeId);
    return EpisodeInfo(
      status: groups[0].servers.isNotEmpty || groups[1].servers.isNotEmpty,
      episodeNumber: match?.group(1),
      referer: referer,
      // One reply is enough to say the connection reached the API: with no
      // servers in it, the fault is ours and the viewer is told so.
      serverAnswered: groups[0].answered || groups[1].answered,
      subServers: groups[0].servers,
      dubServers: groups[1].servers,
      rawServers: const [],
      // Both audio types answer the same skip times; take the first present.
      intro: groups[0].intro ?? groups[1].intro,
      outro: groups[0].outro ?? groups[1].outro,
    );
  }

  Future<_Watch> _watch(String episodeId, String type) async {
    try {
      final response = await _dio.get(
        '/watch/${Uri.encodeComponent(episodeId)}',
        queryParameters: {'type': type},
      );
      final data = response.data;
      return _Watch(
        anikotoServers(data, type: type),
        SkipRange.tryFromJson(data is Map ? data['intro'] : null),
        SkipRange.tryFromJson(data is Map ? data['outro'] : null),
        answered: data is Map,
      );
    } on DioException catch (e) {
      // One audio type failing should not hide the other. An error status is
      // still the API replying; a request that never got through is not.
      return _Watch(const [], null, null, answered: carriesResponse(e));
    }
  }

  /// One group's servers for [episodeId], asked afresh: [type] is `softsub`
  /// or `dub`. Unlike [servers], a failed request throws -- the downloader
  /// has to tell "no connection" (retry later) from "not there" (an empty
  /// list).
  Future<List<Server>> watchServers(String episodeId, String type) async {
    final response = await _dio.get(
      '/watch/${Uri.encodeComponent(episodeId)}',
      queryParameters: {'type': type},
    );
    return anikotoServers(response.data, type: type);
  }

  @override
  String? viewMore(HomeShelf shelf) => switch (shelf) {
        HomeShelf.recentlyUpdated => '/recent-episodes',
        HomeShelf.recentlyAdded => '/recent-added',
        // Hindi-catalogue categories with no equivalent here.
        HomeShelf.cartoon => null,
        HomeShelf.movies => null,
      };
}

/// One `/watch` answer: its servers plus the episode's skip times.
class _Watch {
  const _Watch(this.servers, this.intro, this.outro, {required this.answered});
  final List<Server> servers;
  final SkipRange? intro;
  final SkipRange? outro;

  /// Whether the API replied to this request (see
  /// [EpisodeInfo.serverAnswered]).
  final bool answered;
}

// ---------------------------------------------------------------------------
// Pure mapping, tested against fixtures in test/anikoto_source_test.dart
// ---------------------------------------------------------------------------

int _int(dynamic v) => v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;
String _str(dynamic v) => (v ?? '').toString().trim();
List<String> _strings(dynamic v) =>
    v is List ? v.map(_str).where((s) => s.isNotEmpty).toList() : const [];

/// The `results` list (or another [key]) of a response, as maps.
List<Map<String, dynamic>> anikotoResults(dynamic data,
    [String key = 'results']) {
  if (data is! Map) return const [];
  final list = data[key];
  if (list is! List) return const [];
  return list
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
}

/// A list-endpoint row (search, browse, recent, recommendations).
SmallAnimeDetail anikotoCard(Map<String, dynamic> j) => SmallAnimeDetail(
      title: _str(j['title']),
      imageUrl: _str(j['image']),
      detailUrl: _str(j['id']),
      type: _str(j['type']),
      subCount: _int(j['sub']),
      dubCount: j['dub'] == null ? null : _int(j['dub']),
      episodeCount: j['episodes'] == null ? null : _int(j['episodes']),
      source: CatalogueId.anikoto.key,
    );

/// A spotlight row: a wide banner rather than a poster, and 0/1 sub/dub
/// flags rather than counts, so those are not shown.
SmallAnimeDetail anikotoSpotlight(Map<String, dynamic> j) => SmallAnimeDetail(
      title: _str(j['title']),
      imageUrl:
          _str(j['banner']).isNotEmpty ? _str(j['banner']) : _str(j['image']),
      detailUrl: _str(j['id']),
      type: _str(j['type']),
      subCount: 0,
      source: CatalogueId.anikoto.key,
    );

Episode anikotoEpisode(Map<String, dynamic> j) {
  final number = _int(j['number']);
  final title = _str(j['title']);
  return Episode(
    title: title.isEmpty ? 'Episode $number' : title,
    id: number,
    order: number,
    episodeLink: _str(j['id']),
    isFiller: j['isFiller'] == true,
  );
}

/// "Jul 7, 2026 to Nov 30, 1899": the upstream fills an unknown end date
/// with a sentinel. Drop it, and drop a lone "?".
String anikotoCleanAired(dynamic v) {
  var s = _str(v);
  s = s.replaceAll(RegExp(r'\s+to\s+Nov 30, 1899$'), '');
  s = s.replaceAll(RegExp(r'\s+to\s+\?$'), '');
  return s == '?' ? '' : s;
}

String _cleanText(dynamic v) =>
    _str(v).replaceAll('&NBSP', '').replaceAll('&nbsp;', ' ').trim();

/// The `/info` payload as a detail bundle. The episode list rides on
/// `Anime.watchedEpisode` (the field the model already has for a per-title
/// episode list) so the caller can cache it without a second type.
AnimeDetailBundle anikotoDetails(dynamic data, {required String fallbackId}) {
  final j = data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  final rawEpisodes = anikotoResults(j, 'episodes');
  final episodes = rawEpisodes.map(anikotoEpisode).toList();
  final duration = _str(j['duration']);
  final id = _str(j['id']).isEmpty ? fallbackId : _str(j['id']);
  final anime = Anime(
    title: _str(j['title']),
    japaneseTitle: _str(j['japaneseTitle']),
    imageUrl: _str(j['image']),
    watchUrl: id,
    ageRating: '',
    quality: '',
    subbedEpisodes: rawEpisodes.where((e) => e['isSubbed'] == true).length,
    dubbedEpisodes: rawEpisodes.where((e) => e['isDubbed'] == true).length,
    totalEpisodes: episodes.length,
    type: _str(j['type']),
    duration: duration.startsWith('?') ? '' : duration,
    status: _str(j['status']),
    aired: anikotoCleanAired(j['aired']),
    premiered: _cleanText(j['season']),
    malScore: double.tryParse(_str(j['score'])) ?? 0,
    genres: _strings(j['genres']),
    isAdult: j['isAdult'] == true,
    studio: _strings(j['studios']).join(', '),
    producers: _strings(j['producers']),
    synopsis: _cleanText(j['description']),
    shareCount: 0,
    watch2getherUrl: _str(j['url']),
    watchedEpisode: episodes,
  );
  return AnimeDetailBundle(
    anime: anime,
    seasons: const [],
    recommended: anikotoResults(j, 'recommendations').map(anikotoCard).toList(),
  );
}

/// Servers from a `/watch` payload. Results without an iframe are skipped
/// (`serverId` stays the iframe the web player loads); the direct HLS
/// `sources`, `subtitles` and `headers` ride along for the native player.
/// [type] is the group
/// the caller asked for (`softsub` or `dub`).
List<Server> anikotoServers(dynamic data, {required String type}) {
  final servers = <Server>[];
  for (final r in anikotoResults(data)) {
    final iframe = _str(r['iframe']);
    if (iframe.isEmpty) continue;
    // "Anikoto HD-1 (SoftSub)" -> "HD-1". The group heading already says
    // sub or dub.
    final label = _str(r['name'])
        .replaceFirst(RegExp(r'^anikoto\s+', caseSensitive: false), '')
        .replaceAll(
            RegExp(r'\s*\((?:soft|hard)?(?:sub|dub)\)\s*$',
                caseSensitive: false),
            '')
        .trim();
    final kind = type == 'dub' ? 'dub' : 'sub';
    // Scoped by group, because the label alone is not unique. Both
    // "Anikoto HD-1 (SoftSub)" and "Anikoto HD-1 (Dub)" strip down to "HD-1",
    // and the id is what the chip row compares to decide what is selected and
    // what the per-title server preference is stored under -- so a bare label
    // lit up the Sub and Dub rows together and made a saved choice ambiguous.
    // `label` is untouched: the row heading already says sub or dub.
    servers.add(Server(
      id: label.isEmpty ? kind : '$kind-$label',
      serverId: iframe,
      label: label.isEmpty ? kind : label,
      type: kind,
      sources: _tracks(r['sources'], StreamSource.tryFromJson),
      subtitles: _tracks(r['subtitles'], SubtitleTrack.tryFromJson),
      headers: stringMapOf(r['headers']),
    ));
  }
  // Prefer a CDN-selected variant over the bare embed.
  //
  // The rows are not three servers, they are one embed behind three CDNs:
  // `.../sub`, then the same URL with `?s=tcdn` and `?s=bcdn`. The API lists
  // the bare one first and on a real device it is the one that does not work
  // -- it answers 200, renders, and then sits on a spinner forever, while
  // `?s=tcdn` plays immediately. (The dead one is also the only variant whose
  // page pulls `lib/player-debug.js`, which is the shape of a CDN left
  // serving a debug build.)
  //
  // Nothing downstream can recover from this. These are cross-origin iframe
  // embeds, so the `<video>` is unreachable and no progress event ever gets
  // to Dart; and because the embed answers 200, `notePlayerLoadFailed` never
  // fires either. The server is dead in the only way the app cannot see, so
  // the fix has to be not to choose it first.
  //
  // Partitioned rather than sorted: `List.sort` is explicitly not stable in
  // Dart, and the API's own order within each group is the only signal left
  // once the selector question is settled.
  return [
    ...servers.where((s) => _hasCdnSelector(s.serverId)),
    ...servers.where((s) => !_hasCdnSelector(s.serverId)),
  ];
}

List<T> _tracks<T>(dynamic raw, T? Function(dynamic) parse) =>
    raw is List ? raw.map(parse).whereType<T>().toList() : <T>[];

/// Whether an embed URL picks a specific CDN, as `?s=tcdn` does.
bool _hasCdnSelector(String url) =>
    Uri.tryParse(url)?.queryParameters.containsKey('s') ?? false;

/// Genre slugs `/genre/<slug>` answers for. Anything else (the Hindi-only
/// `cartoon`, `hindi-dub`, ...) returns nothing, so it is left out of a mixed
/// search instead of being sent.
const _anikotoGenres = {
  'action', 'adventure', 'cars', 'comedy', 'dementia', 'demons', 'drama',
  'ecchi', 'fantasy', 'game', 'harem', 'historical', 'horror', 'isekai',
  'josei', 'kids', 'magic', 'martial-arts', 'mecha', 'military', 'music',
  'mystery', 'parody', 'police', 'psychological', 'romance', 'samurai',
  'school', 'sci-fi', 'seinen', 'shoujo', 'shoujo-ai', 'shounen',
  'shounen-ai', 'slice-of-life', 'space', 'sports', 'super-power',
  'supernatural', 'thriller', 'vampire',
};

/// Read the genre slug out of the search filter string (`&genres=action`).
String anikotoGenreFromFilter(String filter) {
  for (final part in filter.split('&')) {
    final kv = part.split('=');
    if (kv.length == 2 && kv[0] == 'genres' && kv[1].isNotEmpty) {
      return kv[1].split(',').first;
    }
  }
  return '';
}
