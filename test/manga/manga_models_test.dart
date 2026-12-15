import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

// Ported from mugen_app's test/manga_models_test.dart. Its `chapter helpers`
// and `MangaReaderContext` groups test manga_shared.dart (Task 5), and
// `migrateMangaPrefs` has no counterpart here (Suraj never had mp- slugs).

void main() {
  group('MangaCard', () {
    test('parses type, year and latest chapter', () {
      final c = MangaCard.fromJson({
        '_id': 'mp-1',
        'slug': 'mp-1',
        'title': 'Solo',
        'thumbnail': 'https://cdn/x.jpg',
        'status': 'Publishing',
        'type': 'manhwa',
        'year': 2018,
        'latestChapter': {'id': 'mp-1-10', 'number': '112', 'title': ''},
      });
      expect(c.type, 'manhwa');
      expect(c.year, 2018);
      expect(c.latestChapter?.id, 'mp-1-10');
      expect(c.latestChapter?.label, 'Ch 112');
    });

    test('tolerates nulls and drops slug-less rows', () {
      final list = MangaCard.list({
        'data': [
          {'_id': 'a', 'title': 'A', 'type': null, 'year': null},
          {'title': 'no id'},
          'junk',
        ],
      });
      expect(list.length, 1);
      expect(list.single.slug, 'a');
      expect(list.single.type, isNull);
      expect(list.single.latestChapter, isNull);
    });

    test('numeric latest chapter numbers lose the .0', () {
      final l = MangaLatestChapter.fromJson({'id': 'x', 'number': 12.0});
      expect(l?.label, 'Ch 12');
    });
  });

  group('MangaPage.hasNextOf', () {
    test('prefers hasNextPage', () {
      expect(MangaPage.hasNextOf({'hasNextPage': false}, 20), isFalse);
      expect(MangaPage.hasNextOf({'hasNextPage': true}, 20), isTrue);
    });
    test('falls back to pagination', () {
      expect(
          MangaPage.hasNextOf({
            'pagination': {'current_page': 3, 'last_page': 3}
          }, 20),
          isFalse);
      expect(
          MangaPage.hasNextOf({
            'pagination': {'current_page': 1, 'last_page': 3}
          }, 20),
          isTrue);
    });
    test('an empty page always ends the list', () {
      expect(MangaPage.hasNextOf({'hasNextPage': true}, 0), isFalse);
      expect(MangaPage.hasNextOf({}, 0), isFalse);
      expect(MangaPage.hasNextOf({}, 5), isTrue);
    });
  });

  test('MangaHomeData reads both rows, or the flat data list', () {
    final h = MangaHomeData.fromJson({
      'trending': [
        {'slug': 't1', 'title': 'T'}
      ],
      'recent': [
        {
          'slug': 'r1',
          'title': 'R',
          'latestChapter': {'id': 'r1-5', 'number': '5'}
        }
      ],
    });
    expect(h.trending.single.slug, 't1');
    expect(h.recent.single.latestChapter?.label, 'Ch 5');
    final flat = MangaHomeData.fromJson({
      'data': [
        {'slug': 'x'}
      ]
    });
    expect(flat.trending.single.slug, 'x');
    expect(MangaHomeData.fromJson(null).isEmpty, isTrue);
  });

  group('progress models', () {
    test('MangaProgressResult + toast', () {
      final r = MangaProgressResult.fromJson({
        'slug': 'mp-1',
        'chapterRead': true,
        'xpAwarded': 2,
        'streak': {'current': 4, 'best': 9, 'todayDone': true},
      });
      expect(r.slug, 'mp-1');
      expect(r.chapterRead, isTrue);
      expect(r.streak?.best, 9);
      expect(r.toast, '+2 XP · 🔥 4-day streak');
      expect(
          MangaProgressResult.fromJson({'chapterRead': true, 'xpAwarded': 0})
              .toast,
          isNull);
      expect(MangaProgressResult.fromJson('nope').xpAwarded, 0);
    });

    test('MangaContinueEntry (0-based page) labels', () {
      final list = MangaContinueEntry.list({
        'data': [
          {
            'slug': 'mp-1',
            'title': 'Solo',
            'thumbnail': '',
            'chapterId': 'mp-1-a',
            'chapterNumber': 12,
            'page': 4,
            'totalPages': 20,
            'updatedAt': '2026-11-20T10:00:00Z',
          },
          {'slug': 'mp-2', 'chapterNumber': null, 'page': '0'},
        ]
      });
      expect(list.length, 2);
      expect(list[0].positionLabel, 'Ch 12 · p 5/20');
      expect(list[0].fraction, closeTo(0.25, 1e-9));
      expect(list[0].updatedAt, DateTime.utc(2026, 11, 20, 10));
      expect(list[1].chapterLabel, 'Continue');
      expect(list[1].positionLabel, 'Continue');
    });

    test('a chapter number of 0 reads as Continue, not "Ch 0"', () {
      const zero = MangaContinueEntry(
          slug: 's',
          title: 't',
          thumbnail: '',
          chapterId: 'c',
          chapterNumber: '0',
          page: 6,
          totalPages: 37);
      expect(zero.chapterLabel, 'Continue');
      expect(zero.positionLabel, 'Continue · p 7/37');
      const twelve = MangaContinueEntry(
          slug: 's',
          title: 't',
          thumbnail: '',
          chapterId: 'c',
          chapterNumber: '12',
          page: 6,
          totalPages: 37);
      expect(twelve.positionLabel, 'Ch 12 · p 7/37');
    });

    test('MangaReads', () {
      final r = MangaReads.fromJson({
        'chapterIds': ['a', 'b', ''],
        'last': {'chapterId': 'b', 'page': 3, 'totalPages': 10},
      });
      expect(r.chapterIds, {'a', 'b'});
      expect(r.last?.page, 3);
      expect(MangaReads.fromJson({'chapterIds': [], 'last': null}).last, isNull);
    });

    test('MangaStreak', () {
      final s = MangaStreak.fromJson(
          {'current': '3', 'best': 5, 'todayDone': false, 'totalChaptersRead': 40});
      expect(s?.current, 3);
      expect(s?.totalChaptersRead, 40);
      expect(MangaStreak.fromJson(null), isNull);
    });

    test('MangaProgressUpdate omits empty extras', () {
      final j = const MangaProgressUpdate(
              slug: 's', chapterId: 'c', page: 0, totalPages: 10)
          .toJson();
      expect(j, {'slug': 's', 'chapterId': 'c', 'page': 0, 'totalPages': 10});
      final k = const MangaProgressUpdate(
              slug: 's',
              chapterId: 'c',
              chapterNumber: 3,
              page: 9,
              totalPages: 10,
              completed: true,
              title: 'T')
          .toJson();
      expect(k['completed'], isTrue);
      expect(k['chapterNumber'], 3);
      expect(k['title'], 'T');
      expect(k.containsKey('thumbnail'), isFalse);
    });
  });

  group('MangaSearchQuery', () {
    test('value equality ignores genre order', () {
      expect(MangaSearchQuery(q: 'a', genres: ['B', 'A']),
          MangaSearchQuery(q: 'a ', genres: ['A', 'B']));
      expect(MangaSearchQuery(q: 'a').hashCode,
          MangaSearchQuery(q: 'a').hashCode);
    });
    test('runnable only with a query or a filter; genres comma-joined', () {
      expect(MangaSearchQuery().isRunnable, isFalse);
      final q = MangaSearchQuery(genres: ['Drama', 'Action'], type: 'manhwa');
      expect(q.isRunnable, isTrue);
      expect(q.filterCount, 3);
      expect(q.toQuery(), {'q': '', 'type': 'manhwa', 'genre': 'Action,Drama'});
    });
  });

  group('ReadlistEntry', () {
    test('parses the readlist payload and round-trips through toJson', () {
      final list = ReadlistEntry.list({
        'entries': [
          {
            'mangaId': 'solo-leveling',
            'title': 'Solo Leveling',
            'thumbnail': 'https://img-r1.2xstorage.com/thumb/solo-leveling.webp',
            'genres': ['Action'],
            'status': 'reading',
            'chaptersRead': 3,
            'totalChapters': 200,
            'score': null,
            'notify': false,
          },
          {'title': 'no id'},
        ]
      });
      expect(list.length, 1);
      final e = list.single;
      expect(e.score, isNull);
      expect(e.notify, isFalse);
      final back = ReadlistEntry.fromJson(e.toJson());
      expect(back.toJson(), e.toJson());
      expect(ReadlistEntry.fromJson({'mangaId': 'x'}).notify, isTrue);
    });
  });

  test('local JSON round-trips for history entries and positions', () {
    final e = MangaContinueEntry.fromJson({
      'slug': 'solo-leveling',
      'title': 'Solo Leveling',
      'thumbnail': '',
      'chapterId': 'solo-leveling/chapter-200',
      'chapterNumber': '200',
      'page': 4,
      'totalPages': 20,
      'updatedAt': '2026-11-20T10:00:00.000Z',
    });
    expect(MangaContinueEntry.fromJson(e.toJson()).toJson(), e.toJson());
    final p = MangaReadPosition.fromJson(
        const MangaReadPosition(chapterId: 'a/b', page: 2, totalPages: 9)
            .toJson());
    expect(p?.chapterId, 'a/b');
    expect(p?.page, 2);
    expect(p?.totalPages, 9);
  });
}
