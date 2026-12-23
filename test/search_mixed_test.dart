import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/search/controllers/search_controller.dart';

SmallAnimeDetail _c(String title, CatalogueId id) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: id == CatalogueId.hindi ? '/series/$title/' : title,
    subCount: 1,
    source: id.key);

List<SmallAnimeDetail> _page(String p, CatalogueId id, int n) =>
    [for (var i = 0; i < n; i++) _c('$p$i', id)];

class _Fake implements CatalogueSource {
  _Fake(this.id, this.pages, {this.mapsGenre = true});

  @override
  final CatalogueId id;
  final Map<int, List<SmallAnimeDetail>> pages;
  final bool mapsGenre;
  final calls = <String>[];
  Object? failWith;
  Completer<void>? gate;

  @override
  String? searchFilterFor(String genreSlug) =>
      mapsGenre ? '${id.key}:$genreSlug' : null;

  @override
  Future<List<SmallAnimeDetail>> search(String query,
      {String filterList = '', required int page}) async {
    calls.add('$query|$filterList#$page');
    if (gate != null) await gate!.future;
    if (failWith != null) throw failWith!;
    return pages[page] ?? const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Spy extends SearchViewController {
  _Spy({super.sourceById, super.initialChip});
  int notices = 0;

  @override
  void notifyLoadFailed() => notices++;
}

List<String> _titles(SearchViewController c) =>
    [for (final i in c.animeList) i.title];

void main() {
  late _Fake ani;
  late _Fake hin;

  SearchViewController make({
    LanguageFilter chip = LanguageFilter.all,
    bool aniMaps = true,
    bool hinMaps = true,
  }) {
    ani = _Fake(CatalogueId.anikoto, {
      1: _page('a', CatalogueId.anikoto, 2),
      2: _page('b', CatalogueId.anikoto, 1),
    }, mapsGenre: aniMaps);
    hin = _Fake(CatalogueId.hindi, {
      1: _page('h', CatalogueId.hindi, 2),
      2: _page('i', CatalogueId.hindi, 1),
    }, mapsGenre: hinMaps);
    return _Spy(
      sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
      initialChip: chip,
    );
  }

  test('under All a query hits both catalogues and alternates', () async {
    final c = make();
    c.searchController.text = 'naruto';
    await c.onRefresh();
    expect(ani.calls, ['naruto|#1']);
    expect(hin.calls, ['naruto|#1']);
    expect(_titles(c), ['a0', 'h0', 'a1', 'h1']);
    expect(c.showBadges, isTrue);
    expect(c.note.value, '');
  });

  test('a throwing catalogue contributes nothing', () async {
    final c = make();
    ani.failWith = Exception('down');
    c.searchController.text = 'naruto';
    await c.onRefresh();
    expect(_titles(c), ['h0', 'h1']);
  });

  test('genre only hindi can map: anikoto is never queried, note says so',
      () async {
    final c = make(aniMaps: false);
    c.setGenre('Isekai');
    await c.onRefresh();
    expect(ani.calls, isEmpty);
    expect(hin.calls, ['|hindi:Isekai#1']);
    expect(_titles(c), ['h0', 'h1']);
    expect(c.note.value, 'Only Hindi results match this filter');
  });

  test('genre only anikoto can map: note names Sub/Dub', () async {
    final c = make(hinMaps: false);
    c.setGenre('Isekai');
    await c.onRefresh();
    expect(hin.calls, isEmpty);
    expect(c.note.value, 'Only Sub/Dub results match this filter');
  });

  test('genre both map: each gets its own filter, no note', () async {
    final c = make();
    c.setGenre('Action');
    await c.onRefresh();
    expect(ani.calls, ['|anikoto:Action#1']);
    expect(hin.calls, ['|hindi:Action#1']);
    expect(c.note.value, '');
  });

  test('Sub/Dub chip queries only anikoto and hides badges', () async {
    final c = make(chip: LanguageFilter.subDub);
    c.searchController.text = 'x';
    await c.onRefresh();
    expect(hin.calls, isEmpty);
    expect(_titles(c), ['a0', 'a1']);
    expect(c.showBadges, isFalse);
  });

  test('page 2 continues per catalogue; empty page ends it', () async {
    final c = make();
    c.searchController.text = 'x';
    await c.onRefresh();
    await c.onLoading();
    expect(_titles(c), ['a0', 'h0', 'a1', 'h1', 'b0', 'i0']);
    await c.onLoading();
    expect(c.hasMore, isFalse);
    final before = ani.calls.length;
    await c.onLoading();
    expect(ani.calls.length, before);
  });

  test('switching chip refilters; empty list fetches the newly allowed',
      () async {
    final c = make(chip: LanguageFilter.subDub);
    c.searchController.text = 'x';
    await c.onRefresh();
    expect(hin.calls, isEmpty);
    await c.setChip(LanguageFilter.hindi);
    expect(hin.calls, ['x|#1']);
    expect(_titles(c), ['h0', 'h1']);
    await c.setChip(LanguageFilter.all);
    // Loaded in two fetches, so each batch stays together.
    expect(_titles(c), ['a0', 'a1', 'h0', 'h1']);
  });

  test('anikoto source maps a genre name to a slug filter', () {
    final s = AnikotoSource(baseUrl: 'http://x');
    expect(s.searchFilterFor('Slice of Life'), 'genres=slice-of-life');
    expect(s.searchFilterFor('Martial Arts'), 'genres=martial-arts');
    expect(s.searchFilterFor('Cartoon'), isNull);
    expect(anikotoGenreFromFilter(s.searchFilterFor('Action')!), 'action');
    expect(s.searchFilterFor(' '), isNull);
  });

  test('genre plus keyword: anikoto is left out and the note says so',
      () async {
    final c = make();
    c.setGenre('Action');
    c.searchController.text = 'naruto';
    await c.onRefresh();
    expect(ani.calls, isEmpty);
    expect(hin.calls, ['naruto|hindi:Action#1']);
    expect(c.note.value, 'Only Hindi results match this filter');
  });

  test('isLoading never sticks when a refresh lands mid-request', () async {
    final c = make();
    c.searchController.text = 'x';
    final first = c.onRefresh();
    // Refresh again while the first is in flight, with nothing left to ask.
    c.setGenre('Cartoon');
    c.chip.value = LanguageFilter.subDub;
    await c.onRefresh();
    await first;
    expect(c.isLoading.value, isFalse);
  });

  test('a load-more page failing twice ends that catalogue, quietly',
      () async {
    final c = make() as _Spy;
    hin.pages[3] = _page('j', CatalogueId.hindi, 1);
    c.searchController.text = 'x';
    await c.onRefresh();
    ani.failWith = StateError('down');
    await c.onLoading();
    await c.onLoading();
    expect(ani.calls, ['x|#1', 'x|#2', 'x|#2']);
    await c.onLoading();
    expect(ani.calls.length, 3);
    // Hindi had results all along: no "Failed to load anime".
    expect(c.notices, 0);
    expect(_titles(c), containsAll(['h0', 'i0', 'j0']));
  });

  test('everything failing with nothing loaded still says so', () async {
    final c = make() as _Spy;
    ani.failWith = StateError('down');
    hin.failWith = StateError('down');
    c.searchController.text = 'x';
    await c.onRefresh();
    expect(c.notices, 1);
  });

  test('a chip switch during an in-flight load fetches once it lands',
      () async {
    final c = make(chip: LanguageFilter.subDub);
    ani.gate = Completer<void>();
    c.searchController.text = 'x';
    final first = c.onRefresh();
    await Future<void>.delayed(Duration.zero);
    await c.setChip(LanguageFilter.hindi);
    expect(hin.calls, isEmpty);
    ani.gate!.complete();
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(hin.calls, ['x|#1']);
    expect(_titles(c), ['h0', 'h1']);
  });
}
