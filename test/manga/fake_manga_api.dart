import 'dart:async';

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

/// An in-memory [MangaApi] for the manga home tests. Every call is logged;
/// nothing touches the network.
class FakeMangaApi extends MangaApi {
  FakeMangaApi() : super(dio: Dio(), uid: () => 'u1');

  MangaHomeData homeData = const MangaHomeData();
  bool homeFails = false;

  /// Popular page 1.
  List<MangaCard> popular = const [];
  bool popularHasNext = false;
  bool popularFails = false;

  /// Popular pages 2…n; a missing page is empty (ends the list).
  Map<int, List<MangaCard>> morePages = const {};

  /// Null = signed out / unsupported.
  List<MangaContinueEntry>? continueEntries;
  MangaStreak? streakData;
  List<String> genreList = const [];
  List<MangaContinueEntry> historyEntries = const [];
  List<ReadlistEntry> readlistEntries = const [];

  /// Slug → detail builder (may throw).
  MangaDetail Function(String slug)? detailFor;

  /// Holds detail() until completed: the page's loading state.
  Completer<void>? detailGate;

  /// Genre seed key (sorted, comma-joined) → results.
  Map<String, List<MangaCard>> searchByGenres = const {};

  /// Genre seed keys whose search throws.
  Set<String> failingSearches = {};

  /// `/manga/reads` answer (null = signed out / none).
  MangaReads? readsData;

  /// What readlist mutations answer (false / null = refused or signed out).
  bool readlistWriteOk = true;
  bool? notifyResult;

  /// Every readlist mutation, e.g. `status:slug:reading`, `remove:slug`,
  /// `score:slug:7`, `notify:slug:false`.
  final readlistCalls = <String>[];

  final popularCalls = <int>[];
  final deleted = <String>[];
  final detailCalls = <String>[];
  final searchCalls = <String>[];

  @override
  Future<MangaHomeData> home() async {
    if (homeFails) throw const MangaApiException(502, 'down');
    return homeData;
  }

  @override
  Future<MangaPage<MangaCard>> popularPage({int page = 1}) async {
    popularCalls.add(page);
    if (popularFails) throw const MangaApiException(502, 'down');
    if (page == 1) return MangaPage(popular, hasNextPage: popularHasNext);
    final items = morePages[page] ?? const <MangaCard>[];
    return MangaPage(items, hasNextPage: items.isNotEmpty);
  }

  @override
  Future<List<MangaContinueEntry>?> continueReading({int limit = 20}) async =>
      continueEntries;

  @override
  Future<MangaStreak?> streak() async => streakData;

  @override
  Future<List<String>> genres() async => genreList;

  @override
  Future<MangaPage<MangaContinueEntry>?> history({int page = 1}) async =>
      MangaPage(historyEntries, hasNextPage: false);

  @override
  Future<List<ReadlistEntry>?> readlist() async => readlistEntries;

  @override
  Future<MangaDetail> detail(String slug) async {
    detailCalls.add(slug);
    await detailGate?.future;
    final f = detailFor;
    if (f == null) throw const MangaApiException(404, 'no detail');
    return f(slug);
  }

  @override
  Future<MangaPage<MangaCard>> searchPage(MangaSearchQuery query,
      {int page = 1}) async {
    final key = query.genres.join(',');
    searchCalls.add(query.q.isNotEmpty ? query.q : key);
    if (failingSearches.contains(key)) {
      throw const MangaApiException(429, 'slow down');
    }
    return MangaPage(searchByGenres[key] ?? const [], hasNextPage: false);
  }

  @override
  Future<MangaReads?> reads(String slug) async => readsData;

  @override
  Future<bool> setReadlistStatus(String slug, String status,
      {String? title, String? thumbnail}) async {
    readlistCalls.add('status:$slug:$status');
    if (readlistWriteOk) {
      readlistEntries = [
        for (final e in readlistEntries)
          if (e.mangaId != slug) e,
        ReadlistEntry(
            mangaId: slug,
            title: title ?? slug,
            thumbnail: thumbnail ?? '',
            genres: const [],
            status: status,
            chaptersRead: 0,
            totalChapters: 0,
            score: null),
      ];
    }
    return readlistWriteOk;
  }

  @override
  Future<bool> removeFromReadlist(String slug) async {
    readlistCalls.add('remove:$slug');
    if (readlistWriteOk) {
      readlistEntries = [
        for (final e in readlistEntries)
          if (e.mangaId != slug) e,
      ];
    }
    return readlistWriteOk;
  }

  @override
  Future<bool> setReadlistScore(String slug, int? score) async {
    readlistCalls.add('score:$slug:$score');
    if (readlistWriteOk) {
      _update(slug, (e) => ReadlistEntry.fromJson({...e.toJson(), 'score': score}));
    }
    return readlistWriteOk;
  }

  void _update(String slug, ReadlistEntry Function(ReadlistEntry) f) =>
      readlistEntries = [
        for (final e in readlistEntries) e.mangaId == slug ? f(e) : e,
      ];

  @override
  Future<bool?> setReadlistNotify(String slug, bool notify) async {
    readlistCalls.add('notify:$slug:$notify');
    final v = notifyResult ?? (readlistWriteOk ? notify : null);
    if (v != null) {
      _update(slug, (e) => ReadlistEntry.fromJson({...e.toJson(), 'notify': v}));
    }
    return v;
  }

  @override
  Future<bool> deleteHistory(String slug) async {
    deleted.add(slug);
    return true;
  }
}

MangaCard card(String slug, {String? type, String? latest}) => MangaCard(
      id: slug,
      slug: slug,
      title: 'Title $slug',
      thumbnail: '',
      status: 'Ongoing',
      type: type,
      latestChapter: latest == null
          ? null
          : MangaLatestChapter(id: '$slug-c', number: latest),
    );

MangaDetail detailWith(List<String> genres,
        {String? canonical, bool isAdult = false}) =>
    MangaDetail.fromJson({
      'title': 'T',
      'genres': [
        for (final g in genres) {'name': g}
      ],
      if (isAdult) 'isAdult': true,
      if (canonical != null) 'canonicalSlug': canonical,
    });

MangaContinueEntry entry(String slug, {String? title}) => MangaContinueEntry(
    slug: slug,
    title: title ?? slug,
    thumbnail: '',
    chapterId: '$slug/chapter-1',
    chapterNumber: '1',
    page: 0,
    totalPages: 10);

ReadlistEntry readlistEntry(String slug,
        [List<String> genres = const [], String? title]) =>
    ReadlistEntry(
        mangaId: slug,
        title: title ?? slug,
        thumbnail: '',
        genres: genres,
        status: 'reading',
        chaptersRead: 0,
        totalChapters: 0,
        score: null);
