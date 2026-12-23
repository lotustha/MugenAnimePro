import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/adult_mode_actions.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';

/// Genre names that make a manga 18+. The manga server sends no adult flag
/// and drops most of these from `genres`, so the title, the description's
/// "covering in ... genres" line and its hashtags are read too.
const Set<String> kMangaAdultGenres = {
  'adult',
  'mature',
  'smut',
  'ecchi',
  'hentai',
  'erotica',
  'erotic',
  'pornographic',
  'nsfw',
  'r-18',
  'r18',
  '18+',
  'lolicon',
  'shotacon',
};

String _norm(String s) => s.trim().toLowerCase();

/// "... covering in Romance, Smut, Drama genres ..." (MangaBuddy's template).
final RegExp _coveringGenres =
    RegExp(r'covering in ([^.]*?) genres', caseSensitive: false);

/// `#Adult`, `#AdultsOnlyBL`, `#Smut`, `#R18` ...
final RegExp _adultHashtag = RegExp(
    r'#(adult\w*|smut|mature|ecchi|hentai|nsfw|r-?18|18\+)',
    caseSensitive: false);

/// Words that are adult wherever they appear. Bare "adult" and "mature" are
/// not here: "adult life" and "Mature Hitman" are ordinary titles.
final RegExp _explicitWord = RegExp(
    r'(^|[^a-z])(hentai|ecchi|smut|nsfw|r-18|sex)([^a-z]|$)',
    caseSensitive: false);

/// Whether a manga is 18+, from what the server does send.
bool mangaLooksAdult({
  String title = '',
  String description = '',
  List<String> genres = const [],
}) {
  if (genres.any((g) => kMangaAdultGenres.contains(_norm(g)))) return true;
  for (final m in _coveringGenres.allMatches(description)) {
    final listed = m.group(1)!.split(RegExp(r',|\band\b'));
    if (listed.any((g) => kMangaAdultGenres.contains(_norm(g)))) return true;
  }
  if (_adultHashtag.hasMatch(description)) return true;
  return _explicitWord.hasMatch(title) || _explicitWord.hasMatch(description);
}

/// Keeps adult manga closed while 18+ mode is off.
///
/// The detail page marks each title it loads ([mark]); every chapter open
/// (detail, history, downloads, the reader's next chapter) and every
/// download asks [allow] first. With 18+ off that asks the 18+ question:
/// Yes asks the phone's own lock and, once it confirms the viewer, turns the
/// mode on and goes ahead; No, or a refused unlock, stops. Marks persist, so
/// a title seen once stays closed from history and downloads too.
class MangaAdultGate {
  MangaAdultGate._(this._read, this._write, this._ask);

  /// In memory only, with [ask] in place of the 18+ sheet (tests).
  factory MangaAdultGate.memory({required Future<bool> Function() ask}) {
    final box = <String, Object?>{};
    return MangaAdultGate._((k) => box[k], (k, v) => box[k] = v, ask);
  }

  static const storageKey = 'mangaAdultSlugs';

  static MangaAdultGate? _instance;
  static MangaAdultGate get instance => _instance ??= MangaAdultGate._(
        (k) {
          try {
            return GetStorage().read(k);
          } catch (_) {
            return null;
          }
        },
        (k, v) {
          try {
            GetStorage().write(k, v);
          } catch (_) {}
        },
        _askWithSheet,
      );

  /// Replaces [instance] in tests; null goes back to the stored one.
  static set debugInstance(MangaAdultGate? g) => _instance = g;

  final Object? Function(String) _read;
  final void Function(String, Object?) _write;
  final Future<bool> Function() _ask;

  /// The 18+ flag to follow; the app's own when null.
  AdultMode? mode;
  AdultMode get _mode => mode ?? AdultMode.instance;

  /// The phone's lock prompt; the system one when null (tests replace it).
  AdultUnlock? unlock;

  Set<String>? _slugs;
  Set<String> get _set => _slugs ??= {
        for (final s in (_read(storageKey) as List?) ?? const []) s.toString()
      };

  bool isAdult(String slug) => slug.isNotEmpty && _set.contains(slug);

  void mark(String slug, {required bool adult}) {
    if (slug.isEmpty) return;
    final changed = adult ? _set.add(slug) : _set.remove(slug);
    if (changed) _write(storageKey, _set.toList());
  }

  /// Adult and 18+ mode is off.
  bool blocks(String slug) => isAdult(slug) && !_mode.isOn;

  /// Whether 18+ mode is on: no title is closed then, known or not.
  bool get modeOn => _mode.isOn;

  /// True when [slug] may be read or downloaded now; asks first if needed.
  Future<bool> allow(String slug) async {
    if (!blocks(slug)) return true;
    final yes = await _ask();
    if (!yes) return false;
    // Yes is a request: the mode comes on only if the phone confirms the
    // viewer, and the title stays closed otherwise.
    return requestUnlock(null);
  }

  /// Asks the phone's own lock to turn 18+ mode on, for a viewer who has
  /// already said they want it (the 18+ question's Yes, "Unlock 18+" on a
  /// locked comment thread). True when the mode is on afterwards. [context]
  /// is where a "set a screen lock first" sheet is drawn.
  Future<bool> requestUnlock(BuildContext? context) =>
      requestAdultModeOn(context, mode: mode, unlock: unlock);

  static Future<bool> _askWithSheet() async {
    final ctx = Get.overlayContext ?? Get.context;
    if (ctx == null || !ctx.mounted) return false;
    return askAdultModeQuestion(ctx);
  }
}
