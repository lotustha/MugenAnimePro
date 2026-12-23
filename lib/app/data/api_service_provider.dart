import 'dart:convert';

import 'package:suraj_anime/app/utils/utf16_safety.dart';
import 'package:flutter/foundation.dart';

import 'package:dio/dio.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/app_constants_provider.dart';
import 'package:suraj_anime/app/data/episode_answer.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/model/DownloadLinkModel.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/new_airing_module.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/video_source.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';

import '../model/episode.dart';

/// Walks a decoded AniList payload down [keys], stopping at the first step
/// that is not a map — an error envelope, an HTML block page, a null field.
///
/// AniList answers a failed query with `{"errors": [...], "data": null}` and
/// its edge answers a blocked one with HTML, so indexing straight through
/// `payload['data']['Media']['nextAiringEpisode']` threw a
/// NoSuchMethodError/TypeError on the response body rather than on anything
/// wrong in the app.
Object? aniListPath(Object? payload, List<String> keys) {
  Object? node = payload;
  for (final key in keys) {
    if (node is! Map) return null;
    node = node[key];
  }
  return node;
}

/// The `data.Page.media` list from an AniList search response; empty for any
/// payload that is not that shape.
List<dynamic> aniListSearchMedia(Object? payload) {
  final media = aniListPath(payload, ['data', 'Page', 'media']);
  return media is List ? media : const [];
}

/// This app's Play package, as the backend's purchase verifier expects it.
const String kPlayPackage = 'com.mugenstream.pro';

/// Library-level alias so the parser can be tested without constructing the
/// service, which needs GetStorage and a server config.
List<Episode> parseEpisodeListPayload(dynamic payload) =>
    ApiServiceProvider.parseEpisodeListPayload(payload);

class ApiServiceProvider extends GetxService {
  late Dio dio;
  final _storage = GetStorage();
  final GlobalSettingsProvider globalSettingsProvider =
      Get.find<GlobalSettingsProvider>();

  ServerConfig? _serverConfig;
  Dio? _dioExternalServer;

  /// Reads the cached config, re-checking storage until it actually shows up.
  ///
  /// The config is fetched from Firestore during startup and can fail (or land
  /// late) on a slow connection. Resolving it lazily means a late arrival still
  /// produces a working client, instead of leaving `dioExternalServer`
  /// permanently uninitialised for the whole session.
  ServerConfig? get _config {
    if (_serverConfig != null) return _serverConfig;
    final raw = _storage.read('serverConfig');
    if (raw == null) return null;
    return _serverConfig =
        ServerConfig.fromJson(Map<String, dynamic>.from(raw));
  }

  ServerConfig get serverConfig => _config ?? ServerConfig.empty();

  /// Built on first use and rebuilt once the real config arrives, so requests
  /// made before the config lands fail individually rather than crashing the
  /// app with a LateInitializationError.
  Dio get dioExternalServer {
    final config = _config;
    if (config == null) {
      return withUtf16Repair(Dio(BaseOptions(headers: _externalHeaders)));
    }
    return _dioExternalServer ??= apiDio(BaseOptions(
      baseUrl: config.hindiAnimeApi,
      headers: _externalHeaders,
    ));
  }

  /// Referer comes from the server config so it can track the source site
  /// without a release; falls back to the packaged default before the config
  /// lands (or when the field is missing from an older cached config).
  String get hindiReferer =>
      _config?.refererHindiAnime ?? ServerConfig.defaultRefererHindiAnime;

  Map<String, String> get _externalHeaders => {
        "referer": hindiReferer,
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36',
        'Accept':
            'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
        'sec-ch-ua':
            '"Google Chrome";v="119", "Chromium";v="119", "Not?A_Brand";v="24"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Windows"',
      };

  /// Turns a `/season` response into episodes, tolerating every shape the
  /// backend actually returns.
  ///
  /// Pure, so the failure modes can be tested without a network. This existed
  /// as an unguarded `data['data']` cast until a device test hit
  /// {"success":false,"message":"Failed to fetch season episodes."} on a real
  /// title and threw "type 'Null' is not a subtype of type 'List<dynamic>'" —
  /// leaving the watch screen showing "Episodes 0" with a dead player, no
  /// message and no retry. A backend that fails to scrape one season is
  /// ordinary; a client rendered unusable by it is not.
  static List<Episode> parseEpisodeListPayload(dynamic payload) {
    if (payload is! Map) return <Episode>[];
    final raw = payload['data'];
    if (raw is! List) return <Episode>[];
    final episodes = <Episode>[];
    for (final entry in raw) {
      // One malformed row costs that row, not the whole season.
      if (entry is! Map) continue;
      try {
        episodes.add(Episode.fromJson(Map<String, dynamic>.from(entry)));
      } catch (e) {
        debugPrint('[episodes] skipped a malformed entry: $e');
      }
    }
    return episodes;
  }

  /// Episodes for one season. Returns an empty list rather than throwing; the
  /// caller distinguishes "none" from "failed" via [lastEpisodeListFailed].
  Future<List<Episode>> getEpisodeList(url) async {
    try {
      final response = await dioExternalServer.get(url);
      final list = parseEpisodeListPayload(response.data);
      // An empty list from a well-formed answer is a real (if odd) result; an
      // empty list because the scrape failed is something the UI must offer to
      // retry, and the two are indistinguishable from the list alone.
      lastEpisodeListFailed = list.isEmpty &&
          !(response.data is Map && response.data['success'] == true);
      return list;
    } catch (e) {
      debugPrint('[episodes] request failed: $e');
      lastEpisodeListFailed = true;
      return <Episode>[];
    }
  }

  /// True when the last [getEpisodeList] came back empty because something went
  /// wrong rather than because the season genuinely has no episodes.
  bool lastEpisodeListFailed = false;

  /// Servers for one episode. Never throws.
  ///
  /// It used to: the call was bare, so a timeout, an HTML error page, or a
  /// `{"data": null}` body all escaped as an unhandled async error -- top-five
  /// crash in Crashlytics, and it left the player spinning forever. A failed
  /// lookup is an ordinary outcome on a phone with bad signal, so it now comes
  /// back as an EpisodeInfo with `status == false` and no servers, and the
  /// caller shows a message. Which message depends on whether the API replied
  /// at all: see lib/app/data/episode_answer.dart.
  Future<EpisodeInfo> getEpisodeInfo({episodeId, url}) async {
    try {
      final response = await dioExternalServer.get(
        "/episodeVideoPlayers?url=$url",
      );
      return episodeInfoFromBody(response.data);
    } catch (e) {
      if (kDebugMode) print('getEpisodeInfo failed: $e');
      return episodeInfoFromError(e);
    }
  }

  /// Sends a viewer's "this episode did not play" report (see
  /// utils/playback_report.dart for the body) to the Hindi API, for either
  /// catalogue. True when the backend took it; never throws: the caller is a
  /// button on a page that may already be showing a failure.
  Future<bool> reportPlaybackProblem(Map<String, dynamic> payload) async {
    try {
      final res =
          await dioExternalServer.post('/playback/report', data: payload);
      final data = res.data;
      return data is Map && data['status'] == 'success';
    } catch (_) {
      return false;
    }
  }

  /// `POST /user/verifyPurchase` — server-side Play Billing verification.
  /// Returns the raw `{status, ...}` map; 'success' carries `proUntil`.
  /// Never grants anything client-side — the server is the entitlement.
  Future<Map<String, dynamic>> verifyVipPurchase({
    required String uid,
    required String productId,
    required String purchaseToken,
  }) async {
    try {
      final res = await dioExternalServer.post('/user/verifyPurchase', data: {
        'uid': uid,
        'productId': productId,
        'purchaseToken': purchaseToken,
        // The backend is shared with NooN; it verifies against the Play app
        // named here (whitelisted server-side) rather than assuming NooN's.
        'package': kPlayPackage,
      });
      final data = res.data;
      if (data is Map<String, dynamic>) return data;
      return {'status': 'error', 'message': 'Unexpected server response.'};
    } catch (_) {
      return {
        'status': 'error',
        'message': 'Couldn’t reach the server. Check your internet and retry.',
      };
    }
  }

  Future<DownloadLinkModel?> getDownloadLoadLinks(String iframe) async {
    String downloadUrl = "/downloadLoadLinks?url=$iframe";
    var responseString = await dioExternalServer.get(downloadUrl);
    final response = responseString.data;
    if (response['success'] == false) {
      return null;
    }
    var downloadJson = response["data"];

    DownloadLinkModel downloadLinkModel =
        DownloadLinkModel.fromJson(downloadJson);
    return downloadLinkModel;
  }

  String removeSymbolsAndNumbers(String input) {
    // Remove non-alphabetic characters and numbers
    String result = input.replaceAll(RegExp(r'[^a-zA-Z\s]'), '');

    // Remove double spaces
    result = result.replaceAll(RegExp(r'\s+'), ' ');

    // Trim any leading or trailing spaces
    return result.trim().toLowerCase();
  }

  /// The next airing episode for [title], from AniList, or null when there
  /// is nothing to show.
  ///
  /// Optional page furniture: the detail page is complete without it, so
  /// nothing in here is allowed to escape. It used to. Two raw `dio.post`s
  /// with no catch, fired without an await from
  /// `AnimeDetailController.nextEpisodeReleaseDate`, meant every AniList 403
  /// or dropped connection became an unhandled async error — the app's single
  /// largest fatal (12,083 events, 3,015 users in a week) for a request the
  /// user never made and a row they never saw. Now it is a non-fatal and the
  /// page carries on without the countdown.
  Future<Episode?> nextReleaseDate(String title) async {
    // An empty japaneseTitle searched AniList for nothing, twice per detail
    // page open, and threw on whatever came back.
    if (title.trim().isEmpty) return null;
    try {
      return await _fetchNextReleaseDate(title);
    } catch (e, s) {
      recordNonFatal(e, s, what: 'AniList next-episode lookup for "$title"');
      return null;
    }
  }

  Future<Episode?> _fetchNextReleaseDate(String title) async {
    Episode? episode;
    var dio = withUtf16Repair(Dio());
    var query = """
      query(\$page:Int = 1 \$id:Int \$type:MediaType \$isAdult:Boolean = false \$search:String \$format:[MediaFormat]\$status:MediaStatus \$countryOfOrigin:CountryCode \$source:MediaSource \$season:MediaSeason \$seasonYear:Int \$year:String \$onList:Boolean \$yearLesser:FuzzyDateInt \$yearGreater:FuzzyDateInt \$episodeLesser:Int \$episodeGreater:Int \$durationLesser:Int \$durationGreater:Int \$chapterLesser:Int \$chapterGreater:Int \$volumeLesser:Int \$volumeGreater:Int \$licensedBy:[String]\$isLicensed:Boolean \$genres:[String]\$excludedGenres:[String]\$tags:[String]\$excludedTags:[String]\$minimumTagRank:Int \$sort:[MediaSort]=[POPULARITY_DESC,SCORE_DESC]){Page(page:\$page,perPage:1){pageInfo{total perPage currentPage lastPage hasNextPage}media(id:\$id type:\$type season:\$season format_in:\$format status:\$status countryOfOrigin:\$countryOfOrigin source:\$source search:\$search onList:\$onList seasonYear:\$seasonYear startDate_like:\$year startDate_lesser:\$yearLesser startDate_greater:\$yearGreater episodes_lesser:\$episodeLesser episodes_greater:\$episodeGreater duration_lesser:\$durationLesser duration_greater:\$durationGreater chapters_lesser:\$chapterLesser chapters_greater:\$chapterGreater volumes_lesser:\$volumeLesser volumes_greater:\$volumeGreater licensedBy_in:\$licensedBy isLicensed:\$isLicensed genre_in:\$genres genre_not_in:\$excludedGenres tag_in:\$tags tag_not_in:\$excludedTags minimumTagRank:\$minimumTagRank sort:\$sort isAdult:\$isAdult){id title{userPreferred}coverImage{extraLarge large color}startDate{year month day}endDate{year month day}bannerImage season description type format status(version:2)episodes duration chapters volumes genres isAdult averageScore popularity nextAiringEpisode{airingAt timeUntilAiring episode}mediaListEntry{id status}studios(isMain:true){edges{isMain node{id name}}}}}}
      """;
    var variables = {
      "page": 1,
      "type": "ANIME",
      "search": title.toLowerCase(),
      "sort": "SEARCH_MATCH"
    };
    var data = {"query": query, "variables": variables};
    const url = "https://graphql.anilist.co";
    var response = await dio.post(url,
        options: Options(
          headers: <String, String>{
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
        data: data);
    List<dynamic> animeList = aniListSearchMedia(response.data);
    if (animeList.isNotEmpty) {
      String? name =
          aniListPath(animeList.first, ['title', 'userPreferred']) as String?;
      name = removeSymbolsAndNumbers(name ?? '');
      title = removeSymbolsAndNumbers(title);
      if (name != '' &&
          removeSymbolsAndNumbers(name) == removeSymbolsAndNumbers(title)) {
        var id = animeList.first['id'];
        var query = """
      query media(\$id:Int,\$type:MediaType,\$isAdult:Boolean){Media(id:\$id,type:\$type,isAdult:\$isAdult){id title{userPreferred romaji english native}coverImage{extraLarge large}bannerImage startDate{year month day}endDate{year month day}description season seasonYear type format status(version:2)episodes duration chapters volumes genres synonyms source(version:3)isAdult isLocked meanScore averageScore popularity favourites hashtag countryOfOrigin isLicensed isFavourite isRecommendationBlocked nextAiringEpisode{airingAt timeUntilAiring episode}relations{edges{id relationType(version:2)node{id title{userPreferred}format type status(version:2)bannerImage coverImage{large}}}}characterPreview:characters(perPage:6,sort:[ROLE,RELEVANCE,ID]){edges{id role name voiceActors(language:JAPANESE,sort:[RELEVANCE,ID]){id name{userPreferred}language:languageV2 image{large}}node{id name{userPreferred}image{large}}}}staffPreview:staff(perPage:8,sort:[RELEVANCE,ID]){edges{id role node{id name{userPreferred}language:languageV2 image{large}}}}studios{edges{isMain node{id name}}}reviewPreview:reviews(perPage:2,sort:[RATING_DESC,ID]){pageInfo{total}nodes{id summary rating ratingAmount user{id name avatar{large}}}}recommendations(perPage:7,sort:[RATING_DESC,ID]){pageInfo{total}nodes{id rating userRating mediaRecommendation{id title{userPreferred}format type status(version:2)bannerImage coverImage{large}}user{id name avatar{large}}}}externalLinks{site url}streamingEpisodes{site title thumbnail url}trailer{id site}rankings{id rank type format year season allTime context}tags{id name description rank isMediaSpoiler isGeneralSpoiler userId}mediaListEntry{id status score}stats{statusDistribution{status amount}scoreDistribution{score amount}}}}
      """;
        var variables = {"id": id, "type": "ANIME", "isAdult": false};
        var data = {"query": query, "variables": variables};
        const url = "https://graphql.anilist.co";
        var response = await dio.post(url,
            options: Options(
              headers: <String, String>{
                'Content-Type': 'application/json; charset=UTF-8',
              },
            ),
            data: data);
        final media = aniListPath(response.data, ['data', 'Media']);
        final next = aniListPath(media, ['nextAiringEpisode']);
        final airingAt = aniListPath(next, ['airingAt']);
        if (aniListPath(media, ['status']) == "FINISHED") {
          episode = Episode();
        } else if (airingAt != null) {
          // Both fields or neither: a row reading "Episode null" is worse
          // than no row, and the view parses episodeLink as the airing epoch.
          episode = Episode(
            title: "Episode ${aniListPath(next, ['episode'])}",
            episodeLink: airingAt.toString(),
          );
        }
      }
    }
    return episode;
  }

  Future<List<NewAiringModel>> fetchAniListAiring(int formatDate) async {
    var dio = withUtf16Repair(Dio());
    final storage = GetStorage();
    String cacheKey = "airing_$formatDate";
    String cacheTimeKey = "airing_time_$formatDate"; // Stores cache timestamp
    int expiryDuration = 7 * 24 * 60 * 60 * 1000; // 7 days in milliseconds

    // Check if cached data exists and is valid
    if (storage.hasData(cacheKey) && storage.hasData(cacheTimeKey)) {
      int cachedTime = storage.read<int>(cacheTimeKey) ?? 0;
      int currentTime = DateTime.now().millisecondsSinceEpoch;

      // If data is older than 7 days, delete cache
      if (currentTime - cachedTime > expiryDuration) {
        storage.remove(cacheKey);
        storage.remove(cacheTimeKey);
      } else {
        // Return cached data if valid
        var cachedData = storage.read<List>(cacheKey);
        if (cachedData != null) {
          return cachedData.map((e) => NewAiringModel.fromJson(e)).toList();
        }
      }
    }

    List<NewAiringModel> newAiringModel = [];
    var query = """query (
    \$weekStart: Int,
    \$weekEnd: Int,
    \$page: Int,
  ){
    Page(page: \$page) {
      pageInfo {
        hasNextPage
        total
      }
      airingSchedules(
          airingAt_greater: \$weekStart
          airingAt_lesser: \$weekEnd
      ) {
        id
        episode
        airingAt
        media {
          id
          title { romaji }
          coverImage { extraLarge }
        }
      }
    }
  }""";

    var page = 1;
    var variables = {
      "weekStart": formatDate ~/ 1000,
      "weekEnd": formatDate ~/ 1000 + 86400,
      "page": page
    };

    var data = {"query": query, "variables": variables};
    const url = "https://graphql.anilist.co";

    try {
      var response = await dio.post(url,
          options: Options(headers: {'Content-Type': 'application/json'}),
          data: data);

      List<dynamic> animeList =
          response.data['data']['Page']['airingSchedules'];
      newAiringModel = animeList
          .map((e) => NewAiringModel(
                title: e['media']['title']['romaji'],
                episode: e['episode'].toString(),
                time: e['airingAt'].toString(),
                image: e['media']['coverImage']['extraLarge'],
              ))
          .toList();

      // Store fetched data in GetStorage
      storage.write(cacheKey, newAiringModel.map((e) => e.toJson()).toList());
      storage.write(cacheTimeKey,
          DateTime.now().millisecondsSinceEpoch); // Save timestamp
    } catch (e) {}

    return newAiringModel;
  }

  getEpisodeSources({id, url}) async {
    var responseString =
        await dioExternalServer.get("/episodeVideoPlayer?id=$id&url=$url");
    final response = responseString.data;
    var videoSourceJson = response["data"];
    VideoSource videoSource = VideoSource.fromJson(videoSourceJson);
    return videoSource;
  }

  Future<List<List<SmallAnimeDetail>>>
      getHiAnimeHomePageExternalServer() async {
    final responseString = await dioExternalServer.get("/home");
    final response = jsonDecode(responseString.data);
    List animeList = response["data"];
    List<List<SmallAnimeDetail>> homeAnimeList = [];
    for (var i = 0; i < animeList.length; i++) {
      List animeListMap = animeList[i];
      List<SmallAnimeDetail> latestAnimeList =
          animeListMap.map((e) => SmallAnimeDetail.fromJson(e)).toList();
      homeAnimeList.add(latestAnimeList);
    }
    return homeAnimeList;
  }

  Future<List<List<SmallAnimeDetail>>> getHiAnimeHomePage() async {
    bool show18Plus = globalSettingsProvider
        .kGlobalAppSettings.value.general.show18PlusContent;
    if (serverConfig.externalServer ||
        globalSettingsProvider
            .kGlobalAppSettings.value.general.forcedExternalServer) {
      return getHiAnimeHomePageExternalServer();
    }
    final response = await dio.get("/home");
    var document = html_parser.parse(response.data);

    List<List<SmallAnimeDetail>> homeAnimeList = [];
    final swiperSlides = document.querySelectorAll('.swiper-slide.item-qtip');
    List<SmallAnimeDetail> trendingAnimeList = [];

    for (var slide in swiperSlides) {
      final titleElement = slide.querySelector('.film-title.dynamic-name');
      final imageUrlElement = slide.querySelector('.film-poster-img');
      final detailUrlElement =
          slide.querySelector('.film-poster')?.attributes['href'];

      if (titleElement != null &&
          imageUrlElement != null &&
          detailUrlElement != null) {
        final title = titleElement.text.trim();
        final imageUrl = imageUrlElement.attributes['data-src'] ?? '';
        final detailUrl = detailUrlElement;

        final subCount = 0;
        final dubCount = null;
        final episodeCount = null;
        SmallAnimeDetail animeDetail = SmallAnimeDetail(
          title: title,
          imageUrl: imageUrl,
          detailUrl: detailUrl,
          subCount: subCount,
          dubCount: dubCount,
          episodeCount: episodeCount,
        );
        trendingAnimeList.add(animeDetail);
      }
    }
    homeAnimeList.add(trendingAnimeList);
    for (var filmList in document.querySelectorAll('.film_list-wrap')) {
      var flwItems = filmList.querySelectorAll('.flw-item');
      List<SmallAnimeDetail> animeList = [];
      for (var item in flwItems) {
        final titleElement = item.querySelector('.film-name a');
        final imageElement = item.querySelector('.film-poster-img');
        final detailElement = item.querySelector('.film-name a');
        final durationElement = item.querySelector('.fdi-item.fdi-duration');
        final subElement = item.querySelector('.tick-item.tick-sub');
        final dubElement = item.querySelector('.tick-item.tick-dub');
        final ageRatingElement = item.querySelector('.tick.tick-rate');
        final typeElement = item.querySelector('.fdi-item');
        final episodeElement = item.querySelector('.tick-item.tick-eps');

        final title = titleElement?.text.trim() ?? "Unknown";
        final imageUrl = imageElement?.attributes['data-src'] ?? "";
        final detailUrl = detailElement?.attributes['href'] ?? "";
        final duration = durationElement?.text.trim() ?? "";
        final ageRating = ageRatingElement?.text.trim() ?? "";
        if (ageRating == '+18' && !show18Plus) {
          continue;
        }
        final type = typeElement?.text.trim() ?? "";
        final subCount = int.tryParse(subElement?.text.trim() ?? "0") ?? 0;
        final dubCount =
            dubElement != null ? int.tryParse(dubElement.text.trim()) : null;
        final episodeCount = episodeElement != null
            ? int.tryParse(episodeElement.text.trim())
            : null;
        SmallAnimeDetail animeDetail = SmallAnimeDetail(
          title: title,
          imageUrl: imageUrl,
          duration: duration,
          ageRating: ageRating,
          detailUrl: detailUrl,
          subCount: subCount,
          dubCount: dubCount,
          type: type,
          episodeCount: episodeCount,
        );
        animeList.add(animeDetail);
      }
      homeAnimeList.add(animeList);
    }
    return homeAnimeList;
  }

  getAnimeTrailer(String keyword) async {
    String videoId = '';
    final response = await dio.get(
        "${AppConstants.theMovieDB}search/movie?query=${keyword.replaceAll(' ', '%20')}");
    var document = html_parser.parse(response.data);
    var cards = document.querySelectorAll('div.results div.card');
    if (cards.isNotEmpty) {
      var card = cards.first;
      var a = card.querySelector('a.result');
      var href = a?.attributes['href'];
      final response =
          await dio.get("${AppConstants.theMovieDB}${(href ?? '').trim()}");
      var document = html_parser.parse(response.data);
      var iframe = document.querySelector('a.play_trailer');
      var src = iframe?.attributes['data-id'];
      videoId = src?.trim() ?? '';
    }
    return videoId;
  }

  String extractEpisodeNumber(String text) {
    // Use a regular expression to find the number
    final RegExp regExp = RegExp(r'\d+'); // Matches one or more digits
    final match = regExp.firstMatch(text);
    return match != null
        ? match.group(0)!
        : text; // Return the matched number or an empty string
  }

  String extractStatus(Document document) {
    Element? statusElement = document
        .querySelectorAll(".line") // Find all `.line` elements
        .firstWhere(
          (element) => element.querySelector(".fa-ellipsis-h") != null,
          // Look for `.fa-ellipsis-h`
          orElse: () =>
              Element.tag('div'), // Return an empty element instead of null
        );

    return statusElement.querySelector(".result")?.text.trim() ??
        "Unknown"; // Extract and trim text
  }

  getHiAnimeDetails(String link) async {
    return getHiAnimeDetailsExternalServer(link);
  }

  Future<List<SmallAnimeDetail>> getSearchAnimeListExternalServer(
      String finalQuery) async {
    List<SmallAnimeDetail> animeList = [];
    final responseString = await dioExternalServer.get(finalQuery);
    final responseJson = responseString.data;
    final List response = responseJson['data'];
    animeList
        .addAll(response.map((e) => SmallAnimeDetail.fromJson(e)).toList());
    return animeList;
  }

  /// Return type is explicit so a branch that forgets to return is a compile
  /// error: the category branch below used to fall off the end and yield null,
  /// which surfaced as an empty grid plus a "Failed to load anime" notice.
  Future<List<SmallAnimeDetail>> getSearchAnimeList({
    required String query,
    String filterList = '',
    required int page,
  }) async {
    query = query.replaceAll(' ', '+');
    // Genre/category browsing filters by path; free-text search uses ?s=.
    final String finalQuery = filterList.isNotEmpty
        ? "$filterList/page/$page/"
        : "/page/$page/?s=$query";
    return getSearchAnimeListExternalServer(finalQuery);
  }

  /// Listings the backend pages with `?page=N` rather than through
  /// `/getCategory/N/?s=<path>`: the routes `getRecentlyUpdatedAnime()` in
  /// index.php answers (its regex is `^/(recently-updated|recently-added|
  /// top-upcoming|tv|movie)\?page=\d+$`). Kept as an exact-match set, not a
  /// prefix test, so a category path can never be mistaken for one of these.
  static const Set<String> _queryPagedListings = {
    '/recently-updated',
    '/recently-added',
    '/top-upcoming',
    '/tv',
    '/movie',
  };

  /// Builds the request path for page [page] of a "view more" listing.
  ///
  /// Every shelf's link used to be a category path and was wrapped verbatim in
  /// `/getCategory/$page/?s=...`. The "Recently Updated" shelf now mirrors the
  /// source site's On-Air Series list (server change, 2026-08-23), whose full
  /// listing is served by `/recently-updated?page=N` -- a differently shaped
  /// route. Wrapping that in getCategory would hit the backend's regex with
  /// `?s=/recently-updated`, scrape `<site>/recently-updated/page/N`, which 404s
  /// upstream, and show an empty grid under a "Failed to load anime" notice.
  ///
  /// Static and pure so the shape can be unit-tested without GetStorage or a
  /// server config.
  static String viewMoreListingPath({required String api, required int page}) {
    if (_queryPagedListings.contains(api)) return '$api?page=$page';
    return '/getCategory/$page/?s=$api';
  }

  Future<List<SmallAnimeDetail>> getViewMoreAnimeListExternalServer(
      {required String api, required int page}) async {
    // Trending ("Best this week/month") is a single, un-paginated list. Serve
    // it whole on page 1 and nothing after, so ViewMoreView shows it once and
    // stops instead of re-appending the same rows on scroll.
    if (api.startsWith('/trending')) {
      if (page > 1) return <SmallAnimeDetail>[];
      final res = await dioExternalServer.get(api);
      final data = res.data['data'];
      return data is List
          ? data.map((e) => SmallAnimeDetail.fromJson(e)).toList()
          : <SmallAnimeDetail>[];
    }
    api = viewMoreListingPath(api: api, page: page);
    List<SmallAnimeDetail> animeList = [];
    final responseString = await dioExternalServer.get(api);
    final responseJson = responseString.data;
    final List response = responseJson['data'];
    animeList
        .addAll(response.map((e) => SmallAnimeDetail.fromJson(e)).toList());
    return animeList;
  }

  /// Community "Best this week/month" — most newly favourited/watched titles
  /// over a rolling window, ranked by distinct users. Server-cached 1h.
  Future<List<SmallAnimeDetail>> getTrendingBest(
      {required String window}) async {
    final animeList = <SmallAnimeDetail>[];
    final responseString =
        await dioExternalServer.get('/trending?window=$window');
    final data = responseString.data['data'];
    if (data is List) {
      animeList.addAll(data.map((e) => SmallAnimeDetail.fromJson(e)));
    }
    return animeList;
  }

  /// Typed on purpose. Untyped, this returned `dynamic`, and
  /// `HindiAnimeSource.browse` mapped the result with a dynamic call: the
  /// `withSource` extension cannot be found that way, so every Hindi "See all"
  /// threw and showed an empty listing (2026-12-15).
  Future<List<SmallAnimeDetail>> getViewMoreAnimeList(
      {required String api, required int page}) {
    return getViewMoreAnimeListExternalServer(api: api, page: page);
  }

  Future<List> getHiAnimeDetailsExternalServer(String link) async {
    // Last line of defence against an absolute url reaching Dio, which skips
    // baseUrl for anything starting with http(s): and would fetch the source
    // site's html instead of this API's json. Callers include favourites and
    // watch history saved by older builds, whose stored detailUrl this code
    // cannot retroactively fix.
    final path = link.toSiteRelativePath();
    final responseString = await dioExternalServer.get(path);
    final details = parseHiAnimeDetail(responseString.data, source: path);
    recordAdultAnswer(path, details);
    return details;
  }
}

/// Remembers what a details answer said about its title being 18+, so the
/// title can be kept closed later from places that hold only its path (the
/// continue-watching tile, downloads, a party, a notification). Every Hindi
/// details fetch passes through here, whichever mode is on. Only a parsed
/// answer gets this far, so a failed fetch never clears a title.
@visibleForTesting
void recordAdultAnswer(String path, List details, {AdultTitles? titles}) {
  final anime = details.isEmpty ? null : details.first;
  if (anime is! Anime) return;
  (titles ?? AdultTitles.loaded)?.mark(path, adult: anime.isAdult);
}

/// Shapes an anime-detail payload into the anime, its seasons and its
/// recommendations, in that order.
///
/// The backend does not always answer with that three-element list. When it is
/// having a moment `data` comes back null, or as an error map keyed by strings,
/// and indexing it blind was the app's second-largest crash: 188 events a day
/// split between `NoSuchMethodError: '[]' was called on null` and `type 'String'
/// is not a subtype of type 'int' of 'index'`, both landing on `response[0]`.
///
/// Throws [FormatException] when the payload is unusable, so a caller can catch
/// it and say something, rather than dying on a type error nobody can read.
/// A malformed season or recommendation is dropped rather than fatal -- those
/// are decoration, and losing one is no reason to lose the page.
///
/// Every message carries [source], the path that was fetched. The exception
/// also gets it as its `source` field, but Crashlytics shows `message`, and a
/// report that cannot say which url produced the bad payload cannot be acted
/// on: the HTML case below was only diagnosed by guessing.
List parseHiAnimeDetail(dynamic responseJson, {String source = ''}) {
  // A web page in place of json. The one seen in the wild: a favourite saved
  // by an older build carried an absolute detailUrl, Dio skips baseUrl for
  // anything starting with http(s), and the SOURCE SITE's homepage came back
  // instead of this API's answer. That fell through to the generic throw
  // below, so Crashlytics showed a bare FormatException and the user was told
  // to check a connection that was fine. Name the payload and quote its head,
  // so the next one is readable from the report alone.
  if (responseJson is String && _looksLikeHtml(responseJson)) {
    throw FormatException(
        'Anime detail response was HTML, not JSON, from $source '
        '-- starts: ${_payloadHead(responseJson)}',
        source);
  }

  final response = responseJson is Map ? responseJson['data'] : null;

  if (response is! List ||
      response.length < 3 ||
      response[0] is! Map<String, dynamic>) {
    throw FormatException(
        'Anime detail response from $source was not '
        '[anime, seasons, recommended]',
        source);
  }

  final seasons = <Season>[];
  for (final season in response[1] is List ? response[1] as List : const []) {
    if (season is Map<String, dynamic>) seasons.add(Season.fromJson(season));
  }

  final recommended = <SmallAnimeDetail>[];
  for (final anime in response[2] is List ? response[2] as List : const []) {
    if (anime is Map<String, dynamic>) {
      recommended.add(SmallAnimeDetail.fromJson(anime));
    }
  }

  return [
    Anime.fromJson(response[0] as Map<String, dynamic>),
    seasons,
    recommended
  ];
}

/// Whether a String body is a web page rather than json Dio failed to decode.
///
/// Leading whitespace is common -- templated error pages start with a blank
/// line -- so the check is on the trimmed start. The doctype and html-tag
/// checks catch a page with a byte-order mark or a comment ahead of its first
/// tag, which the '<' check would miss.
/// A body that opens with `{` or `[` is json Dio left undecoded (the backend
/// serving it under a text/html content-type), not a page, whatever an html
/// tag inside a synopsis says -- so the tag scan runs only when the body
/// does not open as json.
bool _looksLikeHtml(String body) {
  final head = body.trimLeft();
  if (head.startsWith('<')) return true;
  if (head.startsWith('{') || head.startsWith('[')) return false;
  final lower = body.toLowerCase();
  return lower.contains('<!doctype') || lower.contains('<html');
}

/// The first 80 characters of [body] on one line, for an exception message.
///
/// Enough to tell a source-site homepage from a CDN 502 from a captive-portal
/// login, without pasting a whole page into Crashlytics.
String _payloadHead(String body) {
  final flat = body.trim().replaceAll(RegExp(r'\s+'), ' ');
  return flat.length <= 80 ? flat : '${flat.substring(0, 80)}...';
}
