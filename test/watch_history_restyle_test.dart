import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/controllers/watch_anime_history_controller.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

class _Storage extends GetxService implements LocalStorageService {
  @override
  RxList<SmallAnimeDetail> myWatchedHistoryList = <SmallAnimeDetail>[].obs;
  int cleared = 0;
  @override
  void clearMyWatchHistory() {
    cleared++;
    myWatchedHistoryList.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  Future<_Storage> pump(WidgetTester tester, {bool withItem = true}) async {
    final storage = _Storage();
    if (withItem) {
      storage.myWatchedHistoryList.add(SmallAnimeDetail(
          title: 'Frieren', imageUrl: '', detailUrl: '/f', subCount: 1));
    }
    Get.put<LocalStorageService>(storage);
    Get.put(WatchAnimeHistoryController());
    await tester
        .pumpWidget(const GetMaterialApp(home: WatchAnimeHistoryView()));
    await tester.pump();
    return storage;
  }

  testWidgets('empty history shows the shared empty state', (tester) async {
    await pump(tester, withItem: false);
    expect(find.byType(KiroEmptyState), findsOneWidget);
    expect(find.text('No history yet'), findsOneWidget);
    expect(tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar)).title,
        'Watch history');
  });

  testWidgets('Cancel keeps the history', (tester) async {
    final storage = await pump(tester);
    await tester.tap(find.byTooltip('Clear history'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm Clear History'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(storage.cleared, 0);
  });

  testWidgets('Clear, then Delete All, calls clearMyWatchHistory',
      (tester) async {
    final storage = await pump(tester);
    await tester.tap(find.byTooltip('Clear history'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete All'));
    await tester.pumpAndSettle();
    expect(storage.cleared, 1);
    expect(find.text('No history yet'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Mugen Pro page: navy background, a 44 dp clear button',
      (tester) async {
    await pump(tester);
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, KiroTokens.background);
    expect(tester.getSize(find.byTooltip('Clear history')), const Size(44, 44));
    expect(find.bySemanticsLabel('Clear history'), findsOneWidget);
  });

  for (final size in const [Size(360, 800), Size(800, 360), Size(1024, 768)]) {
    testWidgets('no overflow at $size, with and without history',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final storage = await pump(tester);
      expect(tester.takeException(), isNull);
      storage.myWatchedHistoryList.clear();
      await tester.pump();
      expect(find.byType(KiroEmptyState), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
