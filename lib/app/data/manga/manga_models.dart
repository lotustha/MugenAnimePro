// Manga models, parsed from Suraj's own `/manga/*` endpoints (index.php +
// manga_scraper.php + manga_user.php). Ported from mugen_app's
// `lib/models/manga.dart`; the PHP answers with the same field names, so the
// tolerant parsers are kept nearly verbatim.

import 'package:suraj_anime/app/data/manga/manga_adult.dart';

String _s(dynamic v) => v?.toString() ?? '';
int? _intN(dynamic v) =>
    v is int ? v : (v is num ? v.toInt() : int.tryParse(_s(v)));
int _int(dynamic v) => _intN(v) ?? 0;
String? _sN(dynamic v) {
  final s = _s(v).trim();
  return s.isEmpty || s == 'null' ? null : s;
}

/// "12" for 12 / 12.0 / "12"; "12.5" kept as-is; '' for null.
String _numText(dynamic v) {
  if (v == null) return '';
  final n = v is num ? v.toDouble() : double.tryParse(_s(v));
  if (n == null) return _s(v);
  return n == n.truncateToDouble() ? '${n.toInt()}' : '$n';
}

/// The newest chapter a list card advertises ("Latest updates" rows).
class MangaLatestChapter {
  final String id;

  /// As the server sends it ("112", "115.5"); empty when unnumbered.
  final String number;
  final String title;
  const MangaLatestChapter(
      {required this.id, this.number = '', this.title = ''});

  static MangaLatestChapter? fromJson(dynamic j) {
    if (j is! Map) return null;
    final id = _s(j['id'] ?? j['chapterId']);
    final number = _numText(j['number'] ?? j['chapterNumber']);
    if (id.isEmpty && number.isEmpty) return null;
    return MangaLatestChapter(id: id, number: number, title: _s(j['title']));
  }

  Map<String, dynamic> toJson() => {'id': id, 'number': number, 'title': title};

  /// "Ch 112", else the title, else empty.
  String get label =>
      number.isNotEmpty ? 'Ch $number' : (title.isNotEmpty ? title : '');
}

class MangaCard {
  final String id;
  final String slug;
  final String title;
  final String thumbnail;
  final String status;

  /// "manga" / "manhwa" / "manhua" / … — null when the source has none.
  final String? type;
  final int? year;
  final MangaLatestChapter? latestChapter;

  MangaCard({
    required this.id,
    required this.slug,
    required this.title,
    required this.thumbnail,
    required this.status,
    this.type,
    this.year,
    this.latestChapter,
  });

  factory MangaCard.fromJson(Map j) {
    final slug = _s(j['slug']);
    final id = _s(j['_id'] ?? j['id']);
    return MangaCard(
      id: id.isEmpty ? slug : id,
      slug: slug.isEmpty ? id : slug,
      title: _s(j['title']),
      thumbnail: _s(j['thumbnail']),
      status: _s(j['status']),
      type: _sN(j['type']),
      year: _intN(j['year']),
      latestChapter: MangaLatestChapter.fromJson(j['latestChapter']),
    );
  }

  /// Round-trips through [MangaCard.fromJson] (the phone-side home cache).
  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'title': title,
        'thumbnail': thumbnail,
        'status': status,
        if (type != null) 'type': type,
        if (year != null) 'year': year,
        if (latestChapter != null) 'latestChapter': latestChapter!.toJson(),
      };

  static List<MangaCard> list(dynamic v) {
    final arr = v is Map ? (v['data'] ?? v['results'] ?? v['manga']) : v;
    return arr is List
        ? arr
            .whereType<Map>()
            .map((e) => MangaCard.fromJson(e))
            .where((c) => c.slug.isNotEmpty)
            .toList()
        : const [];
  }
}

/// One page of a paged list plus whether another page exists.
class MangaPage<T> {
  final List<T> items;
  final bool hasNextPage;
  const MangaPage(this.items, {required this.hasNextPage});

  /// `hasNextPage` (top level), else `pagination.{current_page,last_page}`,
  /// else "a non-empty page might have a successor" (an empty page ends it).
  static bool hasNextOf(dynamic d, int itemCount) {
    if (itemCount == 0) return false;
    if (d is Map) {
      final h = d['hasNextPage'] ?? d['hasNext'];
      if (h is bool) return h;
      final p = d['pagination'];
      if (p is Map) {
        final cur = _intN(p['current_page'] ?? p['page']);
        final last = _intN(p['last_page'] ?? p['totalPages']);
        if (cur != null && last != null && last > 0) return cur < last;
      }
    }
    return true;
  }

  static MangaPage<MangaCard> cards(dynamic d) {
    final items = MangaCard.list(d);
    return MangaPage(items, hasNextPage: hasNextOf(d, items.length));
  }
}

/// `GET /manga/home` — the two curated rows.
class MangaHomeData {
  final List<MangaCard> trending;
  final List<MangaCard> recent;
  const MangaHomeData({this.trending = const [], this.recent = const []});

  factory MangaHomeData.fromJson(dynamic d) {
    if (d is! Map) return MangaHomeData(trending: MangaCard.list(d));
    final trending = MangaCard.list(d['trending']);
    final recent = MangaCard.list(d['recent']);
    // An older shape carried only the flattened `data` list.
    if (trending.isEmpty && recent.isEmpty) {
      return MangaHomeData(trending: MangaCard.list(d['data']));
    }
    return MangaHomeData(trending: trending, recent: recent);
  }

  bool get isEmpty => trending.isEmpty && recent.isEmpty;

  Map<String, dynamic> toJson() => {
        'trending': [for (final c in trending) c.toJson()],
        'recent': [for (final c in recent) c.toJson()],
      };
}

/// Reading streak (`GET /manga/streak`, and inside a progress response).
class MangaStreak {
  final int current;
  final int best;
  final bool todayDone;
  final int totalChaptersRead;
  const MangaStreak({
    this.current = 0,
    this.best = 0,
    this.todayDone = false,
    this.totalChaptersRead = 0,
  });

  static MangaStreak? fromJson(dynamic j) {
    if (j is! Map) return null;
    return MangaStreak(
      current: _int(j['current']),
      best: _int(j['best']),
      todayDone: j['todayDone'] == true,
      totalChaptersRead: _int(j['totalChaptersRead']),
    );
  }
}

/// `POST /manga/progress` response.
class MangaProgressResult {
  /// The canonical (`mp-…`) slug the server filed this under; local state
  /// keyed by an older slug is re-keyed to it. Null on older servers.
  final String? slug;
  final bool chapterRead;
  final int xpAwarded;
  final MangaStreak? streak;
  const MangaProgressResult(
      {this.slug, this.chapterRead = false, this.xpAwarded = 0, this.streak});

  factory MangaProgressResult.fromJson(dynamic j) {
    if (j is! Map) return const MangaProgressResult();
    return MangaProgressResult(
      slug: _sN(j['slug']),
      chapterRead: j['chapterRead'] == true,
      xpAwarded: _int(j['xpAwarded']),
      streak: MangaStreak.fromJson(j['streak']),
    );
  }

  /// "+2 XP · 🔥 3-day streak", or null when nothing was earned.
  String? get toast {
    if (xpAwarded <= 0) return null;
    final s = streak?.current ?? 0;
    return s > 0 ? '+$xpAwarded XP · 🔥 $s-day streak' : '+$xpAwarded XP';
  }
}

/// A "where I left off" row (`/manga/continue`, `/manga/history`).
class MangaContinueEntry {
  final String slug;
  final String title;
  final String thumbnail;
  final String chapterId;
  final String chapterNumber;

  /// 0-based page index the reader was on (the server stores 0-based).
  final int page;
  final int totalPages;
  final DateTime? updatedAt;

  const MangaContinueEntry({
    required this.slug,
    required this.title,
    required this.thumbnail,
    required this.chapterId,
    this.chapterNumber = '',
    this.page = 0,
    this.totalPages = 0,
    this.updatedAt,
  });

  factory MangaContinueEntry.fromJson(Map j) => MangaContinueEntry(
        slug: _s(j['slug'] ?? j['mangaId']),
        title: _s(j['title']),
        thumbnail: _s(j['thumbnail']),
        chapterId: _s(j['chapterId']),
        chapterNumber: _numText(j['chapterNumber']),
        page: _int(j['page']),
        totalPages: _int(j['totalPages']),
        updatedAt: DateTime.tryParse(_s(j['updatedAt'])),
      );

  /// The server's JSON shape, so a locally kept (signed-out) history reads
  /// back through [fromJson].
  Map<String, dynamic> toJson() => {
        'slug': slug,
        'title': title,
        'thumbnail': thumbnail,
        'chapterId': chapterId,
        'chapterNumber': chapterNumber,
        'page': page,
        'totalPages': totalPages,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  static List<MangaContinueEntry> list(dynamic v) {
    final arr = v is Map ? (v['data'] ?? v['entries']) : v;
    return arr is List
        ? arr
            .whereType<Map>()
            .map(MangaContinueEntry.fromJson)
            .where((e) => e.slug.isNotEmpty)
            .toList()
        : const [];
  }

  /// "Ch 12", or "Continue" when the number is unknown. Upstream sends 0 for
  /// "no number", which is as unknown as an empty one.
  String get chapterLabel => chapterNumber.isEmpty || chapterNumber == '0'
      ? 'Continue'
      : 'Ch $chapterNumber';

  /// "Ch 12 · p 5/20" (shown 1-based).
  String get positionLabel {
    final shown = page + 1;
    if (page <= 0 && totalPages <= 0) return chapterLabel;
    return totalPages > 0
        ? '$chapterLabel · p $shown/$totalPages'
        : '$chapterLabel · p $shown';
  }

  /// 0..1 through the chapter, for a progress bar.
  double get fraction => totalPages > 0
      ? ((page + 1) / totalPages).clamp(0.0, 1.0).toDouble()
      : 0.0;
}

/// Last position inside one title (`GET /manga/reads` → `last`).
class MangaReadPosition {
  final String chapterId;

  /// 0-based page index (the server's convention).
  final int page;
  final int totalPages;
  const MangaReadPosition(
      {required this.chapterId, this.page = 0, this.totalPages = 0});

  static MangaReadPosition? fromJson(dynamic j) {
    if (j is! Map) return null;
    final id = _s(j['chapterId']);
    if (id.isEmpty) return null;
    return MangaReadPosition(
        chapterId: id,
        page: _int(j['page']),
        totalPages: _int(j['totalPages']));
  }

  Map<String, dynamic> toJson() =>
      {'chapterId': chapterId, 'page': page, 'totalPages': totalPages};
}

/// `GET /manga/reads?slug=` — which chapters the viewer finished, and where
/// they stopped.
class MangaReads {
  final Set<String> chapterIds;
  final MangaReadPosition? last;
  const MangaReads({this.chapterIds = const {}, this.last});

  factory MangaReads.fromJson(dynamic j) {
    if (j is! Map) return const MangaReads();
    final ids = j['chapterIds'];
    return MangaReads(
      chapterIds: ids is List
          ? ids.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet()
          : const {},
      last: MangaReadPosition.fromJson(j['last']),
    );
  }
}

/// Browse/search filter set. Value-equal so it can key a cache or a controller tag.
class MangaSearchQuery {
  final String q;
  final String? type;
  final String? status;

  /// Sorted, so two selections in a different order are the same query.
  final List<String> genres;

  MangaSearchQuery({
    this.q = '',
    this.type,
    this.status,
    List<String> genres = const [],
  }) : genres = ([...genres]..sort());

  bool get hasFilters =>
      (type?.isNotEmpty ?? false) ||
      (status?.isNotEmpty ?? false) ||
      genres.isNotEmpty;

  /// The server 400s on an empty `q` with no filter.
  bool get isRunnable => q.trim().isNotEmpty || hasFilters;

  int get filterCount =>
      (type?.isNotEmpty ?? false ? 1 : 0) +
      (status?.isNotEmpty ?? false ? 1 : 0) +
      genres.length;

  MangaSearchQuery copyWith({
    String? q,
    String? Function()? type,
    String? Function()? status,
    List<String>? genres,
  }) =>
      MangaSearchQuery(
        q: q ?? this.q,
        type: type != null ? type() : this.type,
        status: status != null ? status() : this.status,
        genres: genres ?? this.genres,
      );

  Map<String, dynamic> toQuery() => {
        'q': q.trim(),
        if (type?.isNotEmpty ?? false) 'type': type,
        if (status?.isNotEmpty ?? false) 'status': status,
        if (genres.isNotEmpty) 'genre': genres.join(','),
      };

  @override
  bool operator ==(Object other) =>
      other is MangaSearchQuery &&
      other.q.trim() == q.trim() &&
      other.type == type &&
      other.status == status &&
      other.genres.join('\u0000') == genres.join('\u0000');

  @override
  int get hashCode =>
      Object.hash(q.trim(), type, status, genres.join('\u0000'));
}

class MangaChapter {
  final String id;
  final String title;

  /// Numeric chapter number (`number_float`, else parsed from `number`), for
  /// ordering and the "Ch N" labels. Null for oneshots and unnumbered extras.
  final double? number;

  /// Release date of the picked translation, when upstream sends one.
  final DateTime? date;

  /// Page count of the picked translation, when upstream sends one.
  final int? pages;

  /// Free to read for everyone (`free: true` on the chapter — every title's
  /// first chapters). Absent means it follows the usual paywall.
  final bool free;

  MangaChapter(this.id, this.title,
      {this.number, this.date, this.pages, this.free = false});

  /// mangaball chapters carry per-language `translations`, each with its own
  /// `id_chapter` (the id the reader needs). Prefer English, else the first.
  factory MangaChapter.fromJson(Map j) {
    final number = _s(j['number'] ?? j['number_float']);
    final translations = (j['translations'] as List?) ?? const [];
    Map? pick;
    for (final t in translations) {
      if (t is Map && _s(t['language']).toLowerCase().startsWith('en')) {
        pick = t;
        break;
      }
    }
    pick ??= translations.isNotEmpty && translations.first is Map
        ? translations.first as Map
        : null;
    final id = pick != null
        ? _s(pick['id_chapter'] ?? pick['id'])
        : _s(j['id'] ?? j['_id'] ?? j['chapterId'] ?? j['slug']);
    final title = number.isNotEmpty
        ? 'Chapter $number'
        : _s(j['title'] ?? (pick?['name']) ?? 'Chapter');
    final nf = j['number_float'];
    final pg = pick?['pages'];
    return MangaChapter(
      id,
      title,
      number: nf is num ? nf.toDouble() : double.tryParse(number),
      date: DateTime.tryParse(_s(pick?['date'] ?? j['date'])),
      pages: pg is int ? pg : int.tryParse(_s(pg)),
      free: j['free'] == true,
    );
  }
}

class MangaDetail {
  final String title;

  /// Native-script / alternate title (`title_alter`); empty when absent.
  final String altTitle;
  final String thumbnail;
  final String status;
  final List<String> genres;
  final List<MangaChapter> chapters;

  /// Set by the server when upstream HAS chapters but none are readable here
  /// (licensed titles publish externally-hosted chapters we can't serve), so
  /// the UI can explain an empty list instead of rendering a blank page.
  final String? unavailableReason;

  /// Synopsis; empty when the source has none.
  final String description;
  final String? type;
  final int? year;

  /// The id this title should be stored / linked under from now on
  /// (`mp-…`). Null when the server didn't send one.
  final String? canonicalSlug;

  /// 18+: the server's flag, else [mangaLooksAdult] on the title, the
  /// description and the genres. The detail page warns, and with 18+ mode
  /// off chapters neither open nor download.
  final bool isAdult;

  MangaDetail({
    required this.title,
    this.altTitle = '',
    required this.thumbnail,
    required this.status,
    required this.genres,
    required this.chapters,
    this.unavailableReason,
    this.description = '',
    this.type,
    this.year,
    this.canonicalSlug,
    this.isAdult = false,
  });

  factory MangaDetail.fromJson(Map j) {
    final rawCh = j['chapters'];
    // mangaball nests the chapter list under `chapters.all_chapters`; older
    // shapes are a bare list.
    final chList = rawCh is List
        ? rawCh
        : (rawCh is Map
            ? (rawCh['all_chapters'] as List? ?? const [])
            : const []);
    return MangaDetail(
      title: _s(j['title']),
      altTitle: _s(j['title_alter']),
      thumbnail: _s(j['thumbnail']),
      status: _s(j['status']),
      genres: (j['genres'] as List? ?? [])
          .map((e) => e is Map ? _s(e['name'] ?? e['title']) : e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      chapters:
          chList.whereType<Map>().map((e) => MangaChapter.fromJson(e)).toList(),
      unavailableReason:
          rawCh is Map ? rawCh['unavailable_reason']?.toString() : null,
      description: _s(j['description']).trim(),
      type: _sN(j['type']),
      year: _intN(j['year']),
      canonicalSlug: _sN(j['canonicalSlug']),
      isAdult: _truthy(j['isAdult'] ?? j['adult']) ||
          mangaLooksAdult(
            title: _s(j['title']),
            description: _s(j['description']),
            genres: [
              for (final e in (j['genres'] as List? ?? const []))
                e is Map ? _s(e['name'] ?? e['title']) : e.toString()
            ],
          ),
    );
  }
}

/// Progress payload for `POST /manga/progress`. [page] is a 0-based index
/// (the server's convention); [totalPages] a count. `MangaApi` adds the `uid`.
class MangaProgressUpdate {
  final String slug;
  final String chapterId;
  final double? chapterNumber;
  final int page;
  final int totalPages;
  final bool completed;
  final String? title;
  final String? thumbnail;

  const MangaProgressUpdate({
    required this.slug,
    required this.chapterId,
    this.chapterNumber,
    required this.page,
    required this.totalPages,
    this.completed = false,
    this.title,
    this.thumbnail,
  });

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'chapterId': chapterId,
        if (chapterNumber != null) 'chapterNumber': chapterNumber,
        'page': page,
        'totalPages': totalPages,
        if (completed) 'completed': true,
        if (title != null && title!.isNotEmpty) 'title': title,
        if (thumbnail != null && thumbnail!.isNotEmpty) 'thumbnail': thumbnail,
      };
}

bool _bool(dynamic v) => v == true || v == 1;

/// One title on the viewer's readlist (`GET /manga/readlist` → `entries`).
class ReadlistEntry {
  final String mangaId; // slug — opens the detail page
  final String title;
  final String thumbnail;
  final List<String> genres;
  final String status; // reading / completed / ...
  final int chaptersRead;
  final int totalChapters;
  final int? score;

  /// New-chapter pushes for this title. Defaults to on (the server's own
  /// default).
  final bool notify;

  ReadlistEntry({
    required this.mangaId,
    required this.title,
    required this.thumbnail,
    required this.genres,
    required this.status,
    required this.chaptersRead,
    required this.totalChapters,
    required this.score,
    this.notify = true,
  });

  factory ReadlistEntry.fromJson(Map j) => ReadlistEntry(
        mangaId: _s(j['mangaId'] ?? j['id']),
        title: _s(j['title']),
        thumbnail: _s(j['thumbnail']),
        genres: j['genres'] is List
            ? (j['genres'] as List).map((e) => e.toString()).toList()
            : const [],
        status: _s(j['status']),
        chaptersRead: _int(j['chaptersRead']),
        totalChapters: _int(j['totalChapters']),
        score: _intN(j['score']),
        notify: j['notify'] == null ? true : _bool(j['notify']),
      );

  /// The server's JSON shape, so a locally cached readlist reads back through
  /// [fromJson].
  Map<String, dynamic> toJson() => {
        'mangaId': mangaId,
        'title': title,
        'thumbnail': thumbnail,
        'genres': genres,
        'status': status,
        'chaptersRead': chaptersRead,
        'totalChapters': totalChapters,
        'score': score,
        'notify': notify,
      };

  /// Accepts the `{entries:[...]}` payload or a bare list.
  static List<ReadlistEntry> list(dynamic v) {
    final arr = v is Map ? v['entries'] : v;
    return arr is List
        ? arr
            .whereType<Map>()
            .map(ReadlistEntry.fromJson)
            .where((e) => e.mangaId.isNotEmpty)
            .toList()
        : const [];
  }
}

/// `true`, `1`, `"1"` or `"true"`.
bool _truthy(dynamic v) =>
    v == true || v == 1 || v == '1' || v.toString().toLowerCase() == 'true';
