import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';

import 'support/storage_probe.dart';

/// What LocalStorageService writes and sends when nothing changed, and that
/// it still writes and sends everything when something did.
///
/// The service is the real one over the real default box; only Firebase and
/// the network are stand-ins.
/// The signed-in account; a test may switch it (sign out, sign in as
/// someone else) or sign out (null).
String? _signedInUid = 'uid-1';

class _User implements User {
  _User(this.uid);
  @override
  final String uid;
  @override
  String? get email => 'viewer@example.test';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth implements FirebaseAuth {
  @override
  User? get currentUser => _signedInUid == null ? null : _User(_signedInUid!);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifications extends GetxController implements NotificationService {
  final subscribed = <String>[];
  final unsubscribed = <String>[];

  @override
  Future<void> subscribeToTopic(String topic) async => subscribed.add(topic);

  @override
  Future<void> unsubscribeFromTopic(String topic) async =>
      unsubscribed.add(topic);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The `/user` endpoint: answers GET with [row] (or the server's "no such
/// row" when it is null) and records every POST body.
class _UserApi implements HttpClientAdapter {
  Map<String, dynamic>? row;
  final posts = <Map<String, dynamic>>[];
  int gets = 0;

  /// When set, GET answers with this raw text instead (an error page, a
  /// JSON error), with [getContentType].
  String? rawGet;
  String getContentType = Headers.jsonContentType;

  /// No network for GET / POST.
  bool getsFail = false;
  bool postsFail = false;

  /// Held GET answers wait on this (a slow first read).
  Future<void>? holdGets;

  /// Set when a test ends, so a push still pending from it reaches nothing
  /// (a push that succeeds goes on to write to the box the tests share).
  bool down = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (down) throw StateError('the test that owned this server is over');
    Object body;
    if (options.method == 'GET') {
      gets++;
      if (holdGets != null) await holdGets;
      if (getsFail) {
        throw DioException.connectionError(
            requestOptions: options, reason: 'no network');
      }
      final raw = rawGet;
      if (raw != null) {
        return ResponseBody.fromString(raw, 200, headers: {
          Headers.contentTypeHeader: [getContentType],
        });
      }
      body = row == null
          ? {'success': false, 'message': 'User not found'}
          : {'success': true, 'data': row};
    } else {
      if (postsFail) {
        throw DioException.connectionError(
            requestOptions: options, reason: 'no network');
      }
      posts.add(jsonDecode(jsonEncode(options.data)) as Map<String, dynamic>);
      body = {'success': true};
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _Service extends LocalStorageService {
  _Service(this._client);
  final Dio _client;

  @override
  FirebaseAuth get firebaseAuth => _Auth();

  @override
  Dio? get dio => _client;
}

SmallAnimeDetail _a(String title, {int subCount = 12, String? duration}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: 'https://img.test/$title.jpg',
      detailUrl: '/series/$title/',
      subCount: subCount,
      dubCount: 12,
      episodeCount: 12,
      type: 'TV',
      // Set, as on every entry the detail page builds: a null one is read
      // back from the box as ''.
      ageRating: 'PG-13',
      duration: duration,
      source: 'hindi',
    );

List<Map<String, dynamic>> _json(Iterable<SmallAnimeDetail> l) =>
    [for (final a in l) a.toJson()];

/// The burst window of the `/user` push, and then some.
Future<void> _afterSyncBurst() =>
    Future<void>.delayed(const Duration(milliseconds: 600));

void main() {
  late GetStorage box;
  late _UserApi api;
  late _Notifications notifications;
  late String dir;

  setUpAll(() async {
    dir = useTempStorageDir('gs_storage_sync');
    await GetStorage.init();
    box = GetStorage();
  });

  setUp(() async {
    await emptyBox(box);
    Get.reset();
    _signedInUid = 'uid-1';
    // A fresh launch: no account has been read yet.
    PreferredLanguage.debugInstance = null;
    api = _UserApi();
    notifications =
        Get.put<NotificationService>(_Notifications()) as _Notifications;
    Get.put(GlobalSettingsProvider());
  });

  tearDown(() {
    api.down = true;
    stopProbing(box);
  });

  /// A service whose lists were loaded from [box], as on a cold start. Not
  /// `Get.put`: onInit would start the account sync by itself.
  _Service service() {
    final s = _Service(Dio()..httpClientAdapter = api)
      ..loadMyAnimeList()
      ..loadMyWatchedHistoryList();
    addTearDown(s.onClose);
    return s;
  }

  /// The account was read in this launch (as after the launch sync), so
  /// the phone's changes may be sent.
  void accountRead() => PreferredLanguage.instance
    ..bindAccount(_signedInUid)
    ..markAccountRead();

  /// Counts writes of [key] from here on.
  int Function() writesOf(String key) {
    var n = 0;
    final stop = box.listenKey(key, (_) => n++);
    addTearDown(stop);
    return () => n;
  }

  /// Counts flushes of the whole box from here on.
  Future<FlushProbe> countFlushes() async {
    final disk = probeFlushes(box);
    await disk.settled();
    disk.flushes = 0;
    return disk;
  }

  /// What the account sync of an earlier launch left in the box, and the
  /// session started from it as on a cold start.
  Future<void> seedEntitlement(
      {required bool showAds, String? proUntil}) async {
    await box.write('globalShowAdsKey', showAds);
    if (proUntil != null) await box.write('globalProUntilKey', proUntil);
    Get.find<GlobalSettingsProvider>().loadShowAds();
  }

  /// Counts reassignments of [list] from here on.
  int Function() notifiesOf(RxList<SmallAnimeDetail> list) {
    var n = 0;
    final worker = ever(list, (_) => n++);
    addTearDown(worker.dispose);
    return () => n;
  }

  Map<String, dynamic> serverRow({
    required List<SmallAnimeDetail> favourites,
    required List<SmallAnimeDetail> history,
    List<String> topics = const [],
    int showAds = 1,
    String? proUntil,
    String? email = 'viewer@example.test',
  }) =>
      {
        'showAds': showAds,
        'proUntil': proUntil,
        'email': email,
        // The backend stores each list as a JSON string.
        'favoriteAnimeList': jsonEncode(_json(favourites)),
        'watchAnimeHistory': jsonEncode(_json(history)),
        'notificationSubscriptionList': jsonEncode(topics),
      };

  group('clearing watch history', () {
    test('also empties Continue watching, so the latest title does not stay',
        () async {
      final s = service();
      accountRead();
      final settings = Get.find<GlobalSettingsProvider>();
      s.myWatchedHistoryList.assignAll([_a('Naruto'), _a('Bleach')]);
      settings.loadShortAnimeDetail(_a('Naruto'));
      expect(box.hasData(settings.globalShortAnimeDetailKey), isTrue);

      s.clearMyWatchHistory();

      expect(s.myWatchedHistoryList, isEmpty);
      expect(settings.globalShortAnimeDetail.value, isNull);
      expect(settings.globalMainAnime.value, isNull);
      expect(box.hasData(settings.globalShortAnimeDetailKey), isFalse);
      await _afterSyncBurst();
      expect(api.posts.last['watchAnimeHistory'], isEmpty);
    });
  });

  group('opening a favourite (updateFavoriteAnimeDetails)', () {
    test('unchanged details: no write, no rebuild, no upload', () async {
      await box.write('myAnimeList', _json([_a('Naruto'), _a('Bleach')]));
      final s = service();
      accountRead();
      final writes = writesOf('myAnimeList');
      final notifies = notifiesOf(s.myAnimeList);
      final disk = probeFlushes(box);
      await disk.settled();
      disk.flushes = 0;

      // The detail page builds a fresh object with the same fields each time.
      s.updateFavoriteAnimeDetails(anime: _a('Bleach'));
      s.updateFavoriteAnimeDetails(anime: _a('Bleach'));
      await _afterSyncBurst();
      await disk.settled();

      expect(writes(), 0);
      expect(notifies(), 0);
      expect(disk.flushes, 0);
      expect(api.posts, isEmpty);
    });

    test('a changed episode count is saved and uploaded', () async {
      await box.write('myAnimeList', _json([_a('Naruto'), _a('Bleach')]));
      final s = service();
      accountRead();
      final writes = writesOf('myAnimeList');

      s.updateFavoriteAnimeDetails(anime: _a('Bleach', subCount: 13));
      await _afterSyncBurst();

      expect(writes(), 1);
      expect(s.myAnimeList[1].subCount, 13);
      expect((box.read<List>('myAnimeList')![1] as Map)['subCount'], 13);
      expect(api.posts, hasLength(1));
      expect(api.posts.single['favoriteAnimeList'],
          _json([_a('Naruto'), _a('Bleach', subCount: 13)]));
      expect(api.posts.single['uid'], 'uid-1');
    });

    // A card carries `duration`; the entry the detail page builds does not.
    test('any differing field counts, a null one included', () async {
      await box.write('myAnimeList', _json([_a('Bleach', duration: '24m')]));
      final s = service();
      accountRead();
      s.updateFavoriteAnimeDetails(anime: _a('Bleach'));
      await _afterSyncBurst();
      expect(
          (box.read<List>('myAnimeList')!.single as Map)['duration'], isNull);
      expect(api.posts, hasLength(1));
    });

    test('a title that is not a favourite changes nothing', () async {
      await box.write('myAnimeList', _json([_a('Naruto')]));
      final s = service();
      accountRead();
      final writes = writesOf('myAnimeList');
      s.updateFavoriteAnimeDetails(anime: _a('Bleach'));
      await _afterSyncBurst();
      expect(writes(), 0);
      expect(api.posts, isEmpty);
    });
  });

  group('the account sync on launch (loadMyDataFromServer)', () {
    final favourites = [_a('Naruto'), _a('Bleach')];
    final history = [_a('Bleach'), _a('One Piece'), _a('Naruto')];

    Future<void> seedLocal({List<String>? topics}) async {
      await box.write('myAnimeList', _json(favourites));
      await box.write('myWatchedHistoryList', _json(history));
      await box.write(
          'notificationSubscriptionList', topics ?? ['Naruto', 'Bleach']);
    }

    test(
        'the server holds what the phone holds: nothing is rewritten, '
        'rebuilt, flushed or sent back', () async {
      await seedLocal();
      await seedEntitlement(showAds: true);
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach']);
      final s = service();
      final favWrites = writesOf('myAnimeList');
      final histWrites = writesOf('myWatchedHistoryList');
      final favNotifies = notifiesOf(s.myAnimeList);
      final histNotifies = notifiesOf(s.myWatchedHistoryList);
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      await disk.settled();

      expect(favWrites(), 0);
      expect(histWrites(), 0);
      expect(favNotifies(), 0);
      expect(histNotifies(), 0);
      expect(disk.flushes, 0,
          reason: 'one write of any key encodes the whole box, lists included');
      expect(api.posts, isEmpty, reason: 'the lists just came from the server');
      expect(s.myAnimeList.map((a) => a.title), ['Naruto', 'Bleach']);
      expect(box.read('globalShowAdsKey'), isTrue);
    });

    test('a subscriber whose entitlement did not change costs no flush',
        () async {
      await seedLocal();
      await seedEntitlement(showAds: false, proUntil: '2099-01-01');
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 0,
          proUntil: '2099-01-01');
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      await disk.settled();

      expect(disk.flushes, 0);
      expect(Get.find<GlobalSettingsProvider>().globalShowAds.value, isFalse);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isFalse);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2099-01-01');
    });

    test('the first sync of an install stores the entitlement, on disk',
        () async {
      await seedLocal();
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach']);
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(disk.flushes, 1);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isTrue);
      expect(boxOnDisk(dir).containsKey('globalProUntilKey'), isFalse);
    });

    test('a subscription bought since the last launch is stored, on disk',
        () async {
      await seedLocal();
      await seedEntitlement(showAds: true);
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 0,
          proUntil: '2099-01-01');
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(disk.flushes, 1);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isFalse);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2099-01-01');
    });

    test('a renewed end date is stored, on disk', () async {
      await seedLocal();
      await seedEntitlement(showAds: false, proUntil: '2099-01-01');
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 0,
          proUntil: '2099-02-01');
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(disk.flushes, 1);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isFalse);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2099-02-01');
    });

    // The session of a lapsed subscriber starts with ads on while the box
    // still says "ad-free": the box, not the session, is what must be
    // compared, or the stale grant would never be replaced.
    test('a lapsed subscription the server confirms is stored as ads on',
        () async {
      await seedLocal();
      await seedEntitlement(showAds: false, proUntil: '2020-01-01');
      final settings = Get.find<GlobalSettingsProvider>();
      expect(settings.globalShowAds.value, isTrue);
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 1,
          proUntil: '2020-01-01');
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(disk.flushes, 1);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isTrue);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2020-01-01');
    });

    test('a grant with no end date drops the stored date, on disk', () async {
      await seedLocal();
      await seedEntitlement(showAds: false, proUntil: '2099-01-01');
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 0);
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(disk.flushes, 1);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isFalse);
      expect(boxOnDisk(dir).containsKey('globalProUntilKey'), isFalse);
    });

    test('after a sign-out the next sync stores the entitlement again',
        () async {
      await seedLocal();
      await seedEntitlement(showAds: false, proUntil: '2099-01-01');
      Get.find<GlobalSettingsProvider>().clearEntitlement();
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 0,
          proUntil: '2099-01-01');
      final s = service();
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(boxOnDisk(dir)['globalShowAdsKey'], isFalse);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2099-01-01');
    });

    test('after the box is erased the next sync stores the entitlement again',
        () async {
      await seedLocal();
      await seedEntitlement(showAds: true);
      final s = service();
      await s.eraseAll();
      api.row = serverRow(favourites: const [], history: const []);
      final disk = await countFlushes();

      expect(await s.loadMyDataFromServer(), isTrue);
      await disk.settled();

      expect(boxOnDisk(dir)['globalShowAdsKey'], isTrue);
    });

    test('the entitlement is still saved when the lists are unchanged',
        () async {
      await seedLocal();
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          showAds: 0)
        ..['proUntil'] = '2099-01-01';
      expect(await service().loadMyDataFromServer(), isTrue);
      expect(Get.find<GlobalSettingsProvider>().globalShowAds.value, isFalse);
      expect(box.read('globalShowAdsKey'), isFalse);
      expect(box.read('globalProUntilKey'), '2099-01-01');
    });

    test('the server has a different list: the phone takes it and saves it',
        () async {
      await seedLocal();
      final serverFavs = [_a('Naruto'), _a('Bleach'), _a('Monster')];
      final serverHistory = [_a('Monster'), ...history];
      api.row = serverRow(
          favourites: serverFavs,
          history: serverHistory,
          topics: ['Naruto', 'Bleach', 'Monster']);
      final s = service();

      expect(await s.loadMyDataFromServer(), isTrue);

      expect(
          s.myAnimeList.map((a) => a.title), ['Naruto', 'Bleach', 'Monster']);
      expect(box.read<List>('myAnimeList'), _json(serverFavs));
      expect(s.myWatchedHistoryList.first.title, 'Monster');
      expect(box.read<List>('myWatchedHistoryList'), _json(serverHistory));
    });

    test('the same titles in another order is a different list', () async {
      await seedLocal();
      final reordered = history.reversed.toList();
      api.row = serverRow(
          favourites: favourites,
          history: reordered,
          topics: ['Naruto', 'Bleach']);
      final s = service();
      final favWrites = writesOf('myAnimeList');

      expect(await s.loadMyDataFromServer(), isTrue);

      expect(s.myWatchedHistoryList.map((a) => a.title),
          ['Naruto', 'One Piece', 'Bleach']);
      expect(box.read<List>('myWatchedHistoryList'), _json(reordered));
      expect(favWrites(), 0, reason: 'the favourites did not change');
    });

    test('one changed field in one entry is a different list', () async {
      await seedLocal();
      final changed = [_a('Naruto'), _a('Bleach', subCount: 99)];
      api.row = serverRow(
          favourites: changed, history: history, topics: ['Naruto', 'Bleach']);
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      expect(s.myAnimeList[1].subCount, 99);
      expect((box.read<List>('myAnimeList')![1] as Map)['subCount'], 99);
    });

    test('an empty server list empties the phone, on disk too', () async {
      await seedLocal();
      api.row = serverRow(favourites: const [], history: const []);
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      expect(s.myAnimeList, isEmpty);
      expect(s.myWatchedHistoryList, isEmpty);
      expect(box.read<List>('myAnimeList'), isEmpty);
      expect(box.read<List>('myWatchedHistoryList'), isEmpty);
    });

    test('a first launch (nothing stored) takes the server lists', () async {
      api.row = serverRow(
          favourites: favourites, history: history, topics: ['Naruto']);
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      expect(box.read<List>('myAnimeList'), _json(favourites));
      expect(box.read<List>('myWatchedHistoryList'), _json(history));
    });

    test('a favourite with no alert gets one, and that is uploaded', () async {
      await seedLocal(topics: ['Naruto']);
      api.row = serverRow(
          favourites: favourites, history: history, topics: ['Naruto']);
      final s = service();

      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(s.notificationSubscriptionList(), ['Naruto', 'Bleach']);
      expect(notifications.subscribed, contains('bleach_hindi'));
      expect(
          api.posts.last['notificationSubscriptionList'], ['Naruto', 'Bleach']);
      expect(api.posts.last['favoriteAnimeList'], _json(favourites));
      expect(api.posts.last['watchAnimeHistory'], _json(history));
    });

    test(
        'alerts the server knows and the phone does not are taken, and the '
        'merged list is uploaded', () async {
      await seedLocal(topics: ['Naruto', 'Bleach']);
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach', 'Old Show']);
      final s = service();

      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();

      expect(
          s.notificationSubscriptionList(), ['Naruto', 'Bleach', 'Old Show']);
      expect(api.posts.last['notificationSubscriptionList'],
          ['Naruto', 'Bleach', 'Old Show']);
    });

    // An alert switched on while offline never reached the server; the
    // upload that used to follow every sync is what carried it there.
    test('alerts the phone has and the server lacks are still uploaded',
        () async {
      await seedLocal(topics: ['Naruto', 'Bleach', 'Offline Pick']);
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach']);
      final s = service();

      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();

      expect(api.posts, isNotEmpty);
      expect(api.posts.last['notificationSubscriptionList'],
          ['Naruto', 'Bleach', 'Offline Pick']);
    });

    test('an email the row does not have yet is uploaded', () async {
      await seedLocal();
      api.row = serverRow(
          favourites: favourites,
          history: history,
          topics: ['Naruto', 'Bleach'],
          email: '');
      final s = service();

      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();

      expect(api.posts, hasLength(1));
      expect(api.posts.single['email'], 'viewer@example.test');
      expect(api.posts.single['favoriteAnimeList'], _json(favourites));
    });

    test('no row on the server yet: the phone creates it with its lists',
        () async {
      await seedLocal();
      api.row = null;
      final s = service();

      expect(await s.loadMyDataFromServer(), isTrue);

      expect(api.posts, hasLength(1));
      expect(api.posts.single['favoriteAnimeList'], _json(favourites));
      expect(api.posts.single['watchAnimeHistory'], _json(history));
      expect(s.myAnimeList, hasLength(2), reason: 'nothing local is dropped');
    });
  });

  group('the preferred language on the account', () {
    test('an install with no answer sends neither key (old data as today)',
        () async {
      final s = service();
      accountRead();
      s.saveOrUpdateSettingsInServer();
      await _afterSyncBurst();
      expect(api.posts, hasLength(1));
      expect(api.posts.single.containsKey('preferredLanguage'), isFalse);
      expect(api.posts.single.containsKey('showHindi'), isFalse);
    });

    test('once chosen, both keys ride on every sync', () async {
      PreferredLanguage.instance.choose('en');
      final s = service();
      accountRead();
      s.saveOrUpdateSettingsInServer();
      await _afterSyncBurst();
      expect(api.posts.single['preferredLanguage'], 'en');
      expect(api.posts.single['showHindi'], false);
      expect(api.posts.single['favoriteAnimeList'], isEmpty);
    });

    test('a new phone takes the account\'s answer and is not asked again',
        () async {
      api.row = serverRow(favourites: const [], history: const [])
        ..['preferredLanguage'] = 'en'
        ..['showHindi'] = false;
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      final pref = PreferredLanguage.instance;
      expect(pref.answered, isTrue);
      expect(pref.code, 'en');
      expect(pref.showHindi, isFalse);
      expect(box.read(kPreferredLanguageKey), 'en');
    });

    test('an answer the account lacks is sent up after the pull', () async {
      PreferredLanguage.instance.choose('hi');
      api.row = serverRow(favourites: const [], history: const []);
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(api.posts, hasLength(1));
      expect(api.posts.single['preferredLanguage'], 'hi');
      expect(api.posts.single['showHindi'], true);
    });

    test('a push that lands clears the pending change', () async {
      PreferredLanguage.instance.choose('en');
      expect(PreferredLanguage.instance.pendingChange, isNotNull);
      final s = service();
      accountRead();
      s.saveOrUpdateSettingsInServer();
      await _afterSyncBurst();
      expect(api.posts, hasLength(1));
      expect(PreferredLanguage.instance.pendingChange, isNull);
    });

    test('a synced phone takes the newer answer made on another phone',
        () async {
      PreferredLanguage.instance.choose('en');
      PreferredLanguage.instance
          .markSynced(PreferredLanguage.instance.pendingChange);
      api.row = serverRow(favourites: const [], history: const [])
        ..['preferredLanguage'] = 'ta'
        ..['showHindi'] = true;
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(PreferredLanguage.instance.code, 'ta');
      expect(PreferredLanguage.instance.showHindi, isTrue);
      expect(api.posts, isEmpty, reason: 'the old answer is not pushed back');
    });

    test(
        'after a sign-out, another account takes its own answer and is not '
        'given the last one\'s', () async {
      // Account A chose English (Hindi off) on this phone, then signed out.
      box.write(kPreferredLanguageOwnerKey, 'uid-a');
      box.write(kPreferredLanguageKey, 'en');
      box.write(kShowHindiKey, false);
      box.write(kPreferredLanguageAnsweredKey, true);
      box.write(kPreferredLanguageChangedKey, 1);
      // This phone now signs in as uid-1, whose row says Hindi.
      api.row = serverRow(favourites: const [], history: const [])
        ..['preferredLanguage'] = 'hi'
        ..['showHindi'] = true;
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      final pref = PreferredLanguage.instance;
      expect(pref.code, 'hi');
      expect(pref.showHindi, isTrue);
      expect(box.read(kPreferredLanguageOwnerKey), 'uid-1');
      expect(
          api.posts.where(
              (p) => p['preferredLanguage'] == 'en' || p['showHindi'] == false),
          isEmpty,
          reason: 'A\'s answer must not be written into this account');
    });

    test('an old row (no language keys) changes nothing on the phone',
        () async {
      api.row = serverRow(favourites: const [], history: const []);
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(PreferredLanguage.instance.answered, isFalse);
      expect(box.hasData(kPreferredLanguageKey), isFalse);
      expect(box.hasData(kShowHindiKey), isFalse);
      expect(api.posts, isEmpty);
    });
  });

  group('the stored entitlement (saveEntitlement)', () {
    late GlobalSettingsProvider settings;

    setUp(() => settings = Get.find<GlobalSettingsProvider>());

    test('the same answer again is one flush, not one per sync', () async {
      final disk = await countFlushes();
      settings.globalShowAds.value = false;

      settings.saveEntitlement(proUntil: '2099-01-01');
      await disk.settled();
      expect(disk.flushes, 1);

      settings.saveEntitlement(proUntil: '2099-01-01');
      settings.saveEntitlement(proUntil: '2099-01-01');
      await disk.settled();
      expect(disk.flushes, 1);
      expect(boxOnDisk(dir)['globalShowAdsKey'], isFalse);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2099-01-01');
    });

    test('no end date, sent as null or as empty, is not written twice',
        () async {
      final disk = await countFlushes();
      settings.saveEntitlement();
      await disk.settled();
      expect(disk.flushes, 1);

      settings.saveEntitlement(proUntil: '');
      settings.saveEntitlement();
      await disk.settled();
      expect(disk.flushes, 1);
      expect(box.hasData('globalProUntilKey'), isFalse);
    });

    test('a flag that changed with the same date is stored', () async {
      settings.globalShowAds.value = false;
      settings.saveEntitlement(proUntil: '2099-01-01');
      settings.globalShowAds.value = true;
      settings.saveEntitlement(proUntil: '2099-01-01');
      final disk = await countFlushes();
      expect(boxOnDisk(dir)['globalShowAdsKey'], isTrue);
      expect(boxOnDisk(dir)['globalProUntilKey'], '2099-01-01');
      expect(disk.flushes, 0);
    });

    // Nothing in the app stores these, but the box must end up holding
    // exactly what an unconditional save would have left there.
    test('a stored value of the wrong kind is replaced', () async {
      await box.write('globalShowAdsKey', 'yes');
      await box.write('globalProUntilKey', '');
      settings.globalShowAds.value = true;

      settings.saveEntitlement();
      final disk = await countFlushes();

      expect(boxOnDisk(dir)['globalShowAdsKey'], isTrue);
      expect(boxOnDisk(dir).containsKey('globalProUntilKey'), isFalse);
      expect(disk.flushes, 0);
    });

    test('what the build before this one stored is read as before', () async {
      await box.write('globalShowAdsKey', false);
      await box.write('globalProUntilKey', '2099-01-01');
      Get.reset();
      final restarted = Get.put(GlobalSettingsProvider());
      expect(restarted.globalShowAds.value, isFalse);
      expect(restarted.isVip, isTrue);
    });
  });

  group('what must keep writing', () {
    // ProfileController clears the Rx list first and then calls the setter:
    // the list is already equal in memory, and the write must still happen.
    test('clearing history writes the empty list and uploads it', () async {
      await box.write('myWatchedHistoryList', _json([_a('Naruto')]));
      await box.write('myAnimeList', _json([_a('Bleach')]));
      final s = service();
      accountRead();

      s.myWatchedHistoryList.clear();
      s.setMyWatchedAnimeHistoryList(const []);
      await _afterSyncBurst();

      expect(box.read<List>('myWatchedHistoryList'), isEmpty);
      expect(api.posts, hasLength(1));
      expect(api.posts.single['watchAnimeHistory'], isEmpty);
      expect(api.posts.single['favoriteAnimeList'], _json([_a('Bleach')]));
    });

    test('clearing favourites writes the empty list and uploads it', () async {
      await box.write('myAnimeList', _json([_a('Bleach')]));
      final s = service();
      accountRead();

      s.myAnimeList.clear();
      s.setMyAnimeList(const []);
      await _afterSyncBurst();

      expect(box.read<List>('myAnimeList'), isEmpty);
      expect(api.posts.single['favoriteAnimeList'], isEmpty);
    });

    test('watching an episode writes history at once and uploads it', () async {
      await box.write('myWatchedHistoryList', _json([_a('Naruto')]));
      final s = service();
      accountRead();
      final disk = probeFlushes(box);
      await disk.settled();
      disk.flushes = 0;

      s.updateMyWatchedHistoryList(_a('Bleach'));
      await disk.settled();
      expect(disk.flushes, 1, reason: 'history is on disk before any pause');
      await _afterSyncBurst();

      expect(box.read<List>('myWatchedHistoryList'),
          _json([_a('Bleach'), _a('Naruto')]));
      expect(api.posts.single['watchAnimeHistory'],
          _json([_a('Bleach'), _a('Naruto')]));
    });

    test('lists stored by the build before this one load unchanged', () async {
      // NooN-era entries carry no `source` and no `views`.
      await box.write('myAnimeList', [
        {
          'title': 'Naruto',
          'imageUrl': 'https://img.test/n.jpg',
          'detailUrl': '/series/naruto/',
          'subCount': 220,
        }
      ]);
      final s = service();
      expect(s.myAnimeList.single.title, 'Naruto');
      expect(s.myAnimeList.single.detailUrl, '/series/naruto/');
      expect(s.myAnimeList.single.subCount, 220);
    });
  });

  group('the account is never written over before it is read', () {
    final serverFavs = [_a('Naruto'), _a('Bleach')];
    final serverHistory = [_a('Bleach'), _a('One Piece')];

    void serverHas() => api.row = serverRow(
        favourites: serverFavs,
        history: serverHistory,
        topics: ['Naruto', 'Bleach']);

    List<String?> titles(Object? list) =>
        [for (final e in list as List) (e as Map)['title'] as String?];

    test(
        'a new phone: a favourite and a watched episode before the first '
        'read stay local, then one push sends them merged with the account',
        () async {
      serverHas();
      final release = Completer<void>();
      api.holdGets = release.future; // the slow first read
      final s = service();

      final read = s.loadMyDataFromServer();
      s.addAnimeToList(_a('Monster'));
      s.updateMyWatchedHistoryList(_a('Monster'));
      s.setFirstTimeFavoriteNotification();
      await _afterSyncBurst();
      expect(api.posts, isEmpty,
          reason: 'the phone holds only Monster: a push would wipe the rest');
      expect(s.myAnimeList.map((a) => a.title), ['Monster'],
          reason: 'the change is kept on the phone');

      release.complete();
      expect(await read, isTrue);
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(api.posts, hasLength(1));
      expect(titles(api.posts.single['favoriteAnimeList']),
          ['Monster', 'Naruto', 'Bleach']);
      expect(titles(api.posts.single['watchAnimeHistory']),
          ['Monster', 'Bleach', 'One Piece']);
      expect(api.posts.single['uid'], 'uid-1');
      expect(
          s.myAnimeList.map((a) => a.title), ['Monster', 'Naruto', 'Bleach']);
    });

    test('a profile edit that pushes directly waits as well', () async {
      serverHas();
      final s = service();
      expect(await s.pushSettingsToServer(), isNull);
      s.clearMyWatchHistory();
      await _afterSyncBurst();
      expect(api.posts, isEmpty);
    });

    test('an alert change before the read is not sent', () async {
      await box.write('myAnimeList', _json([_a('Naruto')]));
      final s = service();
      s.setFirstTimeFavoriteNotification(); // Naruto gets an alert
      s.removeNotificationSubscriptionList('Naruto');
      await _afterSyncBurst();
      expect(api.posts, isEmpty);
    });

    group('a reply that is not a clear answer is not "no row"', () {
      final replies = <String, String>{
        'a JSON error': jsonEncode({'success': false, 'message': 'DB down'}),
        'an HTML error page': '<html><body>502 Bad Gateway</body></html>',
        'a cut-off body': '{"success":true,"data":{"uid"',
        'success with no row': jsonEncode({'success': true}),
        'a bare failure': jsonEncode({'success': false}),
      };
      replies.forEach((what, raw) {
        test('$what: no push, nothing local changes, the read is retried',
            () async {
          await box.write('myAnimeList', _json(serverFavs));
          await box.write('myWatchedHistoryList', _json(serverHistory));
          api.rawGet = raw;
          api.getContentType =
              raw.startsWith('<') ? 'text/html' : Headers.jsonContentType;
          final s = service();

          expect(await s.loadMyDataFromServer(), isFalse,
              reason: 'false is what makes the launch sync retry');
          s.addAnimeToList(_a('Monster'));
          await _afterSyncBurst();

          expect(api.posts, isEmpty);
          expect(
              PreferredLanguage.instance.accountWasReadFor('uid-1'), isFalse);
          expect(s.myWatchedHistoryList.map((a) => a.title),
              ['Bleach', 'One Piece']);
        });
      });

      test('no network: no push', () async {
        await box.write('myAnimeList', _json(serverFavs));
        api.getsFail = true;
        final s = service();
        expect(await s.loadMyDataFromServer(), isFalse);
        s.addAnimeToList(_a('Monster'));
        await _afterSyncBurst();
        expect(api.posts, isEmpty);
      });
    });

    test('"User not found" creates the row, and later changes are sent',
        () async {
      await box.write('myAnimeList', _json([_a('Naruto')]));
      api.row = null;
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      expect(api.posts, hasLength(1));
      expect(titles(api.posts.single['favoriteAnimeList']), ['Naruto']);

      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      expect(api.posts, hasLength(2));
      expect(
          titles(api.posts.last['favoriteAnimeList']), ['Monster', 'Naruto']);
    });

    test(
        'a row whose lists cannot be read is kept: nothing is pushed, '
        'nothing is adopted', () async {
      await box.write('myAnimeList', _json([_a('Monster')]));
      await box.write('myWatchedHistoryList', _json([_a('Monster')]));
      final s = service();
      // A change that could not be sent earlier, and a language pick.
      s.addAnimeToList(_a('Dororo'));
      PreferredLanguage.instance.choose('en');
      api.row = serverRow(favourites: serverFavs, history: serverHistory)
        ..['favoriteAnimeList'] = '[{"title":"Naruto"'; // cut off

      expect(await s.loadMyDataFromServer(), isTrue,
          reason: 'retrying gets the same row back');
      await _afterSyncBurst();
      s.addAnimeToList(_a('Mushishi'));
      await _afterSyncBurst();

      expect(api.posts, isEmpty, reason: 'the server\'s data is kept');
      expect(
          s.myAnimeList.map((a) => a.title), ['Mushishi', 'Dororo', 'Monster']);
      expect(PreferredLanguage.instance.accountWasReadFor('uid-1'), isFalse);
    });

    test('a row with an entry that is not an anime is kept too', () async {
      final s = service();
      api.row = serverRow(favourites: serverFavs, history: serverHistory)
        ..['watchAnimeHistory'] = '[1, 2, 3]';
      expect(await s.loadMyDataFromServer(), isTrue);
      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      expect(api.posts, isEmpty);
    });

    test('signing in as another account waits for that account\'s read',
        () async {
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      api.posts.clear();

      // Sign out, sign in as uid-2 on the same phone.
      _signedInUid = 'uid-2';
      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      expect(api.posts, isEmpty,
          reason: 'uid-1\'s read says nothing of uid-2\'s account');

      api.row = serverRow(
          favourites: [_a('Vinland Saga')], history: const [], topics: []);
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(api.posts, isNotEmpty);
      expect(api.posts.every((p) => p['uid'] == 'uid-2'), isTrue);
      expect(titles(api.posts.last['favoriteAnimeList']),
          contains('Vinland Saga'));
    });

    test('a read still on its way when the account changes is dropped',
        () async {
      serverHas();
      final release = Completer<void>();
      api.holdGets = release.future;
      final s = service();
      final read = s.loadMyDataFromServer(); // for uid-1
      _signedInUid = 'uid-2';
      release.complete();

      expect(await read, isFalse);
      expect(s.myAnimeList, isEmpty, reason: 'uid-1\'s lists are not adopted');
      expect(PreferredLanguage.instance.accountWasReadFor('uid-2'), isFalse);
      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      expect(api.posts, isEmpty);
    });

    test(
        'offline after the read: the change waits, and the next launch '
        'sends it merged with the account', () async {
      serverHas();
      var s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      api.posts.clear();

      api.postsFail = true;
      s.updateMyWatchedHistoryList(_a('Monster')); // offline player
      await _afterSyncBurst();
      expect(api.posts, isEmpty);

      // The next launch, back online; the server still has the old copy.
      api.postsFail = false;
      PreferredLanguage.debugInstance = null;
      s.onClose();
      s = service();
      expect(s.myWatchedHistoryList.first.title, 'Monster');
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();

      expect(api.posts, hasLength(1));
      expect(titles(api.posts.single['watchAnimeHistory']),
          ['Monster', 'Bleach', 'One Piece']);
      expect(
          titles(api.posts.single['favoriteAnimeList']), ['Naruto', 'Bleach']);
    });

    test(
        'offline at launch: changes wait; when the network returns the '
        'account is read first, then one merged push', () async {
      serverHas();
      api.getsFail = true;
      final s = service();
      expect(await s.loadMyDataFromServer(), isFalse);
      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      expect(api.posts, isEmpty);

      api.getsFail = false;
      s.flushPendingSync(); // OfflineModeService: the network is back
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(api.gets, 2);
      expect(api.posts, hasLength(1));
      expect(titles(api.posts.single['favoriteAnimeList']),
          ['Monster', 'Naruto', 'Bleach']);
    });

    test('changes made under another account are not merged into this one',
        () async {
      serverHas();
      _signedInUid = 'uid-a';
      final s = service();
      api.getsFail = true;
      s.addAnimeToList(_a('Monster')); // pending for uid-a
      await _afterSyncBurst();

      _signedInUid = 'uid-1';
      api.getsFail = false;
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(
          api.posts
              .where((p) => titles(p['favoriteAnimeList']).contains('Monster')),
          isEmpty);
    });
  });

  group('deletes, sign-outs and kills keep the account right', () {
    final serverFavs = [_a('Naruto'), _a('Bleach')];
    final serverHistory = [_a('Bleach'), _a('One Piece')];

    void serverHas({List<SmallAnimeDetail>? favourites}) => api.row =
        serverRow(
            favourites: favourites ?? serverFavs,
            history: serverHistory,
            topics: [for (final a in favourites ?? serverFavs) a.title]);

    Future<void> seedPhone() async {
      await box.write('myAnimeList', _json(serverFavs));
      await box.write('myWatchedHistoryList', _json(serverHistory));
      await box.write('notificationSubscriptionList', ['Naruto', 'Bleach']);
    }

    List<String?> titles(Object? list) =>
        [for (final e in list as List) (e as Map)['title'] as String?];

    test(
        'Clear history and Clear favourites before the read stay cleared '
        'when the read lands', () async {
      await seedPhone();
      serverHas();
      api.getsFail = true; // offline at launch
      final s = service();
      expect(await s.loadMyDataFromServer(), isFalse);
      // ProfileController.clearHistory / clearFavourites
      s.myWatchedHistoryList.clear();
      s.setMyWatchedAnimeHistoryList(const []);
      expect(await s.pushSettingsToServer(), isNull);
      s.myAnimeList.clear();
      s.setMyAnimeList(const []);
      expect(await s.pushSettingsToServer(), isNull);

      api.getsFail = false;
      s.flushPendingSync(); // the network is back
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(s.myWatchedHistoryList, isEmpty);
      expect(s.myAnimeList, isEmpty);
      expect(api.posts, isNotEmpty);
      expect(api.posts.last['watchAnimeHistory'], isEmpty);
      expect(api.posts.last['favoriteAnimeList'], isEmpty);
      expect(box.hasData('userSyncRemoved'), isFalse,
          reason: 'the account has the clear now');
    });

    test(
        'an un-favourite before the read stays removed, and its alert '
        'topic is not taken back', () async {
      await seedPhone();
      serverHas();
      api.getsFail = true;
      final s = service();
      expect(await s.loadMyDataFromServer(), isFalse);
      s.removeAnimeFromList(_a('Naruto'));
      notifications.subscribed.clear();

      api.getsFail = false;
      s.flushPendingSync();
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(s.myAnimeList.map((a) => a.title), ['Bleach']);
      expect(s.notificationSubscriptionList(), ['Bleach']);
      expect(notifications.subscribed, isNot(contains('naruto_hindi')));
      expect(titles(api.posts.last['favoriteAnimeList']), ['Bleach']);
      expect(api.posts.last['notificationSubscriptionList'], ['Bleach']);
    });

    test('a title removed and added back before the read is kept', () async {
      await seedPhone();
      serverHas();
      api.getsFail = true;
      final s = service();
      expect(await s.loadMyDataFromServer(), isFalse);
      s.removeAnimeFromList(_a('Naruto'));
      s.addAnimeToList(_a('Naruto'));

      api.getsFail = false;
      s.flushPendingSync();
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(titles(api.posts.last['favoriteAnimeList']), ['Naruto', 'Bleach']);
    });

    test(
        'a sign-out forgets the lists, alerts and language, so the next '
        'account is given none of them', () async {
      await seedPhone();
      final s = service();
      expect(s.onAuthUser('uid-1'), isTrue);
      PreferredLanguage.instance.setShowHindi(false);
      await box.write('userSyncPending', 'uid-1');

      expect(s.onAuthUser(null), isFalse);

      expect(s.myAnimeList, isEmpty);
      expect(s.myWatchedHistoryList, isEmpty);
      expect(s.notificationSubscriptionList(), isEmpty);
      for (final k in [
        'myAnimeList',
        'myWatchedHistoryList',
        'notificationSubscriptionList',
        'userSyncPending',
      ]) {
        expect(box.hasData(k), isFalse, reason: k);
      }
      expect(notifications.unsubscribed,
          containsAll(['naruto_hindi', 'bleach_hindi']));
      expect(PreferredLanguage.instance.showHindi, isTrue);
      expect(box.hasData(kShowHindiKey), isFalse);

      // B signs in; B has no row yet.
      _signedInUid = 'uid-2';
      api.row = null;
      expect(s.onAuthUser('uid-2'), isTrue);
      expect(await s.loadMyDataFromServer(), isTrue);
      expect(api.posts.single['uid'], 'uid-2');
      expect(api.posts.single['favoriteAnimeList'], isEmpty);
      expect(api.posts.single['watchAnimeHistory'], isEmpty);
      expect(api.posts.single['notificationSubscriptionList'], isEmpty);
      expect(api.posts.single.containsKey('showHindi'), isFalse);
    });

    test(
        'a B change before B\'s read after A signed out merges none of A\'s '
        'lists into B', () async {
      await seedPhone();
      final s = service();
      s.onAuthUser('uid-1');
      s.onAuthUser(null);
      _signedInUid = 'uid-2';
      s.onAuthUser('uid-2');
      api.row = serverRow(
          favourites: [_a('Vinland Saga')], history: const [], topics: []);
      final release = Completer<void>();
      api.holdGets = release.future;
      final read = s.loadMyDataFromServer();
      s.addAnimeToList(_a('Monster'));
      release.complete();
      expect(await read, isTrue);
      await _afterSyncBurst();

      expect(titles(api.posts.last['favoriteAnimeList']),
          ['Monster', 'Vinland Saga']);
      expect(api.posts.last['watchAnimeHistory'], isEmpty);
      expect(api.posts.last['notificationSubscriptionList'],
          unorderedEquals(['Monster', 'Vinland Saga']));
    });

    test('a launch that starts signed out drops the last account\'s data',
        () async {
      await seedPhone();
      await box.write('userSyncPending', true); // an older build's flag
      await box.write('isLogin', false);
      final s = service();
      s.forgetSignedOutAccountOnLaunch();
      expect(s.myAnimeList, isEmpty);
      expect(box.hasData('myAnimeList'), isFalse);
      expect(box.hasData('userSyncPending'), isFalse);
    });

    test('a signed-in launch keeps everything', () async {
      await seedPhone();
      await box.write('isLogin', true);
      final s = service();
      s.forgetSignedOutAccountOnLaunch();
      expect(s.myAnimeList, hasLength(2));
    });

    test(
        'an older build\'s pending flag belongs to the account signed in at '
        'the update, and a sign-out drops it', () async {
      await box.write('myAnimeList', _json([_a('Monster')]));
      await box.write('userSyncPending', true);
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(titles(api.posts.last['favoriteAnimeList']),
          ['Monster', 'Naruto', 'Bleach']);

      await box.write('userSyncPending', true);
      s.onAuthUser('uid-1');
      s.onAuthUser(null);
      expect(box.hasData('userSyncPending'), isFalse);
    });

    test(
        'a change is marked before it is sent: killed inside the burst, the '
        'next launch merges it instead of losing it', () async {
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      api.posts.clear();

      s.addAnimeToList(_a('Monster'));
      expect(box.read('userSyncPending'), 'uid-1',
          reason: 'written with the change, not when a push fails');
      // The process dies: the burst's read never comes back.
      api.holdGets = Completer<void>().future;
      await _afterSyncBurst();
      expect(api.posts, isEmpty);

      // The next launch.
      api.holdGets = null;
      PreferredLanguage.debugInstance = null;
      final next = service();
      expect(await next.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      expect(titles(api.posts.last['favoriteAnimeList']),
          ['Monster', 'Naruto', 'Bleach']);
      expect(next.myAnimeList.first.title, 'Monster');
    });

    test('a push that lands with no newer change clears the flag', () async {
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      await _afterSyncBurst();
      expect(api.posts, isNotEmpty);
      expect(box.hasData('userSyncPending'), isFalse);
    });

    test(
        'a favourite added on another phone since this one\'s read is kept '
        'by this phone\'s next push', () async {
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      // Phone 1 favourites Dororo.
      serverHas(favourites: [_a('Dororo'), ...serverFavs]);

      s.addAnimeToList(_a('Monster')); // phone 2
      await _afterSyncBurst();
      await _afterSyncBurst();

      expect(titles(api.posts.last['favoriteAnimeList']),
          ['Monster', 'Naruto', 'Bleach', 'Dororo']);
      expect(s.myAnimeList.map((a) => a.title),
          ['Monster', 'Naruto', 'Bleach', 'Dororo']);
    });

    test('a removal here is not undone by the read before the push',
        () async {
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      s.removeAnimeFromList(_a('Naruto'));
      await _afterSyncBurst();
      await _afterSyncBurst();
      expect(titles(api.posts.last['favoriteAnimeList']), ['Bleach']);
      expect(api.posts.last['notificationSubscriptionList'], ['Bleach']);
    });

    test('an unreadable row before a push is not overwritten', () async {
      serverHas();
      final s = service();
      expect(await s.loadMyDataFromServer(), isTrue);
      await _afterSyncBurst();
      api.posts.clear();
      api.row = serverRow(favourites: serverFavs, history: serverHistory)
        ..['favoriteAnimeList'] = '[{"title":"Naruto"';
      s.addAnimeToList(_a('Monster'));
      await _afterSyncBurst();
      await _afterSyncBurst();
      expect(api.posts, isEmpty);
      expect(box.read('userSyncPending'), 'uid-1');
    });
  });

  group('mergeKeepingRemovals', () {
    Map<String, String> e(String t) => {'title': t};
    test('leaves out what was removed here', () {
      expect(
          mergeKeepingRemovals([e('A')], [e('B'), e('C')], removed: {'B'}),
          [e('A'), e('C')]);
    });
    test('a cleared list takes nothing from the account', () {
      expect(mergeKeepingRemovals([e('A')], [e('B')], cleared: true), [e('A')]);
    });
    test('a removal record round-trips and adds back', () {
      final r = PendingRemovals.none
          .remove(favourites: ['A', 'B'], alerts: ['A'])
          .restore(favourites: ['B'])
          .clear(history: true);
      final back = PendingRemovals.fromJson(r.toJson());
      expect(back.favourites, {'A'});
      expect(back.alerts, {'A'});
      expect(back.historyCleared, isTrue);
      expect(back.favouritesCleared, isFalse);
    });
  });
}
