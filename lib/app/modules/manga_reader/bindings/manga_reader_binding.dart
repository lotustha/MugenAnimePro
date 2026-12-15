import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_reader/controllers/manga_reader_controller.dart';

/// `READ_MANGA_PAGE` — `Get.arguments` is a [MangaReaderContext] (or its
/// JSON map).
///
/// Tagged by chapter id: moving to the next chapter REPLACES the reader
/// route, so for a moment two readers (two chapters) are alive at once.
/// Each route builds its controller from its own `Get.arguments`.
class MangaReaderBinding extends Bindings {
  /// [create] is for tests (fakes for the platform edges); by default the
  /// controller is built with its production dependencies.
  MangaReaderBinding({this.create});

  final MangaReaderController Function(MangaReaderContext args)? create;

  @override
  void dependencies() {
    final args = MangaReaderContext.from(Get.arguments);
    Get.lazyPut<MangaReaderController>(
      () => create?.call(args) ?? MangaReaderController(args: args),
      tag: args.chapterId,
      // No fenix (unlike the other modules): a fenix factory outlives the
      // route and a later lazyPut under the same tag doesn't replace it, so
      // reopening a chapter would rebuild from the FIRST open's arguments
      // (its pageIndex, titles). Registered per route, disposed with it.
    );
  }
}
