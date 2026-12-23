import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart' as dio;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/offline_episode_rows.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_policy.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/downloads/controllers/downloads_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/views/offline_home_view.dart';
import 'package:suraj_anime/app/modules/offline-player/controllers/offline_player_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';

import 'support/storage_probe.dart';

// Downloads of an 18+ title while 18+ mode is off: nothing is queued,
// resumed or picked up by the queue, the offline player does not open one,
// and the rows that show them offer to unlock.

const _adultPath = '/series/overflow/';

/// [_item] as a build from before the 18+ flag existed saved it: read back
/// from a file with no `isAdult` in it.
DownloadItem _oldItem(
  String key, {
  DownloadStatus status = DownloadStatus.done,
  String detailUrl = '/series/naruto/',
  int minute = 0,
}) =>
    DownloadItem.fromJson(
        _item(key, status: status, detailUrl: detailUrl, minute: minute)
            .toJson()
          ..remove('isAdult'));

DownloadItem _item(
  String key, {
  DownloadStatus status = DownloadStatus.done,
  bool isAdult = false,
  String detailUrl = '/series/naruto/',
  int minute = 0,
}) =>
    DownloadItem(
      key: key,
      animeTitle: 'A',
      animeDetailUrl: detailUrl,
      posterUrl: '',
      episodeTitle: 'E $key',
      episodeLink: 'title-$key\$ep=1\$id=1',
      season: null,
      episodeNumber: 1,
      resolution: '720p',
      audioName: 'Sub',
      audioLang: '',
      totalBytes: 10,
      videoSegmentCount: 10,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime.utc(2026, 12, 20, 10, minute),
      isAdult: isAdult,
    );

/// A Sub/Dub manifest: its download starts by asking the catalogue for the
/// episode's servers, which the tests answer themselves.
DownloadManifest _manifest(String key) => DownloadManifest.anikoto(
      server: Server(
        id: 'sub-HD-1',
        serverId: 'https://megaplay.buzz/stream/s-2/1/sub',
        label: 'HD-1',
        type: 'sub',
      ),
      episodeId: 'title-$key\$ep=1\$id=1',
      resolution: '720p',
    );

/// The download service as the pages see it, recording what they ask of it.
class _Downloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;
  @override
  final RxMap<String, double> progress = <String, double>{}.obs;
  @override
  String? playingKey;
  @override
  VoidCallback? onPlayingDeleted;
  @override
  bool get isDownloadActive => false;

  final resumed = <String>[];
  final paused = <String>[];

  /// Every key whose files the player went looking for: the first thing an
  /// open does.
  final opened = <String>[];

  @override
  Future<void> resume(String key) async => resumed.add(key);

  @override
  Future<void> pause(String key) async => paused.add(key);

  @override
  Future<List<String>> missingPlaybackFiles(String key) async {
    opened.add(key);
    return const ['index.m3u8'];
  }

  /// What the catalogue says when asked whether a title is 18+; left null,
  /// it does not answer.
  bool? adultAnswer;

  /// Held, the answer waits for it.
  Completer<void>? adultGate;

  /// The titles asked about.
  final asked = <String>[];

  /// The titles a viewer waited on, and no answer came.
  final waitedInVain = <String>{};

  /// The titles the catalogue itself could not answer for.
  final gone = <String>{};

  @override
  bool adultAskedInVain(String detailUrl) =>
      gone.contains(detailUrl) || waitedInVain.contains(detailUrl);

  @override
  void adultWaitedInVain(String detailUrl) => waitedInVain.add(detailUrl);

  @override
  Future<bool?> learnAdult(String detailUrl) async {
    asked.add(detailUrl);
    await adultGate?.future;
    final adult = adultAnswer;
    if (adult == null) return null;
    waitedInVain.remove(detailUrl);
    for (var i = 0; i < items.length; i++) {
      if (!items[i].adultKnown && items[i].animeDetailUrl == detailUrl) {
        items[i] = items[i].copyWith(isAdult: adult);
      }
    }
    return adult;
  }

  @override
  ({int position, int duration})? watchPosition(String key) => null;

  @override
  void saveWatchPosition(String key, int positionMs, int durationMs) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Sub/Dub catalogue, counting the episode lists it was asked for.
class _Source implements CatalogueSource {
  final episodesAsked = <String>[];

  @override
  CatalogueId get id => CatalogueId.anikoto;

  @override
  Future<List<Episode>> episodes(String ref) async {
    episodesAsked.add(ref);
    return [Episode(title: 'Episode 1', episodeLink: '$ref\$ep=1\$id=1')];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Catalogue extends Catalogue {
  final source = _Source();

  @override
  // The real one builds its sources from the server config.
  // ignore: must_call_super
  void onInit() {}

  @override
  CatalogueSource sourceById(CatalogueId id) => source;
}

/// The offline player's route for these tests: the real controller, no
/// video under it.
class _PlayerPage extends StatefulWidget {
  const _PlayerPage();

  @override
  State<_PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<_PlayerPage> {
  @override
  void initState() {
    super.initState();
    Get.put(OfflinePlayerController());
  }

  @override
  void dispose() {
    Get.delete<OfflinePlayerController>();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The route is handed over the way the real view does it.
    return OwnRoute(
      onRoute: Get.find<OfflinePlayerController>().attachRoute,
      child: const Scaffold(body: Text('offline player')),
    );
  }
}

void main() {
  final sep = Platform.pathSeparator;
  late String docs;
  late GetStorage box;
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;
  late List<(String, VoidCallback?)> notices;

  Directory dirOf(String key) => Directory('$docs${sep}downloads$sep$key');

  void putOnDisk(DownloadItem item) {
    final dir = dirOf(item.key)..createSync(recursive: true);
    File('${dir.path}${sep}item.json')
        .writeAsStringSync(jsonEncode(item.toJson()));
    File('${dir.path}${sep}manifest.json')
        .writeAsStringSync(jsonEncode(_manifest(item.key).toJson()));
  }

  /// Empties the downloads folder between tests. The service writes a
  /// download's file after it has changed the status in memory, so a test
  /// that ends on the status can leave that write still open, and Windows
  /// refuses to delete a file that is open. The write is over in moments;
  /// the delete is tried again until it is.
  Future<void> wipeDownloads() async {
    final downloads = Directory('$docs${sep}downloads');
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (downloads.existsSync()) {
      try {
        downloads.deleteSync(recursive: true);
      } on FileSystemException {
        if (DateTime.now().isAfter(deadline)) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  setUpAll(() async {
    docs = useTempStorageDir('gs_adult_downloads');
    await GetStorage.init();
    box = GetStorage();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async {
      return null;
    });
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  });

  setUp(() {
    Get.reset();
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
    notices = [];
    adultLockedNoticeOverride = (message, then) => notices.add((message, then));
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    adultLockedNoticeOverride = null;
    offlineHomePlayOverride = null;
    Get.reset();
  });

  group('DownloadService', () {
    /// The episode ids whose download really started (each start asks the
    /// catalogue for servers first; with none to give, it fails at once).
    late List<String> started;
    late DownloadService service;

    Future<void> until(bool Function() done, {String what = ''}) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!done()) {
        if (DateTime.now().isAfter(deadline)) {
          fail('timed out waiting for: $what');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    DownloadStatus? statusOf(String key) =>
        service.items.firstWhereOrNull((i) => i.key == key)?.status;

    setUp(() async {
      await emptyBox(box);
      await wipeDownloads();
      started = [];
      service = DownloadService()
        ..anikotoWatch = (episodeId, type) async {
          started.add(episodeId);
          return const <Server>[];
        };
    });

    test('an 18+ episode is not queued while the mode is off', () async {
      await service.enqueue(
          item: _item('x', status: DownloadStatus.queued, isAdult: true),
          manifest: _manifest('x'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(service.items, isEmpty);
      expect(dirOf('x').existsSync(), isFalse, reason: 'nothing on disk');
      expect(started, isEmpty);
    });

    test('an episode of a title on the known list is not queued either',
        () async {
      titles.mark(_adultPath, adult: true);
      await service.enqueue(
          item: _item('x',
              status: DownloadStatus.queued, detailUrl: _adultPath),
          manifest: _manifest('x'));
      expect(service.items, isEmpty);
      expect(started, isEmpty);
    });

    test('with the mode on it is queued and started', () async {
      mode.setEnabled(true);
      await service.enqueue(
          item: _item('x', status: DownloadStatus.queued, isAdult: true),
          manifest: _manifest('x'));
      await until(() => started.isNotEmpty, what: 'the download to start');
      expect(started, ['title-x\$ep=1\$id=1']);
      await until(() => statusOf('x') == DownloadStatus.failed,
          what: 'the stubbed download to end');
      expect(service.items.single.isAdult, isTrue);
    });

    test('an ordinary episode is queued as before', () async {
      await service.enqueue(
          item: _item('y', status: DownloadStatus.queued),
          manifest: _manifest('y'));
      await until(() => started.isNotEmpty, what: 'the download to start');
      await until(() => statusOf('y') == DownloadStatus.failed,
          what: 'the stubbed download to end');
    });

    test('a paused 18+ download is not resumed while the mode is off',
        () async {
      putOnDisk(_item('x', status: DownloadStatus.paused, isAdult: true));
      await service.rebuildIndexFromDisk();
      expect(service.items.single.isAdult, isTrue,
          reason: 'the flag is read back from the file on disk');

      await service.resume('x');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(statusOf('x'), DownloadStatus.paused);
      expect(started, isEmpty);

      mode.setEnabled(true);
      await service.resume('x');
      await until(() => started.isNotEmpty, what: 'the resume to start');
      await until(() => statusOf('x') == DownloadStatus.failed,
          what: 'the stubbed download to end');
    });

    test(
        'the queue passes over a locked download and runs it once the mode '
        'is turned on', () async {
      // Registered, so it follows the mode the way the running app does.
      service = Get.put(DownloadService())
        ..anikotoWatch = (episodeId, type) async {
          started.add(episodeId);
          return const <Server>[];
        };
      putOnDisk(_item('z', status: DownloadStatus.paused, minute: 3));
      await service.rebuildIndexFromDisk();
      await pumpEventQueue();
      // Queued while it was allowed (the mode was on then), ahead of an
      // ordinary one.
      putOnDisk(_item('x', isAdult: true, minute: 1));
      putOnDisk(_item('y', minute: 2));
      service.items.insertAll(0, [
        _item('x', status: DownloadStatus.queued, isAdult: true, minute: 1),
        _item('y', status: DownloadStatus.queued, minute: 2),
      ]);

      await service.resume('z');
      await until(
          () =>
              statusOf('y') == DownloadStatus.failed &&
              statusOf('z') == DownloadStatus.failed,
          what: 'the two ordinary downloads to run');
      // A download shows its last status a moment before the queue lets go
      // of it (its file is written in between), so the queue is given that
      // moment: left with only the locked download, it must come to rest.
      await until(() => !service.isDownloadActive,
          what: 'the queue to come to rest');
      expect(started, ['title-y\$ep=1\$id=1', 'title-z\$ep=1\$id=1']);
      expect(statusOf('x'), DownloadStatus.queued,
          reason: 'it waits where it is');

      mode.setEnabled(true);
      await until(() => statusOf('x') == DownloadStatus.failed,
          what: 'the waiting download to run');
      expect(started.last, 'title-x\$ep=1\$id=1');
    });
  });

  group('downloads kept from before the app knew which titles are 18+', () {
    const subDubAdult = 'overflow-uncut-1a2b3';
    late DownloadService service;
    late List<String> asked;

    Map<String, dynamic> onDisk(String key) => jsonDecode(
            File('${dirOf(key).path}${sep}item.json').readAsStringSync())
        as Map<String, dynamic>;

    setUp(() async {
      await emptyBox(box);
      await wipeDownloads();
      asked = [];
      service = DownloadService()
        ..adultOf = (detailUrl) async {
          asked.add(detailUrl);
          return detailUrl == subDubAdult;
        };
      putOnDisk(_oldItem('a1', detailUrl: subDubAdult, minute: 1));
      putOnDisk(_oldItem('a2', detailUrl: subDubAdult, minute: 2));
      putOnDisk(_oldItem('n1', minute: 3));
      putOnDisk(_item('new', detailUrl: '/series/bleach/', minute: 4));
      await service.rebuildIndexFromDisk();
    });

    DownloadItem itemOf(String key) =>
        service.items.firstWhere((i) => i.key == key);

    test('until asked, such a download says nothing and nothing closes it',
        () {
      expect(onDisk('a1').containsKey('isAdult'), isFalse);
      expect(itemOf('a1').adultKnown, isFalse);
      expect(service.isLocked(itemOf('a1')), isFalse,
          reason: 'a Sub/Dub id is on no list: this is the hole');
      expect(itemOf('new').adultKnown, isTrue);
    });

    test(
        'each title is asked once, and the answer is written on its '
        'downloads: in memory, in item.json and in the index', () async {
      await service.backfillAdultFlags();

      expect(asked, unorderedEquals([subDubAdult, '/series/naruto/']),
          reason: 'one request a title; the one that already says is left');
      for (final key in ['a1', 'a2']) {
        expect(itemOf(key).isAdult, isTrue, reason: key);
        expect(itemOf(key).adultKnown, isTrue, reason: key);
        expect(onDisk(key)['isAdult'], isTrue, reason: key);
        expect(service.isLocked(itemOf(key)), isTrue, reason: key);
      }
      expect(itemOf('n1').adultKnown, isTrue);
      expect(onDisk('n1')['isAdult'], isFalse);
      expect(service.isLocked(itemOf('n1')), isFalse);
      expect(itemOf('a1').status, DownloadStatus.done,
          reason: 'only the flag is written');

      final index = (box.read<List>('downloads_v1') ?? const [])
          .cast<Map>()
          .firstWhere((e) => e['key'] == 'a1');
      expect(index['isAdult'], isTrue);

      // The next launch reads the answer back and asks nobody.
      asked.clear();
      final next = DownloadService()
        ..adultOf = (detailUrl) async {
          asked.add(detailUrl);
          return false;
        };
      await next.rebuildIndexFromDisk();
      await next.backfillAdultFlags();
      expect(asked, isEmpty);
      expect(next.isLocked(next.items.firstWhere((i) => i.key == 'a2')),
          isTrue);
    });

    test('with 18+ mode on it is asked all the same, and nothing is closed',
        () async {
      mode.setEnabled(true);
      await service.backfillAdultFlags();
      expect(itemOf('a1').isAdult, isTrue);
      expect(service.isLocked(itemOf('a1')), isFalse);
      mode.turnOff();
      expect(service.isLocked(itemOf('a1')), isTrue);
    });

    test('no answer writes nothing, and the title is asked again later',
        () async {
      var online = false;
      service.adultOf = (detailUrl) async {
        asked.add(detailUrl);
        if (!online) throw const SocketException('no route to host');
        return detailUrl == subDubAdult;
      };
      await service.backfillAdultFlags();
      expect(asked, hasLength(DownloadService.adultBackfillNetworkMisses),
          reason: 'a dead network ends the round after a couple of tries');
      expect(itemOf('a1').adultKnown, isFalse);
      expect(onDisk('a1').containsKey('isAdult'), isFalse);

      online = true;
      await service.backfillAdultFlags();
      expect(itemOf('a1').isAdult, isTrue);
      expect(itemOf('n1').adultKnown, isTrue);
    });

    test(
        'a title the background round could not reach is still worth a '
        'wait when its episode is opened; one a viewer waited on is not',
        () async {
      var online = false;
      service.adultOf = (detailUrl) async {
        asked.add(detailUrl);
        if (!online) throw TimeoutException('a slow line at launch');
        return detailUrl == subDubAdult;
      };
      await service.backfillAdultFlags();
      expect(asked, isNotEmpty);
      for (final title in asked) {
        expect(service.adultAskedInVain(title), isFalse,
            reason: 'nobody has waited for $title yet: the round ran '
                'behind the launch');
      }

      // The viewer opens an episode of it, sits through the wait, and no
      // answer comes: that wait is not asked of them twice.
      service.adultWaitedInVain(subDubAdult);
      expect(service.adultAskedInVain(subDubAdult), isTrue);
      expect(service.adultAskedInVain('  $subDubAdult '), isTrue,
          reason: 'by title, however the id is spelled');
      expect(service.adultAskedInVain('/series/naruto/'), isFalse);

      online = true;
      expect(await service.learnAdult(subDubAdult), isTrue);
      expect(service.adultAskedInVain(subDubAdult), isFalse,
          reason: 'an answer takes the title off both lists');
    });

    group('back on screen', () {
      late DateTime now;
      late bool online;

      setUp(() {
        now = DateTime.utc(2026, 12, 23, 9);
        online = false;
        service
          ..clock = (() => now)
          ..adultOf = (detailUrl) async {
            asked.add(detailUrl);
            if (!online) throw TimeoutException('a slow line at launch');
            return detailUrl == subDubAdult;
          };
      });

      test(
          'a round the connection cut short is run again, though the '
          'network was never seen to go down', () async {
        await service.backfillAdultFlags();
        expect(asked, hasLength(DownloadService.adultBackfillNetworkMisses));
        expect(itemOf('a1').adultKnown, isFalse);

        // The connection has recovered; the viewer comes back to the app.
        online = true;
        asked.clear();
        now = now.add(DownloadService.adultBackfillRetryGap);
        service.backfillAdultFlagsOnResume();
        await service.backfillAdultFlags();

        expect(asked, unorderedEquals([subDubAdult, '/series/naruto/']));
        for (final key in ['a1', 'a2']) {
          expect(itemOf(key).isAdult, isTrue, reason: key);
          expect(onDisk(key)['isAdult'], isTrue, reason: key);
          expect(service.isLocked(itemOf(key)), isTrue, reason: key);
        }
        expect(itemOf('n1').adultKnown, isTrue);
      });

      test('not more than once a minute', () async {
        await service.backfillAdultFlags();
        asked.clear();

        now = now.add(
            DownloadService.adultBackfillRetryGap - const Duration(seconds: 1));
        service.backfillAdultFlagsOnResume();
        await pumpEventQueue();
        expect(asked, isEmpty, reason: 'the last round is too recent');

        now = now.add(const Duration(seconds: 1));
        service.backfillAdultFlagsOnResume();
        await pumpEventQueue();
        expect(asked, hasLength(DownloadService.adultBackfillNetworkMisses));

        // That round counts from its own start.
        asked.clear();
        now = now.add(const Duration(seconds: 30));
        service.backfillAdultFlagsOnResume();
        await pumpEventQueue();
        expect(asked, isEmpty);
      });

      test('with every download answered nobody is asked', () async {
        online = true;
        await service.backfillAdultFlags();
        asked.clear();
        now = now.add(const Duration(hours: 1));
        service.backfillAdultFlagsOnResume();
        await pumpEventQueue();
        expect(asked, isEmpty);
      });

      test(
          'a title the catalogue itself cannot answer for does not start '
          'a round of its own', () async {
        const gone = '/series/gone-with-the-old-source/';
        putOnDisk(_oldItem('g1', detailUrl: gone, minute: 30));
        await service.rebuildIndexFromDisk();
        service.adultOf = (detailUrl) async {
          asked.add(detailUrl);
          if (detailUrl == gone) throw const FormatException('not a title');
          return detailUrl == subDubAdult;
        };
        await service.backfillAdultFlags();
        expect(itemOf('g1').adultKnown, isFalse);
        expect(itemOf('a1').adultKnown, isTrue);

        asked.clear();
        now = now.add(const Duration(hours: 1));
        service.backfillAdultFlagsOnResume();
        await pumpEventQueue();
        expect(asked, isEmpty,
            reason: 'it is asked again at the next launch, not at every '
                'return to the app');
      });

      test('the running service follows the app coming back by itself',
          () async {
        // The launch round is started as the service is put, on the clock
        // it is born with.
        now = DateTime.now();
        service = Get.put(DownloadService())
          ..clock = (() => now)
          ..adultOf = (detailUrl) async {
            asked.add(detailUrl);
            if (!online) throw TimeoutException('a slow line at launch');
            return detailUrl == subDubAdult;
          };
        await service.backfillAdultFlags();
        expect(asked, hasLength(DownloadService.adultBackfillNetworkMisses));
        expect(itemOf('a1').adultKnown, isFalse);

        online = true;
        asked.clear();
        now = DateTime.now().add(DownloadService.adultBackfillRetryGap);
        final binding = TestWidgetsFlutterBinding.instance;
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await service.backfillAdultFlags();
        expect(asked, unorderedEquals([subDubAdult, '/series/naruto/']));
        expect(itemOf('a1').isAdult, isTrue);

        // Closed, it no longer listens.
        await Get.delete<DownloadService>(force: true);
        asked.clear();
        now = now.add(const Duration(hours: 1));
        binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await pumpEventQueue();
        expect(asked, isEmpty);
      });
    });

    group('a title the catalogue can no longer answer for', () {
      const gone = '/series/gone-with-the-old-source/';
      const hung = '/series/never-answers/';

      // Newest first is the order the round asks in: the dead title is the
      // first one asked, at every launch.
      setUp(() async {
        putOnDisk(_oldItem('g1', detailUrl: gone, minute: 30));
        await service.rebuildIndexFromDisk();
      });

      test(
          'does not end the round: every title behind it is still asked, '
          'and an 18+ one among them is closed', () async {
        service.adultOf = (detailUrl) async {
          asked.add(detailUrl);
          if (detailUrl == gone) {
            throw const FormatException('the details answer is not a title');
          }
          return detailUrl == subDubAdult;
        };
        await service.backfillAdultFlags();

        expect(asked.first, gone, reason: 'it is the first one asked');
        expect(asked, unorderedEquals([gone, subDubAdult, '/series/naruto/']));
        expect(itemOf('g1').adultKnown, isFalse);
        expect(onDisk('g1').containsKey('isAdult'), isFalse);
        for (final key in ['a1', 'a2']) {
          expect(itemOf(key).isAdult, isTrue, reason: key);
          expect(onDisk(key)['isAdult'], isTrue, reason: key);
          expect(service.isLocked(itemOf(key)), isTrue, reason: key);
        }
        expect(itemOf('n1').adultKnown, isTrue);
        expect(service.adultAskedInVain(gone), isTrue);
        expect(service.adultAskedInVain(subDubAdult), isFalse);
      });

      test('a refusal the server itself sent is the title\'s, not the '
          'network\'s', () async {
        final request = dio.RequestOptions(path: gone);
        service.adultOf = (detailUrl) async {
          asked.add(detailUrl);
          if (detailUrl == gone) {
            throw dio.DioException(
              requestOptions: request,
              type: dio.DioExceptionType.badResponse,
              response:
                  dio.Response<void>(requestOptions: request, statusCode: 404),
            );
          }
          return false;
        };
        await service.backfillAdultFlags();
        expect(asked, hasLength(3));
        expect(itemOf('a1').adultKnown, isTrue);
        expect(itemOf('n1').adultKnown, isTrue);
      });

      test('one title whose request hangs does not end the round either',
          () async {
        putOnDisk(_oldItem('h1', detailUrl: hung, minute: 40));
        await service.rebuildIndexFromDisk();
        service.adultOf = (detailUrl) async {
          asked.add(detailUrl);
          if (detailUrl == hung) throw TimeoutException('no answer');
          if (detailUrl == gone) throw StateError('names no title');
          return detailUrl == subDubAdult;
        };
        await service.backfillAdultFlags();
        expect(asked, hasLength(4), reason: 'hung, gone, and the two others');
        expect(itemOf('a1').isAdult, isTrue);
        expect(itemOf('n1').adultKnown, isTrue);
      });

      test('the next round asks it last, behind what was never asked',
          () async {
        service.adultOf = (detailUrl) async {
          asked.add(detailUrl);
          if (detailUrl == gone) throw const FormatException('not a title');
          return detailUrl == subDubAdult;
        };
        await service.backfillAdultFlags();
        expect(asked.first, gone);

        // An older download turns up (the oldest: it would be asked last).
        putOnDisk(_oldItem('z1', detailUrl: '/series/zeta/', minute: 0));
        await service.rebuildIndexFromDisk();
        asked.clear();
        await service.backfillAdultFlags();
        expect(asked, ['/series/zeta/', gone],
            reason: 'never asked before, so asked first');
        expect(itemOf('z1').adultKnown, isTrue);
      });
    });

    test(
        'a download that finishes while its 18+ answer is being written '
        'keeps its finished status on disk', () async {
      putOnDisk(_oldItem('r1',
          status: DownloadStatus.paused, detailUrl: subDubAdult, minute: 9));
      await service.rebuildIndexFromDisk();
      mode.setEnabled(true);
      // The answer lands on the download in memory; before its file is
      // written the download finishes, as its own run would make it.
      var finished = false;
      final sub = service.items.listen((list) {
        if (finished) return;
        final at = list.indexWhere((i) => i.key == 'r1');
        if (at < 0 || !list[at].adultKnown) return;
        finished = true;
        service.items[at] = list[at].copyWith(status: DownloadStatus.done);
      });
      addTearDown(sub.cancel);

      await service.backfillAdultFlags();
      expect(finished, isTrue);
      expect(itemOf('r1').status, DownloadStatus.done);
      expect(onDisk('r1')['isAdult'], isTrue);
      expect(DownloadItem.fromJson(onDisk('r1')).status, DownloadStatus.done,
          reason: 'the older status must not be written over the newer one');
    });

    test(
        'the 18+ answer and a status change meeting on one download write '
        'its item.json one after the other, and the last write has both',
        () async {
      putOnDisk(_oldItem('r1',
          status: DownloadStatus.paused, detailUrl: subDubAdult, minute: 9));
      await service.rebuildIndexFromDisk();
      // Back in the queue, as a download waiting its turn is.
      final at = service.items.indexWhere((i) => i.key == 'r1');
      service.items[at] =
          service.items[at].copyWith(status: DownloadStatus.queued);
      mode.setEnabled(true);

      // Every write of the file takes its time, so two that are not kept
      // apart are bound to overlap.
      final write = service.writeItemFile;
      var writing = 0;
      var mostAtOnce = 0;
      final written = <String>[];
      service.writeItemFile = (file, text) async {
        if (!file.path.contains('${sep}r1$sep')) return write(file, text);
        writing++;
        if (writing > mostAtOnce) mostAtOnce = writing;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        try {
          await write(file, text);
          written.add(text);
        } finally {
          writing--;
        }
      };

      await Future.wait([
        service.pause('r1'),
        service.learnAdult(subDubAdult),
      ]);

      expect(written.length, greaterThanOrEqualTo(2),
          reason: 'the status and the answer were both written');
      expect(mostAtOnce, 1, reason: 'never two writers in one file');
      final last = DownloadItem.fromJson(onDisk('r1'));
      expect(last.status, DownloadStatus.paused);
      expect(last.isAdult, isTrue);
      expect(last.adultKnown, isTrue);
      expect(jsonEncode(onDisk('r1')), written.last,
          reason: 'the file is one whole write, not two mixed');
    });

    test('a write that fails does not hold up the next one for that download',
        () async {
      final write = service.writeItemFile;
      var fail = true;
      service.writeItemFile = (file, text) {
        if (fail && file.path.contains('${sep}a1$sep')) {
          fail = false;
          throw const FileSystemException('disk full');
        }
        return write(file, text);
      };
      // The first write of a1 fails inside the round, which notes it and
      // goes on; the answer is in memory all the same.
      await service.backfillAdultFlags();
      expect(itemOf('a1').isAdult, isTrue);
      expect(onDisk('a1').containsKey('isAdult'), isFalse);
      expect(onDisk('a2')['isAdult'], isTrue);

      // The next write of it goes through, and carries the answer.
      final at = service.items.indexWhere((i) => i.key == 'a1');
      service.items[at] =
          service.items[at].copyWith(status: DownloadStatus.queued);
      await service.pause('a1');
      expect(onDisk('a1')['isAdult'], isTrue);
      expect(DownloadItem.fromJson(onDisk('a1')).status, DownloadStatus.paused);
    });

    test('a queued download of a title that turns out 18+ is paused',
        () async {
      service = Get.put(DownloadService())
        ..adultOf = ((detailUrl) async => detailUrl == subDubAdult)
        ..anikotoWatch = (episodeId, type) async => const <Server>[];
      putOnDisk(
          _oldItem('q', status: DownloadStatus.queued, detailUrl: subDubAdult));
      await service.rebuildIndexFromDisk();
      // The scan parks an interrupted download; put it back in the queue.
      final at = service.items.indexWhere((i) => i.key == 'q');
      service.items[at] = service.items[at].copyWith(status: DownloadStatus.queued);

      await service.backfillAdultFlags();
      await pumpEventQueue();
      expect(itemOf('q').isAdult, isTrue);
      expect(itemOf('q').status, DownloadStatus.paused);
    });
  });

  group('18+ mode turned off with downloads in hand', () {
    late DownloadService service;
    late List<String> started;

    DownloadStatus? statusOf(String key) =>
        service.items.firstWhereOrNull((i) => i.key == key)?.status;

    setUp(() async {
      await emptyBox(box);
      await wipeDownloads();
      started = [];
      mode.setEnabled(true);
      // Registered, so it follows the mode the way the running app does.
      service = Get.put(DownloadService())
        ..anikotoWatch = (episodeId, type) async {
          started.add(episodeId);
          return const <Server>[];
        };
      // Its own first look at the disk is over before a test adds to it.
      await service.rebuildIndexFromDisk();
      await pumpEventQueue();
    });

    /// Puts [item] in the list (and on disk) without starting the queue.
    void hold(DownloadItem item) {
      putOnDisk(item);
      service.items.add(item);
    }

    test(
        'queued 18+ downloads are paused, not deleted; finished ones and '
        'ordinary titles are left alone', () async {
      hold(_item('a', status: DownloadStatus.queued, isAdult: true));
      titles.mark(_adultPath, adult: true);
      hold(_item('b',
          status: DownloadStatus.queued, detailUrl: _adultPath, minute: 1));
      hold(_item('c', isAdult: true, minute: 2)); // finished
      hold(_item('d', status: DownloadStatus.failed, isAdult: true, minute: 3));
      hold(_item('e', status: DownloadStatus.paused, minute: 4));

      mode.turnOff();
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(statusOf('a'), DownloadStatus.paused);
      expect(statusOf('b'), DownloadStatus.paused,
          reason: 'a title on the known list counts the same');
      expect(statusOf('c'), DownloadStatus.done);
      expect(statusOf('d'), DownloadStatus.failed);
      expect(statusOf('e'), DownloadStatus.paused);
      expect(service.items, hasLength(5), reason: 'nothing was deleted');
      for (final key in ['a', 'b', 'c', 'd', 'e']) {
        expect(dirOf(key).existsSync(), isTrue, reason: key);
      }
      expect(started, isEmpty);
    });

    test('a title that becomes known as 18+ has its queued episode paused',
        () async {
      mode.turnOff();
      await pumpEventQueue();
      hold(_item('k', status: DownloadStatus.queued, detailUrl: _adultPath));
      titles.mark(_adultPath, adult: true);
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(statusOf('k'), DownloadStatus.paused);
      expect(started, isEmpty);
    });

    test('an ordinary queued download stays queued', () async {
      // Held in the list only: the queue is not pumped, so its status is
      // whatever turning the mode off leaves it as.
      hold(_item('y', status: DownloadStatus.queued));
      mode.turnOff();
      await pumpEventQueue();
      await service.pauseLocked();
      expect(statusOf('y'), DownloadStatus.queued);
    });

    test('the one that is running stops and is not picked up again',
        () async {
      // Holds the running download inside its first step.
      final gate = Completer<List<Server>>();
      service.anikotoWatch = (episodeId, type) {
        started.add(episodeId);
        return gate.future;
      };
      await service.enqueue(
          item: _item('x', status: DownloadStatus.queued, isAdult: true),
          manifest: _manifest('x'));
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (started.isEmpty) {
        if (DateTime.now().isAfter(deadline)) fail('the download never began');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(service.isDownloadActive, isTrue);

      mode.turnOff();
      await pumpEventQueue();
      gate.complete(const <Server>[]);
      while (service.isDownloadActive) {
        if (DateTime.now().isAfter(deadline)) fail('the download never ended');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // The stubbed download ends by itself here; a real one stops at its
      // next segment. Either way it is no longer running or waiting.
      expect(statusOf('x'),
          anyOf(DownloadStatus.paused, DownloadStatus.failed));
      expect(service.items, hasLength(1), reason: 'kept, to be resumed');

      // It is not picked up again while the mode is off.
      started.clear();
      await service.resume('x');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(started, isEmpty);
    });

    test('turning the mode on pauses nothing', () async {
      mode.turnOff();
      await pumpEventQueue();
      hold(_item('p', status: DownloadStatus.paused, isAdult: true));
      mode.setEnabled(true);
      await pumpEventQueue();
      expect(statusOf('p'), DownloadStatus.paused,
          reason: 'resumed by hand, never on its own');
      expect(started, isEmpty);
    });
  });

  group('the Downloads page', () {
    late _Downloads downloads;
    late DownloadsController controller;
    late List<DownloadItem> played;

    setUp(() {
      downloads = Get.put<DownloadService>(_Downloads()) as _Downloads;
      controller = DownloadsController();
      played = [];
      controller.openPlayerOverride = played.add;
    });

    test('a finished 18+ episode does not play; the row offers Unlock', () {
      final item = _item('x', isAdult: true);
      controller.open(item);
      expect(played, isEmpty);
      expect(notices, hasLength(1));

      // What the notice's Unlock runs once the phone has confirmed.
      mode.setEnabled(true);
      notices.single.$2!();
      expect(played, [item]);
    });

    test('a paused 18+ download is not resumed from its row', () {
      controller.open(_item('x', status: DownloadStatus.paused, isAdult: true));
      controller.open(_item('f',
          status: DownloadStatus.failed, detailUrl: _adultPath, isAdult: true));
      expect(downloads.resumed, isEmpty);
      expect(notices, hasLength(2));
    });

    test('a title on the known list is closed the same', () {
      titles.mark(_adultPath, adult: true);
      controller.open(_item('x', detailUrl: _adultPath));
      expect(played, isEmpty);
      expect(notices, hasLength(1));
    });

    test('with the mode on, and for ordinary titles, rows work as before', () {
      final ordinary = _item('y');
      controller.open(ordinary);
      controller.open(_item('p', status: DownloadStatus.paused));
      expect(played, [ordinary]);
      expect(downloads.resumed, ['p']);

      mode.setEnabled(true);
      final adult = _item('x', isAdult: true);
      controller.open(adult);
      expect(played, [ordinary, adult]);
      expect(notices, isEmpty);
    });

    test('a running 18+ download can still be paused', () {
      controller.open(
          _item('x', status: DownloadStatus.downloading, isAdult: true));
      expect(downloads.paused, ['x']);
      expect(notices, isEmpty);
    });
  });

  group('the offline home', () {
    test('a finished 18+ episode does not play; unlocking plays it', () {
      final played = <DownloadItem>[];
      offlineHomePlayOverride = played.add;
      final item = _item('x', isAdult: true);
      playOfflineDownload(item);
      expect(played, isEmpty);
      expect(notices, hasLength(1));

      mode.setEnabled(true);
      notices.single.$2!();
      expect(played, [item]);
    });

    test('an ordinary episode plays', () {
      final played = <DownloadItem>[];
      offlineHomePlayOverride = played.add;
      final item = _item('y');
      playOfflineDownload(item);
      expect(played, [item]);
      expect(notices, isEmpty);
    });

    group('an unfinished download, with the network back', () {
      // Offline home still showing, the network reachable again: the one
      // state in which its unfinished rows can be picked up.
      const backOnline = OfflineModeState(
        offline: true,
        manual: false,
        net: NetReach.up,
        backOnline: true,
      );
      late _Downloads downloads;

      setUp(() => downloads = _Downloads());

      test('of an 18+ title is not resumed; unlocking resumes it', () {
        for (final status in [DownloadStatus.paused, DownloadStatus.failed]) {
          notices.clear();
          downloads.resumed.clear();
          mode.turnOff();
          finishOfflineDownload(backOnline, downloads,
              _item('x', status: status, isAdult: true));
          expect(downloads.resumed, isEmpty, reason: '$status');
          expect(notices, hasLength(1), reason: '$status');

          mode.setEnabled(true);
          notices.single.$2!();
          expect(downloads.resumed, ['x'], reason: '$status');
        }
      });

      test('of a title on the known list is closed the same', () {
        titles.mark(_adultPath, adult: true);
        finishOfflineDownload(backOnline, downloads,
            _item('x', status: DownloadStatus.paused, detailUrl: _adultPath));
        expect(downloads.resumed, isEmpty);
        expect(notices, hasLength(1));
      });

      test('of an ordinary title, or with the mode on, is resumed', () {
        finishOfflineDownload(
            backOnline, downloads, _item('y', status: DownloadStatus.paused));
        mode.setEnabled(true);
        finishOfflineDownload(backOnline, downloads,
            _item('x', status: DownloadStatus.failed, isAdult: true));
        expect(downloads.resumed, ['y', 'x']);
        expect(notices, isEmpty);
      });
    });
  });

  group('the offline player', () {
    late _Downloads downloads;

    setUp(() {
      downloads = Get.put<DownloadService>(_Downloads()) as _Downloads;
    });

    Future<void> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/',
              page: () => const Scaffold(body: Text('downloads page'))),
          GetPage(
              name: Routes.OFFLINE_PLAYER, page: () => const _PlayerPage()),
        ],
      ));
      await tester.pump();
    }

    Future<void> open(WidgetTester tester, String key) async {
      unawaited(Get.toNamed<void>(Routes.OFFLINE_PLAYER, arguments: key));
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
    }

    testWidgets(
        'a locked episode is refused before anything is opened: the page '
        'closes and the viewer is offered Unlock', (tester) async {
      downloads.items.add(_item('x', isAdult: true));
      await pumpApp(tester);
      await open(tester, 'x');

      expect(downloads.opened, isEmpty, reason: 'no file was looked for');
      expect(find.text('offline player'), findsNothing);
      expect(find.text('downloads page'), findsOneWidget);
      expect(Get.isRegistered<OfflinePlayerController>(), isFalse);
      expect(notices, hasLength(1));
      expect(notices.single.$2, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an episode of a title on the known list is refused the same',
        (tester) async {
      titles.mark(_adultPath, adult: true);
      downloads.items.add(_item('x', detailUrl: _adultPath));
      await pumpApp(tester);
      await open(tester, 'x');

      expect(downloads.opened, isEmpty);
      expect(find.text('downloads page'), findsOneWidget);
      expect(notices, hasLength(1));
    });

    testWidgets('with the mode on it opens', (tester) async {
      mode.setEnabled(true);
      downloads.items.add(_item('x', isAdult: true));
      await pumpApp(tester);
      await open(tester, 'x');

      expect(downloads.opened, ['x']);
      expect(find.text('offline player'), findsOneWidget);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('an ordinary episode opens as before', (tester) async {
      downloads.items.add(_item('y'));
      await pumpApp(tester);
      await open(tester, 'y');

      expect(downloads.opened, ['y']);
      expect(find.text('offline player'), findsOneWidget);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        '18+ mode turned off while an 18+ episode plays: the player is '
        'taken out from under the page above it, with no "locked" notice',
        (tester) async {
      mode.setEnabled(true);
      downloads.items.add(_item('x', isAdult: true));
      await pumpApp(tester);
      await open(tester, 'x');
      expect(find.text('offline player'), findsOneWidget);
      unawaited(Get.to<void>(() => const Scaffold(body: Text('settings'))));
      await tester.pumpAndSettle();
      expect(Get.isRegistered<OfflinePlayerController>(), isTrue);

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(Get.isRegistered<OfflinePlayerController>(), isFalse);
      expect(find.text('settings'), findsOneWidget);
      expect(notices, isEmpty);
      expect(tester.takeException(), isNull);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.text('downloads page'), findsOneWidget);
      expect(find.text('offline player'), findsNothing);
    });

    testWidgets('on screen when the mode goes off, it closes just the same',
        (tester) async {
      mode.setEnabled(true);
      titles.mark(_adultPath, adult: true);
      downloads.items.add(_item('x', detailUrl: _adultPath));
      await pumpApp(tester);
      await open(tester, 'x');
      expect(find.text('offline player'), findsOneWidget);

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsNothing);
      expect(find.text('downloads page'), findsOneWidget);
      expect(notices, isEmpty);
    });

    testWidgets('an ordinary episode plays on when the mode goes off',
        (tester) async {
      mode.setEnabled(true);
      downloads.items.add(_item('y'));
      await pumpApp(tester);
      await open(tester, 'y');

      mode.turnOff();
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsOneWidget);
      expect(Get.isRegistered<OfflinePlayerController>(), isTrue);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'a download that does not say whether its title is 18+ is asked '
        'about before it plays, and a title that is does not open',
        (tester) async {
      downloads.items.add(_oldItem('x', detailUrl: 'overflow-uncut-1a2b3'));
      downloads.adultAnswer = true;
      downloads.adultGate = Completer<void>();
      await pumpApp(tester);
      unawaited(Get.toNamed<void>(Routes.OFFLINE_PLAYER, arguments: 'x'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(downloads.asked, ['overflow-uncut-1a2b3']);
      expect(downloads.opened, isEmpty,
          reason: 'nothing is opened while the answer is awaited');
      expect(find.text('offline player'), findsOneWidget);

      downloads.adultGate!.complete();
      await tester.pumpAndSettle();
      expect(downloads.opened, isEmpty, reason: 'no file was looked for');
      expect(find.text('offline player'), findsNothing);
      expect(find.text('downloads page'), findsOneWidget);
      expect(notices, hasLength(1));
      expect(notices.single.$2, isNotNull);
      expect(downloads.items.single.isAdult, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('asked and not 18+, it opens; and it is asked once',
        (tester) async {
      downloads.items.add(_oldItem('y'));
      downloads.adultAnswer = false;
      await pumpApp(tester);
      await open(tester, 'y');
      expect(downloads.asked, ['/series/naruto/']);
      expect(downloads.opened, ['y']);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
      await open(tester, 'y');
      expect(downloads.asked, hasLength(1), reason: 'the download says now');
      expect(downloads.opened, ['y', 'y']);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('with no answer it plays, as it would with no network',
        (tester) async {
      downloads.items.add(_oldItem('y'));
      await pumpApp(tester);
      await open(tester, 'y');
      expect(downloads.asked, hasLength(1));
      expect(downloads.opened, ['y']);
      expect(find.text('offline player'), findsOneWidget);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'a title that gave no answer once is not waited for again: the '
        'episode opens at once, it is asked behind it, and a late 18+ '
        'answer still closes the player', (tester) async {
      downloads.items.add(_oldItem('x', detailUrl: 'overflow-uncut-1a2b3'));
      await pumpApp(tester);
      await open(tester, 'x');
      expect(downloads.opened, ['x'], reason: 'no answer: it plays');
      expect(downloads.waitedInVain, ['overflow-uncut-1a2b3'],
          reason: 'the viewer sat through the wait');
      Get.key.currentState!.pop();
      await tester.pumpAndSettle();

      // This time the catalogue takes its time.
      downloads.adultGate = Completer<void>();
      downloads.adultAnswer = true;
      unawaited(Get.toNamed<void>(Routes.OFFLINE_PLAYER, arguments: 'x'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(downloads.opened, ['x', 'x'],
          reason: 'the file is on the device; nothing holds it back twice');
      expect(downloads.asked, hasLength(2), reason: 'asked again all the same');
      expect(find.text('offline player'), findsOneWidget);

      downloads.adultGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsNothing);
      expect(find.text('downloads page'), findsOneWidget);
      expect(notices, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a title the catalogue itself cannot answer for is not waited for '
        'even the first time', (tester) async {
      const path = '/series/gone-with-the-old-source/';
      downloads.items.add(_oldItem('y', detailUrl: path));
      downloads.gone.add(path);
      downloads.adultGate = Completer<void>();
      await pumpApp(tester);
      unawaited(Get.toNamed<void>(Routes.OFFLINE_PLAYER, arguments: 'y'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(downloads.asked, [path], reason: 'asked again all the same');
      expect(downloads.opened, ['y']);

      downloads.adultGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsOneWidget);
      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'an answer that came in time is no wait in vain: a later download '
        'of the title that does not say is waited for again', (tester) async {
      downloads.items.add(_oldItem('y'));
      downloads.adultAnswer = false;
      await pumpApp(tester);
      await open(tester, 'y');
      expect(downloads.waitedInVain, isEmpty);
      expect(downloads.adultAskedInVain('/series/naruto/'), isFalse);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'the episode drawer of a Sub/Dub download that does not say asks '
        'first: an 18+ title closes the player and no episode list is '
        'fetched', (tester) async {
      final catalogue = Get.put<Catalogue>(_Catalogue()) as _Catalogue;
      // Opened while nothing could be locked, so nobody was asked then.
      mode.setEnabled(true);
      downloads.items.add(_oldItem('x', detailUrl: 'overflow-uncut-1a2b3'));
      downloads.adultAnswer = true;
      await pumpApp(tester);
      await open(tester, 'x');
      expect(downloads.asked, isEmpty);
      mode.turnOff();
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsOneWidget,
          reason: 'nothing says it is 18+ yet');

      Get.find<OfflinePlayerController>().toggleEpisodesPanel();
      await tester.pumpAndSettle();
      expect(downloads.asked, ['overflow-uncut-1a2b3']);
      expect(catalogue.source.episodesAsked, isEmpty);
      expect(find.text('offline player'), findsNothing);
      expect(find.text('downloads page'), findsOneWidget);
      expect(notices, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('that drawer lists the episodes of a title that is not 18+',
        (tester) async {
      final catalogue = Get.put<Catalogue>(_Catalogue()) as _Catalogue;
      mode.setEnabled(true);
      downloads.items.add(_oldItem('y', detailUrl: 'frieren-9z8y7'));
      downloads.adultAnswer = false;
      await pumpApp(tester);
      await open(tester, 'y');
      mode.turnOff();
      await tester.pumpAndSettle();

      Get.find<OfflinePlayerController>().toggleEpisodesPanel();
      await tester.pumpAndSettle();
      expect(downloads.asked, ['frieren-9z8y7']);
      expect(catalogue.source.episodesAsked, ['frieren-9z8y7']);
      expect(find.text('offline player'), findsOneWidget);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('with 18+ mode on nobody is asked before it plays',
        (tester) async {
      mode.setEnabled(true);
      downloads.items.add(_oldItem('y'));
      downloads.adultAnswer = true;
      await pumpApp(tester);
      await open(tester, 'y');
      expect(downloads.asked, isEmpty);
      expect(downloads.opened, ['y']);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'a title that becomes known as 18+ while its episode plays: the '
        'player closes and the viewer is offered Unlock', (tester) async {
      downloads.items.add(_item('x', detailUrl: _adultPath));
      await pumpApp(tester);
      await open(tester, 'x');
      expect(find.text('offline player'), findsOneWidget);

      // The backend's list lands, or the title's details are fetched.
      titles.mark(_adultPath, adult: true);
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsNothing);
      expect(find.text('downloads page'), findsOneWidget);
      expect(Get.isRegistered<OfflinePlayerController>(), isFalse);
      expect(notices, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'the download on screen being marked 18+ closes the player too',
        (tester) async {
      downloads.items.add(_oldItem('x', detailUrl: 'overflow-uncut-1a2b3'));
      await pumpApp(tester);
      await open(tester, 'x');
      expect(find.text('offline player'), findsOneWidget);

      downloads.items[0] = downloads.items[0].copyWith(isAdult: true);
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsNothing);
      expect(notices, hasLength(1));
    });

    testWidgets('another title becoming known as 18+ closes nothing',
        (tester) async {
      downloads.items.add(_item('y'));
      await pumpApp(tester);
      await open(tester, 'y');
      titles.mark(_adultPath, adult: true);
      await tester.pumpAndSettle();
      expect(find.text('offline player'), findsOneWidget);
      expect(notices, isEmpty);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('the next episode being locked does not replace this one',
        (tester) async {
      downloads.items
          .addAll([_item('y'), _item('x', isAdult: true, minute: 1)]);
      await pumpApp(tester);
      await open(tester, 'y');
      final c = Get.find<OfflinePlayerController>();
      expect(downloads.opened, ['y']);

      c.upNext.value = downloads.items.last;
      await c.playNext();
      await tester.pump();
      expect(c.downloadKey, 'y');
      expect(downloads.opened, ['y'], reason: 'the locked one was not opened');
      expect(notices, hasLength(1));

      // Unlock on that notice moves on to the episode it refused.
      mode.setEnabled(true);
      notices.single.$2!();
      await tester.pump();
      await tester.pump();
      expect(c.downloadKey, 'x');
      expect(downloads.opened, ['y', 'x']);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'an unfinished 18+ episode in the drawer is not resumed; '
        'unlocking from the notice resumes it', (tester) async {
      final locked = _item('x',
          status: DownloadStatus.paused, isAdult: true, minute: 1);
      downloads.items.addAll([_item('y'), locked]);
      await pumpApp(tester);
      await open(tester, 'y');
      final c = Get.find<OfflinePlayerController>();

      await c.onEpisodeRowTap(OfflineEpisodeRow(
        episode: Episode(title: 'E x', episodeLink: locked.episodeLink),
        download: locked,
      ));
      expect(downloads.resumed, isEmpty);
      expect(notices, hasLength(1));

      mode.setEnabled(true);
      notices.single.$2!();
      expect(downloads.resumed, ['x']);

      Get.key.currentState!.pop();
      await tester.pumpAndSettle();
    });
  });

  test('every place that builds a download says whether its title is 18+', () {
    final builder = RegExp(r'\bDownloadItem\(');
    final offenders = <String>[];
    var sites = 0;
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      // The model itself (its constructor, copyWith and fromJson).
      if (path.endsWith('app/model/download_item.dart')) continue;
      final source = entity.readAsStringSync();
      for (final match in builder.allMatches(source)) {
        sites++;
        // The argument list: up to the bracket that closes the call.
        var depth = 0;
        var end = match.end;
        for (var i = match.end - 1; i < source.length; i++) {
          final ch = source[i];
          if (ch == '(') depth++;
          if (ch == ')' && --depth == 0) {
            end = i;
            break;
          }
        }
        if (!source.substring(match.end, end).contains('isAdult:')) {
          final line = '\n'.allMatches(source.substring(0, match.start)).length;
          offenders.add('$path:${line + 1}');
        }
      }
    }
    expect(sites, greaterThanOrEqualTo(3),
        reason: 'the watch page and the two drawer paths');
    expect(offenders, isEmpty,
        reason: 'a download built without isAdult plays offline while '
            '18+ mode is off');
  });
}
