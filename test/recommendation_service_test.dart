import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

SmallAnimeDetail _a(String url, [String? title]) => SmallAnimeDetail(
    title: title ?? url, imageUrl: '', detailUrl: url, subCount: 0);

class _Lists extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api extends GetxService implements ApiServiceProvider {
  final asked = <String>[];
  Map<String, List<SmallAnimeDetail>> listings = {};
  Completer<void>? hold;

  @override
  Future<List<SmallAnimeDetail>> getSearchAnimeList({
    required String query,
    String filterList = '',
    required int page,
  }) async {
    asked.add(filterList);
    await hold?.future;
    final found = listings[filterList];
    if (found == null) throw Exception('offline');
    return found;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Lists lists;
  late _Api api;
  late RecommendationService service;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('recommend_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await GetStorage.init();
  });

  setUp(() async {
    await GetStorage().erase();
    lists = Get.put<LocalStorageService>(_Lists()) as _Lists;
    api = Get.put<ApiServiceProvider>(_Api()) as _Api;
    service = Get.put(RecommendationService());
    service.noteGenres('/dn', ['Thriller']);
    service.noteGenres('/ds', ['Shounen']);
    api.listings = {
      '/category/genre/thriller': [_a('/dn'), _a('/paprika')],
      '/category/genre/shounen': [_a('/bleach')],
    };
  });

  tearDown(Get.reset);

  List<String> shelf() =>
      service.recommendations.map((a) => a.detailUrl).toList();
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 1000));

  test('follows the list: a title added, then removed', () async {
    lists.myAnimeList.add(_a('/dn'));
    await settle();
    expect(shelf(), ['/paprika']);

    lists.myAnimeList.clear();
    await settle();
    expect(shelf(), isEmpty);
  });

  test('a list that did not change is not fetched again', () async {
    lists.myAnimeList.add(_a('/dn'));
    await service.refresh();
    final asked = api.asked.length;
    lists.myAnimeList.refresh(); // what the sync at launch does
    await settle();
    expect(api.asked.length, asked);
  });

  test('a title added while the shelf is loading is not missed', () async {
    lists.myAnimeList.add(_a('/dn'));
    api.hold = Completer<void>();
    final first = service.refresh();
    lists.myAnimeList.add(_a('/ds'));
    await settle();
    api.hold!.complete();
    await first;
    expect(shelf().toSet(), {'/paprika', '/bleach'});
  });

  test('offline keeps the shelf, and the next change tries again', () async {
    lists.myAnimeList.add(_a('/dn'));
    await service.refresh();
    final online = api.listings;
    api.listings = {};
    await service.refresh();
    expect(shelf(), ['/paprika']);

    api.listings = online;
    final asked = api.asked.length;
    await service.refreshIfProfileChanged();
    expect(api.asked.length, greaterThan(asked));
  });

  test('one title under two addresses is offered once', () async {
    api.listings['/category/genre/thriller'] = [
      _a('/dn-2', 'Death Note'),
      _a('/hikaru', 'The Summer Hikaru Died'),
      _a('/hikaru-2', 'The Summer Hikaru Died '),
    ];
    lists.myAnimeList.add(_a('/dn', 'Death Note'));
    await service.refresh();
    expect(shelf(), ['/hikaru']);
  });
}
