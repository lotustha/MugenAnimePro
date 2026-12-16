import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';

/// The slug a `MANGA_DOWNLOADS` route was opened with (a bare String or a
/// map carrying `slug`).
String mangaDownloadsSlugFrom(Object? args) {
  if (args is String) return args.trim();
  if (args is Map) return (args['slug'] ?? '').toString().trim();
  return '';
}

/// One manga title's downloaded chapters: read offline, retry, delete.
/// Port of mugen_app's `MangaDownloadsScreen` state; the data lives in
/// [MangaDownloads].
class MangaDownloadsController extends GetxController {
  MangaDownloadsController({required this.slug, MangaDownloads? downloads})
      : _injected = downloads;

  final String slug;
  final MangaDownloads? _injected;

  MangaDownloads get downloads => _injected ?? Get.find<MangaDownloads>();

  /// Oldest first. Reactive inside an `Obx`.
  List<MangaDlChapter> get chapters => downloads.chaptersOf(slug);

  /// The title as stored with its downloads; reactive inside an `Obx`.
  MangaDlTitle? get summary =>
      downloads.titles().where((t) => t.slug == slug).firstOrNull;

  String get title => summary?.title ?? downloads.titleOf(slug) ?? 'Manga';

  /// Opens a downloaded chapter. Free, offline or online: its video was
  /// watched when it was downloaded.
  void open(MangaDlChapter ch) => openMangaReader(
        downloaded: true,
        chapterId: ch.id,
        title: title,
        chapterTitle: ch.title,
        slug: slug,
        thumbnail: (summary?.thumbnail.isEmpty ?? true)
            ? null
            : summary!.thumbnail,
      );

  void retry(MangaDlChapter ch) => downloads.retry(ch.id);

  Future<void> delete(MangaDlChapter ch) => downloads.delete(ch.id);

  Future<void> deleteAll() => downloads.deleteTitle(slug);
}
