import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';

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

/// The persisted home language filter. Replaces the old global language mode:
/// it only narrows what is shown, it never decides which API an item uses.
class HomeFilter extends GetxService {
  HomeFilter({GetStorage? box}) : _box = box ?? GetStorage() {
    final stored = _box.read<String>(_key);
    filter.value = LanguageFilter.values
        .firstWhere((f) => f.name == stored, orElse: () => LanguageFilter.all);
  }

  static const _key = 'homeLanguageFilter';

  final GetStorage _box;
  final Rx<LanguageFilter> filter = LanguageFilter.all.obs;

  void set(LanguageFilter f) {
    filter.value = f;
    _box.write(_key, f.name);
  }

  bool get showsHindi => filter.value != LanguageFilter.subDub;
  bool get showsSubDub => filter.value != LanguageFilter.hindi;
}
