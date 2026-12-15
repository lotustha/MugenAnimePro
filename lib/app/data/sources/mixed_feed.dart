import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// a0, b0, a1, b1 ... then the rest of the longer list, cut to [max].
List<T> alternate<T>(List<T> a, List<T> b, {int? max}) {
  final out = <T>[];
  final n = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    if (i < a.length) out.add(a[i]);
    if (i < b.length) out.add(b[i]);
  }
  return max != null && out.length > max ? out.sublist(0, max) : out;
}

final _nonAlnum = RegExp(r'[^a-z0-9]+');
final _noiseWords = RegExp(r'\b(season|part)\b');
final _spaces = RegExp(r'\s+');

/// Key for deciding two catalogues' titles are the same show.
String normaliseTitle(String title) => title
    .toLowerCase()
    .replaceAll(_nonAlnum, ' ')
    .replaceAll(_noiseWords, ' ')
    .replaceAll(_spaces, ' ')
    .trim();

/// The catalogue an item belongs to; untagged (NooN-era) items are resolved
/// by the shape of their detail URL.
CatalogueId catalogueOfItem(SmallAnimeDetail item) => item.sourceId;

/// One poster on the mixed Home: a show, possibly available in both catalogues.
class MixedCard {
  const MixedCard(this.primary, [this.other]);

  final SmallAnimeDetail primary;
  final SmallAnimeDetail? other;

  bool get isDual => other != null;

  Set<CatalogueId> get languages => {
        catalogueOfItem(primary),
        if (other != null) catalogueOfItem(other!),
      };
}

/// Merges the same show from the two catalogues into one card. The first
/// occurrence keeps its position; same-catalogue repeats are dropped.
List<MixedCard> dedupeDual(List<SmallAnimeDetail> items) {
  // Titles that normalise to nothing (all punctuation / non-ASCII) cannot be
  // compared, so each stays its own card: a wrong merge is worse than a repeat.
  var blank = 0;
  final order = <String>[];
  final primaries = <String, SmallAnimeDetail>{};
  final others = <String, SmallAnimeDetail>{};
  for (final it in items) {
    var key = normaliseTitle(it.title);
    if (key.isEmpty) key = '#blank${blank++}';
    final first = primaries[key];
    if (first == null) {
      primaries[key] = it;
      order.add(key);
    } else if (others[key] == null &&
        catalogueOfItem(first) != catalogueOfItem(it)) {
      others[key] = it;
    }
  }
  return [for (final k in order) MixedCard(primaries[k]!, others[k])];
}

List<SmallAnimeDetail> filterItems(
        List<SmallAnimeDetail> items, LanguageFilter f) =>
    items.where((i) => f.allows(catalogueOfItem(i))).toList();
