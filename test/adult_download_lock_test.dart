import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/downloads/controllers/downloads_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/views/offline_home_view.dart';
import 'package:suraj_anime/app/modules/offline-player/controllers/offline_player_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';

import 'support/storage_probe.dart';

// Downloads of an 18+ title while 18+ mode is off: nothing is queued,
// resumed or picked up by the queue, the offline player does not open one,
// and the rows that show them offer to unlock.

const _adultPath = '/series/overflow/';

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

  @override
  ({int position, int duration})? watchPosition(String key) => null;

  @override
  void saveWatchPosition(String key, int positionMs, int durationMs) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
    // What the real view does from its build.
    Get.find<OfflinePlayerController>().attachRoute(ModalRoute.of(context));
    return const Scaffold(body: Text('offline player'));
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
      final downloads = Directory('$docs${sep}downloads');
      if (downloads.existsSync()) downloads.deleteSync(recursive: true);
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
      expect(started, ['title-y\$ep=1\$id=1', 'title-z\$ep=1\$id=1']);
      expect(statusOf('x'), DownloadStatus.queued,
          reason: 'it waits where it is');
      expect(service.isDownloadActive, isFalse);

      mode.setEnabled(true);
      await until(() => statusOf('x') == DownloadStatus.failed,
          what: 'the waiting download to run');
      expect(started.last, 'title-x\$ep=1\$id=1');
    });
  });

  group('18+ mode turned off with downloads in hand', () {
    late DownloadService service;
    late List<String> started;

    DownloadStatus? statusOf(String key) =>
        service.items.firstWhereOrNull((i) => i.key == key)?.status;

    setUp(() async {
      await emptyBox(box);
      final downloads = Directory('$docs${sep}downloads');
      if (downloads.existsSync()) downloads.deleteSync(recursive: true);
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
