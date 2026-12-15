import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/mugen_api_service.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';
import 'package:suraj_anime/app/modules/home_screen/controllers/home_screen_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/widget/mugen_message_modal.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';

/// What a button link in an in-app message opens.
enum MugenLinkKind { article, newsTab, wallpapersTab, web }

const _mugenScheme = 'mugenanime://';

/// The website page a `mugenanime://a/b` link stands for
/// (`https://mugenstream.fun/a/b`), or null when [raw] is not such a link or
/// cannot be read as one.
String? _mugenWebsiteUrl(String raw) {
  if (!raw.startsWith(_mugenScheme)) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null) return null;
  return '${MugenApiService.baseUrl}/${[
    uri.host,
    ...uri.pathSegments
  ].join('/')}';
}

/// Decides what a button link opens. A pure function.
///
/// With [news] on, `mugenanime://news/<slug>` is that article and
/// `mugenanime://news` the News tab. With [wallpapers] on, every
/// `mugenanime://wallpaper(s)` link is the Wallpapers tab; a link to one
/// wallpaper is too, because reading `/api/wallpapers/<id>` bumps a public
/// counter. A link to a tab that is off, and any other `mugenanime://a/b`,
/// is the website page `https://mugenstream.fun/a/b`. Anything else is a web
/// link to [raw] itself.
({MugenLinkKind kind, String? slug, String? url}) resolveMugenLink(
  String raw, {
  required bool news,
  required bool wallpapers,
}) {
  final website = _mugenWebsiteUrl(raw);
  if (website == null) return (kind: MugenLinkKind.web, slug: null, url: raw);

  final uri = Uri.parse(raw);
  if (news && uri.host == 'news') {
    final slug = uri.pathSegments.firstWhere(
      (segment) => segment.isNotEmpty,
      orElse: () => '',
    );
    return slug.isEmpty
        ? (kind: MugenLinkKind.newsTab, slug: null, url: null)
        : (kind: MugenLinkKind.article, slug: slug, url: null);
  }
  if (wallpapers && (uri.host == 'wallpapers' || uri.host == 'wallpaper')) {
    return (kind: MugenLinkKind.wallpapersTab, slug: null, url: null);
  }
  return (kind: MugenLinkKind.web, slug: null, url: website);
}

/// Opens [raw] the way [resolveMugenLink] says. [showTab] returns false when
/// the shell cannot show the tab (it is not up, or the tab is off in this
/// run); the link then opens its page on the website, as it did before the
/// tabs came back.
Future<void> openMugenLink(
  String raw, {
  required bool news,
  required bool wallpapers,
  required void Function(String slug) openArticle,
  required bool Function(HomeTab tab) showTab,
  required Future<void> Function(String url) openWeb,
}) async {
  final link = resolveMugenLink(raw, news: news, wallpapers: wallpapers);
  switch (link.kind) {
    case MugenLinkKind.article:
      openArticle(link.slug!);
    case MugenLinkKind.newsTab:
      if (!showTab(HomeTab.news)) await openWeb(_mugenWebsiteUrl(raw)!);
    case MugenLinkKind.wallpapersTab:
      if (!showTab(HomeTab.wallpapers)) await openWeb(_mugenWebsiteUrl(raw)!);
    case MugenLinkKind.web:
      await openWeb(link.url!);
  }
}

/// Fetches pull-based in-app messages from the MugenStream REST API on launch
/// and shows them as modals, honoring the persistent/cancelable behavior
/// matrix:
///
/// | persistent | cancelable | behavior                                    |
/// |------------|------------|---------------------------------------------|
/// | false      | true       | shows once                                  |
/// | true       | true       | shows every launch until button clicked     |
/// | false      | false      | shows once, must click                      |
/// | true       | false      | shows every launch, must click each time    |
class MugenMessageCenter {
  static const _seenKey = 'mugen_seen_messages';
  static const _clickedKey = 'mugen_clicked_messages';
  static bool _shownThisSession = false;

  static Future<void> checkAndShow() async {
    if (_shownThisSession) return;
    _shownThisSession = true;

    final api = Get.find<MugenApiService>();
    final box = GetStorage();
    final seen = (box.read<List>(_seenKey) ?? []).cast<String>();
    final clicked = (box.read<List>(_clickedKey) ?? []).cast<String>();

    final messages = (await api.getInAppMessages()).where((m) {
      if (!m.active || m.id.isEmpty) return false;
      if (m.targetApp != null &&
          m.targetApp!.isNotEmpty &&
          m.targetApp != MugenApiService.appSlug) return false;
      // persistent + non-cancelable = "required click each launch" — never
      // suppressed. Otherwise a click suppresses until the message is
      // edited/redeployed (the version key changes with updatedAt).
      if (!(m.persistent && !m.cancelable) && clicked.contains(_key(m))) {
        return false;
      }
      if (!m.persistent && seen.contains(_key(m))) return false;
      return true;
    }).toList();

    for (final msg in messages) {
      api.trackInAppEvent(msg.id, 'impression');
      _remember(_seenKey, _key(msg));
      // Popped via Navigator, not Get.back(): when a snackbar is open (or one
      // failed to mount and poisoned GetX's snackbar queue) `Get.back` closes
      // the snackbar and returns without popping the route, leaving the modal
      // stuck on screen forever.
      await Get.dialog(
        Builder(
          builder: (ctx) => MugenMessageModal(
            message: msg,
            onButtonTap: () => _onButtonTap(msg, ctx),
            onDismiss: () => Navigator.of(ctx).pop(),
          ),
        ),
        barrierDismissible: msg.cancelable,
      );
    }
  }

  /// Local bookkeeping key, versioned by the server's updatedAt so that
  /// editing/redeploying a message makes every device show it again.
  static String _key(MugenStreamMessage m) => '${m.id}@${m.updatedAt}';

  static Future<void> _onButtonTap(
      MugenStreamMessage msg, BuildContext ctx) async {
    Get.find<MugenApiService>().trackInAppEvent(msg.id, 'click');
    _remember(_clickedKey, _key(msg));
    Navigator.of(ctx).pop(); // close the dialog before navigating
    final url = msg.buttonUrl;
    if (url == null || url.isEmpty) return;

    final tabs = homeTabsFromConfig();
    await openMugenLink(
      url,
      news: tabs.contains(HomeTab.news),
      wallpapers: tabs.contains(HomeTab.wallpapers),
      openArticle: (slug) =>
          Get.toNamed(Routes.NEWS_DETAIL, arguments: {'slug': slug}),
      showTab: (tab) =>
          Get.isRegistered<HomeScreenController>() &&
          Get.find<HomeScreenController>().show(tab),
      openWeb: openExternalUrl,
    );
  }

  static void _remember(String key, String id) {
    final box = GetStorage();
    final ids = (box.read<List>(key) ?? []).cast<String>();
    if (!ids.contains(id)) {
      final next = [...ids, id];
      // Old versions of redeployed messages accumulate — keep the list bounded.
      box.write(
          key, next.length > 100 ? next.sublist(next.length - 100) : next);
    }
  }
}
