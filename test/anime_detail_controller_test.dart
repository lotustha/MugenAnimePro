import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';

// Opening a title used to decode its poster a second time (120 px wide) and
// run a palette extraction on the UI isolate, for a colour no widget read;
// the controller also wrote a second unread colour on every scroll tick.
// These tests pin that neither happens, and what the page still needs.

class _FakeApi extends GetxService implements ApiServiceProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) => true;

  @override
  bool isNotificationSubscribed(String animeTitle) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _item = SmallAnimeDetail(
  title: 'Naruto',
  imageUrl: 'https://x.test/naruto.jpg',
  detailUrl: '/anikoto/naruto',
  subCount: 220,
  source: 'anikoto',
);

void main() {
  setUp(() {
    // The image cache is one per isolate: start each test with it empty.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    Get.put<ApiServiceProvider>(_FakeApi());
    Get.put<LocalStorageService>(_FakeStorage());
  });

  tearDown(() {
    Get.testMode = false;
    Get.routing.args = null;
    Get.reset();
  });

  testWidgets('opening a title starts no image load of its own', (t) async {
    Get.routing.args = _item;
    final c = AnimeDetailController()..onInit();
    final cache = PaintingBinding.instance.imageCache;
    expect(cache.pendingImageCount, 0);
    expect(cache.liveImageCount, 0);
    // The palette's 15 s timeout used to fire here, into nobody.
    await t.pump(const Duration(seconds: 20));
    expect(t.takeException(), isNull);
    c.onClose();
  });

  testWidgets('what the page needs from the tapped item is there at once',
      (t) async {
    Get.routing.args = _item;
    final c = AnimeDetailController()..onInit();
    expect(c.anime.value, same(_item));
    expect(c.animeDetails.value.title, 'Naruto');
    expect(c.animeDetails.value.imageUrl, 'https://x.test/naruto.jpg');
    expect(c.isFavorite.value, isTrue);
    expect(c.isNotificationSubscribed.value, isTrue);
    // No catalogue is registered here, so the load fails and the page falls
    // back to what the list item gave it.
    await t.pump();
    expect(c.isLoadingDetails.value, isFalse);
    c.onClose();
  });

  testWidgets('the scroll controller drives the page and nothing listens in',
      (t) async {
    Get.routing.args = _item;
    final c = AnimeDetailController()..onInit();
    await t.pumpWidget(MaterialApp(
      home: ListView(
        controller: c.scrollController,
        children: [for (var i = 0; i < 40; i++) SizedBox(height: 100)],
      ),
    ));
    await t.drag(find.byType(ListView), const Offset(0, -300));
    await t.pump();
    expect(c.scrollController.offset, greaterThan(200));
    await t.pumpWidget(const SizedBox());
    // The controller itself adds no listener: the one it had wrote a colour
    // nothing read, once per scroll tick.
    // ignore: invalid_use_of_protected_member
    expect(c.scrollController.hasListeners, isFalse);
    expect(t.takeException(), isNull);
    c.onClose();
    // Disposed with the controller.
    expect(() => c.scrollController.addListener(() {}), throwsFlutterError);
  });

  testWidgets('opened with no item: one inert frame, nothing loaded',
      (t) async {
    Get.routing.args = null;
    // onReady sends this route home; there is no navigator here to do it.
    Get.testMode = true;
    final c = AnimeDetailController()..onInit();
    expect(c.anime.value.title, '');
    expect(c.isLoadingDetails.value, isFalse);
    expect(PaintingBinding.instance.imageCache.pendingImageCount, 0);
    await t.pump();
    expect(t.takeException(), isNull);
    c.onClose();
  });
}
