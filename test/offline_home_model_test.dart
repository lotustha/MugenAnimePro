import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/offline/offline_home_model.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart'
    show mergeListsLocalFirst;
import 'package:suraj_anime/app/model/download_item.dart';

const _mb = 1024 * 1024;

/// A Hindi download ('/series/…' detail url) unless [subDub] names the
/// Sub/Dub group, which makes it an anikoto one.
DownloadItem dl(
  String show,
  int ep, {
  int season = 1,
  DownloadStatus status = DownloadStatus.done,
  int bytes = 100 * _mb,
  int createdDay = 1,
  String? subDub,
  String title = '',
}) =>
    DownloadItem(
      key: '$show-${subDub ?? 'hi'}-${season}x$ep',
      animeTitle: show,
      animeDetailUrl:
          subDub == null ? '/series/$show/' : '${show.toLowerCase()}-9ebd7',
      posterUrl: '',
      episodeTitle: title,
      episodeLink: '/episode/$show-${season}x$ep/',
      season: season,
      episodeNumber: ep,
      resolution: '720p',
      audioName: subDub ?? 'Hindi',
      audioLang: subDub == null ? 'hin' : '',
      totalBytes: bytes,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime.utc(2026, 12, createdDay),
    );

MangaDlTitle manga(String title, List<(double?, MangaDlState, int)> chs) =>
    MangaDlTitle(
      slug: title.toLowerCase(),
      title: title,
      thumbnail: '',
      chapters: [
        for (final (i, c) in chs.indexed)
          MangaDlChapter(
            id: '${title.toLowerCase()}/c$i',
            slug: title.toLowerCase(),
            title: 'Chapter ${c.$1 ?? i}',
            number: c.$1,
            bytes: c.$3,
            state: c.$2,
          ),
      ],
    );

OfflineHomeModel build(
  List<DownloadItem> items, {
  List<MangaDlTitle> mangaTitles = const [],
  WatchSpotOf? spotOf,
  WatchedOf? watchedOf,
  String query = '',
}) =>
    buildOfflineHome(
      items: items,
      manga: mangaTitles,
      spotOf: spotOf ?? (_) => null,
      watchedOf: watchedOf ?? (_) => false,
      query: query,
    );

void main() {
  group('series', () {
    test('one card per anime and language, newest first', () {
      final m = build([
        dl('Solo Leveling', 12, subDub: 'Sub', createdDay: 5),
        dl('Solo Leveling', 11, subDub: 'Sub', createdDay: 5),
        dl('Solo Leveling', 11, subDub: 'Dub', createdDay: 3),
        dl('Apothecary', 19, createdDay: 1),
      ]);
      expect(m.series.map((s) => (s.title, s.badge)), [
        ('Solo Leveling', OfflineBadge.sub),
        ('Solo Leveling', OfflineBadge.dub),
        ('Apothecary', OfflineBadge.hindi),
      ]);
      // Latest episode first, as the mock lists them.
      expect(m.series.first.episodes.map((e) => e.item.episodeNumber),
          [12, 11]);
      expect(m.animeCountLabel, '3 SERIES · 4 EPS');
      expect(m.series.first.subtitle, '2 episodes · 200 MB');
    });

    test('a Hindi download is HINDI whatever its audio track is called', () {
      expect(badgeOf(dl('A', 1)), OfflineBadge.hindi);
      expect(badgeOf(dl('A', 1, subDub: 'Sub')), OfflineBadge.sub);
      expect(badgeOf(dl('A', 1, subDub: 'Dub')), OfflineBadge.dub);
      expect(OfflineBadge.hindi.label, 'HINDI');
    });

    test('one series, one episode: singular labels', () {
      final m = build([dl('Frieren', 3, bytes: 410 * _mb)]);
      expect(m.animeCountLabel, '1 SERIES · 1 EP');
      expect(m.series.single.subtitle, '1 episode · 410 MB');
    });
  });

  group('episode lines', () {
    test('a started episode says how much is left', () {
      final m = build(
        [dl('Solo', 12, title: 'Arise from the Shadow', bytes: 420 * _mb)],
        spotOf: (_) => (position: 10 * 60000, duration: 24 * 60000),
      );
      final e = m.series.single.episodes.single;
      expect(e.title, 'Ep 12 · Arise from the Shadow');
      expect(e.status, '14m left · 420 MB');
      expect(e.playable, isTrue);
      expect(e.watched, isFalse);
    });

    test('watched to the end: Watched, the quiet play box', () {
      final m = build([dl('Solo', 11, bytes: 410 * _mb)],
          watchedOf: (_) => true);
      final e = m.series.single.episodes.single;
      expect(e.status, 'Watched · 410 MB');
      expect(e.watched, isTrue);
    });

    test('never started: quality and size', () {
      final e = build([dl('Solo', 7)]).series.single.episodes.single;
      expect(e.status, '720p · 100 MB');
      expect(e.title, 'Ep 07');
    });

    test('unfinished downloads say so and do not play', () {
      final m = build([
        dl('Solo', 1, status: DownloadStatus.paused),
        dl('Solo', 2, status: DownloadStatus.failed),
        dl('Solo', 3, status: DownloadStatus.downloading),
      ]);
      final eps = m.series.single.episodes;
      expect(eps.every((e) => !e.playable), isTrue);
      expect(eps.map((e) => e.status), [
        'Downloading',
        'Not finished · needs internet',
        'Paused · needs internet to finish',
      ]);
    });

    test('titles', () {
      expect(offlineEpisodeTitle(dl('A', 5, title: 'Episode 5')), 'Ep 05');
      expect(offlineEpisodeTitle(dl('A', 5, season: 2, title: 'Clash')),
          'S2 Ep 05 · Clash');
      expect(minutesLeftLabel(const Duration(seconds: 20)), '1m left');
      expect(minutesLeftLabel(const Duration(minutes: 65)), '1h 5m left');
      expect(minutesLeftLabel(const Duration(minutes: 120)), '2h left');
    });
  });

  group('manga', () {
    test('saved titles with their chapter range and size', () {
      final m = build(const [], mangaTitles: [
        manga('Overgeared', [
          (112, MangaDlState.done, 4 * _mb),
          (118, MangaDlState.done, 24 * _mb),
          (119, MangaDlState.queued, 0),
        ]),
        manga('Frieren', [(84, MangaDlState.done, 22 * _mb)]),
        manga('Queued only', [(1, MangaDlState.queued, 0)]),
      ]);
      expect(m.manga.map((t) => t.name), ['Overgeared', 'Frieren']);
      expect(m.manga.first.chapters, 'Ch. 112–118');
      expect(m.manga.first.size, '28 MB');
      expect(m.manga.last.chapters, 'Ch. 84');
      expect(m.mangaCountLabel, '2 SERIES');
      expect(m.hasAnything, isTrue);
    });

    test('chapters without numbers are counted', () {
      final t = manga('X', [
        (null, MangaDlState.done, 1),
        (null, MangaDlState.done, 1),
      ]);
      expect(mangaChapterRange(t), '2 chapters');
    });

    test('opens where the reader stopped, else the last opened, else first',
        () {
      final t = manga('X', [
        (1, MangaDlState.done, 1),
        (2, MangaDlState.done, 1),
        (3, MangaDlState.queued, 0),
      ]);
      expect(
          mangaOpenTarget(t, positionChapterId: 'x/c1', positionPage: 7),
          (chapterId: 'x/c1', chapterTitle: 'Chapter 2.0', page: 7));
      // The position is in a chapter that is not saved: the last opened.
      expect(
          mangaOpenTarget(t,
                  positionChapterId: 'x/c2', lastChapterId: 'x/c1')
              ?.chapterId,
          'x/c1');
      expect(mangaOpenTarget(t)?.chapterId, 'x/c0');
      expect(mangaOpenTarget(manga('Y', [(1, MangaDlState.queued, 0)])),
          isNull);
    });
  });

  group('search, filters and totals', () {
    final items = [
      dl('Solo Leveling', 1, subDub: 'Sub'),
      dl('Wind Breaker', 7, title: 'Rooftop Clash'),
    ];
    final mangaTitles = [manga('Frieren', [(84, MangaDlState.done, _mb)])];

    test('the search matches anime, episode and manga titles', () {
      expect(
          build(items, mangaTitles: mangaTitles, query: 'solo')
              .series
              .map((s) => s.title),
          ['Solo Leveling']);
      expect(
          build(items, mangaTitles: mangaTitles, query: 'rooftop')
              .series
              .map((s) => s.title),
          ['Wind Breaker']);
      final m = build(items, mangaTitles: mangaTitles, query: 'frier');
      expect(m.series, isEmpty);
      expect(m.manga.map((t) => t.name), ['Frieren']);
      // What is on the device does not change with the search.
      expect(m.hasAnything, isTrue);
      expect(m.totalBytes, 201 * _mb);
    });

    test('the filter decides which sections show', () {
      final m = build(items, mangaTitles: mangaTitles);
      expect(m.showsAnime(OfflineFilter.all), isTrue);
      expect(m.showsManga(OfflineFilter.all), isTrue);
      expect(m.showsManga(OfflineFilter.anime), isFalse);
      expect(m.showsAnime(OfflineFilter.manga), isFalse);
    });

    test('storage used', () {
      expect(offlineBytes(1352914698), '1.26 GB');
      expect(offlineBytes(830 * _mb), '830 MB');
      expect(offlineBytes(4404019), '4.2 MB');
      expect(build(const []).usedLabel, '0 MB used');
    });

    test('empty', () {
      final m = build(const []);
      expect(m.hasAnything, isFalse);
      expect(m.series, isEmpty);
      expect(m.manga, isEmpty);
    });
  });

  group('history written offline survives the next pull', () {
    test('local entries first, server entries it lacks after', () {
      final merged = mergeListsLocalFirst(
        [
          {'title': 'Naruto'},
          {'title': 'Bleach'},
        ],
        [
          {'title': 'One Piece'},
          {'title': 'Naruto', 'stale': true},
        ],
      );
      expect(merged.map((e) => (e as Map)['title']),
          ['Naruto', 'Bleach', 'One Piece']);
      expect((merged.first as Map).containsKey('stale'), isFalse);
    });
  });
}
