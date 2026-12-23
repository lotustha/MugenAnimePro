import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart'
    show openAnimeDetail;
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';

/// Test seam: replaces [runPromoAction].
@visibleForTesting
Future<void> Function(HouseCreative c)? promoActionOverride;

/// What a promo's button (or a Home banner tap) does:
/// - `vip`: the VIP page;
/// - `url`: the external browser;
/// - `play`: the Play listing (`market://`, else the website);
/// - `anime`: the title's detail page, by a site-relative detail path.
Future<void> runPromoAction(HouseCreative c) async {
  final seam = promoActionOverride;
  if (seam != null) return seam(c);
  switch (c.cta) {
    case PromoCta.vip:
      await Get.toNamed(Routes.VIP_PAGE);
    case PromoCta.url:
      if (c.ctaTarget.isNotEmpty) await openExternalUrl(c.ctaTarget);
    case PromoCta.play:
      final pkg = c.ctaTarget.trim();
      if (pkg.isEmpty) return;
      final uris = playStoreUris(pkg);
      try {
        if (await launchUrl(uris.first, mode: LaunchMode.externalApplication)) {
          return;
        }
      } catch (_) {
        // No Play Store app: the website.
      }
      await openExternalUrl(uris.last.toString());
    case PromoCta.anime:
      final path = animeDetailPathOf(c.ctaTarget);
      if (path == null) return;
      openAnimeDetail(SmallAnimeDetail(
        title: c.title,
        imageUrl: '',
        detailUrl: path,
        subCount: 0,
      ));
    case PromoCta.none:
      return;
  }
}
