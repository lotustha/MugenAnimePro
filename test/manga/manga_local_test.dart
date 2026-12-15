import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';

void main() {
  late MangaLocal local;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // GetStorage needs a documents directory; keep it out of the repo.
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

  test('a chapter id with a slash round-trips unmangled', () async {
    expect(local.lastChapter('solo-leveling'), isNull);
    await local.setLastChapter('solo-leveling', 'solo-leveling/chapter-200');
    expect(local.lastChapter('solo-leveling'), 'solo-leveling/chapter-200');

    await local.setLocalPosition('solo-leveling',
        const MangaReadPosition(
            chapterId: 'solo-leveling/chapter-200', page: 4, totalPages: 30));
    final p = local.localPosition('solo-leveling');
    expect(p?.chapterId, 'solo-leveling/chapter-200');
    expect(p?.page, 4);
    expect(p?.totalPages, 30);
  });

  test('reader preferences have mugen_app defaults and persist', () async {
    expect(local.fitWidth, isFalse);
    expect(local.autoAdvance, isTrue);
    expect(local.volumeKeys, isFalse);
    expect(local.globalReaderMode, isNull);
    local
      ..fitWidth = true
      ..autoAdvance = false
      ..volumeKeys = true
      ..globalReaderMode = 'pagedRtl';
    expect(local.fitWidth, isTrue);
    expect(local.autoAdvance, isFalse);
    expect(local.volumeKeys, isTrue);
    expect(local.globalReaderMode, 'pagedRtl');

    await local.setReaderMode('solo-leveling', 'vertical');
    expect(local.readerMode('solo-leveling'), 'vertical');
    await local.setReaderMode('solo-leveling', null);
    expect(local.readerMode('solo-leveling'), isNull);
  });

  test('readlist cache and local history round-trip', () {
    expect(local.readlistCache, isEmpty);
    expect(local.localHistory, isEmpty);
    local.readlistCache = [
      ReadlistEntry(
        mangaId: 'solo-leveling',
        title: 'Solo Leveling',
        thumbnail: '',
        genres: const ['Action'],
        status: 'reading',
        chaptersRead: 2,
        totalChapters: 200,
        score: 9,
        notify: false,
      ),
    ];
    local.localHistory = [
      const MangaContinueEntry(
        slug: 'solo-leveling',
        title: 'Solo Leveling',
        thumbnail: '',
        chapterId: 'solo-leveling/chapter-200',
        chapterNumber: '200',
        page: 3,
        totalPages: 30,
      ),
    ];
    final r = local.readlistCache.single;
    expect(r.score, 9);
    expect(r.notify, isFalse);
    final h = local.localHistory.single;
    expect(h.chapterId, 'solo-leveling/chapter-200');
    expect(h.positionLabel, 'Ch 200 · p 4/30');
  });
}
