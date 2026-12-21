import 'dart:async';
import 'package:suraj_anime/app/utils/utf16_safety.dart';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../modules/watch-anime/controllers/watch_anime_controller.dart'
    show sameStoredEpisode;
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/account_deletion.dart';
import 'package:suraj_anime/app/utils/account_sync.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';

import '../model/episode_info.dart';

class LocalStorageService extends GetxService {
  final _localeKey = 'locale';
  final _themeKey = 'theme';
  // Late so a test can stand in for it (a subclass overriding the getter):
  // FirebaseAuth.instance needs an initialised Firebase app.
  late final FirebaseAuth firebaseAuth = FirebaseAuth.instance;
  final _storage = GetStorage();
  RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  RxList<SmallAnimeDetail> myWatchedHistoryList = <SmallAnimeDetail>[].obs;
  RxInt appOpeningCount = 0.obs;
  final NotificationService notificationController =
      Get.find<NotificationService>();
  ServerConfig? _serverConfig;
  Dio? _dio;
  StreamSubscription<User?>? _authSub;
  bool _sawSignedInUser = false;

  /// Resolved lazily: the Firestore config can fail or arrive late on a slow
  /// connection, and a `late` field made every later call throw
  /// LateInitializationError for the rest of the session.
  ServerConfig? get _config {
    if (_serverConfig != null) return _serverConfig;
    final raw = _storage.read('serverConfig');
    if (raw == null) return null;
    return _serverConfig =
        ServerConfig.fromJson(Map<String, dynamic>.from(raw));
  }

  ServerConfig get serverConfig => _config ?? ServerConfig.empty();

  /// `null` until the server config is available — callers skip the sync
  /// instead of crashing.
  Dio? get dio {
    final config = _config;
    if (config == null) return null;
    return _dio ??= apiDio(BaseOptions(baseUrl: config.hindiAnimeApi));
  }

  final String appOpeningCountKey = "app_opening_count";
  final String didDisplayInAppReviewKey = "didDisplayInAppReview";
  final RxBool didDisplayInAppReview = false.obs;

  @override
  void onInit() {
    super.onInit();

    loadDidDisplayInAppReview();
    loadAppOpeningCount();
    increaseInAppOpeningCount();
    loadMyAnimeList();
    loadMyWatchedHistoryList();

    // Not a bare loadMyDataFromServer(): firebase_auth restores the session
    // asynchronously, so currentUser can still be null when this service is
    // built, and the sync used to give up silently for the whole session. The
    // VIP entitlement rides in that response, so giving up meant a paying
    // subscriber saw ads until the next launch. authStateChanges() emits the
    // current state immediately and again whenever it changes.
    _authSub = firebaseAuth.authStateChanges().listen((user) {
      if (user == null) {
        // Only a real sign-OUT clears the entitlement, which belongs to the
        // account and not the device. The stream can also emit null *before*
        // firebase_auth has finished restoring a session, and treating that as
        // a sign-out would throw away the very cache this exists to protect.
        if (_sawSignedInUser) {
          Get.find<GlobalSettingsProvider>().clearEntitlement();
          // Whoever signs in next is read before anything is sent to them.
          PreferredLanguage.instance.resetAccountRead();
        }
        return;
      }
      _sawSignedInUser = true;
      _syncUserWithRetries();
    });
  }

  @override
  void onClose() {
    _authSub?.cancel();
    super.onClose();
  }

  /// Pulls the account with bounded retries.
  ///
  /// Retries exist for the entitlement specifically: `showAds` only arrives in
  /// this response, so one dropped request used to cost a VIP their ad-free
  /// session. Everything else here (lists, history) is already on disk.
  Future<void> _syncUserWithRetries() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (await loadMyDataFromServer()) return;
      await Future.delayed(Duration(seconds: 2 << attempt));
    }
  }

  eraseAll() async {
    // Step 1: Clear all reactive lists and variables in memory.
    // This will immediately update the UI where these lists are being observed.
    myAnimeList.clear();
    myWatchedHistoryList.clear();
    appOpeningCount.value = 0;
    didDisplayInAppReview.value = false;

    // You can also clear other non-reactive variables if needed.

    // Step 2: Erase the entire GetStorage container from the device's storage.
    // This returns a Future, so we await it.
    await _storage.erase();

    print("All local data and in-memory state has been cleared.");
  }

  loadDidDisplayInAppReview() {
    if (!_storage.hasData(didDisplayInAppReviewKey)) {
      return false;
    }
    didDisplayInAppReview.value = _storage.read(didDisplayInAppReviewKey);
    return didDisplayInAppReview.value;
  }

  setDidDisplayInAppReview() {
    _storage.write(didDisplayInAppReviewKey, didDisplayInAppReview.value);
  }

  increaseInAppOpeningCount() {
    appOpeningCount.value++;
    setAppOpeningCount();
  }

  int loadAppOpeningCount() {
    if (!_storage.hasData(appOpeningCountKey)) {
      _storage.write(appOpeningCountKey, 1);
      return 1;
    }
    appOpeningCount.value = _storage.read(appOpeningCountKey);
    return appOpeningCount.value;
  }

  setAppOpeningCount() {
    _storage.write(appOpeningCountKey, appOpeningCount.value);
  }

  myAppSettings() {
    if (!_storage.hasData(AppSettings.kGlobalAppSettingsKey)) {
      return;
    }
    return _storage.read(AppSettings.kGlobalAppSettingsKey);
  }

  setAppSettings(Map<String, dynamic> appSettings) {
    final GlobalSettingsProvider globalSettingsProvider =
        Get.find<GlobalSettingsProvider>();
    globalSettingsProvider.kGlobalAppSettings.value =
        AppSettings.fromJson(appSettings);
    _storage.write(AppSettings.kGlobalAppSettingsKey, appSettings);
  }

  /// Returns true when the account was actually read, so callers can retry.
  /// Never throws: a network failure must leave the cached entitlement in
  /// place rather than take a subscriber's ad-free session away.
  ///
  /// The read is also what opens the account to this phone's pushes
  /// ([PreferredLanguage.accountWasReadFor]): the `/user` POST replaces the
  /// account's lists with the phone's, so nothing is sent until the row was
  /// read and merged, or the server said in so many words that there is no
  /// row. A reply that says neither sends nothing and creates nothing.
  Future<bool> loadMyDataFromServer() async {
    final uid = firebaseAuth.currentUser?.uid;
    if (uid == null) return false;
    final client = dio;
    if (client == null) return false; // server config not available yet
    // Deliberately untyped: `Response` is ambiguous here (dio and get both
    // export one), and the body below reads it dynamically anyway.
    final dynamic response;
    try {
      response = await client.get("/user?uid=$uid");
    } catch (e) {
      debugPrint('⚠️ /user sync failed, keeping cached entitlement: $e');
      return false;
    }
    // Signed out, or in as someone else, while the answer was on its way:
    // it is not the account now signed in.
    if (firebaseAuth.currentUser?.uid != uid) return false;
    final Object? body = response.data;
    final language = PreferredLanguage.instance..bindAccount(uid);
    switch (classifyAccountRead(body)) {
      case AccountReadOutcome.missing:
        return _createAccountRow(language);
      case AccountReadOutcome.failed:
        debugPrint('⚠️ /user read gave no clear answer; nothing is sent');
        return false;
      case AccountReadOutcome.found:
        break;
    }
    final data = accountRowOf(body)!;

    var showAds = data['showAds'];
    GlobalSettingsProvider globalSettingsProvider = Get.find();
    // showAds: 1 = show ads, 0 = ad-free (pro). Accept int or string.
    globalSettingsProvider.globalShowAds.value =
        (showAds == 1 || showAds == '1');
    // proUntil rides along so the cache can expire by itself offline.
    globalSettingsProvider.saveEntitlement(
        proUntil: data['proUntil']?.toString());

    // The lists, read in full before anything is adopted or sent. A row
    // that cannot be read stays as it is on the server: the account is not
    // marked read, so nothing from this phone is pushed over it.
    final List<SmallAnimeDetail> serverFavourites;
    final List<SmallAnimeDetail> serverHistory;
    final List<String> serverSubscriptions;
    try {
      final lists = parseAccountLists(data);
      if (lists == null) {
        throw const FormatException('a list in the /user row is unreadable');
      }
      serverFavourites = [
        for (final e in lists.favourites)
          SmallAnimeDetail.fromJson(Map<String, dynamic>.from(e))
      ];
      serverHistory = [
        for (final e in lists.history)
          SmallAnimeDetail.fromJson(Map<String, dynamic>.from(e))
      ];
      serverSubscriptions = lists.subscriptions;
    } catch (e, s) {
      recordNonFatal(e, s,
          what: 'Reading the account lists of /user; nothing is sent');
      // Retrying gets the same row back.
      return true;
    }

    // From here on this phone may write to the account. Every push below
    // goes through the 400 ms burst, so it leaves once, after the merge.
    language.markAccountRead();

    // The preferred language: a phone with no answer takes the account's
    // (so a new phone is not asked again); a phone whose answer the
    // account lacks sends it up.
    try {
      if (language.adoptFromServer(data)) saveOrUpdateSettingsInServer();
    } catch (e) {
      debugPrint('[language] account values not read: $e');
    }

    // Lists changed before this read, or while the last push could not get
    // through (no network, offline mode), are newer than the server's copy:
    // merged in front of it instead of being replaced by it, and sent up.
    List<dynamic> favourites = [for (final a in serverFavourites) a.toJson()];
    List<dynamic> history = [for (final a in serverHistory) a.toJson()];
    final pending = _syncPending;
    if (pending) {
      favourites = mergeListsLocalFirst(
          [for (final a in myAnimeList) a.toJson()], favourites);
      history = mergeListsLocalFirst(
          [for (final a in myWatchedHistoryList) a.toJson()], history);
    }
    try {
      _adoptFromServer(myAnimeList, 'myAnimeList', favourites);
      _adoptFromServer(myWatchedHistoryList, 'myWatchedHistoryList', history);
      if (pending) saveOrUpdateSettingsInServer();
      setNotificationSubscriptionList(serverSubscriptions);
      // What the upload that used to follow every sync was still good for,
      // now that the lists are not sent straight back: a favourite with no
      // alert gets one (which uploads by itself), and the two things this
      // phone can know that the row does not, its alerts and the account's
      // email, are sent when they differ.
      setFirstTimeFavoriteNotification();
      final rowEmail = data['email']?.toString() ?? '';
      if (!sameJson(notificationSubscriptionList(), serverSubscriptions) ||
          rowEmail != (firebaseAuth.currentUser?.email ?? '')) {
        saveOrUpdateSettingsInServer();
      }
    } catch (e) {
      print("⚠️ Failed to apply user data from server: $e");
    }
    return true;
  }

  /// The server said there is no row for this uid: the phone's lists are
  /// all the account has, so they create it.
  Future<bool> _createAccountRow(PreferredLanguage language) async {
    // A new row has no language: the account has nothing to give.
    language.markAccountRead();
    try {
      var newResponse = await pushSettingsToServer();
      if (newResponse != null && newResponse.data != null) {
        // dio may hand back a decoded Map already, or a raw JSON string.
        var newResponseJson = newResponse.data is String
            ? jsonDecode(newResponse.data)
            : newResponse.data;
        if (newResponseJson['success'] == true ||
            newResponseJson['status'] == 'success') {
          print('New Entry in Database created');
          // A brand-new row has no entitlement — that IS the answer, so
          // don't keep retrying.
          return true;
        } else {
          print("Error: ${newResponseJson['message']}");
        }
      }
    } catch (e) {
      debugPrint('⚠️ Could not create the user row: $e');
    }
    return false;
  }

  setFirstTimeFavoriteNotification() async {
    for (var anime in myAnimeList) {
      // Check if the anime is in the notification subscription list
      if (!isNotificationSubscribed(anime.title)) {
        // Add the anime to the notification subscription list
        addNotificationSubscriptionList(anime.title);
      }
    }
  }

  /// Pushes the local lists to the backend. Returns null if it could not.
  ///
  /// Six of the callers below fire this and walk away (every favourite toggle,
  /// every history update), so a rejected POST had nobody to catch it and
  /// surfaced as an unhandled async error -- the second-largest crash cluster,
  /// 65 users, almost all of it `connection abort` from phones that moved
  /// between cells mid-request. The local write has already happened by then
  /// and the next mutation re-sends everything, so a failed sync is genuinely
  /// nothing to report: swallow it here rather than at every call site.
  /// One POST per burst of writes -- see [Coalescer]. Callers that need the
  /// server's answer (profile edits, the first-sync merge) call
  /// [pushSettingsToServer] directly and get it; the fire-and-forget callers
  /// go through here and reach the same end state for a third of the requests.
  final Coalescer _syncBurst = Coalescer(const Duration(milliseconds: 400));

  void saveOrUpdateSettingsInServer() {
    // Before the account is read the change stays on the phone, marked to
    // be merged and sent by [loadMyDataFromServer].
    if (!_accountReadForCurrentUser) {
      _markSyncPending();
      return;
    }
    _syncBurst(() => pushSettingsToServer());
  }

  /// Whether the signed-in account was read (or confirmed to have no row)
  /// in this launch: the one gate for every `/user` POST.
  bool get _accountReadForCurrentUser => PreferredLanguage.instance
      .accountWasReadFor(firebaseAuth.currentUser?.uid);

  /// Sends the phone's lists, which REPLACE the account's. Returns null, and
  /// sends nothing, when it could not, or may not yet: before the account
  /// was read this launch the phone may hold none of its lists (a new
  /// phone, a sign-in, a slow first read), and a push then would wipe them.
  /// The change is marked pending and goes up merged after the read.
  Future<dynamic> pushSettingsToServer() async {
    if (!_accountReadForCurrentUser) {
      _markSyncPending();
      return null;
    }
    var data = {
      "uid": firebaseAuth.currentUser?.uid,
      "email": firebaseAuth.currentUser?.email,
      "favoriteAnimeList": myAnimeList.map((e) => e.toJson()).toList(),
      "watchAnimeHistory": myWatchedHistoryList.map((e) => e.toJson()).toList(),
      "notificationSubscriptionList": notificationSubscriptionList(),
      // preferredLanguage / showHindi, once the viewer has answered.
      ...PreferredLanguage.instance.syncFields(),
    };
    final languageChange = PreferredLanguage.instance.pendingChange;
    final client = dio;
    if (client == null) {
      _markSyncPending(); // server config not available yet
      return null;
    }
    try {
      var result = await client.post("/user", data: data);
      if (result.data != null) {
        setFirstTimeFavoriteNotification();
      }
      _clearSyncPending();
      // The account now holds this language change.
      PreferredLanguage.instance.markSynced(languageChange);
      return result;
    } catch (e) {
      print("⚠️ Failed to sync settings to server: $e");
      _markSyncPending();
      return null;
    }
  }

  /// Set when a push of the lists could not get through -- typically history
  /// written by the offline player with no network -- or was held back
  /// because the account had not been read yet. Without it the next pull
  /// replaced the local lists with the server's older copy and the change
  /// was lost; [loadMyDataFromServer] merges instead.
  ///
  /// Holds the uid the change was made under, so it is not merged into
  /// another account that signs in on this phone. `true` is what builds
  /// before this one wrote.
  static const _syncPendingKey = 'userSyncPending';

  bool get _syncPending {
    final marked = _storage.read(_syncPendingKey);
    return marked == true ||
        (marked != null && marked == firebaseAuth.currentUser?.uid);
  }

  void _markSyncPending() {
    final uid = firebaseAuth.currentUser?.uid;
    if (uid == null) return;
    if (_storage.read(_syncPendingKey) != uid) {
      _storage.write(_syncPendingKey, uid);
    }
  }

  void _clearSyncPending() {
    if (_storage.hasData(_syncPendingKey)) _storage.remove(_syncPendingKey);
  }

  /// Sends lists that could not be sent earlier. Called when the network
  /// comes back (OfflineModeService); a no-op when nothing is waiting. An
  /// account not read yet (offline at launch) is read first, which merges
  /// and sends them.
  void flushPendingSync() {
    if (!_syncPending) return;
    if (_accountReadForCurrentUser) {
      saveOrUpdateSettingsInServer();
    } else {
      unawaited(loadMyDataFromServer());
    }
  }

  /// Deletes this account's data on the server. [idToken] is a fresh
  /// Firebase ID token for the same uid: `/delete` checks it (Authorization:
  /// Bearer), so it must be sent BEFORE the Firebase account is deleted.
  /// Never throws; a refusal or no network is `ok: false`.
  Future<BackendDeleteResult> deleteUser({required String idToken}) async {
    final uid = firebaseAuth.currentUser?.uid;
    final client = dio;
    if (uid == null) {
      return const BackendDeleteResult(false, 'You are not signed in.');
    }
    if (client == null) {
      // The server config is not available yet.
      return const BackendDeleteResult(
          false, 'Could not reach the server. Check your connection.');
    }
    try {
      final result = await client.post(
        "/delete",
        data: {"uid": uid},
        options: Options(headers: {'Authorization': 'Bearer $idToken'}),
      );
      return backendDeleteResultFrom(result.statusCode, result.data);
    } on DioException catch (e) {
      final r = e.response;
      if (r != null) return backendDeleteResultFrom(r.statusCode, r.data);
      return const BackendDeleteResult(
          false, 'Could not reach the server. Check your connection.');
    } catch (_) {
      return const BackendDeleteResult(
          false, 'Could not reach the server. Check your connection.');
    }
  }

  void loadMyWatchedHistoryList() {
    if (_storage.hasData('myWatchedHistoryList')) {
      final storedHistoryList = _storage.read<List>('myWatchedHistoryList');
      if (storedHistoryList != null) {
        myWatchedHistoryList.value =
            (repairJsonStrings(storedHistoryList) as List)
                .map((animeJson) => SmallAnimeDetail.fromJson(animeJson))
                .toList();
      }
    }
  }

  void updateMyWatchedHistoryList(SmallAnimeDetail anime) {
    myWatchedHistoryList.removeWhere((item) => item.title == anime.title);
    myWatchedHistoryList.insert(0, anime);
    _saveMyWatchedHistoryList();
  }

  /// Takes every history entry titled like one of [titles] out of the watch
  /// history (Continue watching), returning what was removed with where it
  /// sat, so [restoreWatchedHistory] can put it back for Undo.
  List<MapEntry<int, SmallAnimeDetail>> removeFromWatchedHistory(
      Iterable<String> titles) {
    final drop = titles.where((t) => t.isNotEmpty).toSet();
    final removed = <MapEntry<int, SmallAnimeDetail>>[];
    for (var i = 0; i < myWatchedHistoryList.length; i++) {
      final item = myWatchedHistoryList[i];
      if (drop.contains(item.title)) removed.add(MapEntry(i, item));
    }
    if (removed.isEmpty) return removed;
    myWatchedHistoryList.removeWhere((item) => drop.contains(item.title));
    _saveMyWatchedHistoryList();
    return removed;
  }

  /// Undo for [removeFromWatchedHistory]: back where they were.
  void restoreWatchedHistory(List<MapEntry<int, SmallAnimeDetail>> removed) {
    if (removed.isEmpty) return;
    for (final e in removed) {
      if (myWatchedHistoryList.any((h) => h.title == e.value.title)) continue;
      myWatchedHistoryList.insert(
          e.key.clamp(0, myWatchedHistoryList.length), e.value);
    }
    _saveMyWatchedHistoryList();
  }

  /// Empties the history and Home's Continue watching with it: the title in
  /// progress lives in [GlobalSettingsProvider], and left there it stayed on
  /// Home after "Clear history".
  void clearMyWatchHistory() {
    myWatchedHistoryList.value = <SmallAnimeDetail>[];
    if (Get.isRegistered<GlobalSettingsProvider>()) {
      Get.find<GlobalSettingsProvider>().clearContinueWatching();
    }
    _saveMyWatchedHistoryList();
  }

  void _saveMyWatchedHistoryList() {
    _storage.write('myWatchedHistoryList',
        myWatchedHistoryList.map((anime) => anime.toJson()).toList());
    saveOrUpdateSettingsInServer();
  }

  List<String> notificationSubscriptionList() {
    List<String> notificationSubscriptionAnimeTitleList = [];
    if (_storage.hasData('notificationSubscriptionList')) {
      final storedAnimeTitleList =
          _storage.read<List>('notificationSubscriptionList');
      if (storedAnimeTitleList != null) {
        notificationSubscriptionAnimeTitleList =
            storedAnimeTitleList.map((title) => title.toString()).toList();
      }
    }
    return notificationSubscriptionAnimeTitleList;
  }

  addNotificationSubscriptionList(String animeTitle) {
    List<String> notificationSubscriptionAnimeTitleList =
        notificationSubscriptionList();
    bool isNotification = isNotificationSubscribed(animeTitle);
    if (!isNotification) {
      notificationSubscriptionAnimeTitleList.add(animeTitle);
      animeTitle = sanitizedTopic(animeTitle);
      subscribeToTopic(animeTitle);
      _saveNotificationSubscriptionList(notificationSubscriptionAnimeTitleList);
    }
  }

  removeNotificationSubscriptionList(String animeTitle) {
    List<String> notificationSubscriptionAnimeTitleList =
        notificationSubscriptionList();
    notificationSubscriptionAnimeTitleList.remove(animeTitle);
    animeTitle = sanitizedTopic(animeTitle);
    unSubscribeToTopic(animeTitle);
    _saveNotificationSubscriptionList(notificationSubscriptionAnimeTitleList);
  }

  _saveNotificationSubscriptionList(
      List<String> notificationSubscriptionAnimeTitleList) {
    _storage.write(
        'notificationSubscriptionList', notificationSubscriptionAnimeTitleList);
    saveOrUpdateSettingsInServer();
  }

  bool isNotificationSubscribed(String animeTitle) {
    bool isSubscribed = false;
    List<String> notificationSubscriptionAnimeTitleList =
        notificationSubscriptionList();
    if (notificationSubscriptionAnimeTitleList.contains(animeTitle)) {
      isSubscribed = true;
    }
    return isSubscribed;
  }

  void loadMyAnimeList() {
    if (_storage.hasData('myAnimeList')) {
      final storedAnimeList = _storage.read<List>('myAnimeList');
      if (storedAnimeList != null) {
        myAnimeList.value = (repairJsonStrings(storedAnimeList) as List)
            .map((animeJson) => SmallAnimeDetail.fromJson(animeJson))
            .toList();
      }
    }
  }

  String sanitizedTopic(String topic) {
    return topic.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');
  }

  subscribeToTopic(String animeTitle) {
    notificationController
        .subscribeToTopic(sanitizedTopic("${animeTitle}_hindi"));
  }

  unSubscribeToTopic(String animeTitle) {
    notificationController
        .unsubscribeFromTopic(sanitizedTopic("${animeTitle}_hindi"));
  }

  void addAnimeToList(SmallAnimeDetail anime) {
    if (!isAnimeInMyList(anime)) {
      addNotificationSubscriptionList(anime.title);
      myAnimeList.insert(0, anime);
      _saveMyAnimeList();
    }
  }

  void reArrangeAnimeList() {
    _saveMyAnimeList();
  }

  bool isAnimeInMyList(SmallAnimeDetail anime) {
    return myAnimeList.any((myAnime) => myAnime.title == anime.title);
  }

  void toggleFavorite(SmallAnimeDetail anime) {
    if (isAnimeInMyList(anime)) {
      removeAnimeFromList(anime);
    } else {
      addAnimeToList(anime);
    }
  }

  void removeAnimeFromList(SmallAnimeDetail anime) {
    removeNotificationSubscriptionList(anime.title);
    myAnimeList.removeWhere((myAnime) => myAnime.title == anime.title);
    _saveMyAnimeList();
  }

  void _saveMyAnimeList() {
    _storage.write(
        'myAnimeList', myAnimeList.map((anime) => anime.toJson()).toList());
    saveOrUpdateSettingsInServer();
  }

  Locale get locale {
    final langCode = _storage.read(_localeKey) ?? 'en';
    return Locale(langCode);
  }

  void updateLocale(String langCode) {
    _storage.write(_localeKey, langCode);
    Get.updateLocale(Locale(langCode));
  }

  ThemeMode get themeMode {
    final storedTheme = _storage.read(_themeKey);
    return storedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light;
  }

  void updateTheme(ThemeMode themeMode) {
    _storage.write(_themeKey, themeMode == ThemeMode.dark ? 'dark' : 'light');
    Get.changeThemeMode(themeMode);
  }

  List<Episode> getThisAnimeWatchedEpisodeList(
      SmallAnimeDetail smallAnimeDetail) {
    List<Episode> list = [];
    if (_storage.hasData('${smallAnimeDetail.title}watchedEpisodeList')) {
      final storedAnimeList =
          _storage.read<List>('${smallAnimeDetail.title}watchedEpisodeList');
      if (storedAnimeList != null) {
        list = storedAnimeList
            .map((animeJson) => Episode.fromJson(animeJson))
            .toList();
      }
    }
    return list;
  }

  removeAnimeEpisodeFromList(
      SmallAnimeDetail smallAnimeDetail, Episode episode) {}

  addAnimeEpisodeToList(SmallAnimeDetail smallAnimeDetail, Episode episode) {}

  void _updateWatchedList(
      SmallAnimeDetail smallAnimeDetail, List<Episode> list) {
    _storage.write(
      '${smallAnimeDetail.title}watchedEpisodeList',
      list.map((anime) => anime.toJson()).toList(),
    );
  }

  List<Episode> _getStoredWatchedEpisodeList(
      SmallAnimeDetail smallAnimeDetail) {
    if (_storage.hasData('${smallAnimeDetail.title}watchedEpisodeList')) {
      final storedAnimeList =
          _storage.read<List>('${smallAnimeDetail.title}watchedEpisodeList');
      if (storedAnimeList != null) {
        return storedAnimeList
            .map((animeJson) => Episode.fromJson(animeJson))
            .toList();
      }
    }
    return <Episode>[];
  }

  void toggleWatchedEpisode({
    required SmallAnimeDetail smallAnimeDetail,
    required Episode episode,
  }) {
    List<Episode> list = _getStoredWatchedEpisodeList(smallAnimeDetail);

    if (list.any((e) => e.id == episode.id)) {
      list.removeWhere((e) => e.id == episode.id);
    } else {
      episode.isWatched = true;
      list.insert(0, episode);
    }

    _updateWatchedList(smallAnimeDetail, list);
  }

  void setWatchedEpisode({
    required SmallAnimeDetail smallAnimeDetail,
    required Episode episode,
  }) {
    List<Episode> list = _getStoredWatchedEpisodeList(smallAnimeDetail);
    // By path, not by id. Episode.id is the order number off the wire, so
    // storing season 2 episode 5 used to delete season 1 episode 5 from the
    // history it was supposed to be adding to.
    list.removeWhere((e) => sameStoredEpisode(e, episode));
    list.insert(0, episode);

    _updateWatchedList(smallAnimeDetail, list);
  }

  void removeWatchedEpisode({
    required SmallAnimeDetail smallAnimeDetail,
    required Episode episode,
  }) {
    List<Episode> list = _getStoredWatchedEpisodeList(smallAnimeDetail);
    list.removeWhere((e) => sameStoredEpisode(e, episode));

    _updateWatchedList(smallAnimeDetail, list);
  }

  void updateFavoriteAnimeDetails({required SmallAnimeDetail anime}) {
    if (isAnimeInMyList(anime)) {
      int i = myAnimeList.indexWhere((element) => element.title == anime.title);
      if (i >= 0) {
        // The detail page calls this on every open, nearly always with the
        // entry that is already here. Replacing it anyway rebuilt everything
        // that shows My List, wrote the whole box and uploaded the whole
        // account, as the page swapped its skeleton for the details. Every
        // field is compared, so a new episode count or poster still saves.
        if (sameJson(myAnimeList[i].toJson(), anime.toJson())) return;
        myAnimeList[i] = anime;
        _saveMyAnimeList();
      }
    }
  }

  /// Takes a list the server just sent, if it is not the one already here.
  ///
  /// The sync on every launch used to go through the public setters below,
  /// which reassign the list (rebuilding everything that shows it), write
  /// the whole box and POST the whole account straight back to the server
  /// it came from, in the seconds when Home first paints and nearly always
  /// for a list that had not changed. No upload here either way.
  ///
  /// The setters stay as they are: clearing history or favourites empties
  /// the list first and then calls them, and that write must happen.
  void _adoptFromServer(
      RxList<SmallAnimeDetail> into, String key, List<dynamic> data) {
    final next =
        data.map((animeJson) => SmallAnimeDetail.fromJson(animeJson)).toList();
    final nextJson = [for (final anime in next) anime.toJson()];
    if (sameJson(nextJson, [for (final anime in into) anime.toJson()])) return;
    into.value = next;
    _storage.write(key, nextJson);
  }

  void setMyAnimeList(List<dynamic> data) {
    myAnimeList.value =
        data.map((animeJson) => SmallAnimeDetail.fromJson(animeJson)).toList();
    _saveMyAnimeList();
  }

  void setMyWatchedAnimeHistoryList(List<dynamic> data) {
    myWatchedHistoryList.value =
        data.map((animeJson) => SmallAnimeDetail.fromJson(animeJson)).toList();
    _saveMyWatchedHistoryList();
  }

  void setNotificationSubscriptionList(data) {
    for (var title in data) {
      addNotificationSubscriptionList(title);
    }
  }

  /// The server last tapped for this title. On a Hindi title, the one tapped
  /// on an episode that had Hindi on offer (chooseServer, server_choice.dart).
  Server? getSelectedServer(SmallAnimeDetail shortAnimeDetail) {
    String? selectedServer =
        _storage.read("${shortAnimeDetail.title}SelectedServerLabel");
    if (selectedServer != null) {
      Server server = Server.fromJson(jsonDecode(selectedServer));
      return server;
    } else {
      return null;
    }
  }

  void setSelectedServer(SmallAnimeDetail shortAnimeDetail, Server server) {
    _storage.write("${shortAnimeDetail.title}SelectedServerLabel",
        jsonEncode(server.toJson()));
    // Marks the pick as written by a build that keeps taps on episodes with
    // no Hindi apart ([setStopgapServer]). Earlier builds wrote every tap to
    // the key above, those taps included, and never wrote this one.
    _storage.write("${shortAnimeDetail.title}SelectedServerFiled", true);
  }

  /// Whether [getSelectedServer]'s pick was written by a build that keeps
  /// taps on episodes with no Hindi apart ([setStopgapServer]).
  bool selectedServerIsFiled(SmallAnimeDetail shortAnimeDetail) =>
      _storage.read("${shortAnimeDetail.title}SelectedServerFiled") == true;

  /// The server last tapped for this Hindi title on an episode with no Hindi.
  /// Its own key, so that tap neither replaces the pick above nor is taken
  /// for it on an episode that has Hindi.
  Server? getStopgapServer(SmallAnimeDetail shortAnimeDetail) {
    final saved =
        _storage.read("${shortAnimeDetail.title}SelectedServerNoHindi");
    if (saved is! String) return null;
    return Server.fromJson(jsonDecode(saved));
  }

  void setStopgapServer(SmallAnimeDetail shortAnimeDetail, Server server) {
    _storage.write("${shortAnimeDetail.title}SelectedServerNoHindi",
        jsonEncode(server.toJson()));
  }

  void setSelectedSeason(SmallAnimeDetail shortAnimeDetail, Season value) {
    _storage.write("${shortAnimeDetail.title}SelectedSeasonLabel",
        jsonEncode(value.toJson()));
  }

  Season? getSelectedSeason(SmallAnimeDetail shortAnimeDetail) {
    String? selectedSeason =
        _storage.read("${shortAnimeDetail.title}SelectedSeasonLabel");
    if (selectedSeason != null) {
      Season season = Season.fromJson(jsonDecode(selectedSeason));
      return season;
    }
    return null;
  }
}

/// [local] first (newer), then every [server] entry it does not already have,
/// matched on `title` -- the key every list here is deduplicated on. Pure, so
/// the "offline history survives the next pull" rule is unit-tested.
List<dynamic> mergeListsLocalFirst(List<dynamic> local, List<dynamic> server) {
  String? titleOf(dynamic e) => e is Map ? e['title']?.toString() : null;
  final seen = <String>{
    for (final e in local)
      if (titleOf(e) != null) titleOf(e)!,
  };
  return [
    ...local,
    for (final e in server)
      if (titleOf(e) == null || !seen.contains(titleOf(e))) e,
  ];
}
