import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/related_mix.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

SmallAnimeDetail _t(String title, String url) =>
    SmallAnimeDetail(title: title, imageUrl: '', detailUrl: url, subCount: 0);

class _Source implements CatalogueSource {
  _Source(this.hits, this.recommended, {this.fail = false});
  final List<SmallAnimeDetail> hits;
  final List<SmallAnimeDetail> recommended;
  final bool fail;
  final searched = <String>[];
  final opened = <String>[];

  @override
  Future<List<SmallAnimeDetail>> search(String query,
      {String filterList = '', required int page}) async {
    if (fail) throw StateError('offline');
    searched.add(query);
    return hits;
  }

  @override
  Future<AnimeDetailBundle> details(String id) async {
    opened.add(id);
    throw _Bundle(recommended);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// details() cannot build a real Anime here, so it fails on purpose: the
/// tests check what was searched and opened.
class _Bundle implements Exception {
  _Bundle(this.recommended);
  final List<SmallAnimeDetail> recommended;
}

void main() {
  group('relatedQuery / relatedKey', () {
    test('drops notes, catalogue tags and seasons', () {
      expect(relatedQuery('Overflow (TV ver.)'), 'Overflow');
      expect(relatedQuery('Overflow (Uncensored)'), 'Overflow');
      expect(relatedQuery('Naruto Shippuden Hindi Dub'), 'Naruto Shippuden');
      expect(relatedQuery('Solo Leveling Season 2'), 'Solo Leveling');
      expect(relatedKey('Jujutsu Kaisen!'), relatedKey('jujutsu kaisen'));
    });
  });

  group('pickCounterpart', () {
    final hits = [
      _t('Boruto: Naruto Next Generations', 'b'),
      _t('Naruto Shippuden (Dub)', 'ns'),
      _t('Naruto', 'n'),
    ];

    test('the same show by key, not a loose contains', () {
      expect(pickCounterpart('Naruto', hits)?.detailUrl, 'n');
      expect(pickCounterpart('Naruto Shippuden', hits)?.detailUrl, 'ns');
      expect(pickCounterpart('Boruto Naruto Next', hits)?.detailUrl, 'b',
          reason: 'a slightly longer official name that starts with ours');
      expect(pickCounterpart('Boruto', hits), isNull,
          reason: 'much longer: likely another show, so none');
      expect(pickCounterpart('One Piece', hits), isNull);
      expect(pickCounterpart('Na', hits), isNull, reason: 'too short to trust');
    });
  });

  group('mixRelated', () {
    test('alternates own and other, own first, without self or repeats', () {
      final mixed = mixRelated(
        [_t('A', '/a/'), _t('B', '/b/'), _t('C', '/c/')],
        [_t('X', 'x'), _t('A again', '/a/'), _t('Self', '/self/')],
        selfDetailUrl: '/self/',
      );
      expect(mixed.map((e) => e.detailUrl), ['/a/', 'x', '/b/', '/c/']);
    });

    test('caps the row', () {
      final own = [for (var i = 0; i < 20; i++) _t('o$i', 'o$i')];
      final other = [for (var i = 0; i < 20; i++) _t('x$i', 'x$i')];
      expect(mixRelated(own, other, selfDetailUrl: '', max: 24), hasLength(24));
    });

    test('nothing from the other side leaves the row as it was', () {
      final own = [_t('A', '/a/'), _t('B', '/b/')];
      expect(mixRelated(own, const [], selfDetailUrl: '/self/'), own);
    });
  });

  group('otherCatalogueRelated', () {
    test('no counterpart: nothing, and no details fetched', () async {
      final src = _Source([_t('Bleach', 'bl')], const []);
      expect(await otherCatalogueRelated(src, 'Overflow'), isEmpty);
      expect(src.searched, ['Overflow']);
      expect(src.opened, isEmpty);
    });

    test('a failing catalogue is never the page\'s problem', () async {
      final src = _Source(const [], const [], fail: true);
      expect(await otherCatalogueRelated(src, 'Overflow'), isEmpty);
    });

    test('searches with the cleaned title and opens the counterpart',
        () async {
      final src = _Source([_t('Overflow (TV ver.)', 'ov')], const []);
      // details() throws in this stand-in, which the function swallows.
      expect(await otherCatalogueRelated(src, 'Overflow'), isEmpty);
      expect(src.searched, ['Overflow']);
      expect(src.opened, ['ov']);
    });
  });
}
