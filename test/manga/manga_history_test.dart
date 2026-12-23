import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/modules/manga_history/controllers/manga_history_controller.dart';
import 'package:suraj_anime/app/modules/manga_history/views/manga_history_view.dart';

import 'fake_manga_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

Future<({FakeMangaApi api, MangaLocal local})> _pump(
  WidgetTester tester, {
  required bool signedIn,
  List<String> server = const [],
  List<String> local = const [],
  Size size = const Size(1080, 2400),
  double pixelRatio = 2.75,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  final api = FakeMangaApi()
    ..historyEntries = [for (final s in server) entry(s, title: 'Title $s')];
  final box = GetStorage(MangaLocal.boxName);
  final mangaLocal = MangaLocal(box: box);
  mangaLocal.localHistory = [
    for (final s in local) entry(s, title: 'Title $s')
  ];
  Get.put<MangaApi>(api);
  Get.put(MangaHistoryController(
      api: api, local: mangaLocal, signedIn: () => signedIn));
  await tester.pumpWidget(const GetMaterialApp(home: MangaHistoryView()));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return (api: api, local: mangaLocal);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('manga_gs').path,
    );
    await GetStorage.init(MangaLocal.boxName);
  });

  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
  });
  tearDown(Get.reset);

  testWidgets('renders the server entries', (tester) async {
    await _pump(tester, signedIn: true, server: ['a', 'b']);
    expect(find.text('Title a'), findsOneWidget);
    expect(find.text('Title b'), findsOneWidget);
  });

  testWidgets('delete removes the row and calls the API', (tester) async {
    final h = await _pump(tester, signedIn: true, server: ['a', 'b']);
    await tester.tap(find.byTooltip('Remove from history').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(h.api.deleted, ['a']);
    expect(find.text('Title a'), findsNothing);
    expect(find.text('Title b'), findsOneWidget);
  });

  testWidgets('shows the empty state', (tester) async {
    await _pump(tester, signedIn: true);
    expect(find.text('Nothing read yet'), findsOneWidget);
  });

  testWidgets('signed out reads and deletes from localHistory', (tester) async {
    final h = await _pump(tester,
        signedIn: false, server: ['server'], local: ['x', 'y']);
    expect(find.text('Title x'), findsOneWidget);
    expect(find.text('Title server'), findsNothing);

    await tester.tap(find.byTooltip('Remove from history').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Title x'), findsNothing);
    expect(h.local.localHistory.map((e) => e.slug), ['y']);
    expect(h.api.deleted, isEmpty);
  });

  testWidgets('shared app bar, KiroEmptyState, 40x56 cover and red progress',
      (tester) async {
    await _pump(tester, signedIn: true);
    expect(find.byType(KiroEmptyState), findsOneWidget);
    expect(find.text('Nothing read yet'), findsOneWidget);
    final bar = tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar));
    expect(bar.title, 'Reading history');
  });

  testWidgets('a tile has a 40x56 thumb and the brand progress bar',
      (tester) async {
    await _pump(tester, signedIn: true, server: ['a']);
    expect(find.byType(KiroPageAppBar), findsOneWidget);
    final thumb = find.byKey(const ValueKey('history-thumb-a'));
    expect(tester.getSize(thumb), const Size(40, 56));
    final bar = tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(bar.color, KiroTokens.primary);
  });

  group('by size', () {
    final row = find.byKey(const ValueKey('history-a'));

    for (final size in const [Size(776, 1242), Size(1164, 776)]) {
      testWidgets('a tablet $size: rows are a centred column at most 720 wide',
          (tester) async {
        await _pump(tester,
            signedIn: true, server: ['a', 'b'], size: size, pixelRatio: 1);
        final r = tester.getRect(row);
        expect(r.width, 720);
        expect(r.center.dx, size.width / 2);
        // The list still spans the page, so it scrolls from the margins.
        expect(
            tester
                .getSize(find.byKey(const ValueKey('manga-history-list')))
                .width,
            size.width);
        expect(tester.getSize(find.byKey(const ValueKey('history-thumb-a'))),
            const Size(40, 56));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a tablet: delete still removes the row', (tester) async {
      final h = await _pump(tester,
          signedIn: true,
          server: ['a', 'b'],
          size: const Size(1164, 776),
          pixelRatio: 1);
      await tester.tap(find.byTooltip('Remove from history').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(h.api.deleted, ['a']);
      expect(find.text('Title a'), findsNothing);
    });

    testWidgets('a phone: rows are the width of the screen, as before',
        (tester) async {
      await _pump(tester,
          signedIn: true,
          server: ['a'],
          size: const Size(390, 844),
          pixelRatio: 1);
      final r = tester.getRect(row);
      expect(r.left, 0);
      expect(r.width, 390);
      expect(tester.getRect(find.byKey(const ValueKey('history-thumb-a'))).left,
          16);
    });

    // 832 x 384 is a medium window, and still a phone.
    testWidgets('a phone turned sideways: rows are not capped', (tester) async {
      await _pump(tester,
          signedIn: true,
          server: ['a'],
          size: const Size(832, 384),
          pixelRatio: 1);
      final r = tester.getRect(row);
      expect(r.left, 0);
      expect(r.width, 832);
      expect(tester.getRect(find.byKey(const ValueKey('history-thumb-a'))).left,
          20);
      expect(tester.takeException(), isNull);
    });
  });
}
