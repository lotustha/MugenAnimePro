import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';

/// `MANGA_DETAIL` — `Get.arguments` is the title's slug.
///
/// Tagged by slug: a detail opened from another detail's "You may also like"
/// rail is a second page on the stack and needs its own controller.
class MangaDetailBinding extends Bindings {
  @override
  void dependencies() {
    final slug = mangaDetailSlugFrom(Get.arguments);
    Get.lazyPut<MangaDetailController>(
      () => MangaDetailController(routeSlug: slug),
      tag: slug,
      fenix: true,
    );
  }
}
