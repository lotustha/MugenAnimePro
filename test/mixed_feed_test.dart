import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

SmallAnimeDetail item(String title, CatalogueId id, {String? url}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: url ??
          (id == CatalogueId.hindi ? '/series/$title/' : '$title-9ebd7'),
      subCount: 0,
      source: id.key,
    );

void main() {
  group('alternate', () {
    test('interleaves and continues with the longer list', () {
      expect(alternate([1, 2, 3], [10]), [1, 10, 2, 3]);
      expect(alternate([1], [10, 20, 30]), [1, 10, 20, 30]);
    });
    test('truncates to max', () {
      expect(alternate([1, 2, 3], [10, 20, 30], max: 3), [1, 10, 2]);
    });
    test('empty first list returns second', () {
      expect(alternate<int>([], [10, 20]), [10, 20]);
    });
  });

  group('normaliseTitle', () {
    test('ignores case and punctuation', () {
      expect(normaliseTitle('Naruto: Shippuden!'),
          normaliseTitle('naruto shippuden'));
    });
    test('drops season and part words', () {
      expect(normaliseTitle('Solo Leveling Season 2'),
          normaliseTitle('Solo Leveling 2'));
      expect(normaliseTitle('Foo Part 2'), 'foo 2');
    });
    test('keeps words that merely contain season', () {
      expect(normaliseTitle('Seasonal Part'), 'seasonal');
    });
  });

  group('dedupeDual', () {
    test('merges across catalogues at the first position', () {
      final cards = dedupeDual([
        item('Naruto Shippuden', CatalogueId.anikoto),
        item('Bleach', CatalogueId.hindi),
        item('Naruto: Shippuden', CatalogueId.hindi),
      ]);
      expect(cards.length, 2);
      expect(cards[0].isDual, isTrue);
      expect(cards[0].primary.sourceId, CatalogueId.anikoto);
      expect(cards[0].other!.sourceId, CatalogueId.hindi);
      expect(cards[0].languages, {CatalogueId.anikoto, CatalogueId.hindi});
      expect(cards[1].isDual, isFalse);
      expect(cards[1].languages, {CatalogueId.hindi});
    });
    test('does not merge Naruto with Naruto Shippuden', () {
      final cards = dedupeDual([
        item('Naruto', CatalogueId.anikoto),
        item('Naruto Shippuden', CatalogueId.hindi),
      ]);
      expect(cards.length, 2);
    });
    test('titles that normalise to nothing never merge across catalogues', () {
      final cards = dedupeDual([
        item('進撃', CatalogueId.anikoto, url: 'a-1'),
        item('鎬鋼', CatalogueId.hindi, url: '/series/b/'),
      ]);
      expect(cards.length, 2);
      expect(cards.every((c) => !c.isDual), isTrue);
    });
    test('titles that normalise to nothing are kept within a catalogue', () {
      final cards = dedupeDual([
        item('進撃', CatalogueId.anikoto, url: 'a-1'),
        item('鎬鋼', CatalogueId.anikoto, url: 'b-2'),
      ]);
      expect(cards.length, 2);
    });
    test('drops same-catalogue duplicates', () {
      final cards = dedupeDual([
        item('Naruto', CatalogueId.anikoto),
        item('naruto', CatalogueId.anikoto, url: 'naruto-2-abc'),
      ]);
      expect(cards.length, 1);
      expect(cards[0].isDual, isFalse);
    });
  });

  group('catalogueOfItem', () {
    test('falls back to the detailUrl shape when source is empty', () {
      expect(
          catalogueOfItem(SmallAnimeDetail(
              title: 'x',
              imageUrl: '',
              detailUrl: '/series/x/',
              subCount: 0,
              source: '')),
          CatalogueId.hindi);
      expect(
          catalogueOfItem(SmallAnimeDetail(
              title: 'x',
              imageUrl: '',
              detailUrl: 'x-9ebd7',
              subCount: 0,
              source: '')),
          CatalogueId.anikoto);
    });
    test('uses source when present', () {
      expect(catalogueOfItem(item('x', CatalogueId.hindi, url: 'weird')),
          CatalogueId.hindi);
    });
  });

  group('filterItems', () {
    final items = [
      item('a', CatalogueId.anikoto),
      item('b', CatalogueId.hindi),
    ];
    test('all keeps everything', () {
      expect(filterItems(items, LanguageFilter.all).length, 2);
    });
    test('subDub keeps anikoto', () {
      expect(filterItems(items, LanguageFilter.subDub).single.title, 'a');
    });
    test('hindi keeps hindi', () {
      expect(filterItems(items, LanguageFilter.hindi).single.title, 'b');
    });
  });
}
