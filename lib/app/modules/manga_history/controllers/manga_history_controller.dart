import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';

/// Reading history, newest first. Signed in it pages through
/// [MangaApi.history]; signed out it shows [MangaLocal.localHistory]
/// (one page). [MangaApi] never writes [MangaLocal], so a signed-out delete
/// is written here.
class MangaHistoryController extends GetxController {
  MangaHistoryController(
      {MangaApi? api, MangaLocal? local, bool Function()? signedIn})
      : _injectedApi = api,
        _injectedLocal = local,
        _signedIn = signedIn ?? _firebaseSignedIn;

  final MangaApi? _injectedApi;
  final MangaLocal? _injectedLocal;
  final bool Function() _signedIn;
  MangaApi get _api => _injectedApi ?? Get.find<MangaApi>();
  MangaLocal get _local => _injectedLocal ?? Get.find<MangaLocal>();

  static bool _firebaseSignedIn() => FirebaseAuth.instance.currentUser != null;

  late final paged =
      PagedController<MangaContinueEntry>(_fetch, keyOf: (e) => e.slug);

  Future<MangaPage<MangaContinueEntry>?> _fetch(int page) async {
    if (!_signedIn()) {
      return MangaPage(_local.localHistory, hasNextPage: false);
    }
    return _api.history(page: page);
  }

  @override
  void onInit() {
    super.onInit();
    paged.loadMore();
  }

  @override
  void onClose() {
    paged.onDelete();
    super.onClose();
  }

  Future<void> refreshList() => paged.reset();

  /// Removes [e] from the list and from the server (or the device when
  /// signed out). False when the server refused; the list is then reloaded.
  Future<bool> delete(MangaContinueEntry e) async {
    paged.remove((x) => x.slug == e.slug);
    var ok = true;
    if (_signedIn()) {
      try {
        ok = await _api.deleteHistory(e.slug);
      } catch (_) {
        ok = false;
      }
    } else {
      _local.localHistory = [
        for (final x in _local.localHistory)
          if (x.slug != e.slug) x,
      ];
    }
    if (!ok) {
      await paged.reset();
      return false;
    }
    if (Get.isRegistered<MangaHomeController>()) {
      Get.find<MangaHomeController>().refreshAll();
    }
    return true;
  }
}
