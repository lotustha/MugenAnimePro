import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// The ad state a session should START in, from the last values `GET /user`
/// returned. `true` = show ads.
///
/// Exists because the entitlement arrives over the network but is needed before
/// the network answers — the episode gate reads it. A
/// bare cached flag would be wrong in the other direction (a lapsed
/// subscription would stay ad-free forever offline), so the cached flag is only
/// honoured while the entitlement's own end date still covers today.
///
/// [cachedShowAds] is null when nothing has ever synced. [proUntil] is the
/// server's `yyyy-MM-dd` end date, or null for an account granted `showAds = 0`
/// directly in the DB — a grant with no expiry to check.
///
/// Free of plugin state so it is directly testable.
bool showAdsFromCache({
  required bool? cachedShowAds,
  required String? proUntil,
  required DateTime today,
}) {
  if (cachedShowAds == null) return true; // fresh install
  if (cachedShowAds) return true; // last sync said ads on
  if (proUntil == null || proUntil.isEmpty) return false; // admin grant

  final end = DateTime.tryParse(proUntil);
  // Never punish a payer for a malformed field; the next sync corrects it.
  if (end == null) return false;

  // One day of cushion. Play renews on the expiry date but `proUntil` only
  // moves once the app re-verifies, so a strict comparison would show ads to a
  // subscriber who is mid-renewal; it also absorbs device/server timezone skew.
  final lastCoveredDay = DateTime(end.year, end.month, end.day + 1);
  final todayOnly = DateTime(today.year, today.month, today.day);
  return todayOnly.isAfter(lastCoveredDay);
}

/// How long a reported watch position may wait before it is written.
///
/// Also the most a process killed mid-episode can lose: the fraction on disk
/// is never older than this. See [GlobalSettingsProvider.saveProgressBarSoon].
const Duration kProgressSaveDelay = Duration(seconds: 5);

class GlobalSettingsProvider extends GetxService {
  final _storage = GetStorage();
  Rx<Anime?> globalMainAnime = Rx<Anime?>(null);
  Rx<Episode?> globalAnimeEpisode = Rx<Episode?>(null);
  RxDouble globalProgressBar = 0.0.obs;
  Rx<SmallAnimeDetail?> globalShortAnimeDetail = Rx<SmallAnimeDetail?>(null);
  String globalMainAnimeKey = "globalMainAnime";
  String globalAnimeEpisodeKey = "globalAnimeEpisode";
  String globalShortAnimeDetailKey = "globalShortAnimeDetail";
  String globalProgressBarKey = "globalProgressBarKey";
  String globalShowAdsKey = "globalShowAdsKey";
  String globalProUntilKey = "globalProUntilKey";

  Rx<AppSettings> kGlobalAppSettings = AppSettings(
    general: GeneralSettings(
      forcedExternalServer: false,
      language: 'English',
      show18PlusContent: false,
      playerMode: 'native',
    ),
    notifications: NotificationSettings(
      newEpisodeAlerts: true,
      animeRecommendations: true,
      commentReplies: true,
      commentLikes: true,
      commentsOnFavourites: false,
    ),
    advanced: AdvancedSettings(
      cacheEnabled: true,
      reportIssues: false,
      watchHistoryEnabled: true,
    ),
  ).obs;
  RxBool globalShowAds = true.obs;

  /// Whether this account is VIP right now.
  ///
  /// The per-user entitlement from `GET /user` (cache-restored by
  /// [loadShowAds] until the network answers), NOT `AdsService.adsEnabled`:
  /// that one is also false when the Firestore kill switch turns ads off for
  /// everyone, which must not hand every host the VIP episode-switch perk.
  /// The server's own `partyIsVip` derives from the same `proUntil`, so the
  /// client-side gate agrees with the 403 the backend would send.
  bool get isVip => globalShowAds.value == false;

  @override
  void onInit() {
    // First, and unconditionally: every ad gate reads globalShowAds, and the
    // /user sync that would set it needs the network, Firebase auth and the
    // server config. A VIP must be VIP before all of that resolves.
    loadShowAds();
    loadAppSettings();
    loadMainAnimeFromStorage();
    loadShortAnimeFromStorage();
    loadAnimeEpisodeFromStorage();
    loadProgressBarFromStorage();
    super.onInit();
  }

  saveAppSettings() {
    _storage.write(
        AppSettings.kGlobalAppSettingsKey, kGlobalAppSettings.value.toJson());
  }

  /// Persists the ad state together with the date it expires, so the next cold
  /// start is right before the network answers — and cannot stay ad-free once
  /// the entitlement lapses. [proUntil] is the server's `yyyy-MM-dd`, or null
  /// for an account with no expiry (or none at all).
  ///
  /// Each key is touched only when the box does not already hold the answer.
  /// This runs after every `GET /user`, so once per launch while Home
  /// paints, nearly always with what the launch before stored, and a
  /// GetStorage write is not one key: it encodes the WHOLE box, favourites
  /// and history included. Asked of the box and not of [globalShowAds],
  /// which a lapsed cache or a sign-out leaves different from what is
  /// stored; the box ends up holding exactly what writing every time left.
  saveEntitlement({String? proUntil}) {
    if (_storage.read(globalShowAdsKey) != globalShowAds.value) {
      _storage.write(globalShowAdsKey, globalShowAds.value);
    }
    if (proUntil == null || proUntil.isEmpty) {
      if (_storage.read(globalProUntilKey) != null) {
        _storage.remove(globalProUntilKey);
      }
    } else if (_storage.read(globalProUntilKey) != proUntil) {
      _storage.write(globalProUntilKey, proUntil);
    }
  }

  /// Restores the cached entitlement. Runs first in [onInit] — every ad gate
  /// depends on it. See [showAdsFromCache] for why the date matters.
  loadShowAds() {
    final cached = _storage.read(globalShowAdsKey);
    final proUntil = _storage.read(globalProUntilKey);
    globalShowAds.value = showAdsFromCache(
      cachedShowAds: cached is bool ? cached : null,
      proUntil: proUntil is String ? proUntil : null,
      today: DateTime.now(),
    );
  }

  /// Drops the entitlement along with the account it belonged to, so signing
  /// out (or into a different account) can't leave the device ad-free.
  clearEntitlement() {
    globalShowAds.value = true;
    _storage.remove(globalShowAdsKey);
    _storage.remove(globalProUntilKey);
  }

  loadMainAnime(Anime anime) {
    globalMainAnime.value = anime;
    // Stored without the episode list. The anikoto source fills it with
    // every episode of the title (1000+ rows for a long runner), nothing
    // reads the stored copy (the watch page fetches episodes through the
    // source), and everything in this box is encoded again by every write
    // to it. The copy in memory keeps its list.
    _storage.write(globalMainAnimeKey, anime.toJson()..remove('episodes'));
  }

  loadAnimeEpisode(Episode episode) {
    globalAnimeEpisode.value = episode;
    _storage.write(globalAnimeEpisodeKey, episode.toJson());
  }

  loadShortAnimeDetail(SmallAnimeDetail anime) {
    globalShortAnimeDetail.value = anime;
    _storage.write(globalShortAnimeDetailKey, anime.toJson());
  }

  clearContinueWatching() {
    clearMainAnime();
    clearShortAnimeDetail();
    clearAnimeEpisode();
  }

  clearAnimeEpisode() {
    globalAnimeEpisode.value = null;
    _storage.remove(globalAnimeEpisodeKey);
  }

  clearMainAnime() {
    globalMainAnime.value = null;
    _storage.remove(globalMainAnimeKey);
  }

  clearShortAnimeDetail() {
    globalShortAnimeDetail.value = null;
    _storage.remove(globalShortAnimeDetailKey);
  }

  loadMainAnimeFromStorage() {
    if (_storage.hasData(globalMainAnimeKey)) {
      var json = _storage.read(globalMainAnimeKey);
      if (json != null) {
        globalMainAnime.value = Anime.fromJson(json);
      }
    }
  }

  loadShortAnimeFromStorage() {
    if (_storage.hasData(globalShortAnimeDetailKey)) {
      var json = _storage.read(globalShortAnimeDetailKey);
      if (json != null) {
        globalShortAnimeDetail.value = SmallAnimeDetail.fromJson(json);
      }
    }
  }

  loadProgressBarFromStorage() {
    if (_storage.hasData(globalProgressBarKey)) {
      var json = _storage.read(globalProgressBarKey);
      if (json != null) {
        globalProgressBar.value = json;
      }
    }
  }

  loadAnimeEpisodeFromStorage() {
    if (_storage.hasData(globalAnimeEpisodeKey)) {
      var json = _storage.read(globalAnimeEpisodeKey);
      if (json != null) {
        globalAnimeEpisode.value = Episode.fromJson(json);
      }
    }
  }

  loadAppSettings() {
    if (!_storage.hasData(AppSettings.kGlobalAppSettingsKey)) {
      saveAppSettings();
    }
    var json = _storage.read(AppSettings.kGlobalAppSettingsKey);
    if (json != null) {
      AppSettings settings = AppSettings.fromJson(json);
      kGlobalAppSettings.value = settings;
    }
  }

  myAppSettingsJson() {
    return kGlobalAppSettings.value.toJson();
  }

  Timer? _progressSave;

  // Asked of the box rather than remembered in a field, so it stays right
  // after LocalStorageService.eraseAll empties the box.
  bool get _progressIsSaved =>
      _storage.read(globalProgressBarKey) == globalProgressBar.value;

  /// Saves the Continue Watching fraction within [kProgressSaveDelay].
  ///
  /// The player reports its position one to four times a second, and a
  /// GetStorage write is not one key: it encodes the WHOLE box to JSON twice
  /// (the file, then its backup) on the UI thread. Doing that per report
  /// stuttered the watch page for the length of every episode. The timer is
  /// trailing and reads the live value when it fires, so the last report
  /// always lands even if reports stop. The moments that must not wait
  /// (pause, end, close, background) call [saveProgressBar].
  void saveProgressBarSoon() {
    // The native player reports once a second even while paused.
    if (_progressIsSaved) return;
    _progressSave ??= Timer(kProgressSaveDelay, saveProgressBar);
  }

  /// Saves the fraction now, unless the box already holds it. Cancels a
  /// pending [saveProgressBarSoon], so nothing older can land after this.
  void saveProgressBar() {
    _progressSave?.cancel();
    _progressSave = null;
    if (_progressIsSaved) return;
    _storage.write(globalProgressBarKey, globalProgressBar.value);
  }
}
