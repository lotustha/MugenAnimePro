import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_continue_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart'
    show openAnimeDetailOverride;
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/cast/cast_ui.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/community_comments_shelf.dart';

import 'support/fake_device_lock.dart';
import 'support/storage_probe.dart';

// What stays closed while 18+ mode is off: the rule itself, the gate every
// "straight to the player" opener goes through, and each of those openers.

const _path = '/series/overflow/';

Anime _anime({bool isAdult = false, String title = 'Overflow'}) => Anime(
      title: title,
      japaneseTitle: '',
      imageUrl: '',
      watchUrl: '/watch/overflow',
      ageRating: '',
      quality: '',
      subbedEpisodes: 0,
      dubbedEpisodes: 0,
      totalEpisodes: 8,
      type: 'TV',
      duration: '24m',
      status: '',
      aired: '',
      premiered: '',
      malScore: 0,
      genres: const [],
      studio: '',
      producers: const [],
      synopsis: '',
      shareCount: 0,
      watch2getherUrl: '',
      isAdult: isAdult,
    );

/// A title as an older build stored it: no `isAdult` key at all.
Anime _storedBeforeTheFlag() =>
    Anime.fromJson({'title': 'Overflow', 'watch_url': '/watch/overflow'});

SmallAnimeDetail _short({String url = _path}) => SmallAnimeDetail(
      title: 'Overflow',
      imageUrl: '',
      detailUrl: url,
      subCount: 0,
      source: 'hindi',
    );

class _Settings extends GetxService implements GlobalSettingsProvider {
  @override
  final Rx<Anime?> globalMainAnime = Rx<Anime?>(null);
  @override
  final Rx<Episode?> globalAnimeEpisode = Rx<Episode?>(null);
  @override
  final RxDouble globalProgressBar = 0.0.obs;
  @override
  final Rx<SmallAnimeDetail?> globalShortAnimeDetail =
      Rx<SmallAnimeDetail?>(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;

  @override
  List<Episode> getThisAnimeWatchedEpisodeList(SmallAnimeDetail a) => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Comments extends GetxService implements CommentService {
  _Comments(this.items);
  final List<CommentFeedItem> items;

  @override
  Future<List<CommentFeedItem>> recent({int limit = 12}) async => items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api extends GetxService implements ApiServiceProvider {
  _Api(this.answer);
  final List<dynamic> Function(String link) answer;
  final asked = <String>[];

  @override
  getHiAnimeDetails(String link) async {
    asked.add(link);
    return answer(link);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;

  /// Every locked notice asked for: its message and what unlocking runs.
  late List<(String, VoidCallback?)> notices;
  late List<String> fetched;

  setUpAll(() async {
    // Turning the mode on drops cached lists from the default box.
    useTempStorageDir('gs_adult_lock');
    await GetStorage.init();
  });

  setUp(() {
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
    notices = [];
    fetched = [];
    adultLockedNoticeOverride = (message, then) => notices.add((message, then));
    adultGuardOnlineOverride = () => true;
    resetAdultGuardMemory();
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    DeviceLock.debugInstance = null;
    adultLockedNoticeOverride = null;
    adultGuardFetchOverride = null;
    adultGuardOnlineOverride = null;
    continueRowResumeOverride = null;
    resumeInProgressOverride = null;
    openCastEpisodeNavigateOverride = null;
    openWatchDirectOverride = null;
    openAnimeDetailOverride = null;
    watchDirectFetchOverride = null;
    watchDirectNavigateOverride = null;
    commentsShelfWatchOverride = null;
    Get.reset();
  });

  group('the rule', () {
    test('an ordinary title is never locked, whatever the mode', () {
      expect(adultTitleKnown(path: _path), isFalse);
      expect(adultTitleLocked(path: _path), isFalse);
      mode.setEnabled(true);
      expect(adultTitleLocked(path: _path), isFalse);
    });

    test('18+ by its own details: locked while the mode is off', () {
      expect(adultTitleKnown(isAdult: true), isTrue);
      expect(adultTitleLocked(isAdult: true, path: _path), isTrue);
      mode.setEnabled(true);
      expect(adultTitleLocked(isAdult: true, path: _path), isFalse);
      mode.turnOff();
      expect(adultTitleLocked(isAdult: true, path: _path), isTrue);
    });

    test('18+ by the known set, in any spelling of its path', () {
      titles.mark(_path, adult: true);
      expect(adultTitleLocked(path: _path), isTrue);
      expect(
          adultTitleLocked(path: 'https://host/series/Overflow?x=1'), isTrue);
      expect(adultTitleLocked(path: '/series/other/'), isFalse);
      mode.setEnabled(true);
      expect(adultTitleLocked(path: _path), isFalse);
    });

    test('with the known set never loaded it goes by the flag alone', () {
      AdultTitles.debugInstance = null;
      expect(AdultTitles.loaded, isNull);
      expect(adultTitleKnown(path: _path), isFalse);
      expect(adultTitleKnown(isAdult: true, path: _path), isTrue);
      expect(AdultTitles.loaded, isNull, reason: 'asking must not load it');
    });

    test('an ordinary title does not even look at the mode', () {
      AdultMode.debugInstance = null;
      expect(adultTitleLocked(path: _path), isFalse);
      expect(AdultMode.loaded, isNull);
    });

    test('a download: by the flag saved with it, or by its title', () {
      DownloadItem item({bool isAdult = false, String url = _path}) =>
          DownloadItem(
            key: 'k',
            episodeLink: '/episode/overflow-1x1/',
            animeTitle: 'Overflow',
            animeDetailUrl: url,
            posterUrl: '',
            episodeTitle: 'Episode 1',
            season: 1,
            episodeNumber: 1,
            resolution: '720p',
            audioName: '',
            audioLang: '',
            totalBytes: 0,
            videoSegmentCount: 0,
            audioSegmentCount: 0,
            status: DownloadStatus.done,
            createdAt: DateTime(2026),
            isAdult: isAdult,
          );
      expect(downloadLocked(item()), isFalse);
      expect(downloadLocked(item(isAdult: true)), isTrue);
      titles.mark(_path, adult: true);
      expect(downloadLocked(item()), isTrue);
      expect(downloadLocked(item(url: '/series/other/')), isFalse);
      mode.setEnabled(true);
      expect(downloadLocked(item(isAdult: true)), isFalse);
    });

    test('the refusal a follow throws names the title', () {
      expect(const AdultTitleLocked(_path).path, _path);
      expect('${const AdultTitleLocked(_path)}', contains(_path));
    });
  });

  group('what a stored title knows about itself', () {
    test('a copy stored before the flag existed says nothing either way', () {
      final old = _storedBeforeTheFlag();
      expect(old.isAdult, isFalse);
      expect(old.adultKnown, isFalse);
      expect(old.toJson().containsKey('isAdult'), isFalse,
          reason: 'storing it again must not turn "unknown" into "not 18+"');
      expect(Anime.fromJson(old.toJson()).adultKnown, isFalse);
    });

    test('an answer from the catalogue is known, and stays known when stored',
        () {
      for (final adult in [true, false]) {
        final fresh = Anime.fromJson({'title': 't', 'isAdult': adult});
        expect(fresh.adultKnown, isTrue);
        expect(fresh.isAdult, adult);
        final again = Anime.fromJson(fresh.toJson());
        expect(again.adultKnown, isTrue);
        expect(again.isAdult, adult);
      }
      expect(_anime().adultKnown, isTrue);
      expect(Anime.empty().adultKnown, isTrue);
    });

    test('withAdult stamps the answer on a copy and keeps the rest', () {
      final old = _storedBeforeTheFlag()
        ..seasonList = [Season(season: '1', link: 's1')];
      final stamped = old.withAdult(true);
      expect(stamped.adultKnown, isTrue);
      expect(stamped.isAdult, isTrue);
      expect(stamped.title, old.title);
      expect(stamped.watchUrl, old.watchUrl);
      expect(stamped.seasonList, old.seasonList);
      expect(old.adultKnown, isFalse, reason: 'the original is untouched');
      expect(Anime.fromJson(stamped.toJson()).isAdult, isTrue);
      expect(old.withAdult(false).toJson()['isAdult'], isFalse);
    });
  });

  group('adultGuard', () {
    setUp(() {
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        return _anime();
      };
    });

    test('18+ by its details, mode off: refused, nothing fetched', () async {
      void again() {}
      final out = await adultGuard(
          path: _path, anime: _anime(isAdult: true), onUnlocked: again);
      expect(out, isNull);
      expect(notices.single.$1, kAdultLockedNoticeMessage);
      expect(notices.single.$2, same(again));
      expect(fetched, isEmpty);
    });

    test('18+ by the known set, mode off: refused, nothing fetched', () async {
      titles.mark(_path, adult: true);
      expect(await adultGuard(path: _path, anime: _anime()), isNull);
      expect(await adultGuard(path: _path, anime: _storedBeforeTheFlag()),
          isNull);
      expect(notices, hasLength(2));
      expect(fetched, isEmpty);
    });

    test('mode on: everything opens as stored, nothing fetched', () async {
      mode.setEnabled(true);
      titles.mark(_path, adult: true);
      final adult = _anime(isAdult: true);
      final old = _storedBeforeTheFlag();
      expect(await adultGuard(path: _path, anime: adult), same(adult));
      expect(await adultGuard(path: _path, anime: old), same(old));
      expect(notices, isEmpty);
      expect(fetched, isEmpty);
    });

    test('known not to be 18+: opens, nothing fetched', () async {
      final anime = _anime();
      expect(await adultGuard(path: _path, anime: anime), same(anime));
      expect(fetched, isEmpty);
      expect(notices, isEmpty);
    });

    test(
        'no flag stored, online: the catalogue is asked first; an 18+ answer '
        'refuses', () async {
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        return _anime(isAdult: true);
      };
      expect(await adultGuard(path: _path, anime: _storedBeforeTheFlag()),
          isNull);
      expect(fetched, [_path]);
      expect(notices, hasLength(1));
    });

    test('no flag stored, online, not 18+: opens with the answer stamped on',
        () async {
      final old = _storedBeforeTheFlag();
      final out = await adultGuard(path: _path, anime: old);
      expect(fetched, [_path]);
      expect(out, isNotNull);
      expect(out!.adultKnown, isTrue);
      expect(out.isAdult, isFalse);
      expect(out.title, old.title);
      expect(notices, isEmpty);
      // The stamped copy is not asked about again.
      expect(await adultGuard(path: _path, anime: out), same(out));
      expect(fetched, [_path]);
    });

    test('no flag stored, offline: opens on what is known, nothing fetched',
        () async {
      adultGuardOnlineOverride = () => false;
      final old = _storedBeforeTheFlag();
      expect(await adultGuard(path: _path, anime: old), same(old));
      expect(fetched, isEmpty);
      expect(notices, isEmpty);
    });

    test('the catalogue failing leaves it at what is known', () async {
      adultGuardFetchOverride = (path) async => throw StateError('down');
      final old = _storedBeforeTheFlag();
      expect(await adultGuard(path: _path, anime: old), same(old));
      expect(notices, isEmpty);
    });

    test('the catalogue not answering is given up on after the timeout', () {
      fakeAsync((clock) {
        adultGuardFetchOverride = (path) => Completer<Anime?>().future;
        final old = _storedBeforeTheFlag();
        Anime? out;
        var done = false;
        adultGuard(path: _path, anime: old).then((a) {
          out = a;
          done = true;
        });
        clock.elapse(kAdultGuardFetchTimeout - const Duration(seconds: 1));
        expect(done, isFalse);
        clock.elapse(const Duration(seconds: 2));
        expect(done, isTrue);
        expect(out, same(old));
      });
    });

    test(
        'after one wait with no answer, the next tap on that title opens at '
        'once and the catalogue is asked again behind it', () async {
      var answers = false;
      final pending = <Completer<Anime?>>[];
      adultGuardFetchOverride = (path) {
        fetched.add(path);
        if (!answers) return Future<Anime?>.error(StateError('down'));
        final c = Completer<Anime?>();
        pending.add(c);
        return c.future;
      };
      final old = _storedBeforeTheFlag();
      expect(await adultGuard(path: _path, anime: old), same(old));
      expect(fetched, hasLength(1));

      // The second tap does not wait for an answer that is still out.
      answers = true;
      expect(await adultGuard(path: _path, anime: old), same(old));
      expect(fetched, hasLength(2), reason: 'asked again, quietly');
      expect(pending.single.isCompleted, isFalse);

      // It says "not 18+": from here on nothing is asked this launch.
      pending.single.complete(_anime());
      await pumpEventQueue();
      final out = await adultGuard(path: _path, anime: old);
      expect(out!.adultKnown, isTrue);
      expect(out.isAdult, isFalse);
      expect(fetched, hasLength(2));
      expect(notices, isEmpty);
    });

    test('an 18+ answer to the quiet second ask closes the title', () async {
      var down = true;
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        if (down) throw StateError('down');
        // The real fetch records its answer in the known set.
        titles.mark(path, adult: true);
        return _anime(isAdult: true);
      };
      final old = _storedBeforeTheFlag();
      expect(await adultGuard(path: _path, anime: old), same(old));
      down = false;
      expect(await adultGuard(path: _path, anime: old), same(old));
      await pumpEventQueue();
      expect(titles.isAdult(_path), isTrue);
      expect(await adultGuard(path: _path, anime: old), isNull);
      expect(notices, hasLength(1));
    });

    test('another title still waits for its own answer', () async {
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        if (path == _path) throw StateError('down');
        return _anime(isAdult: true);
      };
      final old = _storedBeforeTheFlag();
      expect(await adultGuard(path: _path, anime: old), same(old));
      expect(await adultGuard(path: '/series/other/', anime: old), isNull);
      expect(notices, hasLength(1));
    });

    test('an answer that the known set calls 18+ refuses too', () async {
      // The real fetch records its answer; a path on the server's own list
      // is 18+ even when the details did not say so.
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        titles.mark(path, adult: true);
        return _anime();
      };
      expect(await adultGuard(path: _path, anime: _storedBeforeTheFlag()),
          isNull);
      expect(notices, hasLength(1));
    });
  });

  group('the locked notice', () {
    Future<void> pumpApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(body: Text('page')),
      ));
    }

    testWidgets('says the title is 18+ and offers Unlock, 44 px to tap',
        (tester) async {
      adultLockedNoticeOverride = null;
      await pumpApp(tester);
      showAdultLockedNotice();
      await tester.pumpAndSettle();
      expect(find.text(kAdultLockedTitle), findsOneWidget);
      expect(find.text(kAdultLockedNoticeMessage), findsOneWidget);
      final unlock = find.widgetWithText(TextButton, kAdultLockedNoticeAction);
      expect(unlock, findsOneWidget);
      expect(tester.getSize(unlock).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(unlock).width, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle(const Duration(seconds: 7));
    });

    testWidgets('Unlock asks the phone; confirmed, the refused tap is run',
        (tester) async {
      adultLockedNoticeOverride = null;
      final lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
      await pumpApp(tester);
      var ran = 0;
      showAdultLockedNotice(onUnlocked: () => ran++);
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(TextButton, kAdultLockedNoticeAction));
      await tester.pump();
      await tester.pump();
      expect(lock.prompts, 1);
      expect(mode.isOn, isTrue);
      expect(ran, 1);
      await tester.pumpAndSettle(const Duration(seconds: 7));
    });

    testWidgets('the phone not confirming runs nothing', (tester) async {
      adultLockedNoticeOverride = null;
      final lock = FakeDeviceLock(DeviceLockResult.cancelled);
      DeviceLock.debugInstance = lock;
      await pumpApp(tester);
      var ran = 0;
      showAdultLockedNotice(onUnlocked: () => ran++);
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(TextButton, kAdultLockedNoticeAction));
      await tester.pump();
      await tester.pump();
      expect(lock.prompts, 1);
      expect(mode.isOn, isFalse);
      expect(ran, 0);
      await tester.pumpAndSettle(const Duration(seconds: 7));
    });
  });

  group('the spinner over a guarded tap', () {
    testWidgets(
        'is up while the catalogue is asked, holds Back, and is gone '
        'before the answer is handed on', (tester) async {
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(body: Text('page')),
      ));
      final answer = Completer<Anime?>();
      adultGuardFetchOverride = (path) => answer.future;
      Anime? out;
      var done = false;
      unawaited(adultGuard(path: _path, anime: _storedBeforeTheFlag())
          .then((a) {
        out = a;
        done = true;
      }));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Back does not close it: the answer decides what opens.
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(done, isFalse);

      answer.complete(_anime());
      await tester.pump();
      expect(done, isTrue);
      expect(out, isNotNull);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('page'), findsOneWidget);
      // Only the page is left on the stack.
      final top = topRouteOf(Get.key.currentState);
      expect(top?.isFirst, isTrue);
    });

    testWidgets('closeRoute takes a covered route out from under another',
        (tester) async {
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(body: Text('page')),
      ));
      final nav = Get.key.currentState!;
      final under = MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('under')));
      final over = MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('over')));
      unawaited(nav.push(under));
      unawaited(nav.push(over));
      await tester.pumpAndSettle();
      expect(topRouteOf(nav), same(over));

      expect(closeRoute(under), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('over'), findsOneWidget);
      expect(under.isActive, isFalse);

      expect(closeRoute(over), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('page'), findsOneWidget);
      expect(closeRoute(over), isFalse, reason: 'already gone');
      expect(closeRoute(null), isFalse);
    });
  });

  group('continue watching', () {
    late _Settings settings;
    late List<Anime?> resumed;

    setUp(() {
      settings = Get.put<GlobalSettingsProvider>(_Settings()) as _Settings;
      Get.put<LocalStorageService>(_Storage());
      settings.globalShortAnimeDetail.value = _short();
      settings.globalAnimeEpisode.value = Episode(order: 2, title: 'Ep');
      settings.globalProgressBar.value = 0.4;
      resumed = [];
      continueRowResumeOverride = (short, main) => resumed.add(main);
      resumeInProgressOverride = (short, main) => resumed.add(main);
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        return _anime(isAdult: true);
      };
    });

    final surfaces = <String, (Widget, Finder)>{
      'the Kiro card': (
        const KiroContinueWatching(),
        find.byKey(const ValueKey('resume-in-progress')),
      ),
      'the poster row': (
        const HomeContinueRow(),
        find.byKey(const ValueKey('continue-progress')),
      ),
    };

    for (final entry in surfaces.entries) {
      final (widget, card) = entry.value;

      Future<void> pump(WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: widget)),
        ));
        await tester.pump();
      }

      testWidgets(
          '${entry.key}: an 18+ title is not offered while the mode is off, '
          'and is back once it is on', (tester) async {
        settings.globalMainAnime.value = _anime(isAdult: true);
        await pump(tester);
        expect(card, findsNothing);
        expect(find.text('Overflow'), findsNothing);
        expect(fetched, isEmpty);

        mode.setEnabled(true);
        await tester.pump();
        await tester.tap(card);
        await tester.pump();
        expect(resumed.single!.title, 'Overflow');
      });

      testWidgets('${entry.key}: unlocking from the notice resumes it',
          (tester) async {
        // Only a title the app did not know as 18+ is still there to tap.
        settings.globalMainAnime.value = _storedBeforeTheFlag();
        await pump(tester);
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(resumed, isEmpty);
        // What the notice's Unlock runs once the phone has confirmed.
        mode.setEnabled(true);
        notices.single.$2!();
        await tester.pump();
        expect(resumed.single!.title, 'Overflow');
      });

      testWidgets('${entry.key}: with the mode on it resumes', (tester) async {
        mode.setEnabled(true);
        settings.globalMainAnime.value = _anime(isAdult: true);
        await pump(tester);
        await tester.tap(card);
        await tester.pump();
        expect(resumed, hasLength(1));
        expect(notices, isEmpty);
      });

      testWidgets('${entry.key}: an ordinary title resumes as before',
          (tester) async {
        final anime = _anime();
        settings.globalMainAnime.value = anime;
        await pump(tester);
        await tester.tap(card);
        await tester.pump();
        expect(resumed.single, same(anime));
        expect(fetched, isEmpty);
      });

      testWidgets(
          '${entry.key}: a title stored before the flag is checked with the '
          'catalogue first, and refused when it is 18+', (tester) async {
        settings.globalMainAnime.value = _storedBeforeTheFlag();
        await pump(tester);
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(fetched, [_path]);
        expect(resumed, isEmpty);
        expect(notices, hasLength(1));
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });

      testWidgets('${entry.key}: a title that joins the known list leaves',
          (tester) async {
        settings.globalMainAnime.value = _storedBeforeTheFlag();
        await pump(tester);
        expect(card, findsOneWidget);
        titles.mark(_path, adult: true);
        await tester.pump();
        expect(card, findsNothing);
        expect(resumed, isEmpty);
        expect(fetched, isEmpty);
      });
    }
  });

  group('the cast bar', () {
    late _Settings settings;
    late List<List<dynamic>> opened;

    setUp(() {
      settings = Get.put<GlobalSettingsProvider>(_Settings()) as _Settings;
      settings.globalShortAnimeDetail.value = _short();
      opened = [];
      openCastEpisodeNavigateOverride = opened.add;
    });

    test('an 18+ title is refused, and the reconnect is not armed', () async {
      settings.globalMainAnime.value = _anime(isAdult: true);
      var armed = 0;
      await openCastEpisode(path: '/episode/x-1x2/', beforeOpen: () => armed++);
      expect(opened, isEmpty);
      expect(armed, 0);
      expect(notices, hasLength(1));

      // Unlocked from the notice: the same episode opens, armed once.
      mode.setEnabled(true);
      notices.single.$2!();
      await Future<void>.delayed(Duration.zero);
      expect(opened.single[2], '/episode/x-1x2/');
      expect(armed, 1);
    });

    test('an ordinary title opens on the episode asked for', () async {
      final anime = _anime();
      settings.globalMainAnime.value = anime;
      var armed = 0;
      await openCastEpisode(path: '/episode/x-1x2/', beforeOpen: () => armed++);
      expect(opened.single, [settings.globalShortAnimeDetail.value, anime,
        '/episode/x-1x2/']);
      expect(armed, 1);
      await openCastEpisode();
      expect(opened.last, hasLength(2));
    });

    test('a title stored before the flag is asked about first', () async {
      adultGuardFetchOverride = (path) async {
        fetched.add(path);
        return _anime(isAdult: true);
      };
      settings.globalMainAnime.value = _storedBeforeTheFlag();
      await openCastEpisode();
      expect(fetched, [_path]);
      expect(opened, isEmpty);
      expect(notices, hasLength(1));
    });

    test('nothing stored: nothing happens', () async {
      await openCastEpisode();
      expect(opened, isEmpty);
      expect(notices, isEmpty);
    });
  });

  group('home Play (openWatchDirect)', () {
    late List<SmallAnimeDetail> details;
    List<dynamic>? navigated;
    late int fetches;

    setUp(() {
      Get.put<LocalStorageService>(_Storage());
      details = [];
      navigated = null;
      fetches = 0;
      openAnimeDetailOverride = details.add;
      watchDirectNavigateOverride = (args) => navigated = args;
    });

    Future<void> open(WidgetTester tester, SmallAnimeDetail item) async {
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(body: SizedBox()),
      ));
      unawaited(openWatchDirect(item));
      await tester.pumpAndSettle();
    }

    void answerWith(Anime anime) {
      watchDirectFetchOverride = (_) async {
        fetches++;
        return [
          anime,
          [Season(season: '1', link: '/s1')],
          <SmallAnimeDetail>[],
        ];
      };
    }

    testWidgets('a title known to be 18+ is refused before anything is fetched',
        (tester) async {
      titles.mark(_path, adult: true);
      answerWith(_anime());
      await open(tester, _short());
      expect(fetches, 0);
      expect(navigated, isNull);
      expect(details, isEmpty);
      expect(notices, hasLength(1));
      expect(Get.isDialogOpen, isNot(true));
    });

    testWidgets('details that say 18+ refuse it after the fetch',
        (tester) async {
      answerWith(_anime(isAdult: true));
      await open(tester, _short());
      expect(fetches, 1);
      expect(navigated, isNull);
      expect(details, isEmpty, reason: 'no fallback to the detail page');
      expect(notices, hasLength(1));
      expect(Get.isDialogOpen, isNot(true));
    });

    testWidgets('unlocking from the notice plays it', (tester) async {
      answerWith(_anime(isAdult: true));
      final item = _short();
      await open(tester, item);
      expect(navigated, isNull);
      mode.setEnabled(true);
      notices.single.$2!();
      await tester.pumpAndSettle();
      expect(navigated![0], same(item));
      expect((navigated![1] as Anime).isAdult, isTrue);
    });

    testWidgets('with the mode on an 18+ title plays', (tester) async {
      mode.setEnabled(true);
      titles.mark(_path, adult: true);
      answerWith(_anime(isAdult: true));
      await open(tester, _short());
      expect(navigated, isNotNull);
      expect(notices, isEmpty);
    });

    testWidgets('an ordinary title plays as before', (tester) async {
      answerWith(_anime());
      await open(tester, _short());
      expect(fetches, 1);
      expect(navigated, isNotNull);
      expect(notices, isEmpty);
    });
  });

  group('the comments shelf card', () {
    late List<List<dynamic>> opened;

    CommentFeedItem card({String targetType = 'episode'}) => CommentFeedItem(
          title: 'Overflow',
          imageUrl: '',
          detailUrl: _path,
          total: 3,
          comments: [
            FeedComment(
              displayName: 'Asha',
              body: 'this episode',
              targetType: targetType,
              targetId: '/episode/overflow-1x2/',
            ),
          ],
        );

    Future<_Api> pump(WidgetTester tester, {required bool adult}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put<CommentService>(_Comments([card()]));
      final api = _Api((link) => [
            _anime(isAdult: adult),
            [Season(season: '1', link: '/s1')],
            <SmallAnimeDetail>[],
          ]);
      Get.put<ApiServiceProvider>(api);
      opened = [];
      commentsShelfWatchOverride = opened.add;
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CommunityCommentsShelf()),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('3 comments'), findsOneWidget);
      return api;
    }

    testWidgets('a title known to be 18+ is refused before its details',
        (tester) async {
      final api = await pump(tester, adult: true);
      // Learned after the shelf loaded (another page's details said so):
      // the card is still up, and its tap is what refuses.
      titles.mark(_path, adult: true);
      await tester.tap(find.text('3 comments'));
      await tester.pumpAndSettle();
      expect(api.asked, isEmpty);
      expect(opened, isEmpty);
      expect(notices, hasLength(1));
    });

    testWidgets('a title already known to be 18+ has no card on the shelf',
        (tester) async {
      titles.mark(_path, adult: true);
      Get.put<CommentService>(_Comments([card()]));
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CommunityCommentsShelf()),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('3 comments'), findsNothing);
      expect(find.text('Overflow'), findsNothing);
    });

    testWidgets('details that say 18+ refuse it: the player does not open',
        (tester) async {
      final api = await pump(tester, adult: true);
      await tester.tap(find.text('3 comments'));
      await tester.pumpAndSettle();
      expect(api.asked, [_path]);
      expect(opened, isEmpty);
      expect(notices, hasLength(1));
      expect(Get.isDialogOpen, isNot(true));
    });

    testWidgets('with the mode on the episode opens', (tester) async {
      mode.setEnabled(true);
      await pump(tester, adult: true);
      await tester.tap(find.text('3 comments'));
      await tester.pumpAndSettle();
      expect(opened.single[2], '/episode/overflow-1x2/');
      expect(notices, isEmpty);
    });

    testWidgets('an ordinary title opens on the episode as before',
        (tester) async {
      await pump(tester, adult: false);
      await tester.tap(find.text('3 comments'));
      await tester.pumpAndSettle();
      expect(opened.single[2], '/episode/overflow-1x2/');
      expect((opened.single[0] as SmallAnimeDetail).detailUrl, _path);
      expect(notices, isEmpty);
    });
  });
}
