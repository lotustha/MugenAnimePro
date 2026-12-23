import 'package:get/get.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/hindi_anime_source.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// Which catalogue a stored `detailUrl` belongs to when no tag travelled
/// with it (party rooms, deep links, comments, NooN-era favourites).
///
/// Hindi paths are site-relative and always start with `/`
/// (`/series/solo-leveling/`); anikoto ids never do
/// (`solo-leveling-9ebd7`). Empty is Hindi, the source that existed first.
CatalogueId catalogueIdOf(String detailUrl) {
  final u = detailUrl.trim();
  if (u.isEmpty || u.startsWith('/') || u.startsWith('http')) {
    return CatalogueId.hindi;
  }
  return CatalogueId.anikoto;
}

/// The one place that knows there are two catalogues.
///
/// Resolves the source for a catalogue id or for any stored item (My List,
/// history, downloads, a party's episode).
class Catalogue extends GetxService {
  Catalogue({ApiServiceProvider? api, AnikotoSource? anikoto})
      : _api = api,
        _anikotoOverride = anikoto;

  final ApiServiceProvider? _api;
  final AnikotoSource? _anikotoOverride;
  late final HindiAnimeSource _hindi;
  late final AnikotoSource _anikoto;

  @override
  void onInit() {
    super.onInit();
    final api = _api ?? Get.find<ApiServiceProvider>();
    _hindi = HindiAnimeSource(api);
    _anikoto =
        _anikotoOverride ?? AnikotoSource(baseUrl: api.serverConfig.anikotoApi);
  }

  CatalogueSource sourceById(CatalogueId id) =>
      id == CatalogueId.anikoto ? _anikoto : _hindi;

  /// The catalogue an item came from -- its tag first, its id's shape when
  /// the tag never travelled with it.
  CatalogueSource sourceFor(SmallAnimeDetail item) =>
      sourceById(item.source.isNotEmpty
          ? CatalogueId.fromKey(item.source)
          : catalogueIdOf(item.detailUrl));

  CatalogueSource sourceForDetailUrl(String detailUrl) =>
      sourceById(catalogueIdOf(detailUrl));
}
