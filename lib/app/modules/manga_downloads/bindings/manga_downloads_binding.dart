import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/manga_downloads/controllers/manga_downloads_controller.dart';

/// `MANGA_DOWNLOADS` — `Get.arguments` is the title's slug.
///
/// Tagged by slug, like the detail page, so each title's page builds from
/// its own slug.
class MangaDownloadsBinding extends Bindings {
  @override
  void dependencies() {
    final slug = mangaDownloadsSlugFrom(Get.arguments);
    Get.lazyPut<MangaDownloadsController>(
      () => MangaDownloadsController(slug: slug),
      tag: slug,
      fenix: true,
    );
  }
}
