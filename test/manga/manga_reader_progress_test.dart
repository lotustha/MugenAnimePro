import 'dart:io';import 'package:flutter/services.dart';import 'package:flutter_test/flutter_test.dart';import 'package:get_storage/get_storage.dart';import 'package:suraj_anime/app/data/manga/manga_local.dart';import 'package:suraj_anime/app/data/manga/manga_models.dart';import 'package:suraj_anime/app/data/manga/reader_progress.dart';

/// Timers run on the widget tester's fake clock, so `tester.pump(d)` drives
/// the save interval deterministically.
void main() {
  late List<MangaProgressUpdate> sent;
  late List<MangaProgressResult> results;

  ReaderProgressSaver make({MangaProgressResult? reply}) {
    sent = [];
    results = [];
    return ReaderProgressSaver(
      slug: 'mp-1',
      chapterId: 'mp-1-a',
      chapterNumber: 3,
      title: 'Solo',
      send: (u) async {
        sent.add(u);
        return reply ?? const MangaProgressResult();
      },
      onResult: results.add,
    );
  }

  testWidgets('saves at most once per interval while paging', (tester) async {
    final s = make();
    s.update(1, 20);
    s.update(2, 20);
    s.update(3, 20);
    expect(sent, isEmpty);
    expect(s.hasPending, isTrue);
    await tester.pump(const Duration(seconds: 3));
    expect(sent.length, 1);
    // Sent 0-based: the viewer was on page 3 of 20.
    expect(sent.single.page, 2);
    expect(sent.single.totalPages, 20);
    expect(sent.single.completed, isFalse);
    expect(sent.single.chapterNumber, 3);

    // Paging keeps saving about every 3s, not per page.
    s.update(4, 20);
    await tester.pump(const Duration(seconds: 1));
    s.update(5, 20);
    await tester.pump(const Duration(seconds: 1));
    expect(sent.length, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(sent.length, 2);
    expect(sent.last.page, 4);
  });

  testWidgets('no save when the page is unchanged', (tester) async {
    final s = make();
    s.update(2, 10);
    await tester.pump(const Duration(seconds: 3));
    s.update(2, 10);
    await tester.pump(const Duration(seconds: 5));
    expect(sent.length, 1);
    expect(await s.flush(), isNull);
    expect(sent.length, 1);
  });

  testWidgets('reaching the last page completes once, immediately', (
    tester,
  ) async {
    final s = make(
        reply: const MangaProgressResult(
            chapterRead: true,
            xpAwarded: 2,
            streak: MangaStreak(current: 3)));
    s.update(5, 10);
    s.update(10, 10);
    await tester.pump();
    expect(sent.length, 1);
    expect(sent.single.completed, isTrue);
    expect(sent.single.page, 9); // last page, 0-based
    expect(s.completed, isTrue);
    expect(s.hasPending, isFalse, reason: 'the pending save was folded in');
    expect(results.single.toast, '+2 XP · 🔥 3-day streak');

    // The end card / last page again: no second completion.
    await s.markComplete();
    s.update(10, 10);
    await tester.pump(const Duration(seconds: 4));
    expect(sent.length, 1);
  });

  testWidgets('dispose flushes the pending page, then goes quiet', (
    tester,
  ) async {
    final s = make();
    s.update(4, 12);
    await s.dispose();
    expect(sent.single.page, 3);
    s.update(6, 12);
    await tester.pump(const Duration(seconds: 4));
    expect(sent.length, 1);
  });

  testWidgets('a failing sender never throws', (tester) async {
    final s = ReaderProgressSaver(
      slug: 's',
      chapterId: 'c',
      send: (_) async => throw Exception('offline'),
    );
    s.update(2, 5);
    await tester.pump(const Duration(seconds: 3));
    expect(await s.markComplete(), isNull);
  });

  group('local position', () {
    late MangaLocal local;

    setUpAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.createTempSync('manga_gs').path,
      );
      await GetStorage.init(MangaLocal.boxName);
    });

    setUp(() async {
      await GetStorage(MangaLocal.boxName).erase();
      local = MangaLocal();
    });

    testWidgets('every flush records the position, even if send fails', (
      tester,
    ) async {
      final s = ReaderProgressSaver(
        slug: 'solo',
        chapterId: 'solo/chapter-2',
        local: local,
        send: (_) async => throw Exception('offline'),
      );
      s.update(4, 12);
      await tester.runAsync(() => s.flush());
      final pos = local.localPosition('solo')!;
      expect(pos.chapterId, 'solo/chapter-2');
      expect(pos.page, 3); // 0-based
      expect(pos.totalPages, 12);
      expect(local.lastChapter('solo'), 'solo/chapter-2');
    });
  });

  group('visiblePageIndex', () {
    test('page crossing the 40% line', () {
      expect(
          visiblePageIndex([
            (index: 2, leading: -0.5, trailing: 0.3),
            (index: 3, leading: 0.3, trailing: 1.4),
          ], 10),
          3);
    });
    test('last page fully on screen counts as the end', () {
      expect(
          visiblePageIndex([
            (index: 8, leading: -0.4, trailing: 0.2),
            (index: 9, leading: 0.2, trailing: 0.9),
            (index: 10, leading: 0.9, trailing: 1.5), // end card
          ], 10),
          9);
    });
    test('only the end card visible → last page; nothing → null', () {
      expect(
          visiblePageIndex([(index: 10, leading: 0, trailing: 1)], 10), 9);
      expect(visiblePageIndex(const [], 10), isNull);
      expect(visiblePageIndex([(index: 0, leading: 0, trailing: 1)], 0),
          isNull);
    });
  });
}
