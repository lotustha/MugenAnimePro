import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';

/// Which catalogue(s) the home screen shows.
enum LanguageFilter {
  all('All'),
  subDub('Sub/Dub'),
  hindi('Hindi');

  const LanguageFilter(this.label);
  final String label;

  /// Whether items from catalogue [id] pass this filter.
  bool allows(CatalogueId id) => switch (this) {
        LanguageFilter.all => true,
        LanguageFilter.subDub => id == CatalogueId.anikoto,
        LanguageFilter.hindi => id == CatalogueId.hindi,
      };
}

/// What the Hindi switch lets through: both catalogues, or Sub/Dub only.
LanguageFilter switchFilter({required bool showHindi}) =>
    showHindi ? LanguageFilter.all : LanguageFilter.subDub;

/// The filter a page applies: the chip, narrowed to Sub/Dub while the Hindi
/// switch is off.
LanguageFilter effectiveFilter(LanguageFilter chip,
        {required bool showHindi}) =>
    showHindi ? chip : LanguageFilter.subDub;

/// The chip drawn as selected. With Hindi off a Hindi chip kept from before
/// is drawn as All, since Hindi titles are not shown.
LanguageFilter shownChip(LanguageFilter chip, {required bool showHindi}) =>
    !showHindi && chip == LanguageFilter.hindi ? LanguageFilter.all : chip;

/// The persisted home language filter. Replaces the old global language mode:
/// it only narrows what is shown, it never decides which API an item uses.
///
/// The chip is a temporary narrowing on top of the Hindi switch
/// ([PreferredLanguage.showHindi]): with the switch off every page sees
/// Sub/Dub only ([effective]), whatever chip is stored.
class HomeFilter extends GetxService {
  HomeFilter({GetStorage? box, PreferredLanguage? language})
      : _box = box ?? GetStorage(),
        // An injected box (tests) gets its own switch over the same box; the
        // app's default box shares the app-wide instance, so its ticks reach
        // every Obx reading [hindiOn].
        _language = language ??
            (box == null
                ? PreferredLanguage.instance
                : PreferredLanguage(
                    read: (k) => box.read(k),
                    write: (k, v) => box.write(k, v),
                    remove: (k) => box.remove(k),
                  )) {
    final stored = _box.read<String>(_key);
    filter.value = LanguageFilter.values
        .firstWhere((f) => f.name == stored, orElse: () => LanguageFilter.all);
  }

  static const _key = 'homeLanguageFilter';

  final GetStorage _box;
  final PreferredLanguage _language;

  /// The Hindi switch's store this filter follows.
  PreferredLanguage get language => _language;

  /// The chip the viewer picked, kept across launches. Pages read
  /// [effective], which also follows the Hindi switch.
  final Rx<LanguageFilter> filter = LanguageFilter.all.obs;

  void set(LanguageFilter f) {
    filter.value = f;
    _box.write(_key, f.name);
  }

  /// The Hindi switch. Reading it inside an Obx follows its changes.
  bool get hindiOn {
    _language.changes.value;
    return _language.showHindi;
  }

  /// The filter in force: the chip, or Sub/Dub only while Hindi is off.
  LanguageFilter get effective =>
      effectiveFilter(filter.value, showHindi: hindiOn);

  /// The chip to draw as selected (see [shownChip]).
  LanguageFilter get shown => shownChip(filter.value, showHindi: hindiOn);

  bool get showsHindi => effective != LanguageFilter.subDub;
  bool get showsSubDub => effective != LanguageFilter.hindi;
}
