import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';

void main() {
  group('chapter helpers', () {
    final chapters = [
      MangaChapter('s/chapter-3', 'Chapter 3', number: 3),
      MangaChapter('s/chapter-1', 'Chapter 1', number: 1),
      MangaChapter('s/extra', 'Extra'),
      MangaChapter('s/chapter-2', 'Chapter 2', number: 2),
    ];

    test('ordering puts unnumbered extras last', () {
      expect(orderedChapters(chapters).map((c) => c.id),
          ['s/chapter-1', 's/chapter-2', 's/chapter-3', 's/extra']);
    });

    test('next / prev by number regardless of list order', () {
      expect(nextChapter(chapters, 's/chapter-1')?.id, 's/chapter-2');
      expect(nextChapter(chapters, 's/chapter-3'), isNull);
      expect(prevChapter(chapters, 's/chapter-3')?.id, 's/chapter-2');
      expect(prevChapter(chapters, 's/chapter-1'), isNull);
      expect(nextChapter(chapters, 's/extra'), isNull);
    });

    test('number falls back to the title; labels drop ".0"', () {
      expect(chapterNumberOf(MangaChapter('a', 'Chapter 12.5')), 12.5);
      expect(chapterNumLabel(MangaChapter('a', 'x', number: 12)), '12');
      expect(chapterNumLabel(MangaChapter('a', 'x', number: 115.6)), '115.6');
      expect(chapterShortLabel(MangaChapter('a', 'Extra')), 'Extra');
      expect(chapterShortLabel(MangaChapter('a', 'x', number: 4)), 'Ch 4');
    });

    test('slug from a chapter id is the part before the slash', () {
      expect(slugFromChapterId('solo-leveling/chapter-200'), 'solo-leveling');
      expect(slugFromChapterId('abc'), isNull);
      expect(slugFromChapterId('/chapter-1'), isNull);
    });
  });

  group('MangaReaderContext', () {
    test('round-trips through JSON with a resume page', () {
      const ctx = MangaReaderContext(
          chapterId: 'solo/chapter-2',
          displayTitle: 'Solo',
          chapterTitle: 'Chapter 2',
          slug: 'solo',
          pageIndex: 4);
      final c = MangaReaderContext.from(ctx.toJson());
      expect(c.chapterId, 'solo/chapter-2');
      expect(c.displayTitle, 'Solo');
      expect(c.chapterTitle, 'Chapter 2');
      expect(c.slug, 'solo');
      expect(c.pageIndex, 4);
      expect(identical(MangaReaderContext.from(ctx), ctx), isTrue);
    });

    test('page 0, empty slug and thumbnail are normalised away', () {
      final c = MangaReaderContext.from(const MangaReaderContext(
              chapterId: 's/c', displayTitle: 'T', slug: 's', pageIndex: 0)
          .toJson()
        ..['slug'] = ''
        ..['thumbnail'] = '');
      expect(c.pageIndex, isNull);
      expect(c.slug, isNull);
      expect(c.thumbnail, isNull);
    });

    test('missing or malformed arguments give an empty context', () {
      final c = MangaReaderContext.from(null);
      expect(c.chapterId, isEmpty);
      expect(c.displayTitle, 'Reader');
      expect(MangaReaderContext.from('One Piece').chapterId, isEmpty);
    });
  });
}
