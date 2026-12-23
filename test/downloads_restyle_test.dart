import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/downloads/controllers/downloads_controller.dart';
import 'package:suraj_anime/app/modules/downloads/views/downloads_view.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

class _FakeDownloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;
  @override
  final progress = <String, double>{}.obs;
  final resumed = <String>[];

  @override
  int get totalBytesUsed => items.fold(0, (s, i) => s + i.totalBytes);

  @override
  Future<void> resume(String key) async => resumed.add(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DownloadItem _item(String key, DownloadStatus status,
        {int bytes = 0, String? fail, int ep = 1}) =>
    DownloadItem(
      key: key,
      animeTitle: 'Frieren',
      animeDetailUrl: '/series/frieren',
      posterUrl: '',
      episodeTitle: 'The Journey',
      episodeLink: '/watch/$key',
      season: null,
      episodeNumber: ep,
      resolution: '720p',
      audioName: '',
      audioLang: '',
      totalBytes: bytes,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime(2026, 1, 1),
      failReason: fail,
    );

Future<_FakeDownloads> _pump(
    WidgetTester tester, List<DownloadItem> items) async {
  final fake = _FakeDownloads()..items.assignAll(items);
  Get.put<DownloadService>(fake);
  Get.put(DownloadsController());
  await tester.pumpWidget(const GetMaterialApp(home: DownloadsView()));
  await tester.pump();
  return fake;
}

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('page chrome is the shared one', (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.done, bytes: 2048)]);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        KiroTokens.background);
    final bar = tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar));
    expect(bar.title, 'Downloads');
    expect(bar.caption, DownloadsController.formatBytes(2048));
    final field = tester.widget<KiroSearchField>(find.byType(KiroSearchField));
    expect(field.hint, 'Search downloads…');
    for (final l in ['All', 'Ready', 'In progress', 'Failed']) {
      expect(find.widgetWithText(KiroPill, l), findsOneWidget, reason: l);
    }
    expect(find.byTooltip('Delete all'), findsOneWidget);
  });

  testWidgets('no bytes means no storage caption', (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.queued)]);
    expect(tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar)).caption,
        isNull);
  });

  testWidgets('no downloads shows the shared empty state', (tester) async {
    await _pump(tester, []);
    expect(find.byType(KiroEmptyState), findsOneWidget);
    expect(find.text('No downloads yet'), findsOneWidget);
    expect(
        find.textContaining('save it here and watch offline'), findsOneWidget);
  });

  testWidgets('filtering to nothing keeps the Nothing matches copy',
      (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.done)]);
    await tester.tap(find.widgetWithText(KiroPill, 'Failed'));
    await tester.pump();
    expect(find.byType(KiroEmptyState), findsOneWidget);
    expect(find.text('Nothing matches'), findsOneWidget);
    expect(find.text('Try a different search or filter'), findsOneWidget);
  });

  testWidgets('a failed row is danger-coloured and tapping retries',
      (tester) async {
    final fake = await _pump(
        tester, [_item('f', DownloadStatus.failed, fail: 'No net')]);
    final status = tester.widget<Text>(find.text('No net · tap to retry'));
    expect(status.style!.color, KiroTokens.error);
    await tester.tap(find.text('E1 · The Journey'));
    expect(fake.resumed, ['f']);
  });

  testWidgets('an active row shows a 2px brand progress line', (tester) async {
    final fake = await _pump(tester, [_item('d', DownloadStatus.downloading)]);
    fake.progress['d'] = 0.5;
    await tester.pump();
    final bars = tester
        .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator))
        .toList();
    expect(bars, hasLength(1));
    expect(bars.single.minHeight, 2);
    expect((bars.single.valueColor as AlwaysStoppedAnimation<Color>).value,
        KiroTokens.primary);
    expect(find.text('50%'), findsOneWidget);
  });

  testWidgets('a ready row uses muted text, not green', (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.done, bytes: 1024)]);
    final icon = tester.widget<Icon>(find.byIcon(Icons.play_circle_fill));
    expect(icon.color, KiroTokens.onSurfaceVariant);
  });

  testWidgets('row delete icon opens the delete confirm', (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.done, bytes: 10)]);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Delete download?'), findsOneWidget);
  });

  testWidgets('header Delete all opens the group confirm', (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.done, bytes: 10)]);
    await tester.tap(find.byTooltip('Delete all'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all downloads?'), findsOneWidget);
  });

  testWidgets('tapping the header collapses and expands the group',
      (tester) async {
    await _pump(tester, [_item('a', DownloadStatus.done, bytes: 10)]);
    expect(find.text('E1 · The Journey'), findsOneWidget);
    await tester.tap(find.text('Frieren'));
    await tester.pump();
    expect(find.text('E1 · The Journey'), findsNothing);
    await tester.tap(find.text('Frieren'));
    await tester.pump();
    expect(find.text('E1 · The Journey'), findsOneWidget);
  });

  testWidgets('a 30 character title keeps 150px at 360 wide', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _FakeDownloads();
    final long = _item('a', DownloadStatus.done, bytes: 10);
    fake.items.assignAll([
      DownloadItem(
        key: long.key,
        animeTitle: 'Frieren Beyond Journeys End 2',
        animeDetailUrl: long.animeDetailUrl,
        posterUrl: '',
        episodeTitle: long.episodeTitle,
        episodeLink: long.episodeLink,
        season: null,
        episodeNumber: 1,
        resolution: '720p',
        audioName: '',
        audioLang: '',
        totalBytes: 10,
        videoSegmentCount: 0,
        audioSegmentCount: 0,
        status: DownloadStatus.done,
        createdAt: long.createdAt,
      ),
    ]);
    Get.put<DownloadService>(fake);
    Get.put(DownloadsController());
    await tester.pumpWidget(const GetMaterialApp(home: DownloadsView()));
    await tester.pump();
    final title = find.text('Frieren Beyond Journeys End 2');
    expect(tester.getSize(title).width, greaterThanOrEqualTo(150));
    // The count sits under the title, not beside it.
    expect(tester.getTopLeft(find.text('1 episode · 10 B')).dy,
        greaterThan(tester.getBottomLeft(title).dy - 1));
  });

  // On a tablet the search field, the pills and the rows share one centred
  // column of 720; the list keeps the width of the page.
  group('the column', () {
    Future<void> pumpAt(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester, [
        _item('a', DownloadStatus.done, bytes: 2048),
        _item('b', DownloadStatus.done, bytes: 2048, ep: 2),
      ]);
    }

    for (final size in const [Size(776, 1242), Size(1164, 776)]) {
      testWidgets('is 720 wide and centred at $size', (tester) async {
        await pumpAt(tester, size);
        expect(tester.takeException(), isNull);
        final left = (size.width - 720) / 2;

        final field = tester.getRect(find.byType(KiroSearchField));
        expect(field.left, left);
        expect(field.width, 720);
        final rows = tester.getRect(find.byType(KiroListGroup));
        expect(rows.left, left);
        expect(rows.width, 720);
        // The header of the group starts with the column too.
        expect(tester.getRect(find.byTooltip('Delete all')).right,
            lessThanOrEqualTo(left + 720));
        // The first pill starts at the column's edge.
        expect(tester.getRect(find.widgetWithText(KiroPill, 'All')).left, left);
        // The list spans the page: a drag in the margin reaches it.
        final list = find.byWidgetPredicate(
            (w) => w is ListView && w.scrollDirection == Axis.vertical);
        expect(tester.getSize(list).width, size.width);
      });
    }

    testWidgets('a phone keeps its 16 gutter', (tester) async {
      await pumpAt(tester, const Size(390, 844));

      final field = tester.getRect(find.byType(KiroSearchField));
      expect(field.left, 16);
      expect(field.right, 390 - 16);
      final rows = tester.getRect(find.byType(KiroListGroup));
      expect(rows.left, 16);
      expect(rows.right, 390 - 16);
      expect(tester.getRect(find.widgetWithText(KiroPill, 'All')).left, 16);
    });

    testWidgets('a phone on its side keeps its 20 gutter', (tester) async {
      await pumpAt(tester, const Size(832, 384));

      final field = tester.getRect(find.byType(KiroSearchField));
      expect(field.left, 20);
      expect(field.right, 832 - 20);
      final rows = tester.getRect(find.byType(KiroListGroup));
      expect(rows.left, 20);
      expect(rows.right, 832 - 20);
    });
  });
}
