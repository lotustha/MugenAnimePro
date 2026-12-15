import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';

void main() {
  late GetStorage box;
  var n = 0;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // GetStorage needs a documents directory; keep it out of the repo.
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() async {
    final name = 'home_filter_test_${n++}';
    await GetStorage.init(name);
    box = GetStorage(name);
    await box.erase();
  });

  test('defaults to all on an empty box', () {
    final f = HomeFilter(box: box);
    expect(f.filter.value, LanguageFilter.all);
    expect(f.showsHindi, isTrue);
    expect(f.showsSubDub, isTrue);
  });

  test('set persists and a fresh service over the same box reads it', () async {
    final f = HomeFilter(box: box);
    f.set(LanguageFilter.hindi);
    await Future<void>.delayed(Duration.zero);
    expect(HomeFilter(box: box).filter.value, LanguageFilter.hindi);
    expect(f.showsHindi, isTrue);
    expect(f.showsSubDub, isFalse);
  });

  test('the old catalogueLanguageMode key is ignored', () async {
    await box.write('catalogueLanguageMode', 'hindi');
    expect(HomeFilter(box: box).filter.value, LanguageFilter.all);
  });

  test('allows truth table', () {
    expect(LanguageFilter.all.allows(CatalogueId.anikoto), isTrue);
    expect(LanguageFilter.all.allows(CatalogueId.hindi), isTrue);
    expect(LanguageFilter.subDub.allows(CatalogueId.anikoto), isTrue);
    expect(LanguageFilter.subDub.allows(CatalogueId.hindi), isFalse);
    expect(LanguageFilter.hindi.allows(CatalogueId.anikoto), isFalse);
    expect(LanguageFilter.hindi.allows(CatalogueId.hindi), isTrue);
  });

  test('labels are exact', () {
    expect(LanguageFilter.all.label, 'All');
    expect(LanguageFilter.subDub.label, 'Sub/Dub');
    expect(LanguageFilter.hindi.label, 'Hindi');
  });
}
