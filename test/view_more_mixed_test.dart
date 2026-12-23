import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/view-more/controllers/view_more_controller.dart';

SmallAnimeDetail _c(String title, CatalogueId id) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: id == CatalogueId.hindi ? '/series/$title/' : title,
    subCount: 1,
    source: id.key);

List<SmallAnimeDetail> _page(String p, CatalogueId id, int n) =>
    [for (var i = 0; i < n; i++) _c('$p$i', id)];

class _Fake implements CatalogueSource {
  _Fake(this.id, this.pages);

  @override
  final CatalogueId id;

  /// 1-based page -> items; missing page = empty.
  final Map<int, List<SmallAnimeDetail>> pages;
  final calls = <String>[];
  Object? failWith;

  @override
  Future<List<SmallAnimeDetail>> browse(String api, int page) async {
    calls.add('$api#$page');
    if (failWith != null) throw failWith!;
    return pages[page] ?? const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Spy extends ViewMoreController {
  _Spy({super.args, super.sourceById});
  int notices = 0;

  @override
  void notifyLoadFailed() => notices++;
}

List<String> _titles(ViewMoreController c) =>
    [for (final i in c.animeList) i.title];

void main() {
  late _Fake ani;
  late _Fake hin;

  ViewMoreController mixed() => ViewMoreController(
        args: ViewMoreArgs(title: 'Recently Updated', apis: const {
          CatalogueId.anikoto: 'ani-recent',
          CatalogueId.hindi: 'hin-recent',
        }),
        sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
      );

  test('mixed page 1 alternates the two catalogues', () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 2)});
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 2)});
    final c = mixed();
    await c.loadMore();
    expect(_titles(c), ['a0', 'h0', 'a1', 'h1']);
    expect(c.isMixed, isTrue);
    expect(c.showBadges, isTrue);
  });

  test('a catalogue that ends early: paging continues with the other only',
      () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 2)});
    hin = _Fake(CatalogueId.hindi, {
      1: _page('h', CatalogueId.hindi, 2),
      2: _page('i', CatalogueId.hindi, 2),
      3: _page('j', CatalogueId.hindi, 2),
    });
    final c = mixed();
    await c.loadMore(); // p1 both
    await c.loadMore(); // anikoto p2 empty -> done; hindi p2
    expect(ani.calls, ['ani-recent#1', 'ani-recent#2']);
    expect(_titles(c).skip(4), ['i0', 'i1']);
    expect(c.hasMore, isTrue);
    await c.loadMore(); // only hindi
    expect(ani.calls.length, 2);
    expect(hin.calls.last, 'hin-recent#3');
    expect(c.hasMore, isTrue);
    await c.loadMore(); // hindi p4 empty
    expect(c.hasMore, isFalse);
    await c.loadMore(); // no-op
    expect(hin.calls.length, 4);
  });

  test('short page: 5 anikoto vs 20 hindi alternates then continues',
      () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 5)});
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 20)});
    final c = mixed();
    await c.loadMore();
    expect(c.animeList.length, 25);
    expect(_titles(c).take(4), ['a0', 'h0', 'a1', 'h1']);
    expect(_titles(c).skip(10).first, 'h5');
    expect(c.hasMore, isTrue);
  });

  test('chip filters loaded items without a browse call', () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 2)});
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 2)});
    final c = mixed();
    await c.loadMore();
    final before = ani.calls.length + hin.calls.length;
    c.setChip(LanguageFilter.hindi);
    expect(_titles(c), ['h0', 'h1']);
    expect(c.showBadges, isFalse);
    c.setChip(LanguageFilter.subDub);
    expect(_titles(c), ['a0', 'a1']);
    c.setChip(LanguageFilter.all);
    expect(c.animeList.length, 4);
    expect(ani.calls.length + hin.calls.length, before);
  });

  test('with a chip on Hindi only hindi is fetched and hasMore ignores anikoto',
      () async {
    ani = _Fake(CatalogueId.anikoto, {
      1: _page('a', CatalogueId.anikoto, 1),
      2: _page('b', CatalogueId.anikoto, 1),
    });
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 1)});
    final c = mixed();
    await c.loadMore();
    c.setChip(LanguageFilter.hindi);
    await c.loadMore(); // hindi p2 empty -> done
    expect(ani.calls, ['ani-recent#1']);
    expect(c.hasMore, isFalse);
    c.setChip(LanguageFilter.subDub);
    expect(c.hasMore, isTrue);
  });

  test('switching to a chip with nothing loaded fetches only that catalogue',
      () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 2)});
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 2)});
    final c = mixed();
    await c.setChip(LanguageFilter.hindi); // empty -> loads hindi only
    expect(ani.calls, isEmpty);
    expect(_titles(c), ['h0', 'h1']);
    await c.setChip(LanguageFilter.subDub);
    expect(ani.calls, ['ani-recent#1']);
    expect(hin.calls.length, 1);
    expect(_titles(c), ['a0', 'a1']);
  });

  test('refresh restarts both cursors', () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 1)});
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 1)});
    final c = mixed();
    await c.loadMore();
    await c.loadMore();
    expect(c.hasMore, isFalse);
    await c.onRefresh();
    expect(_titles(c), ['a0', 'h0']);
    expect(c.hasMore, isTrue);
  });

  test('one catalogue failing keeps the other and is retried next time',
      () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 1)})
      ..failWith = StateError('down');
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 1)});
    final c = mixed();
    await c.loadMore();
    expect(_titles(c), ['h0']);
    expect(c.hasMore, isTrue);
    ani.failWith = null;
    await c.loadMore();
    expect(_titles(c), contains('a0'));
  });

  test('single-catalogue args page one source, no chips', () async {
    hin = _Fake(CatalogueId.hindi, {
      1: _page('h', CatalogueId.hindi, 2),
      2: _page('i', CatalogueId.hindi, 1),
    });
    ani = _Fake(CatalogueId.anikoto, {});
    final c = ViewMoreController(
      args: ViewMoreArgs(
          title: 'Cartoon', apis: const {CatalogueId.hindi: '/cartoon'}),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await c.loadMore();
    await c.loadMore();
    expect(_titles(c), ['h0', 'h1', 'i0']);
    expect(c.isMixed, isFalse);
    expect(c.showBadges, isFalse);
    expect(ani.calls, isEmpty);
  });

  test('legacy [title, api, isManga] list args load the Hindi source', () {
    final a = ViewMoreArgs.from(['Trending', '/trending', false]);
    expect(a.title, 'Trending');
    expect(a.apis, {CatalogueId.hindi: '/trending'});
    expect(a.isManga, isFalse);
    final m = ViewMoreArgs.from(['Manga', '/m', true]);
    expect(m.isManga, isTrue);
    final same = ViewMoreArgs(title: 't', apis: const {});
    expect(ViewMoreArgs.from(same), same);
  });

  test('a load-more page failing twice ends that catalogue, quietly',
      () async {
    ani = _Fake(CatalogueId.anikoto, {1: _page('a', CatalogueId.anikoto, 1)});
    hin = _Fake(CatalogueId.hindi, {
      for (var p = 1; p <= 4; p++) p: _page('h$p-', CatalogueId.hindi, 1),
    });
    final c = _Spy(
      args: ViewMoreArgs(title: 'Recently Updated', apis: const {
        CatalogueId.anikoto: 'ani-recent',
        CatalogueId.hindi: 'hin-recent',
      }),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await c.loadMore();
    ani.failWith = StateError('down');
    await c.loadMore();
    await c.loadMore();
    expect(ani.calls, ['ani-recent#1', 'ani-recent#2', 'ani-recent#2']);
    await c.loadMore();
    expect(ani.calls.length, 3);
    expect(hin.calls.length, 4);
    expect(c.notices, 0);
  });

  test('a single listing whose first page fails says so in the page, '
      'and retry loads it', () async {
    hin = _Fake(CatalogueId.hindi, {1: _page('h', CatalogueId.hindi, 2)})
      ..failWith = StateError('down');
    ani = _Fake(CatalogueId.anikoto, {});
    final c = _Spy(
      args: ViewMoreArgs(
          title: 'Cartoon', apis: const {CatalogueId.hindi: '/cartoon'}),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await c.loadMore();
    // The page itself carries the error and its Retry; no toast on top.
    expect(c.loadFailed.value, isTrue);
    expect(c.animeList, isEmpty);
    expect(c.notices, 0);

    hin.failWith = null;
    await c.retry();
    expect(c.loadFailed.value, isFalse);
    expect(c.animeList.map((e) => e.title), ['h0', 'h1']);
    expect(hin.calls, ['/cartoon#1', '/cartoon#1']);
  });

  test('an empty first page is "nothing here", not a failure', () async {
    hin = _Fake(CatalogueId.hindi, {});
    ani = _Fake(CatalogueId.anikoto, {});
    final c = _Spy(
      args: ViewMoreArgs(
          title: 'Cartoon', apis: const {CatalogueId.hindi: '/cartoon'}),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await c.loadMore();
    expect(c.loadFailed.value, isFalse);
    expect(c.animeList, isEmpty);
  });

  test('a later page failing under cards already shown is a notice, '
      'not an error page', () async {
    hin = _Fake(CatalogueId.hindi, {
      1: _page('h', CatalogueId.hindi, 2),
      2: _page('i', CatalogueId.hindi, 2),
    });
    ani = _Fake(CatalogueId.anikoto, {});
    final c = _Spy(
      args: ViewMoreArgs(
          title: 'Cartoon', apis: const {CatalogueId.hindi: '/cartoon'}),
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
    );
    await c.loadMore();
    hin.failWith = StateError('down');
    await c.loadMore();
    expect(c.loadFailed.value, isFalse);
    expect(c.animeList, hasLength(2));
    expect(c.notices, 1);
  });
}
