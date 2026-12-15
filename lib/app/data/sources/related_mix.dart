import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// "More like this" across both catalogues: a Hindi title also offers its
/// Sub/Dub counterpart and that one's recommendations, and the other way
/// round. Everything here is pure, so it is tested without a network.

/// A title as a search query: no bracketed notes ("(TV ver.)", "(Hindi
/// Dub)"), no trailing "Hindi"/"Dub" tags, no season suffix.
String relatedQuery(String title) {
  var t = title.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ');
  t = t.replaceAll(
      RegExp(r'\b(hindi|dub(bed)?|sub(bed)?|season\s*\d+|s\d+)\b',
          caseSensitive: false),
      ' ');
  t = t.replaceAll(RegExp(r'[:\-–|]+\s*$'), ' ');
  return t.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Lowercase letters and digits only: "Overflow (TV ver.)" and "Overflow"
/// compare equal once the notes are gone.
String relatedKey(String title) =>
    relatedQuery(title).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// The search hit that is this same show, or null. Exact key first, then a
/// hit whose key starts with ours (a longer official name), never a loose
/// contains -- a wrong counterpart is worse than none.
SmallAnimeDetail? pickCounterpart(String title, List<SmallAnimeDetail> hits) {
  final key = relatedKey(title);
  if (key.length < 3) return null;
  for (final h in hits) {
    if (relatedKey(h.title) == key) return h;
  }
  for (final h in hits) {
    final k = relatedKey(h.title);
    if (k.startsWith(key) && k.length - key.length <= 12) return h;
  }
  return null;
}

/// [own] and [other] alternated (own first), without the page's own title
/// and without repeats, at most [max] titles.
List<SmallAnimeDetail> mixRelated(
  List<SmallAnimeDetail> own,
  List<SmallAnimeDetail> other, {
  required String selfDetailUrl,
  int max = 24,
}) {
  final seen = <String>{selfDetailUrl};
  final out = <SmallAnimeDetail>[];
  void take(SmallAnimeDetail item) {
    if (out.length >= max || !seen.add(item.detailUrl)) return;
    out.add(item);
  }

  final n = own.length > other.length ? own.length : other.length;
  for (var i = 0; i < n; i++) {
    if (i < own.length) take(own[i]);
    if (i < other.length) take(other[i]);
  }
  return out;
}

/// The other catalogue's side of "More like this" for [title]: its version of
/// the show first, then that version's recommendations. Empty when the other
/// catalogue has no such show or anything fails -- this is extra, never a
/// reason for the page to show an error.
Future<List<SmallAnimeDetail>> otherCatalogueRelated(
    CatalogueSource other, String title) async {
  try {
    final query = relatedQuery(title);
    if (query.length < 3) return const [];
    final hits = await other.search(query, page: 1);
    final match = pickCounterpart(title, hits);
    if (match == null) return const [];
    final bundle = await other.details(match.detailUrl);
    return [match, ...bundle.recommended];
  } catch (_) {
    return const [];
  }
}
