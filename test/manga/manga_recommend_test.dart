import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_recommend.dart';

MangaCard _c(String slug, {String? id, String? title}) => MangaCard(
    id: id ?? slug,
    slug: slug,
    title: title ?? slug,
    thumbnail: '',
    status: '');

MangaContinueEntry _e(String slug, {String? title}) => MangaContinueEntry(
    slug: slug,
    title: title ?? slug,
    thumbnail: '',
    chapterId: '$slug-1',
    chapterNumber: '1',
    page: 0,
    totalPages: 10);

ReadlistEntry _r(String slug,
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

List<String> _slugs(List<MangaCard> l) => [for (final c in l) c.slug];

void main() {
  group('excludeAndDedupe', () {
    test('drops excluded slugs and ids, keeps order', () {
      final out = excludeAndDedupe(
        [_c('a'), _c('b'), _c('c', id: 'legacy-c'), _c('d')],
        {'b', 'legacy-c'},
      );
      expect(_slugs(out), ['a', 'd']);
    });

    test('de-duplicates by slug (first wins) and skips blank slugs', () {
      final out = excludeAndDedupe(
          [_c('a'), _c(' '), _c('a', id: 'other'), _c('b')], const {});
      expect(_slugs(out), ['a', 'b']);
      expect(out.first.id, 'a');
    });

    test('caps at the limit after exclusions', () {
      final cards = [for (var i = 0; i < 30; i++) _c('m$i')];
      final out = excludeAndDedupe(cards, {'m0', 'm1'});
      expect(out.length, mangaRecLimit);
      expect(out.first.slug, 'm2');
      expect(excludeAndDedupe(cards, const {}, limit: 3).length, 3);
    });
  });

  group('pickSeedGenres', () {
    test('first two distinct non-empty genres', () {
      expect(pickSeedGenres([' Action ', '', 'action', 'Fantasy', 'Drama']),
          ['Action', 'Fantasy']);
      expect(pickSeedGenres(const []), isEmpty);
      expect(pickSeedGenres(['Romance']), ['Romance']);
    });
  });

  group('genre frequency', () {
    test('counts each genre once per title, case-insensitively', () {
      final f = genreFrequency([
        ['Action', 'Fantasy', 'action'],
        ['ACTION', 'Romance'],
        ['Fantasy', ' '],
      ]);
      expect(f, {'Action': 2, 'Fantasy': 2, 'Romance': 1});
    });

    test('top genre: highest count, ties to the most recent title', () {
      expect(
          topGenre([
            ['Romance', 'Drama'],
            ['Action', 'Drama'],
            ['Action'],
          ]),
          'Drama'); // Drama 2, Action 2 — Drama appeared first
      expect(
          topGenre([
            ['Romance'],
            ['Action'],
            ['action'],
          ]),
          'Action');
      expect(topGenre(const []), isNull);
      expect(
          topGenre([
            <String>[],
            [''],
          ]),
          isNull);
    });
  });

  test('genreSeedKey is order-insensitive', () {
    expect(genreSeedKey(['Fantasy', 'Action']), 'Action,Fantasy');
    expect(genreSeedKey(['Action', ' Fantasy ', '']), 'Action,Fantasy');
    expect(genreSeedKey(const []), '');
  });

  test('recentSlugs: continue, history, readlist; deduped and capped', () {
    final s = recentSlugs(
      continueEntries: [_e('a'), _e('b')],
      history: [_e('b'), _e('c')],
      readlist: [_r('a'), _r('d'), _r('')],
    );
    expect(s, ['a', 'b', 'c', 'd']);
    expect(
        recentSlugs(
            history: [for (var i = 0; i < 20; i++) _e('h$i')]).length,
        mangaRecGenreSampleSize);
  });

  group('old-slug exclusion', () {
    test('normalizeMangaTitle ignores case, spacing and punctuation', () {
      expect(normalizeMangaTitle("Frieren: Beyond Journey's End"),
          'frierenbeyondjourneysend');
      expect(normalizeMangaTitle('  ONE-PIECE '), 'onepiece');
      expect(normalizeMangaTitle('葬送のフリーレン'), '葬送のフリーレン');
      expect(normalizeMangaTitle(' -- '), '');
    });

    test('excludeAndDedupe drops cards whose title is excluded', () {
      final out = excludeAndDedupe(
        [
          _c('mp-1', title: 'One Piece'),
          _c('mp-2', title: 'Naruto'),
          _c('mp-3', title: '!!!'),
        ],
        const {},
        excludeTitles: {'onepiece', ''},
      );
      expect(_slugs(out), ['mp-2', 'mp-3']);
    });

    test('MangaRecExclude.from: raw + canonical slugs and titles', () {
      final ex = MangaRecExclude.from(
        continueEntries: [_e('frieren-old', title: 'Frieren')],
        history: [_e('op-123', title: 'One Piece')],
        readlist: [_r('naruto-x', const [], 'Naruto'), _r('')],
        canonicalSlugs: ['mp-1', null, ' '],
      );
      expect(ex.slugs, {'frieren-old', 'op-123', 'naruto-x', 'mp-1'});
      expect(ex.titles, {'frieren', 'onepiece', 'naruto'});
      final out = ex.apply([
        _c('mp-1', title: 'Sousou no Frieren'), // canonical id of frieren-old
        _c('mp-9', title: 'ONE PIECE'), // old entry matched by title
        _c('mp-5', title: 'Dandadan'),
        _c('mp-6', title: 'Chainsaw Man'),
      ], [
        'mp-6'
      ]);
      expect(_slugs(out), ['mp-5']);
    });
  });

  test('MangaRecSeed.slugs includes the canonical id when present', () {
    const a = MangaRecSeed(slug: 'a', title: 'A', genres: []);
    const b =
        MangaRecSeed(slug: 'a', canonicalSlug: 'a-2', title: 'A', genres: []);
    expect(a.slugs, {'a'});
    expect(b.slugs, {'a', 'a-2'});
  });
}
