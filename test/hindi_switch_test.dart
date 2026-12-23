import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/search/controllers/search_controller.dart';
import 'package:suraj_anime/app/modules/view-more/controllers/view_more_controller.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';

PreferredLanguage memoryLanguage(Map<String, Object?> box) => PreferredLanguage(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
      remove: box.remove,
    );

SmallAnimeDetail _c(String title, CatalogueId id) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: id == CatalogueId.hindi ? '/series/$title/' : title,
    subCount: 1,
    source: id.key);

List<SmallAnimeDetail> _row(String prefix, CatalogueId id, int n) =>
    [for (var i = 0; i < n; i++) _c('$prefix$i', id)];

class _FakeSource implements CatalogueSource {
  _FakeSource(this.id, this.feed);

  @override
  final CatalogueId id;
  final HomeFeed Function() feed;

  @override
  Future<HomeFeed> home() async => feed();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Hindi switch: off means Home, Search and View all show Sub/Dub only.
void main() {
  group('the rules', () {
    test('the switch lets through both catalogues, or Sub/Dub only', () {
      expect(switchFilter(showHindi: true), LanguageFilter.all);
      expect(switchFilter(showHindi: false), LanguageFilter.subDub);
    });

    test('Hindi on keeps every chip; Hindi off narrows every chip to Sub/Dub',
        () {
      for (final chip in LanguageFilter.values) {
        expect(effectiveFilter(chip, showHindi: true), chip);
        expect(effectiveFilter(chip, showHindi: false), LanguageFilter.subDub);
      }
    });

    test('with Hindi off a kept Hindi chip is drawn as All', () {
      expect(shownChip(LanguageFilter.hindi, showHindi: false),
          LanguageFilter.all);
      expect(shownChip(LanguageFilter.subDub, showHindi: false),
          LanguageFilter.subDub);
      expect(
          shownChip(LanguageFilter.all, showHindi: false), LanguageFilter.all);
      for (final chip in LanguageFilter.values) {
        expect(shownChip(chip, showHindi: true), chip);
      }
    });

    test('the Hindi filter drops Hindi items only', () {
      final mixed = [
        _c('a', CatalogueId.anikoto),
        _c('h', CatalogueId.hindi),
        _c('b', CatalogueId.anikoto),
      ];
      expect(
          filterItems(mixed, switchFilter(showHindi: false))
              .map((e) => e.title),
          ['a', 'b']);
      expect(filterItems(mixed, switchFilter(showHindi: true)).length, 3);
    });

    test('all_hindi needs both all-episode alerts and Hindi on', () {
      expect(kAllHindiTopic, 'all_hindi');
      expect(
          wantsAllHindiTopic(newEpisodeAlerts: true, showHindi: true), isTrue);
      expect(wantsAllHindiTopic(newEpisodeAlerts: true, showHindi: false),
          isFalse);
      expect(wantsAllHindiTopic(newEpisodeAlerts: false, showHindi: true),
          isFalse);
      expect(wantsAllHindiTopic(newEpisodeAlerts: false, showHindi: false),
          isFalse);
    });
  });

  group('setShowHindi', () {
    test('stores the switch, ticks, and is sent with the sync', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      expect(pref.syncFields(), isEmpty);
      pref.setShowHindi(false);
      expect(pref.showHindi, isFalse);
      expect(pref.changes.value, 1);
      expect(pref.syncFields(), {'showHindi': false});
      // The language and the question are untouched.
      expect(pref.code, isNull);
      expect(pref.answered, isFalse);
    });

    test('the same value writes nothing', () {
      final pref = memoryLanguage({kShowHindiKey: true});
      pref.setShowHindi(true);
      expect(pref.changes.value, 0);
    });

    test('keeps the chosen language in the sync', () {
      final pref = memoryLanguage({});
      pref.choose('en');
      pref.setShowHindi(true);
      expect(pref.syncFields(), {'preferredLanguage': 'en', 'showHindi': true});
    });

    test('an install with no stored switch shows Hindi, as today', () {
      expect(memoryLanguage({}).showHindi, isTrue);
    });
  });

  group('with GetStorage', () {
    var n = 0;
    late GetStorage box;

    setUpAll(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      final dir = Directory.systemTemp.createTempSync('gs_test').path;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir,
      );
    });

    setUp(() async {
      final name = 'hindi_switch_${n++}';
      await GetStorage.init(name);
      box = GetStorage(name);
      await box.erase();
      Get.reset();
    });

    tearDown(Get.reset);

    test('HomeFilter: no stored switch means the chip alone decides', () {
      final f = HomeFilter(box: box);
      f.set(LanguageFilter.hindi);
      expect(f.hindiOn, isTrue);
      expect(f.effective, LanguageFilter.hindi);
      expect(f.shown, LanguageFilter.hindi);
    });

    test('HomeFilter reads the switch from its own box', () async {
      await box.write(kShowHindiKey, false);
      final f = HomeFilter(box: box);
      expect(f.hindiOn, isFalse);
      expect(f.effective, LanguageFilter.subDub);
      expect(f.showsHindi, isFalse);
    });

    test('HomeFilter: Hindi off narrows, and the kept chip comes back on', () {
      final pref = memoryLanguage({});
      final f = HomeFilter(box: box, language: pref);
      f.set(LanguageFilter.hindi);
      pref.setShowHindi(false);
      expect(f.effective, LanguageFilter.subDub);
      expect(f.shown, LanguageFilter.all);
      expect(f.showsHindi, isFalse);
      expect(f.showsSubDub, isTrue);
      // The chip itself is kept.
      expect(f.filter.value, LanguageFilter.hindi);
      pref.setShowHindi(true);
      expect(f.effective, LanguageFilter.hindi);
    });

    test('Home with Hindi off: Sub/Dub shelves only, Hindi shelves hidden',
        () async {
      final pref = memoryLanguage({});
      final filter = HomeFilter(box: box, language: pref);
      final c = HiAnimeHomeController(
        bestFetcher: (w) async => [_c('best-$w', CatalogueId.hindi)],
        sourceOf: (id) => id == CatalogueId.anikoto
            ? _FakeSource(
                id,
                () => [
                      _row('spot', CatalogueId.anikoto, 3),
                      _row('srec', CatalogueId.anikoto, 2),
                      _row('sadd', CatalogueId.anikoto, 2),
                      [],
                    ])
            : _FakeSource(
                id,
                () => [
                      _row('trend', CatalogueId.hindi, 3),
                      _row('hrec', CatalogueId.hindi, 2),
                      _row('cart', CatalogueId.hindi, 2),
                      _row('mov', CatalogueId.hindi, 2),
                    ]),
        filter: filter,
        box: box,
      );
      await c.refreshHome();
      expect(c.heroItems.length, 6);

      pref.setShowHindi(false);
      for (final chip in LanguageFilter.values) {
        filter.set(chip);
        expect(c.heroItems.map((e) => e.title), ['spot0', 'spot1', 'spot2']);
        expect(
            c.recentlyUpdated.map((m) => m.primary.title), ['srec0', 'srec1']);
        expect(c.recentlyAdded.length, 2);
        expect(c.cartoon, isEmpty);
        expect(c.movies, isEmpty);
        expect(c.showHindiShelves, isFalse);
      }

      pref.setShowHindi(true);
      filter.set(LanguageFilter.all);
      expect(c.heroItems.length, 6);
      expect(c.showHindiShelves, isTrue);
    });

    test('Search with Hindi off starts on the kept chip but shows Sub/Dub', () {
      var on = false;
      final s = SearchViewController(
        sourceById: (id) => throw 'no fetch',
        initialChip: LanguageFilter.all,
        showHindi: () => on,
      );
      expect(s.effectiveChip, LanguageFilter.subDub);
      expect(s.showBadges, isFalse);
      expect(s.shownChipValue, LanguageFilter.all);
      on = true;
      expect(s.effectiveChip, LanguageFilter.all);
      expect(s.showBadges, isTrue);
    });

    test('Search takes the Home chip as drawn (a kept Hindi chip is All)',
        () async {
      await box.write(kShowHindiKey, false);
      final f = HomeFilter(box: box)..set(LanguageFilter.hindi);
      Get.put<HomeFilter>(f);
      final s = SearchViewController(sourceById: (id) => throw 'no fetch');
      expect(s.chip.value, LanguageFilter.all);
      expect(s.hindiOn, isFalse);
      expect(s.effectiveChip, LanguageFilter.subDub);
    });
    test('View all: a mixed listing is narrowed, a Hindi-only one is not',
        () async {
      await box.write(kShowHindiKey, false);
      Get.put<HomeFilter>(HomeFilter(box: box));
      final mixed = ViewMoreController(
        args: const ViewMoreArgs(title: 'Mixed', apis: {
          CatalogueId.anikoto: '/a',
          CatalogueId.hindi: '/h',
        }),
        sourceById: (id) => throw 'no fetch',
      );
      expect(mixed.hindiOn, isFalse);
      expect(mixed.effectiveChip, LanguageFilter.subDub);
      expect(mixed.showBadges, isFalse);
      final hindiOnly = ViewMoreController(
        args: const ViewMoreArgs(
            title: 'Movies', apis: {CatalogueId.hindi: '/h'}),
        sourceById: (id) => throw 'no fetch',
      );
      expect(hindiOnly.effectiveChip, LanguageFilter.all);
    });
  });
}
