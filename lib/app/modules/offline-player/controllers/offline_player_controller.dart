import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/download_embed.dart';
import 'package:suraj_anime/app/data/offline/download_gate.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/data/offline/offline_captions.dart';
import 'package:suraj_anime/app/data/offline/offline_episode_rows.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/data/offline/offline_play_failure.dart';
import 'package:suraj_anime/app/data/offline/offline_watch_marking.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/download_picker_sheet.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/utils/orientation_policy.dart';
import 'package:suraj_anime/app/utils/secure_screen.dart';
import 'package:suraj_anime/app/utils/wakelock_policy.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Plays a finished download from the loopback media server.
///
/// The webview player is useless here — offline episodes are local HLS, so
/// this is the app's one native video surface: play/pause, seek, ±10s,
/// fullscreen, aspect/fit modes, captions (when present), and auto-next of the
/// next downloaded episode.
class OfflinePlayerController extends GetxController
    with WidgetsBindingObserver {
  final DownloadService _downloads = Get.find<DownloadService>();

  /// Mutable so auto-next can swap the episode in place without leaving/re-
  /// entering the route.
  late String downloadKey = Get.arguments as String;

  VideoPlayerController? player;
  final ready = false.obs;
  final error = RxnString();
  final playing = false.obs;
  final position = Duration.zero.obs;
  final duration = Duration.zero.obs;
  final controlsVisible = true.obs;
  final fullscreen = false.obs;

  /// How the video is scaled inside the screen. Cycled by [cycleFit].
  final fit = Rx<BoxFit>(BoxFit.contain);

  /// Captions: whether this download has a subtitle track, and whether it's on.
  final hasSubtitles = false.obs;
  final subtitlesOn = false.obs;
  String? _subtitlePath;

  /// Set once the viewer turns captions on or off here. Until then a
  /// download that has subtitles (a Sub download) starts with them on: a
  /// subbed episode without its subtitles is not watchable.
  bool _subtitleChoiceMade = false;

  /// Auto-play the next downloaded episode when this one ends.
  final autoNext = true.obs;

  /// Non-null while the "Up next" overlay is counting down.
  final upNext = Rxn<DownloadItem>();
  Timer? _upNextTimer;

  Timer? _hideTimer;
  bool _completed = false;
  int _lastSaveMs = 0;

  // ── Episode drawer ─────────────────────────────────────────────────────────
  // The full season's episodes, downloaded or not. Not-downloaded rows can be
  // fetched right here behind the same ad/VIP gate as the watch page, then
  // auto-play when they finish (if the viewer is still in this player).

  final showEpisodes = false.obs;
  final episodesLoading = false.obs;
  final episodesError = RxnString();
  final episodeRows = <OfflineEpisodeRow>[].obs;

  /// The episode currently going through gate→servers→probe, to show a
  /// spinner on its row and refuse double-taps.
  final preparingEpisodeKey = RxnString();

  /// Set when a drawer download starts; when that key completes, play it.
  String? _autoPlayKey;
  List<Episode> _fetchedEpisodes = const [];
  Worker? _itemsWorker;

  static const _fitCycle = <BoxFit>[
    BoxFit.contain, // Fit
    BoxFit.fill, // Stretch
    BoxFit.cover, // Crop/Zoom
    BoxFit.fitWidth, // Fit width
    BoxFit.fitHeight, // Fit height
  ];

  DownloadItem? get item =>
      _downloads.items.firstWhereOrNull((i) => i.key == downloadKey);

  // ── 18+ lock ───────────────────────────────────────────────────────────────

  /// This page's own route, so the page can close itself and nothing else.
  /// The view hands it over when it builds ([attachRoute]); until then it
  /// is the top route as the page was first built, if that is this page.
  Route<dynamic>? _ownRoute;

  /// Called by the page's view from its build with the route it sits in.
  void attachRoute(Route<dynamic>? route) {
    if (route != null) _ownRoute = route;
  }

  /// The episode this page was opened for is closed to this viewer: nothing
  /// was opened for it, and [onReady] closes the page.
  bool _lockedOut = false;

  /// Whether the download [key] is closed to this viewer: an 18+ title (by
  /// the flag saved with the download or by its title's path) while 18+
  /// mode is off.
  bool _locked(String key) {
    final d = _downloads.items.firstWhereOrNull((i) => i.key == key);
    return d != null && downloadLocked(d);
  }

  /// Set once this page has been closed for the lock, so it is closed and
  /// explained once however many things report the lock after that.
  bool _turnedAway = false;

  /// Stops whatever plays, closes this page and tells the viewer why, with
  /// the way to unlock; unlocking from the notice opens the episode again.
  ///
  /// [notice] false closes the page without the notice: the viewer has just
  /// turned 18+ mode off themselves and is being told that.
  void _turnAwayLocked({bool notice = true}) {
    if (_turnedAway) return;
    _turnedAway = true;
    final key = downloadKey;
    _openAttempt++;
    player?.pause();
    // Only this page's own route is ever closed.
    closeRoute(_ownRoute);
    if (!notice) return;
    showAdultLockedNotice(
      onUnlocked: () => Get.toNamed(Routes.OFFLINE_PLAYER, arguments: key),
    );
  }

  Worker? _adultModeWorker;
  Worker? _adultTitlesWorker;

  /// 18+ mode was turned off while this page is open on an 18+ episode
  /// (from a page pushed over it): it stops and goes, at once.
  void _onAdultModeOff() {
    if (isClosed || _lockedOut || !_locked(downloadKey)) return;
    _turnAwayLocked(notice: false);
  }

  /// The title became known as 18+ while its episode is open (the backend's
  /// list landed, or the title's details were asked for a download that did
  /// not say): it stops and goes, with the way to unlock.
  void _onAdultLearned() {
    if (isClosed || _lockedOut || !_locked(downloadKey)) return;
    _turnAwayLocked();
  }

  /// Whether anything has said if [d]'s title is 18+: the download itself,
  /// or the known set. An episode queued from the drawer of a download that
  /// does not say is left unanswered like it, to be asked about with it.
  bool _adultAnswered(DownloadItem d) =>
      d.adultKnown || adultTitleKnown(path: d.animeDetailUrl);

  /// Whether [d] has to be asked about before it may play: a download from
  /// before the app knew which titles are 18+, with 18+ mode off and a
  /// network to ask over. Offline there is nobody to ask, and it plays.
  bool _unanswered(DownloadItem d) =>
      !d.adultKnown &&
      d.animeDetailUrl.trim().isNotEmpty &&
      AdultMode.loaded?.isOn == false &&
      !OfflineModeService.noNetwork;

  /// Asks whether [d]'s title is 18+ (the answer is saved with the download,
  /// so this happens once), waiting at most [kAdultGuardFetchTimeout] for
  /// it. With no answer in time the caller goes by what is known, as it
  /// would offline.
  ///
  /// A title that waiting has already shown to be for nothing this launch
  /// ([DownloadService.adultAskedInVain]: its path is gone from the
  /// catalogue, or the viewer has sat through this wait for it once) is
  /// asked again but not waited for: the file is on the device. An 18+
  /// answer that does come closes the page through the download list
  /// ([_onItemsChanged]).
  ///
  /// [wait] false asks without waiting at all.
  Future<void> _askAdult(DownloadItem d, {bool wait = true}) async {
    final behind = !wait || _downloads.adultAskedInVain(d.animeDetailUrl);
    final answer = _downloads.learnAdult(d.animeDetailUrl);
    if (behind) {
      unawaited(answer.then<void>((_) {}, onError: (_) {}));
      return;
    }
    try {
      if (await answer.timeout(kAdultGuardFetchTimeout) != null) return;
    } catch (_) {
      // No answer: decided on what is known.
    }
    // The viewer has paid for this wait once; the next open does not.
    _downloads.adultWaitedInVain(d.animeDetailUrl);
  }

  /// [_askAdult], then opens the episode or turns it away.
  Future<void> _askThenOpen(DownloadItem d) async {
    await _askAdult(d);
    if (isClosed || _turnedAway) return;
    if (_locked(downloadKey)) return _turnAwayLocked();
    unawaited(_init());
  }

  /// Live per-key progress (0..1) for the drawer's in-flight rows.
  RxMap<String, double> get downloadProgress => _downloads.progress;

  @override
  void onInit() {
    super.onInit();
    // Screenshot/recording block for the player, held until onClose.
    SecureScreen.acquire();
    _downloads.playingKey = downloadKey;
    // Offline playback opens straight into fullscreen landscape — no portrait
    // letterbox. Restored to the app's resting portrait in onClose.
    fullscreen.value = true;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    allowFullscreenRotation();
    // video_player leaves screen-sleep to the app: without this the display
    // times out mid-episode on any untouched playback.
    WakelockPlus.enable();
    // Deleting the episode that is on screen pops this page first.
    _downloads.onPlayingDeleted = () {
      if (Get.currentRoute.contains('offline-player')) Get.back();
    };
    _itemsWorker = ever<List<DownloadItem>>(_downloads.items, _onItemsChanged);
    // Backgrounding the app must not leave the episode's audio running
    // behind the launcher (or another app). Deliberately no auto-resume:
    // coming back to a paused frame is expected; audio restarting on its
    // own is not.
    WidgetsBinding.instance.addObserver(this);
    final top = topRouteOf(Get.key.currentState);
    _ownRoute = top?.settings.name == Routes.OFFLINE_PLAYER ? top : null;
    final adultMode = AdultMode.loaded;
    if (adultMode != null) {
      _adultModeWorker = ever<bool>(adultMode.enabled, (on) {
        if (!on) _onAdultModeOff();
      });
    }
    final adultTitles = AdultTitles.loaded;
    if (adultTitles != null) {
      _adultTitlesWorker =
          ever<int>(adultTitles.revision, (_) => _onAdultLearned());
    }
    // Checked before a single file is opened: a locked episode never plays,
    // not even for the moment it takes to close the page.
    if (_locked(downloadKey)) {
      _lockedOut = true;
      return;
    }
    // A download that does not say whether its title is 18+ is asked about
    // first; the page shows its spinner meanwhile.
    final opening = item;
    if (opening != null && _unanswered(opening)) {
      unawaited(_askThenOpen(opening));
      return;
    }
    _init();
  }

  @override
  void onReady() {
    super.onReady();
    if (_lockedOut) _turnAwayLocked();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) player?.pause();
  }

  /// Marks the episode watched in the same history the watch page writes,
  /// at playback start — identical semantics to the online path, which
  /// marks when an episode begins, not when it ends. Covers onInit, the
  /// drawer's in-place swaps and auto-next alike (every path runs _init).
  void _markWatched() {
    final d = item;
    if (d == null || !Get.isRegistered<LocalStorageService>()) return;
    final storage = Get.find<LocalStorageService>();
    final anime = animeDetailOfDownload(d);
    storage.setWatchedEpisode(
        smallAnimeDetail: anime, episode: episodeOfDownload(d));
    storage.updateMyWatchedHistoryList(anime);
  }

  /// Counts the opens, so an open that finishes (or fails) after the viewer
  /// has moved to another episode says nothing about the one on screen.
  int _openAttempt = 0;

  /// Opens [downloadKey] from where it was left. [play] false leaves it
  /// paused there.
  Future<void> _init({bool play = true}) async {
    final attempt = ++_openAttempt;
    final key = downloadKey;
    _completed = false;
    // The last episode's failure is not this one's: without this, one bad
    // download left the error panel up over every episode after it, auto-next
    // and drawer taps included.
    error.value = null;
    _markWatched();
    // Which step is running, so a failure can be told apart from the others
    // (offline_play_failure.dart).
    var step = OfflineOpenStep.files;
    try {
      final missing = await _downloads.missingPlaybackFiles(key);
      if (missing.isNotEmpty) throw OfflineFilesMissing(missing);
      final subtitlePath = await _downloads.subtitlePathFor(key);
      step = OfflineOpenStep.server;
      final url = await _downloads.playbackUrl(key);
      if (attempt != _openAttempt || isClosed) return;
      _subtitlePath = subtitlePath;
      hasSubtitles.value = _subtitlePath != null;
      if (!_subtitleChoiceMade) subtitlesOn.value = hasSubtitles.value;
      step = OfflineOpenStep.player;
      final c = VideoPlayerController.networkUrl(
        url,
        formatHint: VideoFormat.hls,
        closedCaptionFile: subtitlesOn.value ? _loadCaptions() : null,
      );
      player = c;
      // A load that never reported ready or an error was an endless spinner.
      await c.initialize().timeout(offlineOpenTimeout);
      // Swapped away while it was opening: [_swapTo] has disposed it.
      if (attempt != _openAttempt || isClosed) return;
      // Asked again after every wait below. An open overtaken there went on
      // to mark the page ready and playing, with its own length and place,
      // over the episode that had replaced it.
      await _preferHindiAudio(c);
      if (_overtaken(attempt, c)) return;
      c.addListener(_onTick);
      duration.value = c.value.duration;
      position.value = Duration.zero;
      // Resume where the viewer left off, unless that's the very start or the
      // very end.
      final saved = _downloads.watchPosition(key);
      if (saved != null && saved.duration > 0) {
        final pos = saved.position;
        if (pos > 5000 && pos < saved.duration - 5000) {
          await c.seekTo(Duration(milliseconds: pos));
          if (_overtaken(attempt, c)) return;
          position.value = Duration(milliseconds: pos);
        }
      }
      _lastGood = position.value;
      ready.value = true;
      if (!play) return;
      await c.play();
      if (_overtaken(attempt, c)) return;
      playing.value = true;
      _scheduleHide();
    } catch (e, s) {
      // An older open losing its race with a newer one, or with the page
      // closing: nothing on screen is its to speak for.
      if (attempt != _openAttempt || isClosed) return;
      // Only what the player itself reports (a PlatformException): missing
      // files or a server that would not start are said at once.
      if (step == OfflineOpenStep.player &&
          e is PlatformException &&
          _reopen(partway: false, play: play)) {
        return;
      }
      final failure = offlineOpenFailure(step, e);
      final what = offlineFailureReport(failure, key);
      debugPrint('[offline] $what: $e');
      recordNonFatal(e, s, what: what);
      _dropPlayer();
      error.value = offlinePlayFailureMessage(failure);
    }
  }

  /// Whether the open counted as [attempt] is no longer the one on screen:
  /// the viewer moved to another episode, or the page closed. Its player [c]
  /// is then let go of here, whether or not whoever overtook it already did
  /// (disposing twice is harmless), so a stale one can never be left playing
  /// under the episode that replaced it.
  bool _overtaken(int attempt, VideoPlayerController c) {
    if (attempt == _openAttempt && !isClosed) return false;
    c.removeListener(_onTick);
    if (identical(player, c)) player = null;
    unawaited(c.dispose().catchError((Object _) {}));
    return true;
  }

  /// How long to wait before each new try at a download whose player gave
  /// up: a decoder another app holds, or one that has just crashed, needs a
  /// moment.
  @visibleForTesting
  static List<Duration> reopenDelays = const [
    Duration(milliseconds: 500),
    Duration(milliseconds: 1500),
  ];

  /// Playing on this far past a failure earns the next one its own tries.
  static const _reopenFreshAfter = Duration(seconds: 30);

  /// Tries made at the current trouble spot of [_reopenKey].
  int _reopens = 0;
  String? _reopenKey;
  Duration _failedAt = Duration.zero;

  /// The last position the player reported before it failed (a failed player
  /// reports zero).
  Duration _lastGood = Duration.zero;

  /// Opens the download again where it was, without a word: a phone's video
  /// decoder gives up now and then on a download that is fine. False once the
  /// tries are used up. A file that has gone missing is found, and said, by
  /// [_init].
  bool _reopen({required bool partway, required bool play}) {
    final key = downloadKey;
    if (_reopenKey != key ||
        (partway && _lastGood - _failedAt >= _reopenFreshAfter)) {
      _reopenKey = key;
      _reopens = 0;
    }
    if (_reopens >= reopenDelays.length) return false;
    final wait = reopenDelays[_reopens++];
    if (partway) {
      _failedAt = _lastGood;
      if (duration.value > Duration.zero) {
        _downloads.saveWatchPosition(
            key, _lastGood.inMilliseconds, duration.value.inMilliseconds);
      }
    }
    _dropPlayer();
    final attempt = ++_openAttempt;
    unawaited(Future<void>.delayed(wait, () async {
      if (attempt != _openAttempt || isClosed || _turnedAway) return;
      // Paused, or away from the app: it waits there for the viewer.
      final state = WidgetsBinding.instance.lifecycleState;
      final away = state != null && state != AppLifecycleState.resumed;
      await _init(play: play && !away);
    }));
    return true;
  }

  /// Lets go of a player that did not open. One that timed out is still
  /// trying; left alone it would hold the decoder until the page closed.
  void _dropPlayer() {
    final dead = player;
    if (dead == null) return;
    player = null;
    ready.value = false;
    dead.removeListener(_onTick);
    unawaited(dead.dispose().catchError((Object _) {}));
  }

  /// A download with more than one audio track (a multi-audio HLS kept
  /// whole) starts by the online players' order ([pickStartAudio]): the
  /// preferred language, the last hand pick, English; Hindi first when no
  /// language was chosen. Most
  /// downloads carry the one track picked at download time: nothing to do.
  /// Never fails the playback.
  Future<void> _preferHindiAudio(VideoPlayerController c) async {
    try {
      if (!c.isAudioTrackSupportAvailable()) return;
      final tracks = await c.getAudioTracks();
      if (tracks.length < 2) return;
      final choices = [
        for (var i = 0; i < tracks.length; i++)
          AudioChoice(
            id: tracks[i].id,
            label: audioTrackLabel(
                label: tracks[i].label, language: tracks[i].language, index: i),
            language: audioLanguageCode(tracks[i].language),
          ),
      ];
      final want = pickStartAudio(choices,
          sessionPick: sessionAudioPick,
          preferredLanguage: preferredAudioLanguage,
          hindiFirst: hindiAudioFirst);
      if (want == null) return;
      final playing = tracks.where((t) => t.isSelected).firstOrNull?.id;
      if (want.id == playing) return;
      // Not waited for: the first frame must not wait on the answer.
      unawaited(c.selectAudioTrack(want.id).catchError((Object _) {}));
    } catch (_) {
      // No list: the download plays its default.
    }
  }

  /// Subtitles, or none.
  ///
  /// Never throws. The future this returns is handed straight to
  /// `VideoPlayerController.networkUrl` in an argument position and called
  /// again from [toggleSubtitles]; neither is inside a try of ours, so a
  /// subtitle file deleted between [DownloadService.subtitlePathFor] and this
  /// read escaped as an unhandled async error -- reported fatal, and with no
  /// stack to say which read it was. Missing captions are worth carrying on
  /// without; they are not worth a crash.
  Future<ClosedCaptionFile> _loadCaptions() async {
    final path = _subtitlePath;
    if (path == null) return _EmptyCaptions();
    try {
      final content = await File(path).readAsString();
      // Off the UI isolate, with overlapping cues merged: the player draws
      // one caption at a time, and Sub tracks have signs over speech.
      return await parseOfflineCaptions(content);
    } catch (e, s) {
      recordNonFatal(e, s, what: 'Reading the downloaded subtitles at $path');
      hasSubtitles.value = false;
      return _EmptyCaptions();
    }
  }

  void _onTick() {
    final v = player?.value;
    if (v == null) return;
    final wasPlaying = playing.value;
    if (!v.hasError) _lastGood = v.position;
    position.value = v.position;
    playing.value = v.isPlaying;
    // Persist progress every ~5s so the home "continue" shelf and resume work.
    final nowMs = v.position.inMilliseconds;
    if ((nowMs - _lastSaveMs).abs() >= 5000 && v.duration > Duration.zero) {
      _lastSaveMs = nowMs;
      _downloads.saveWatchPosition(
          downloadKey, nowMs, v.duration.inMilliseconds);
    }
    if (v.hasError && error.value == null) {
      if (_reopen(partway: true, play: wasPlaying)) return;
      // Once per failure ([error] is set below). What the player said is the
      // whole diagnosis, and it used to go nowhere.
      final said = v.errorDescription ?? 'no description';
      final what =
          offlineFailureReport(OfflinePlayFailure.stoppedMidPlay, downloadKey);
      debugPrint('[offline] $what: $said');
      recordNonFatal(OfflinePlaybackError(said), null, what: what);
      error.value =
          offlinePlayFailureMessage(OfflinePlayFailure.stoppedMidPlay);
    }
    // Completion: position reached the end and playback stopped.
    if (!_completed &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 400)) {
      _completed = true;
      _onEnded();
    }
  }

  void _savePosition() {
    final v = player?.value;
    if (v == null || v.duration <= Duration.zero) return;
    _downloads.saveWatchPosition(
        downloadKey, v.position.inMilliseconds, v.duration.inMilliseconds);
  }

  void _onEnded() {
    _savePosition(); // near-end save clears it, dropping it from "continue"
    controlsVisible.value = true;
    if (!autoNext.value) return;
    final current = item;
    if (current == null) return;
    final next = _downloads.nextDownloadedAfter(current);
    if (next == null) return;
    // Show the up-next card and advance after a short grace period.
    upNext.value = next;
    _upNextTimer?.cancel();
    _upNextTimer = Timer(const Duration(seconds: 5), playNext);
  }

  void cancelUpNext() {
    _upNextTimer?.cancel();
    upNext.value = null;
  }

  // ── Episode drawer behavior ────────────────────────────────────────────────

  void toggleEpisodesPanel() {
    showEpisodes.toggle();
    if (showEpisodes.value && _fetchedEpisodes.isEmpty) {
      _loadEpisodes();
    }
  }

  Future<void> _loadEpisodes() async {
    final current = item;
    if (current == null) return;
    // Offline (no network, or offline mode on) the drawer is what is on the
    // device -- not a failed request with an error line under it.
    if (OfflineModeService.shellOffline || OfflineModeService.noNetwork) {
      episodesError.value = null;
      _rebuildRows();
      return;
    }
    episodesLoading.value = true;
    episodesError.value = null;
    try {
      if (_isSubDub(current)) {
        // A download that does not say whether its title is 18+: the Hindi
        // branch below learns it from the details it fetches anyway, this
        // one has to ask. A title that turns out locked stops here.
        // With 18+ mode on nothing can be locked, so the answer is only
        // written down and the list does not wait for it.
        if (!current.adultKnown) {
          await _askAdult(current, wait: _unanswered(current));
          if (isClosed || _turnedAway) return;
          if (_locked(downloadKey)) return _turnAwayLocked();
        }
        // One list per Sub/Dub title, no seasons: the catalogue that owns it.
        final episodes = await Get.find<Catalogue>()
            .sourceById(CatalogueId.anikoto)
            .episodes(current.animeDetailUrl);
        _fetchedEpisodes = episodes;
        _rebuildRows();
        if (episodes.isEmpty) {
          episodesError.value =
              'Could not load the episode list — showing downloads only.';
        }
        return;
      }
      final api = Get.find<ApiServiceProvider>();
      final detail = await api.getHiAnimeDetails(current.animeDetailUrl);
      // A download made before the app knew which titles are 18+ carries no
      // flag, and offline there was nobody to ask. Online, this answer is
      // the first to say: a title that turns out locked stops here.
      final title = detail[0];
      if (!isClosed &&
          title is Anime &&
          adultTitleLocked(
              isAdult: title.isAdult, path: current.animeDetailUrl)) {
        _turnAwayLocked();
        return;
      }
      final seasons = (detail[1] as List).cast<Season>();
      // The season this download came from, else the only/first one. With no
      // season data at all we can still show what's on the device.
      Season? season;
      if (seasons.isNotEmpty) {
        season = seasons.firstWhereOrNull(
                (s) => s.season == '${current.season ?? ''}') ??
            seasons.first;
      }
      var episodes = const <Episode>[];
      if (season != null) {
        episodes = await api.getEpisodeList(
            '/season?post-season=${season.season}&post-data=${season.link}');
      }
      _fetchedEpisodes = episodes;
      _rebuildRows();
      if (episodes.isEmpty) {
        episodesError.value =
            'Could not load the episode list — showing downloads only.';
      }
    } catch (_) {
      episodesError.value =
          'Could not load the episode list — showing downloads only.';
      _rebuildRows();
    } finally {
      episodesLoading.value = false;
    }
  }

  /// Rows for the drawer: the fetched season when we have it, otherwise this
  /// anime's downloads so the drawer still works fully offline.
  void _rebuildRows() {
    final current = item;
    final mine = _downloads.items
        .where((i) => i.animeDetailUrl == current?.animeDetailUrl)
        .toList();
    if (_fetchedEpisodes.isEmpty) {
      episodeRows.assignAll([
        for (final d in mine)
          OfflineEpisodeRow(
            episode: Episode(
              title: d.episodeTitle,
              episodeLink: d.episodeLink,
              order: d.episodeNumber,
            ),
            download: d,
          ),
      ]);
      return;
    }
    episodeRows.assignAll(offlineEpisodeRows(_fetchedEpisodes, mine));
  }

  Future<void> onEpisodeRowTap(OfflineEpisodeRow row) async {
    final d = row.download;
    if (d != null) {
      switch (d.status) {
        case DownloadStatus.done:
          if (d.key != downloadKey) await _swapTo(d.key);
          showEpisodes.value = false;
          return;
        case DownloadStatus.queued:
        case DownloadStatus.fetching:
        case DownloadStatus.downloading:
          return; // Progress is already on the row.
        case DownloadStatus.paused:
        case DownloadStatus.failed:
          if (OfflineModeService.noNetwork) {
            OfflineModeService.needsInternet(
                'Connect to the internet to finish this download.');
            return;
          }
          if (downloadLocked(d)) {
            // Unlocking from the notice carries the tap out after all.
            showAdultLockedNotice(onUnlocked: () {
              if (!isClosed) _resumeFromDrawer(d.key);
            });
            return;
          }
          _resumeFromDrawer(d.key);
          return;
      }
    }
    if (OfflineModeService.shellOffline || OfflineModeService.noNetwork) {
      OfflineModeService.needsInternet(
          'Connect to the internet to download this episode.');
      return;
    }
    await _startDrawerDownload(row.episode);
  }

  /// Finishes the unfinished download [key] and plays it when it is done.
  /// Same rule as the watch page: the gate was passed when this download
  /// first started, so resume skips it.
  void _resumeFromDrawer(String key) {
    _autoPlayKey = key;
    _downloads.resume(key);
  }

  /// How long the drawer waits for the backend's servers before treating the
  /// episode as unreachable -- the watch page's budget, for the same reason:
  /// the request has no total timeout of its own, and the row would spin (and
  /// every other row's download stay locked) for as long as it hung.
  static const _serverFetchBudget = Duration(seconds: 25);

  /// The watch page's download flow, driven from the drawer: resolve a
  /// downloadable server for that episode → probe → gate → quality sheet →
  /// enqueue.
  ///
  /// The gate comes AFTER the episode is known to be there. It used to come
  /// first, so a free viewer watched the download ad and was then told the
  /// episode had no video, or that its host would not serve the file.
  Future<void> _startDrawerDownload(Episode episode) async {
    final current = item;
    final link = episode.episodeLink ?? '';
    if (current == null || link.isEmpty) return;
    if (preparingEpisodeKey.value != null) return;
    final key = downloadKeyFromEpisodeLink(link);
    preparingEpisodeKey.value = key;
    var wasPlaying = false;
    try {
      if (_isSubDub(current)) {
        wasPlaying = await _startSubDubDrawerDownload(current, episode, key);
        return;
      }
      final api = Get.find<ApiServiceProvider>();
      final info = await api
          .getEpisodeInfo(url: link)
          .timeout(_serverFetchBudget, onTimeout: EpisodeInfo.unavailable);
      final embedUrl = downloadableEmbed(info);
      if (embedUrl == null) {
        AppNotice.show(
            title: 'Downloads',
            message: noDownloadMessage(info),
            icon: Icons.download_rounded);
        return;
      }

      // Throws when the host will not hand the file over; caught below,
      // before anyone has been asked to watch anything for it.
      final probe = await _downloads.probe(embedUrl);
      if (isClosed) return;

      // The gate can play a rewarded ad or push the VIP page over this route;
      // the episode must not keep talking underneath either. Resumed below
      // only if it was playing. A VIP is never shown anything by the gate, so
      // their episode is not interrupted for it.
      final ads = Get.find<AdsService>();
      if (ads.adsEnabled) {
        wasPlaying = player?.value.isPlaying ?? false;
        player?.pause();
      }
      if (!await gateDownloadWithAdOrVip(ads: ads)) return;

      Get.bottomSheet(
        DownloadPickerSheet(
          master: probe.master,
          durationSeconds: probe.durationSeconds,
          onConfirm: (variant, audio) async {
            final se = seasonEpisodeFromPath(link);
            _autoPlayKey = key;
            await _downloads.enqueue(
              item: DownloadItem(
                key: key,
                animeTitle: current.animeTitle,
                animeDetailUrl: current.animeDetailUrl,
                posterUrl: current.posterUrl,
                episodeTitle: episode.title ?? '',
                episodeLink: link,
                season: se?.season ?? current.season,
                episodeNumber: se?.episode ?? episode.order,
                resolution: variant.name ?? variant.resolution ?? '',
                audioName: audio?.name ?? '',
                audioLang: audio?.lang ?? '',
                totalBytes: 0,
                videoSegmentCount: 0,
                audioSegmentCount: 0,
                status: DownloadStatus.queued,
                createdAt: DateTime.now(),
                isAdult: adultTitleKnown(
                    isAdult: current.isAdult, path: current.animeDetailUrl),
                adultKnown: _adultAnswered(current),
              ),
              manifest: DownloadManifest(
                embedUrl: embedUrl,
                referer: api.hindiReferer,
                resolution: variant.name ?? '',
                audioLang: audio?.lang ?? '',
                audioName: audio?.name ?? '',
              ),
            );
          },
        ),
        isScrollControlled: true,
      );
    } on UnsupportedPlaylist {
      // The host answered and has no file to give: not a connection problem.
      // Nothing to say once the viewer has left the player.
      if (isClosed) return;
      AppNotice.show(
          title: 'Downloads',
          message: "This episode can't be downloaded from its server.",
          icon: Icons.download_rounded);
    } catch (_) {
      if (isClosed) return;
      AppNotice.show(
          title: 'Downloads',
          message: 'Could not reach the video server. Try again in a moment.',
          icon: Icons.download_rounded);
    } finally {
      preparingEpisodeKey.value = null;
      // Back on this screen (dialogs closed, VIP page popped, or the quality
      // sheet is up over the video) — picking up where they were is right.
      if (wasPlaying && player != null && !player!.value.isPlaying) {
        player!.play();
      }
    }
  }

  /// Whether [d] is a Sub/Dub download: its title id is an anikoto one.
  bool _isSubDub(DownloadItem d) =>
      catalogueIdOf(d.animeDetailUrl) == CatalogueId.anikoto;

  /// [_startDrawerDownload] for a Sub/Dub title, in the same order: servers
  /// -> probe -> gate -> quality sheet -> enqueue. The episode is downloaded
  /// in the group (Sub or Dub) of the download that is playing, never the
  /// other one: the ad comes before the sheet that would say which it is.
  ///
  /// Throws what the probe throws; the caller words it. Returns whether the
  /// episode on screen was paused for the gate, for the caller to resume.
  Future<bool> _startSubDubDrawerDownload(
      DownloadItem current, Episode episode, String key) async {
    final dub = current.audioName == anikotoAudioName('dub');
    final info = await Get.find<Catalogue>()
        .sourceById(CatalogueId.anikoto)
        .servers(episode)
        .timeout(_serverFetchBudget, onTimeout: EpisodeInfo.unavailable);
    if (isClosed) return false;
    final server = anikotoDownloadServer(info, dub: dub);
    if (server == null) {
      final group = dub ? info.dubServers : info.subServers;
      AppNotice.show(
          title: 'Downloads',
          message: info.status && group.isEmpty
              ? 'This episode has no ${dub ? 'Dub' : 'Sub'} yet.'
              : noDownloadMessage(info),
          icon: Icons.download_rounded);
      return false;
    }

    final probe = await _downloads.probeAnikoto(server);
    if (isClosed) return false;

    var wasPlaying = false;
    final ads = Get.find<AdsService>();
    if (ads.adsEnabled) {
      wasPlaying = player?.value.isPlaying ?? false;
      player?.pause();
    }
    if (!await gateDownloadWithAdOrVip(ads: ads)) return wasPlaying;

    final link = episode.episodeLink ?? '';
    Get.bottomSheet(
      DownloadPickerSheet(
        master: probe.master,
        durationSeconds: probe.durationSeconds,
        fixedAudio: anikotoAudioName(server.type),
        note: anikotoDownloadNote(server),
        onConfirm: (variant, _) async {
          _autoPlayKey = key;
          final manifest = DownloadManifest.anikoto(
              server: server,
              episodeId: link,
              resolution: variantLabel(variant));
          await _downloads.enqueue(
            item: DownloadItem(
              key: key,
              animeTitle: current.animeTitle,
              animeDetailUrl: current.animeDetailUrl,
              posterUrl: current.posterUrl,
              episodeTitle: episode.title ?? '',
              episodeLink: link,
              season: current.season,
              episodeNumber: episode.order,
              resolution: variantLabel(variant),
              audioName: manifest.audioName,
              audioLang: '',
              totalBytes: 0,
              videoSegmentCount: 0,
              audioSegmentCount: 0,
              status: DownloadStatus.queued,
              createdAt: DateTime.now(),
              isAdult: adultTitleKnown(
                  isAdult: current.isAdult, path: current.animeDetailUrl),
              adultKnown: _adultAnswered(current),
            ),
            manifest: manifest,
          );
        },
      ),
      isScrollControlled: true,
    );
    return wasPlaying;
  }

  /// Reacts to the download index changing: refresh drawer rows, and when the
  /// episode the viewer asked for from this drawer completes, play it.
  void _onItemsChanged(List<DownloadItem> items) {
    // The download on screen has just been marked 18+ (its title was asked
    // about while it played): it does not go on.
    if (!_lockedOut && !_turnedAway && _locked(downloadKey)) {
      _turnAwayLocked();
      return;
    }
    _rebuildRows();
    final wanted = _autoPlayKey;
    if (wanted == null) return;
    final done = items.firstWhereOrNull((i) => i.key == wanted)?.status ==
        DownloadStatus.done;
    if (!done) return;
    _autoPlayKey = null;
    _swapTo(wanted);
  }

  /// Loads the queued next episode in place (no route change).
  Future<void> playNext() async {
    final next = upNext.value;
    _upNextTimer?.cancel();
    upNext.value = null;
    if (next == null) return;
    await _swapTo(next.key);
  }

  Future<void> _swapTo(String key) async {
    // The next episode is asked like the first was: a locked one does not
    // replace what is playing.
    if (_locked(key)) {
      // Unlocking from the notice moves on to it after all.
      showAdultLockedNotice(onUnlocked: () {
        if (!isClosed && !_turnedAway) unawaited(_swapTo(key));
      });
      return;
    }
    // Whatever is still opening is no longer the episode on screen; its
    // result, good or bad, is dropped ([_init]).
    _openAttempt++;
    _savePosition();
    player?.removeListener(_onTick);
    await player?.dispose();
    player = null;
    ready.value = false;
    downloadKey = key;
    _downloads.playingKey = key;
    await _init();
  }

  void togglePlay() {
    final c = player;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      // Replaying after the end restarts completion tracking.
      if (_completed) _completed = false;
      c.play();
      _scheduleHide();
    }
  }

  void seekBy(int seconds) {
    final c = player;
    if (c == null) return;
    c.seekTo(c.value.position + Duration(seconds: seconds));
    _completed = false;
    _scheduleHide();
  }

  void seekToFraction(double fraction) {
    final c = player;
    if (c == null || duration.value == Duration.zero) return;
    c.seekTo(duration.value * fraction);
    _completed = false;
    _scheduleHide();
  }

  void toggleControls() {
    controlsVisible.toggle();
    if (controlsVisible.value) _scheduleHide();
  }

  /// Cycles Fit → Fill → Crop → Fit-width → Fit-height, with a label toast.
  void cycleFit() {
    final i = _fitCycle.indexOf(fit.value);
    fit.value = _fitCycle[(i + 1) % _fitCycle.length];
    AppNotice.show(
      title: 'Screen',
      message: fitLabel(fit.value),
      icon: Icons.aspect_ratio_rounded,
      duration: const Duration(seconds: 1),
    );
    _scheduleHide();
  }

  static String fitLabel(BoxFit f) {
    switch (f) {
      case BoxFit.contain:
        return 'Fit';
      case BoxFit.fill:
        return 'Stretch';
      case BoxFit.cover:
        return 'Crop';
      case BoxFit.fitWidth:
        return 'Fit width';
      case BoxFit.fitHeight:
        return 'Fit height';
      default:
        return 'Fit';
    }
  }

  Future<void> toggleSubtitles() async {
    final c = player;
    if (c == null || !hasSubtitles.value) return;
    _subtitleChoiceMade = true;
    subtitlesOn.toggle();
    await c.setClosedCaptionFile(subtitlesOn.value ? _loadCaptions() : null);
    _scheduleHide();
  }

  void toggleAutoNext() {
    autoNext.toggle();
    AppNotice.show(
      title: 'Auto-play',
      message: autoNext.value ? 'Next episode: on' : 'Next episode: off',
      icon: Icons.playlist_play_rounded,
      duration: const Duration(seconds: 1),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (playing.value) controlsVisible.value = false;
    });
  }

  Future<void> deleteAndClose() async {
    await _downloads.delete(downloadKey);
  }

  @override
  void onClose() {
    _savePosition();
    _hideTimer?.cancel();
    _upNextTimer?.cancel();
    _itemsWorker?.dispose();
    _adultModeWorker?.dispose();
    _adultTitlesWorker?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (_downloads.playingKey == downloadKey) {
      _downloads.playingKey = null;
      _downloads.onPlayingDeleted = null;
    }
    player?.removeListener(_onTick);
    player?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    applyRestingOrientation();
    if (shouldReleaseWakelockOnPlayerClose(
        downloadActive: _downloads.isDownloadActive)) {
      WakelockPlus.disable();
    }
    SecureScreen.release();
    super.onClose();
  }
}

/// A no-op caption file for the "subtitles requested but path missing" edge.
class _EmptyCaptions extends ClosedCaptionFile {
  _EmptyCaptions();
  @override
  List<Caption> get captions => const [];
}
