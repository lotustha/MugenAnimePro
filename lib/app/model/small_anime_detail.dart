import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';

class SmallAnimeDetail {
  final String title;
  final String imageUrl;
  final String detailUrl;
  final String? duration;
  final String? type;
  final int subCount;
  final int? dubCount;
  final int? episodeCount;
  final String? ageRating;

  /// Community trending count (distinct users who added it in the window).
  /// 0 for anime not sourced from the /trending endpoint.
  final int views;

  /// Which catalogue this came from: `hindi` or `anikoto`. Empty means
  /// untagged (NooN-era data), which `catalogueIdOf` resolves by the
  /// shape of [detailUrl].
  final String source;
  SmallAnimeDetail({
    required this.title,
    required this.imageUrl,
    required this.detailUrl,
    this.duration, // Made nullable
    required this.subCount,
    this.dubCount,
    this.episodeCount,
    this.type,
    this.ageRating,
    this.views = 0,
    this.source = '',
  });

  /// Placeholder for a screen that was opened without its arguments (a route
  /// Android restored after killing the process). Lets the page build one inert
  /// frame instead of throwing a LateInitializationError, while the controller
  /// navigates away.
  factory SmallAnimeDetail.empty() => SmallAnimeDetail(
        title: '',
        imageUrl: '',
        detailUrl: '',
        subCount: 0,
      );

  factory SmallAnimeDetail.fromJson(Map<String, dynamic> json) {
    // Recommendations historically shipped `link` (full URL) instead of
    // `detailUrl` (path-only). Accept both so old cached PHP responses still
    // resolve when the user taps a recommendation.
    //
    // Both are stripped to a path. `detailUrl` used to be trusted verbatim on
    // the assumption the API always sent one -- it does not. When the source
    // site moved from animesky.top to animesky.app the API's domain-literal
    // strip stopped matching and absolute urls reached us. Dio skips baseUrl
    // for anything starting with http(s):, so those tapped straight through to
    // the source site and came back as html, and the detail page said the
    // title could not be loaded. Path-only is also what favourites, watch
    // history and comment topics key on, so an absolute url silently forks
    // the identity of a title as well as breaking the fetch.
    String resolvedDetailUrl() {
      final detail = (json['detailUrl'] as String?)?.trim() ?? '';
      if (detail.isNotEmpty) return detail.toSiteRelativePath();
      final link = (json['link'] as String?)?.trim() ?? '';
      if (link.isEmpty) return '';
      return link.toSiteRelativePath();
    }

    return SmallAnimeDetail(
      title: json['title'] as String? ?? '',
      imageUrl: json['imageUrl'] as String? ?? '',
      detailUrl: resolvedDetailUrl(),
      type: json['type'] as String? ?? '',
      ageRating: json['ageRating'] as String? ?? '',
      duration: json['duration'] as String?,
      subCount: json['subCount'] as int? ?? 0,
      dubCount: json['dubCount'] as int?,
      episodeCount: json['episodeCount'] as int?,
      views: json['views'] as int? ?? 0,
      source: json['source'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'imageUrl': imageUrl,
      'detailUrl': detailUrl,
      'type': type,
      'ageRating': ageRating,
      'duration': duration,
      'subCount': subCount,
      'dubCount': dubCount,
      'episodeCount': episodeCount,
      'views': views,
      'source': source,
    };
  }
}

extension SmallAnimeDetailSource on SmallAnimeDetail {
  CatalogueId get sourceId => source.isNotEmpty
      ? CatalogueId.fromKey(source)
      : catalogueIdOf(detailUrl);

  /// The same card, tagged. Cards are immutable; sources tag on the way out.
  SmallAnimeDetail withSource(CatalogueId id) => source == id.key
      ? this
      : SmallAnimeDetail(
          title: title,
          imageUrl: imageUrl,
          detailUrl: detailUrl,
          duration: duration,
          subCount: subCount,
          dubCount: dubCount,
          episodeCount: episodeCount,
          type: type,
          ageRating: ageRating,
          views: views,
          source: id.key,
        );
}

extension SiteRelativePath on String {
  /// Drops any `scheme://host` prefix, leaving a path this app's API can serve.
  ///
  /// Host-agnostic on purpose: the source site has changed domain twice, and a
  /// client already in users' hands cannot be patched for the next move.
  String toSiteRelativePath() => replaceFirst(RegExp(r'^https?://[^/]+'), '');
}
