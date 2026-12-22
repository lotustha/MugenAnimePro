import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

import 'support/storage_probe.dart';

/// Answers each request with what [answer] makes of it.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);

  final Object? Function(RequestOptions options) answer;
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.uri.path);
    final body = answer(options);
    if (body == null) {
      return ResponseBody.fromString('gone', 500);
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _hindiDetails({required Object? isAdult}) => {
      'data': [
        {
          'title': 'A title',
          'imageUrl': 'https://x/1.jpg',
          if (isAdult != null) 'isAdult': isAdult,
        },
        <Object?>[],
        <Object?>[],
      ]
    };

AdultMode _mode(bool on) {
  final box = <String, Object?>{kAdultModeKey: on};
  return AdultMode(read: (k) => box[k], write: (k, v) => box[k] = v);
}

/// Where the app learns which titles are 18+: the two details fetchers,
/// and nowhere else.
void main() {
  group('a Hindi details answer', () {
    late AdultTitles titles;
    setUp(() => titles = AdultTitles.memory(mode: _mode(false)));

    test('that says adult is remembered under the title path', () {
      recordAdultAnswer('/series/Overflow',
          parseHiAnimeDetail(_hindiDetails(isAdult: true)),
          titles: titles);
      expect(titles.isAdult('/series/overflow/'), isTrue);
      expect(titles.blocks('https://animesalt.cx/series/overflow/'), isTrue);
    });

    test('that says not adult clears an earlier mark', () {
      titles.mark('/series/a/', adult: true);
      recordAdultAnswer(
          '/series/a/', parseHiAnimeDetail(_hindiDetails(isAdult: false)),
          titles: titles);
      expect(titles.isAdult('/series/a/'), isFalse);
    });

    test('with no flag at all counts as not adult', () {
      titles.mark('/series/a/', adult: true);
      recordAdultAnswer(
          '/series/a/', parseHiAnimeDetail(_hindiDetails(isAdult: null)),
          titles: titles);
      expect(titles.isAdult('/series/a/'), isFalse);
    });

    test('is recorded whichever mode is on', () {
      final on = AdultTitles.memory(mode: _mode(true));
      recordAdultAnswer(
          '/series/a/', parseHiAnimeDetail(_hindiDetails(isAdult: true)),
          titles: on);
      expect(on.isAdult('/series/a/'), isTrue);
      expect(on.blocks('/series/a/'), isFalse);
    });

    test('that is not a details list records nothing', () {
      titles.mark('/series/a/', adult: true);
      recordAdultAnswer('/series/a/', const [], titles: titles);
      recordAdultAnswer('/series/a/', const ['x', [], []], titles: titles);
      expect(titles.isAdult('/series/a/'), isTrue);
    });

    test('where the sets were never loaded, nothing is touched', () {
      AdultTitles.debugInstance = null;
      recordAdultAnswer(
          '/series/a/', parseHiAnimeDetail(_hindiDetails(isAdult: true)));
      expect(AdultTitles.loaded, isNull);
    });
  });

  group('ApiServiceProvider.getHiAnimeDetailsExternalServer', () {
    late ApiServiceProvider api;
    late _Adapter adapter;
    late bool adult;
    late bool fail;

    setUpAll(() async {
      useTempStorageDir('gs_adult_marking');
      await GetStorage.init();
    });

    setUp(() async {
      await GetStorage().erase();
      await GetStorage()
          .write('serverConfig', {'hindiAnimeApi': 'http://api.test'});
      Get.put(GlobalSettingsProvider());
      AdultTitles.debugInstance = AdultTitles.memory(mode: _mode(false));
      adult = true;
      fail = false;
      adapter = _Adapter((_) => fail ? null : _hindiDetails(isAdult: adult));
      api = ApiServiceProvider();
      api.dioExternalServer.httpClientAdapter = adapter;
    });
    tearDown(() {
      AdultTitles.debugInstance = null;
      Get.reset();
    });

    test('marks the title it fetched, and unmarks it on a later "not adult"',
        () async {
      final details = await api
          .getHiAnimeDetailsExternalServer('https://site.test/series/Overflow/');
      expect((details[0] as Anime).isAdult, isTrue);
      expect(adapter.paths.single, '/series/Overflow/');
      expect(AdultTitles.instance.blocks('/series/overflow/'), isTrue);

      adult = false;
      await api.getHiAnimeDetailsExternalServer('/series/overflow/');
      expect(AdultTitles.instance.isAdult('/series/overflow/'), isFalse);
    });

    test('a failed fetch leaves the mark alone', () async {
      await api.getHiAnimeDetailsExternalServer('/series/overflow/');
      fail = true;
      await expectLater(
          api.getHiAnimeDetailsExternalServer('/series/overflow/'),
          throwsA(isA<DioException>()));
      expect(AdultTitles.instance.isAdult('/series/overflow/'), isTrue);
    });

    test('getHiAnimeDetails goes the same way', () async {
      await api.getHiAnimeDetails('/series/x/');
      expect(AdultTitles.instance.isAdult('/series/x/'), isTrue);
    });
  });

  group('AnikotoSource.details', () {
    late AdultTitles titles;
    late Object? Function(RequestOptions) answer;
    late AnikotoSource source;

    setUp(() {
      titles = AdultTitles.memory(mode: _mode(false));
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = _Adapter((o) => answer(o));
      source =
          AnikotoSource(baseUrl: 'http://x', dio: dio, adultTitles: titles);
    });

    Map<String, dynamic> info(String id, {Object? isAdult}) => {
          'id': id,
          'title': 'Some show',
          'episodes': <Object?>[],
          if (isAdult != null) 'isAdult': isAdult,
        };

    test('an adult answer is remembered under the id', () async {
      answer = (_) => info('some-show-12ab', isAdult: true);
      final bundle = await source.details('some-show-12ab');
      expect(bundle.anime.isAdult, isTrue);
      expect(titles.blocks('some-show-12ab'), isTrue);
      expect(titles.blocks('Some-Show-12ab'), isTrue);
    });

    test('the id asked for and the id answered are both remembered',
        () async {
      answer = (_) => info('some-show-12ab', isAdult: true);
      await source.details('some-show');
      expect(titles.isAdult('some-show'), isTrue);
      expect(titles.isAdult('some-show-12ab'), isTrue);
    });

    test('a later answer that says not adult clears the mark', () async {
      answer = (_) => info('s-1', isAdult: true);
      await source.details('s-1');
      answer = (_) => info('s-1');
      await source.details('s-1');
      expect(titles.isAdult('s-1'), isFalse);
    });

    test('is recorded whichever mode is on', () async {
      final on = AdultTitles.memory(mode: _mode(true));
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = _Adapter((_) => info('s-1', isAdult: true));
      await AnikotoSource(baseUrl: 'http://x', dio: dio, adultTitles: on)
          .details('s-1');
      expect(on.isAdult('s-1'), isTrue);
    });

    test('a failed fetch, or a body that is not a title, clears nothing',
        () async {
      titles.mark('s-1', adult: true);
      answer = (_) => null;
      await expectLater(source.details('s-1'), throwsA(isA<DioException>()));
      expect(titles.isAdult('s-1'), isTrue);

      answer = (_) => {'error': 'not found'};
      await source.details('s-1');
      expect(titles.isAdult('s-1'), isTrue);
    });

    test('where the sets were never loaded, nothing is touched', () async {
      AdultTitles.debugInstance = null;
      final dio = Dio(BaseOptions(baseUrl: 'http://x'))
        ..httpClientAdapter = _Adapter((_) => info('s-1', isAdult: true));
      await AnikotoSource(baseUrl: 'http://x', dio: dio).details('s-1');
      expect(AdultTitles.loaded, isNull);
    });
  });

  test('main loads the sets at startup and asks the backend once', () {
    final main = File('lib/main.dart').readAsStringSync();
    final load = main.indexOf('AdultTitles.load();');
    expect(load, greaterThan(main.indexOf('await GetStorage.init();')),
        reason: 'the sets are read right after storage opens');
    expect(load, lessThan(main.indexOf('runApp(')));
    expect('refreshFromServer()'.allMatches(main), hasLength(1));
    expect(main.indexOf('refreshFromServer()'),
        greaterThan(main.indexOf('serverConfigReady = _loadServerConfig')),
        reason: 'only once the server config is known');
  });
}
