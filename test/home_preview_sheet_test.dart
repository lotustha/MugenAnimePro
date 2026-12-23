import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_preview_sheet.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

// The quick-preview sheet a home card opens, after the "Kiro" mock: handle
// and close, the 4/12 poster beside tag, rating, title, meta and synopsis,
// Play and My List, then More info.

class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) =>
      myAnimeList.any((a) => a.title == anime.title);

  @override
  void toggleFavorite(SmallAnimeDetail anime) => isAnimeInMyList(anime)
      ? myAnimeList.removeWhere((a) => a.title == anime.title)
      : myAnimeList.add(anime);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRatings extends GetxService implements RatingService {
  @override
  Future<RatingSummary> summaryFor(
          {required String targetType, required String targetId}) async =>
      const RatingSummary(average: 4.9, count: 120);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title, {String source = 'hindi'}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: '/$source/${title.toLowerCase().replaceAll(' ', '-')}',
      subCount: 0,
      type: 'TV',
      episodeCount: 25,
      source: source,
    );

late _FakeStorage _storage;

Future<void> _open(
  WidgetTester t,
  MixedCard card, {
  Size size = const Size(393, 852),
  double textScale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(GetMaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: const Scaffold(),
  ));
  showHomePreview(card);
  await t.pumpAndSettle();
}

void main() {
  setUp(() {
    Get.reset();
    _storage = _FakeStorage();
    Get.put<LocalStorageService>(_storage);
    Get.put<RatingService>(_FakeRatings());
  });

  tearDown(() {
    openAnimeDetailOverride = null;
    openWatchDirectOverride = null;
    Get.reset();
  });

  test('meta: type, episodes and the first genre', () {
    expect(previewMeta(_item('Solo Leveling'), null), 'TV · 25 eps');
  });

  testWidgets(
      'layout: handle, close, 4/12 poster at 3:4, tag, rating, '
      'title, two equal buttons, More info', (t) async {
    await _open(t, MixedCard(_item('Solo Leveling')));
    final sheet = t.getRect(find.byKey(HomePreviewSheet.surfaceKey));
    expect(sheet.bottom, 852);
    final poster = t.getRect(find.byKey(HomePreviewSheet.posterKey));
    const col = (393 - 32 - 11 * 12) / 12;
    expect(poster.left, 16);
    expect(poster.width, closeTo(4 * col + 3 * 12, 0.01));
    expect(poster.height, closeTo(poster.width * 4 / 3, 0.01));
    // Handle (12) and a 16 gap under the 8 top padding.
    expect(poster.top - sheet.top, closeTo(8 + 12 + 16, 0.5));

    expect(find.text('HINDI'), findsOneWidget);
    expect(find.text('4.9'), findsOneWidget);
    final title = t.widget<Text>(find.text('Solo Leveling'));
    expect(title.style, KiroText.headlineMd);
    expect(find.text('TV · 25 eps'), findsOneWidget);

    final close = t.getRect(find.byKey(HomePreviewSheet.closeKey));
    expect(close.size, const Size(44, 44));
    expect(close.right, closeTo(sheet.right - 10, 0.01));

    final play = t.getRect(find.widgetWithText(KiroButton, 'Play'));
    final list = t.getRect(find.widgetWithText(KiroButton, 'My List'));
    expect(play.width, closeTo(list.width, 0.01));
    expect(play.height, greaterThanOrEqualTo(44));
    expect(t.getRect(find.byKey(HomePreviewSheet.moreInfoKey)).height,
        greaterThanOrEqualTo(44));
    expect(find.text('More info'), findsOneWidget);
  });

  testWidgets('My List toggles to In My List with a tick', (t) async {
    await _open(t, MixedCard(_item('Solo Leveling')));
    await t.tap(find.text('My List'));
    await t.pump();
    expect(find.text('In My List'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(_storage.myAnimeList, hasLength(1));
  });

  testWidgets(
      'Play closes the sheet and opens the watch flow; Continue '
      'once watched', (t) async {
    final opened = <SmallAnimeDetail>[];
    openWatchDirectOverride = opened.add;
    final item = _item('Solo Leveling');
    _storage.myWatchedHistoryList.add(item);
    await _open(t, MixedCard(item));
    expect(find.text('Continue'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(opened, [item]);
    expect(find.byType(HomePreviewSheet), findsNothing);
  });

  testWidgets('More info opens the detail page; close dismisses', (t) async {
    final detail = <SmallAnimeDetail>[];
    openAnimeDetailOverride = detail.add;
    final item = _item('Solo Leveling');
    await _open(t, MixedCard(item));
    await t.tap(find.byKey(HomePreviewSheet.moreInfoKey));
    await t.pumpAndSettle();
    expect(detail, [item]);
    expect(find.byType(HomePreviewSheet), findsNothing);

    showHomePreview(MixedCard(item));
    await t.pumpAndSettle();
    await t.tap(find.byKey(HomePreviewSheet.closeKey));
    await t.pumpAndSettle();
    expect(find.byType(HomePreviewSheet), findsNothing);
  });

  testWidgets('drag down dismisses', (t) async {
    await _open(t, MixedCard(_item('Solo Leveling')));
    await t.drag(find.text('Solo Leveling'), const Offset(0, 500));
    await t.pumpAndSettle();
    expect(find.byType(HomePreviewSheet), findsNothing);
  });

  testWidgets('a dual card: both tags and a Play per catalogue', (t) async {
    final opened = <SmallAnimeDetail>[];
    openWatchDirectOverride = opened.add;
    final sub = _item('Naruto', source: 'anikoto');
    final hindi = _item('Naruto');
    await _open(t, MixedCard(sub, hindi));
    expect(find.text('SUB'), findsOneWidget);
    expect(find.text('HINDI'), findsOneWidget);
    await t.tap(find.text('Play in Hindi'));
    await t.pumpAndSettle();
    expect(opened, [hindi]);
  });

  for (final (name, size) in [
    ('360x800', const Size(360, 800)),
    ('landscape 915x412', const Size(915, 412)),
  ]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$name at $scale: nothing overflows', (t) async {
        await _open(
          t,
          MixedCard(
              _item('That Time I Got Reincarnated as a Slime',
                  source: 'anikoto'),
              _item('That Time I Got Reincarnated as a Slime')),
          size: size,
          textScale: scale,
        );
        expect(t.takeException(), isNull);
        final sheet = t.getRect(find.byKey(HomePreviewSheet.surfaceKey));
        expect(sheet.width, lessThanOrEqualTo(kPreviewMaxWidth));
        await t.scrollUntilVisible(find.text('More info'), 100,
            scrollable: find.byType(Scrollable).last);
        expect(t.takeException(), isNull);
      });
    }
  }
}
