import 'package:suraj_anime/app/data/manga/manga_models.dart';
// Client-side manga recommendations: genre searches seeded from what the
// viewer reads. No dedicated server endpoint — everything is built from
// `/manga/search?genre=…`, `/manga/continue`, `/manga/history`, `/readlist`
// and title details.

/// Cards per recommendation row.
const mangaRecLimit = 15;

/// A row with fewer cards than this (after exclusions) is hidden.
const mangaRecMinCards = 3;

/// Recent titles whose genres feed the "More in `Genre`" frequency count.
const mangaRecGenreSampleSize = 10;

// ---- pure helpers (unit-tested) -------------------------------------------

/// Title key for matching the same series across slug schemes: lowercase,
/// letters and digits only ("Frieren: Beyond Journey's End" becomes
/// "frierenbeyondjourneysend"). Empty when there are no letters/digits.
String normalizeMangaTitle(String title) => title
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

/// Drops cards whose slug or id is in [exclude] (or whose
/// [normalizeMangaTitle] is in [excludeTitles]), de-duplicates by slug
/// (first wins) and caps the result at [limit].
List<MangaCard> excludeAndDedupe(
  Iterable<MangaCard> results,
  Set<String> exclude, {
  Set<String> excludeTitles = const {},
  int limit = mangaRecLimit,
}) {
  final seen = <String>{};
  final out = <MangaCard>[];
  for (final c in results) {
    if (out.length >= limit) break;
    final slug = c.slug.trim();
    if (slug.isEmpty) continue;
    if (exclude.contains(slug) ||
        (c.id.isNotEmpty && exclude.contains(c.id))) {
      continue;
    }
    if (excludeTitles.isNotEmpty) {
      final t = normalizeMangaTitle(c.title);
      if (t.isNotEmpty && excludeTitles.contains(t)) continue;
    }
    if (!seen.add(slug)) continue;
    out.add(c);
  }
  return out;
}

/// The first [n] distinct non-empty genres (case-insensitive), trimmed —
/// the seed for a genre search.
List<String> pickSeedGenres(Iterable<String> genres, {int n = 2}) {
  final seen = <String>{};
  final out = <String>[];
  for (final g in genres) {
    final t = g.trim();
    if (t.isEmpty || !seen.add(t.toLowerCase())) continue;
    out.add(t);
    if (out.length >= n) break;
  }
  return out;
}

/// Genre → count across titles (each title counts a genre at most once).
/// Keys use the casing of the first occurrence; matching is
/// case-insensitive. Insertion order follows first appearance.
Map<String, int> genreFrequency(Iterable<Iterable<String>> perTitleGenres) {
  final display = <String, String>{}; // lower → display
  final counts = <String, int>{}; // lower → count
  for (final title in perTitleGenres) {
    final once = <String>{};
    for (final g in title) {
      final t = g.trim();
      if (t.isEmpty) continue;
      final k = t.toLowerCase();
      if (!once.add(k)) continue;
      display.putIfAbsent(k, () => t);
      counts[k] = (counts[k] ?? 0) + 1;
    }
  }
  return {for (final e in counts.entries) display[e.key]!: e.value};
}

/// Most frequent genre; ties go to the one that appeared first (titles are
/// passed most-recent first). Null when there's no genre data.
String? topGenre(Iterable<Iterable<String>> perTitleGenres) {
  String? best;
  var bestCount = 0;
  genreFrequency(perTitleGenres).forEach((g, c) {
    if (c > bestCount) {
      best = g;
      bestCount = c;
    }
  });
  return best;
}

/// Cache key for a genre set: sorted, comma-joined (matches how
/// [MangaSearchQuery] normalises genres, so the same set is one entry).
String genreSeedKey(Iterable<String> genres) =>
    ([for (final g in genres) g.trim()]..removeWhere((g) => g.isEmpty)..sort())
        .join(',');

/// Recent slugs, most recent first, de-duplicated: continue, then history,
/// then readlist.
List<String> recentSlugs({
  Iterable<MangaContinueEntry> continueEntries = const [],
  Iterable<MangaContinueEntry> history = const [],
  Iterable<ReadlistEntry> readlist = const [],
  int limit = mangaRecGenreSampleSize,
}) {
  final seen = <String>{};
  final out = <String>[];
  for (final s in [
    for (final e in continueEntries) e.slug,
    for (final e in history) e.slug,
    for (final e in readlist) e.mangaId,
  ]) {
    final t = s.trim();
    if (t.isEmpty || !seen.add(t)) continue;
    out.add(t);
    if (out.length >= limit) break;
  }
  return out;
}

/// What the viewer has already read / saved: slugs (raw, plus the canonical
/// ids their details resolved to) and normalised titles. The title keys
/// catch the same series saved under a different slug.
class MangaRecExclude {
  final Set<String> slugs;
  final Set<String> titles;
  const MangaRecExclude({this.slugs = const {}, this.titles = const {}});

  /// Builds the exclusion from the viewer's lists; [canonicalSlugs] are the
  /// ids details resolved to.
  factory MangaRecExclude.from({
    Iterable<MangaContinueEntry> continueEntries = const [],
    Iterable<MangaContinueEntry> history = const [],
    Iterable<ReadlistEntry> readlist = const [],
    Iterable<String?> canonicalSlugs = const [],
  }) {
    final slugs = <String>{
      for (final e in continueEntries) e.slug.trim(),
      for (final e in history) e.slug.trim(),
      for (final e in readlist) e.mangaId.trim(),
      for (final s in canonicalSlugs)
        if (s != null) s.trim(),
    }..removeWhere((s) => s.isEmpty);
    final titles = <String>{
      for (final e in continueEntries) normalizeMangaTitle(e.title),
      for (final e in history) normalizeMangaTitle(e.title),
      for (final e in readlist) normalizeMangaTitle(e.title),
    }..removeWhere((t) => t.isEmpty);
    return MangaRecExclude(slugs: slugs, titles: titles);
  }

  /// [excludeAndDedupe] against this exclusion plus [extraSlugs].
  List<MangaCard> apply(Iterable<MangaCard> results,
          [Iterable<String> extraSlugs = const []]) =>
      excludeAndDedupe(results, {...slugs, ...extraSlugs},
          excludeTitles: titles);
}

/// One of the viewer's recent titles with its genres and, when its detail
/// was fetched, the canonical id it resolves to.
class MangaRecRecent {
  final String slug;
  final List<String> genres;
  final String? canonicalSlug;
  const MangaRecRecent(
      {required this.slug, this.genres = const [], this.canonicalSlug});
}

/// Seed for "Because you read `Title`".
class MangaRecSeed {
  final String slug;

  /// The server's canonical id for the seed title when it differs
  /// from [slug] — excluded too, so the title can't recommend itself.
  final String? canonicalSlug;
  final String title;
  final List<String> genres;
  const MangaRecSeed({
    required this.slug,
    this.canonicalSlug,
    required this.title,
    required this.genres,
  });

  Set<String> get slugs => {slug, if (canonicalSlug != null) canonicalSlug!};
}

