import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

/// Device-local manga state, in the GetStorage box [boxName] (opened in
/// `main.dart`): per-title reading hints, reader preferences, and the
/// signed-out / offline fallbacks for the readlist and history.
///
/// mugen_app kept these in SharedPreferences; the key names follow it.
class MangaLocal extends GetxService {
  static const boxName = 'manga';

  /// [box] is for tests.
  MangaLocal({GetStorage? box}) : _box = box ?? GetStorage(boxName);

  final GetStorage _box;

  // ---- per-title hints ----------------------------------------------------

  /// The chapter last opened in [slug] (a `<slug>/<chapter-slug>` id).
  String? lastChapter(String slug) => _string('manga_last_chapter_$slug');

  Future<void> setLastChapter(String slug, String chapterId) =>
      _box.write('manga_last_chapter_$slug', chapterId);

  /// Where the reader stopped in [slug], for resuming when the server's
  /// `reads` is unavailable (signed out, offline).
  MangaReadPosition? localPosition(String slug) =>
      MangaReadPosition.fromJson(_box.read('manga_last_pos_$slug'));

  Future<void> setLocalPosition(String slug, MangaReadPosition position) =>
      _box.write('manga_last_pos_$slug', position.toJson());

  /// The reader mode chosen for [slug] (the mode's name), or null to follow
  /// [globalReaderMode] / the horizontal default.
  String? readerMode(String slug) => _string('manga_reader_mode_$slug');

  Future<void> setReaderMode(String slug, String? mode) => mode == null
      ? _box.remove('manga_reader_mode_$slug')
      : _box.write('manga_reader_mode_$slug', mode);

  // ---- reader preferences -------------------------------------------------

  String? get globalReaderMode => _string('manga_reader_mode');
  set globalReaderMode(String? mode) => mode == null
      ? _box.remove('manga_reader_mode')
      : _box.write('manga_reader_mode', mode);

  bool get fitWidth => _bool('manga_reader_fit_width', false);
  set fitWidth(bool v) => _box.write('manga_reader_fit_width', v);

  bool get autoAdvance => _bool('manga_reader_auto_advance', true);
  set autoAdvance(bool v) => _box.write('manga_reader_auto_advance', v);

  bool get volumeKeys => _bool('manga_reader_volume_keys', false);
  set volumeKeys(bool v) => _box.write('manga_reader_volume_keys', v);

  /// The reader brightness last chosen (0..1), or null if never set.
  double? get readerBrightness {
    final v = _box.read('manga_reader_brightness');
    return v is num ? v.toDouble() : null;
  }

  set readerBrightness(double? v) => v == null
      ? _box.remove('manga_reader_brightness')
      : _box.write('manga_reader_brightness', v);

  // ---- fallback lists -----------------------------------------------------

  /// The readlist shown signed out / offline, and the last signed-in readlist
  /// mirrored here so the page paints before the network answers.
  List<ReadlistEntry> get readlistCache =>
      ReadlistEntry.list(_box.read('manga_readlist_cache'));
  set readlistCache(List<ReadlistEntry> entries) => _box.write(
      'manga_readlist_cache', entries.map((e) => e.toJson()).toList());

  /// Reading history kept on the device while signed out, newest first, in
  /// the server's `MangaContinueEntry` JSON.
  List<MangaContinueEntry> get localHistory =>
      MangaContinueEntry.list(_box.read('manga_local_history'));
  set localHistory(List<MangaContinueEntry> entries) => _box.write(
      'manga_local_history', entries.map((e) => e.toJson()).toList());

  // ---- helpers ------------------------------------------------------------

  String? _string(String key) {
    final v = _box.read(key);
    return v is String && v.isNotEmpty ? v : null;
  }

  bool _bool(String key, bool fallback) {
    final v = _box.read(key);
    return v is bool ? v : fallback;
  }
}
