import 'dart:async';

import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';
import 'package:suraj_anime/app/data/content/article_parser.dart';
import 'package:suraj_anime/app/data/content/content_share.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';

/// Why an article could not be shown.
enum NewsDetailError {
  /// The request failed: no connection, a timeout, an answer that is not a
  /// post. Asking again can work.
  offline,

  /// The post is not there (HTTP 404), or the page was opened with no slug.
  gone,
}

/// One news article: what the list handed over (the [post] seed), then the
/// full post and its body read into an [Article].
///
/// It is owned by its page (`NewsDetailView` starts and deletes it) and is
/// never registered in Get: an article opened from a link inside another
/// article is a second page of the same type, and `Get.find` would hand it
/// the first page's controller.
class NewsDetailController extends GetxController {
  /// [slug] and [seed] default to the route's arguments (a `Map` with `slug`
  /// and, from the list, the `post`), then to the route's `slug` parameter.
  NewsDetailController({
    MugenContentApi? api,
    String? slug,
    Post? seed,
    Future<bool> Function(String url)? launch,
    Future<void> Function(String text, String subject)? shareText,
    void Function(String slug)? openArticle,
  })  : _injectedApi = api,
        _launch = launch ?? _launchExternal,
        _shareText = shareText ?? _shareWithSheet,
        _openArticle = openArticle ?? _pushArticle {
    final arguments = Get.arguments;
    final args = arguments is Map ? arguments : const <Object?, Object?>{};
    final argSlug = args['slug'];
    final argPost = args['post'];
    final given = seed ?? (argPost is Post ? argPost : null);
    this.slug = _firstFilled([
      slug,
      argSlug is String ? argSlug : null,
      Get.parameters['slug'],
      given?.slug,
    ]);
    // A seed is the list's item for this article and nothing else: one that
    // names another article would put the wrong headline over the body.
    if (given != null && given.slug == this.slug) post.value = given;
  }

  final MugenContentApi? _injectedApi;
  MugenContentApi get _api => _injectedApi ?? Get.find<MugenContentApi>();

  final Future<bool> Function(String url) _launch;
  final Future<void> Function(String text, String subject) _shareText;
  final void Function(String slug) _openArticle;

  /// The article's slug; empty when the page was opened with none.
  late final String slug;

  /// The list's item at first, the full post once it has loaded.
  final post = Rxn<Post>();

  /// The body, once the full post has loaded.
  final article = Rxn<Article>();
  final loading = false.obs;
  final error = Rxn<NewsDetailError>();

  /// How many times the post has been asked for. The page's pictures take it
  /// as their retry token: `Retry` after a load that failed off line asks
  /// again for the pictures that failed with it, which nothing else would
  /// (they still have the same address).
  final loads = 0.obs;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  /// Fetches the post and reads its body (first load, and Retry). A call
  /// while one is out does nothing; an answer for a page that has been
  /// closed is dropped.
  Future<void> load() async {
    if (loading.value || isClosed) return;
    if (slug.isEmpty) {
      error.value = NewsDetailError.gone;
      return;
    }
    loading.value = true;
    error.value = null;
    loads.value++;
    try {
      final found = await _api.post(slug);
      if (isClosed) return;
      post.value = found;
      article.value = parseArticle(found.content ?? '');
    } on ContentNotFound {
      if (!isClosed) error.value = NewsDetailError.gone;
    } catch (_) {
      if (!isClosed) error.value = NewsDetailError.offline;
    } finally {
      if (!isClosed) loading.value = false;
    }
  }

  /// Shares the title, the source's address when the body named one, and the
  /// store link. Text, not a link to us: the site has no page per article.
  /// Does nothing while there is no post.
  void share() {
    final current = post.value;
    if (current == null) return;
    final text = newsShareText(
        title: current.title, sourceUrl: article.value?.sourceUrl);
    unawaited(_quietly(() => _shareText(text, current.title)));
  }

  /// Opens the story on the site it came from.
  void openSource() {
    final url = article.value?.sourceUrl;
    if (url == null) return;
    unawaited(_quietly(() => _launch(url)));
  }

  /// A tap on a link in the body: another site goes to the browser, another
  /// article of ours opens here, and anything else is ignored.
  void openLink(String href) {
    final to = resolveArticleLink(href);
    final external = to.external;
    final newsSlug = to.newsSlug;
    if (external != null) {
      unawaited(_quietly(() => _launch(external)));
    } else if (newsSlug != null) {
      _openArticle(newsSlug);
    }
  }

  /// A share sheet or a browser that cannot be opened must not take the page
  /// down: the launcher shows its own notice, the sheet simply does not come.
  static Future<void> _quietly(Future<Object?> Function() action) async {
    try {
      await action();
    } catch (_) {}
  }

  static String _firstFilled(List<String?> candidates) {
    for (final candidate in candidates) {
      final value = candidate?.trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  // No failureMessage: the launcher's own notice ("No app on this device
  // could open that link.") is the right one for a link in an article.
  static Future<bool> _launchExternal(String url) => openExternalUrl(url);

  static Future<void> _shareWithSheet(String text, String subject) =>
      SharePlus.instance.share(ShareParams(text: text, subject: subject));

  static void _pushArticle(String slug) {
    Get.toNamed(Routes.NEWS_DETAIL,
        arguments: {'slug': slug}, preventDuplicates: false);
  }
}
