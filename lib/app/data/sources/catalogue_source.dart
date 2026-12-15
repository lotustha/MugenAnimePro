import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// Which catalogue an item came from.
///
/// Stored on [SmallAnimeDetail.source] and serialised with it, so favourites,
/// history, downloads and party rooms open against the API that knows their
/// ids. Absent (NooN-era data) means [hindi].
enum CatalogueId {
  hindi('hindi'),
  anikoto('anikoto');

  const CatalogueId(this.key);
  final String key;

  static CatalogueId fromKey(String? key) =>
      key == anikoto.key ? anikoto : hindi;
}

/// The rows of the home page, in the order the slider draws them:
/// trending (hero), latest, newly added, upcoming. Empty rows are hidden.
typedef HomeFeed = List<List<SmallAnimeDetail>>;

/// A title's detail page in one fetch: the full record, its other seasons
/// (empty for sources that have none) and what to recommend beside it.
class AnimeDetailBundle {
  final Anime anime;
  final List<Season> seasons;
  final List<SmallAnimeDetail> recommended;
  const AnimeDetailBundle({
    required this.anime,
    required this.seasons,
    required this.recommended,
  });

  /// The `[Anime, seasons, recommended]` list the NooN controllers grew up on.
  List<dynamic> toLegacyList() => [anime, seasons, recommended];
}

/// The "view all" targets the home shelves link to. Null hides the shelf: a
/// source without the category has nothing to show behind the button.
enum HomeShelf { recentlyUpdated, recentlyAdded, cartoon, movies }

/// One catalogue: where titles, episodes and players come from.
///
/// Two implementations, one per API, behind the same eight calls. The rest
/// of the app asks [Catalogue] for the right one and never sees which it got;
/// that is what lets the player, downloads, party, comments and VIP stay
/// exactly as NooN shipped them.
abstract class CatalogueSource {
  CatalogueId get id;

  /// Referer/Origin the player presents when an episode carries none of its
  /// own. Embed hosts 403 on the wrong one.
  String get referer;

  /// Whether the offline downloader understands this source's players.
  bool get supportsDownloads;

  Future<HomeFeed> home();

  /// A paginated listing, [api] being one of this source's own paths.
  Future<List<SmallAnimeDetail>> browse(String api, int page);

  /// Keyword search, or a genre/filter browse when [query] is empty.
  Future<List<SmallAnimeDetail>> search(String query,
      {String filterList = '', required int page});

  /// This source's own filter string for a genre [genreSlug] (the name the
  /// genre chips carry, e.g. `Action`), as [search]'s `filterList`; null when
  /// the source cannot apply it, so a mixed search leaves it out rather than
  /// returning unfiltered results.
  String? searchFilterFor(String genreSlug);

  Future<AnimeDetailBundle> details(String id);

  /// Episodes for a season path (Hindi) or a series id (anikoto).
  Future<List<Episode>> episodes(String ref);

  /// Servers for an episode, grouped sub / dub / raw.
  Future<EpisodeInfo> servers(Episode episode);

  /// Where a shelf's "view all" goes, or null to hide the shelf.
  String? viewMore(HomeShelf shelf);
}
