import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/hindi_anime_source.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

// Every Hindi "See all" showed "No anime found" on a release build while the
// server answered each request 200 with a full page (surajapp access log,
// 2026-12-15 03:46-03:48). The listing came back from ApiServiceProvider
// typed only as `dynamic`, so browse's `.map(...)` was a dynamic call that
// built a List<dynamic>, and returning that as a List<SmallAnimeDetail> threw
// a TypeError, which the listing reported as a failed load of nothing.

class _Api implements ApiServiceProvider {
  _Api(this.rows);
  final List<SmallAnimeDetail> rows;
  final asked = <String>[];

  // The real method's shape: a List<SmallAnimeDetail> built at runtime.
  @override
  Future<List<SmallAnimeDetail>> getViewMoreAnimeList(
      {required String api, required int page}) async {
    asked.add('$api#$page');
    return List<SmallAnimeDetail>.of(rows);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _card(int i) => SmallAnimeDetail(
    title: 't$i', imageUrl: '', detailUrl: '/series/t$i/', subCount: 0);

void main() {
  test('browse returns the page, every card tagged Hindi', () async {
    final api = _Api([_card(0), _card(1), _card(2)]);
    final items =
        await HindiAnimeSource(api).browse('/trending?window=week', 1);
    expect(items, hasLength(3));
    expect(items.map((e) => e.title), ['t0', 't1', 't2']);
    expect(items.every((e) => e.source == CatalogueId.hindi.key), isTrue);
    expect(api.asked, ['/trending?window=week#1']);
  });

  test('browse passes an empty page through as empty', () async {
    final items =
        await HindiAnimeSource(_Api(const [])).browse('/recently-updated', 3);
    expect(items, isEmpty);
  });
}
