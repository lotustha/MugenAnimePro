import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/embed_rules.dart';

SmallAnimeDetail _card(
        {String detailUrl = '/series/x/', String source = '', int? dub}) =>
    SmallAnimeDetail(
        title: 't',
        imageUrl: '',
        detailUrl: detailUrl,
        subCount: 1,
        dubCount: dub,
        source: source);

void main() {
  group('catalogueIdOf', () {
    test('site-relative Hindi paths and absolute urls are Hindi', () {
      expect(catalogueIdOf('/series/solo-leveling/'), CatalogueId.hindi);
      expect(
          catalogueIdOf('https://animesky.app/series/x/'), CatalogueId.hindi);
      expect(catalogueIdOf(''), CatalogueId.hindi);
    });

    test('bare slugs are anikoto ids', () {
      expect(catalogueIdOf('solo-leveling-9ebd7'), CatalogueId.anikoto);
    });
  });

  group('SmallAnimeDetail.source', () {
    test('round-trips through JSON and defaults to untagged', () {
      final tagged = _card(detailUrl: 'abc', source: 'anikoto');
      final back = SmallAnimeDetail.fromJson(tagged.toJson());
      expect(back.source, 'anikoto');
      expect(back.sourceId, CatalogueId.anikoto);

      // NooN-era favourites carry no tag: the path decides.
      final legacy = SmallAnimeDetail.fromJson({
        'title': 't',
        'imageUrl': '',
        'detailUrl': '/series/x/',
        'subCount': 1
      });
      expect(legacy.source, '');
      expect(legacy.sourceId, CatalogueId.hindi);
    });

    test('withSource tags without copying an already-tagged card', () {
      final c = _card();
      final tagged = c.withSource(CatalogueId.anikoto);
      expect(tagged.source, 'anikoto');
      expect(identical(tagged.withSource(CatalogueId.anikoto), tagged), isTrue);
    });
  });

  test('anikoto embed hosts are wrapped like abyss', () {
    expect(
        needsIframeWrapper('https://megaplay.buzz/stream/s-2/1/sub'), isTrue);
    expect(needsIframeWrapper('https://as-cdn26.top/video/abc'), isFalse);
  });
}
