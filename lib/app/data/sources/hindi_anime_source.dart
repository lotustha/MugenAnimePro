import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// The Hindi catalogue: NooN's hindianime API, exactly as NooN calls it.
///
/// A thin wrapper over [ApiServiceProvider] so the scraping, caching and
/// referer rules that took a year to get right stay in one place. The only
/// thing added is the source tag on every card that leaves here.
class HindiAnimeSource implements CatalogueSource {
  HindiAnimeSource(this._api);
  final ApiServiceProvider _api;

  @override
  CatalogueId get id => CatalogueId.hindi;

  @override
  String get referer => _api.hindiReferer;

  @override
  bool get supportsDownloads => true;

  @override
  Future<HomeFeed> home() async {
    List<dynamic> rows = await _api.getHiAnimeHomePageExternalServer();
    if (rows.isEmpty) rows = await _api.getHiAnimeHomePage();
    return rows
        .map((row) => (row as List)
            .whereType<SmallAnimeDetail>()
            .map((e) => e.withSource(id))
            .toList())
        .toList();
  }

  @override
  Future<List<SmallAnimeDetail>> browse(String api, int page) async =>
      (await _api.getViewMoreAnimeList(api: api, page: page))
          .map((e) => e.withSource(id))
          .toList();

  @override
  Future<List<SmallAnimeDetail>> search(String query,
          {String filterList = '', required int page}) async =>
      (await _api.getSearchAnimeList(
              query: query, filterList: filterList, page: page))
          .map((e) => e.withSource(id))
          .toList();

  @override
  String? searchFilterFor(String genreSlug) {
    final slug = genreSlug.trim();
    return slug.isEmpty ? null : '/category/genre/$slug';
  }

  @override
  Future<AnimeDetailBundle> details(String link) async {
    final raw = await _api.getHiAnimeDetails(link) as List<dynamic>;
    return AnimeDetailBundle(
      anime:
          raw.isNotEmpty && raw[0] is Anime ? raw[0] as Anime : Anime.empty(),
      seasons: raw.length > 1 && raw[1] is List
          ? (raw[1] as List).whereType<Season>().toList()
          : const [],
      recommended: raw.length > 2 && raw[2] is List
          ? (raw[2] as List)
              .whereType<SmallAnimeDetail>()
              .map((e) => e.withSource(id))
              .toList()
          : const [],
    );
  }

  @override
  Future<List<Episode>> episodes(String seasonPath) =>
      _api.getEpisodeList(seasonPath);

  @override
  Future<EpisodeInfo> servers(Episode episode) =>
      _api.getEpisodeInfo(episodeId: episode.id, url: episode.episodeLink);

  @override
  String? viewMore(HomeShelf shelf) => switch (shelf) {
        HomeShelf.recentlyUpdated => '/recently-updated',
        // Home's Recently Added is anikoto-only.
        HomeShelf.recentlyAdded => null,
        HomeShelf.cartoon => '/category/type/cartoon/',
        HomeShelf.movies => '/category/type/anime/?type=movies',
      };
}
