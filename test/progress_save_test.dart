import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';

import 'support/storage_probe.dart';

/// The Continue Watching bar's fraction is reported by the player one to four
/// times a second. It used to be written (a flush of the whole box) on every
/// report; now it reaches disk on a trailing timer and at the moments that
/// matter (pause, end, close, background), which the callers ask for with
/// [GlobalSettingsProvider.saveProgressBar].
void main() {
  late GetStorage box;

  setUpAll(() async {
    useTempStorageDir('gs_progress');
    await GetStorage.init();
    box = GetStorage();
  });

  setUp(() async {
    await emptyBox(box);
    Get.reset();
  });

  tearDown(() => stopProbing(box));

  const key = 'globalProgressBarKey';

  /// Runs [body] on a fake clock with a settings service and a flush counter
  /// that starts at zero.
  void timed(
      void Function(FakeAsync async, GlobalSettingsProvider s, FlushProbe disk)
          body) {
    fakeAsync((async) {
      final disk = probeFlushes(box, run: false);
      final s = Get.put(GlobalSettingsProvider());
      async.flushMicrotasks();
      disk.flushes = 0;
      body(async, s, disk);
      // A write left in a microtask would jam the box for the next test.
      async.flushMicrotasks();
    });
  }

  group('watch progress', () {
    test('a process killed mid-episode loses at most 5 seconds', () {
      expect(kProgressSaveDelay, const Duration(seconds: 5));
    });

    test('twenty reports inside five seconds are one flush of the box', () {
      timed((async, s, disk) {
        for (var i = 1; i <= 20; i++) {
          s.globalProgressBar.value = i / 100;
          s.saveProgressBarSoon();
          async.elapse(const Duration(milliseconds: 250));
        }
        expect(disk.flushes, 1);
        expect(box.read(key), 0.20,
            reason: 'the timer saves the value of the moment it fires');
      });
    });

    test('what is saved is never more than 5 s behind a playing video', () {
      timed((async, s, disk) {
        // One report a second, each worth one "tick" of progress.
        int behind() =>
            ((s.globalProgressBar.value - (box.read<double>(key) ?? 0)) * 1000)
                .round();
        for (var tick = 1; tick <= 60; tick++) {
          s.globalProgressBar.value = tick / 1000;
          s.saveProgressBarSoon();
          expect(behind(), lessThanOrEqualTo(5), reason: 'at tick $tick');
          async.elapse(const Duration(seconds: 1));
          expect(behind(), lessThanOrEqualTo(5), reason: 'after tick $tick');
        }
        expect(disk.flushes, 12, reason: 'one flush per 5 s of playback');
      });
    });

    test('a paused player reporting the same position writes nothing', () {
      timed((async, s, disk) {
        s.globalProgressBar.value = 0.3;
        s.saveProgressBar();
        async.flushMicrotasks();
        expect(disk.flushes, 1);

        // The native player's ticker runs once a second, paused or not.
        for (var i = 0; i < 30; i++) {
          s.globalProgressBar.value = 0.3;
          s.saveProgressBarSoon();
          async.elapse(const Duration(seconds: 1));
        }
        expect(disk.flushes, 1);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('saveProgressBar writes now and the timer does not write again', () {
      timed((async, s, disk) {
        s.globalProgressBar.value = 0.40;
        s.saveProgressBarSoon();
        async.elapse(const Duration(seconds: 2));
        expect(disk.flushes, 0);

        s.globalProgressBar.value = 0.42;
        s.saveProgressBar();
        async.flushMicrotasks();
        expect(box.read(key), 0.42);
        expect(disk.flushes, 1);
        expect(async.pendingTimers, isEmpty);

        async.elapse(const Duration(seconds: 10));
        expect(disk.flushes, 1);
      });
    });

    test('saveProgressBar with nothing new to save does not flush', () {
      timed((async, s, disk) {
        s.globalProgressBar.value = 0.5;
        s.saveProgressBar();
        s.saveProgressBar();
        s.saveProgressBar();
        async.elapse(const Duration(seconds: 10));
        expect(disk.flushes, 1);
        expect(box.read(key), 0.5);
      });
    });

    test('an episode switch saves 0 at once and no old fraction lands later',
        () {
      timed((async, s, disk) {
        s.globalProgressBar.value = 0.9;
        s.saveProgressBarSoon();
        async.elapse(const Duration(seconds: 3));

        // WatchAnimeController, on a new episode.
        s.globalProgressBar.value = 0.0;
        s.saveProgressBar();
        expect(box.read(key), 0.0);

        async.elapse(const Duration(seconds: 10));
        expect(box.read(key), 0.0);
        expect(disk.flushes, 1);
      });
    });

    test('reports after a save start a new timer', () {
      timed((async, s, disk) {
        s.globalProgressBar.value = 0.1;
        s.saveProgressBarSoon();
        async.elapse(const Duration(seconds: 5));
        expect(box.read(key), 0.1);

        s.globalProgressBar.value = 0.2;
        s.saveProgressBarSoon();
        async.elapse(const Duration(seconds: 4));
        expect(box.read(key), 0.1);
        async.elapse(const Duration(seconds: 1));
        expect(box.read(key), 0.2);
        expect(disk.flushes, 2);
      });
    });

    test('a fraction saved by the build before this one is restored',
        () async {
      await box.write(key, 0.37);
      final s = Get.put(GlobalSettingsProvider());
      expect(s.globalProgressBar.value, 0.37);
    });

    test('a restored fraction is not written back on the first report', () {
      box.writeInMemory(key, 0.37);
      timed((async, s, disk) {
        expect(s.globalProgressBar.value, 0.37);
        s.saveProgressBarSoon();
        s.saveProgressBar();
        async.elapse(const Duration(seconds: 10));
        expect(disk.flushes, 0);
      });
    });

    test('after the box is erased the next save writes again', () {
      timed((async, s, disk) {
        s.globalProgressBar.value = 0.6;
        s.saveProgressBar();
        async.flushMicrotasks();
        // LocalStorageService.eraseAll (sign-out, delete account).
        box.erase();
        async.flushMicrotasks();
        s.saveProgressBar();
        expect(box.read(key), 0.6);
      });
    });
  });

  group('the stored copy of the playing title', () {
    Anime longRunner() => Anime.empty()
      ..watchedEpisode = [
        for (var i = 1; i <= 300; i++)
          Episode(title: 'Episode $i', id: i, episodeLink: '/ep/$i', order: i),
      ]
      ..seasonList = [Season(title: 'Season 1', link: '/s/1', season: '1')];

    Anime titled() {
      final a = longRunner();
      return Anime(
        title: 'One Piece',
        japaneseTitle: 'Wan Pisu',
        imageUrl: 'https://img.test/op.jpg',
        watchUrl: '/anikoto/one-piece',
        ageRating: a.ageRating,
        quality: a.quality,
        subbedEpisodes: 300,
        dubbedEpisodes: 280,
        totalEpisodes: 300,
        type: 'TV',
        duration: '24m',
        status: a.status,
        aired: a.aired,
        premiered: a.premiered,
        malScore: 8.7,
        genres: const ['Action'],
        studio: 'Toei',
        producers: const [],
        watchedEpisode: a.watchedEpisode,
        seasonList: a.seasonList,
        synopsis: 'Pirates.',
        shareCount: 0,
        watch2getherUrl: '',
      );
    }

    test('has no episode list; the one in memory keeps it', () async {
      final s = Get.put(GlobalSettingsProvider());
      s.loadMainAnime(titled());

      final stored = box.read<Map>(s.globalMainAnimeKey)!;
      expect(stored.containsKey('episodes'), isFalse);
      expect(stored['title'], 'One Piece');
      expect(s.globalMainAnime.value!.watchedEpisode, hasLength(300),
          reason: 'the continue card hands this object to the watch page');
    });

    test('title, poster, watch url and seasons survive a restart', () async {
      Get.put(GlobalSettingsProvider()).loadMainAnime(titled());
      Get.reset();

      final restored = Get.put(GlobalSettingsProvider()).globalMainAnime.value!;
      expect(restored.title, 'One Piece');
      expect(restored.japaneseTitle, 'Wan Pisu');
      expect(restored.imageUrl, 'https://img.test/op.jpg');
      expect(restored.watchUrl, '/anikoto/one-piece');
      expect(restored.totalEpisodes, 300);
      expect(restored.malScore, 8.7);
      expect(restored.seasonList!.single!.link, '/s/1');
      expect(restored.watchedEpisode, isNull);
    });

    test('a copy stored by the build before this one still loads', () async {
      // That build stored the episode list too.
      await box.write('globalMainAnime', titled().toJson());
      final restored = Get.put(GlobalSettingsProvider()).globalMainAnime.value!;
      expect(restored.title, 'One Piece');
      expect(restored.watchedEpisode, hasLength(300));
      expect(restored.seasonList, hasLength(1));
    });
  });
}
