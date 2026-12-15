import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';

import 'support/storage_probe.dart';

/// The detailUrl -> genres map behind "Recommended for you". It grows by one
/// entry the first time a title is opened, and that used to be a flush of the
/// whole default box as the detail page swapped its skeleton for content.
class _Api extends GetxService implements ApiServiceProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const key = 'animeGenreCache';
  late String dir;
  late GetStorage box;

  setUpAll(() async {
    dir = useTempStorageDir('gs_genre_cache');
    await GetStorage.init();
    box = GetStorage();
  });

  setUp(() async {
    await emptyBox(box);
    Get.reset();
    Get.put<ApiServiceProvider>(_Api());
  });

  tearDown(() {
    stopProbing(box);
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  RecommendationService service() => RecommendationService()..onInit();

  test('opening a new title costs no flush; the map is written in the '
      'background', () async {
    final disk = probeFlushes(box);
    await disk.settled();
    disk.flushes = 0;

    service().noteGenres('/series/naruto/', ['Action', 'Adventure']);
    await disk.settled();
    expect(disk.flushes, 0);
    expect(box.read<Map>(key), {
      '/series/naruto/': ['Action', 'Adventure']
    });

    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await disk.settled();
    expect(disk.flushes, 1);
    expect(boxOnDisk(dir)[key], {
      '/series/naruto/': ['Action', 'Adventure']
    });
  });

  test('a later service sees what an earlier one noted', () async {
    service().noteGenres('/series/naruto/', ['Action']);
    final disk = probeFlushes(box);
    await disk.settled();
    disk.flushes = 0;

    // Unchanged for the new service: it read the entry back.
    service().noteGenres('/series/naruto/', ['Action']);
    await disk.settled();
    expect(disk.flushes, 0);
    expect(box.read<Map>(key)!.keys, ['/series/naruto/']);
  });

  test('a map stored by the build before this one is kept and added to',
      () async {
    await box.write(key, {
      '/series/bleach/': ['Action'],
    });
    service().noteGenres('/series/naruto/', ['Adventure']);
    expect(box.read<Map>(key), {
      '/series/bleach/': ['Action'],
      '/series/naruto/': ['Adventure'],
    });
  });
}
