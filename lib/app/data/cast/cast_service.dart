import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_rules.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart'
    show variantLabel;
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart'
    show audioLanguageCode;
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/stream_proxy.dart';
import 'package:suraj_anime/app/utils/adult_hidden.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

export 'package:suraj_anime/app/data/cast/cast_rules.dart';

/// What the watch page hands the TV for one episode.
class CastMedia {
  final NativePlan plan;
  final String title;
  final String series;
  final String episodeLabel;
  final String poster;
  final SkipRange? intro;
  final SkipRange? outro;

  /// The episode's key (its link): the watch page's way of telling whether
  /// what the TV plays is the episode on screen.
  final String episodeKey;

  /// The episode after it as a watch-page target, and its label, for the
  /// Home bar's "Up next" when the TV finishes with no watch page open.
  final String nextPath;
  final String nextLabel;

  /// The title this episode belongs to (its detail path or Sub/Dub id) and
  /// whether its details said it is 18+: what decides if the TV is stopped
  /// when 18+ mode is turned off.
  final String titlePath;
  final bool isAdult;

  const CastMedia({
    required this.plan,
    required this.title,
    required this.series,
    required this.episodeLabel,
    required this.poster,
    required this.episodeKey,
    this.intro,
    this.outro,
    this.nextPath = '',
    this.nextLabel = '',
    this.titlePath = '',
    this.isAdult = false,
  });
}

/// The watch page, while one is open: the remote's episode and server
/// controls go through it, and it hears when the TV finishes an episode.
abstract class CastHost {
  /// Before a TV is connected from this page: true to go ahead (the
  /// episode's cast ad is watched here, while nothing is connected).
  Future<bool> castBeforeConnect();

  /// A session just connected: put the episode on screen onto the TV.
  void castSessionStarted();

  /// The session is over; [at] is where the TV was, to carry on locally.
  void castSessionEnded(Duration at);

  /// The TV played the episode to its end.
  void castEpisodeFinished();

  /// The TV's position, about once a second while it plays.
  void castProgress(Duration position, Duration duration);

  /// The TV could not play what it was given.
  void castLoadFailed(String message);
}

class CastLoadError implements Exception {
  final String message;

  /// The TV was asked and said no, so what it was playing is gone too.
  final bool refused;
  const CastLoadError(this.message, {this.refused = false});
  @override
  String toString() => message;
}

/// Google Cast for the whole app: the devices on the network, the session,
/// and what the TV plays.
///
/// One instance for the app's life ([CastService.to]); never deleted or
/// swapped (the GetX fenix trap). The SDK is started on the first [start],
/// which the first cast button calls, never at launch.
class CastService extends GetxService {
  /// [lanAddress] finds the address the TV reaches this phone on; tests pass
  /// their own.
  CastService({CastPlatform? platform, Future<String?> Function()? lanAddress})
      : _platform = platform ?? MethodChannelCast(),
        _lanAddress = lanAddress ?? findLanAddress;

  final Future<String?> Function() _lanAddress;

  static CastService get to => Get.isRegistered<CastService>()
      ? Get.find<CastService>()
      : Get.put(CastService(), permanent: true);

  final CastPlatform _platform;
  StreamSubscription<Map>? _sub;
  Future<bool>? _starting;

  Worker? _adultModeWorker;
  Worker? _adultTitlesWorker;

  @override
  void onInit() {
    super.onInit();
    final mode = AdultMode.loaded;
    if (mode != null) {
      _adultModeWorker = ever<bool>(mode.enabled, (on) {
        if (!on) unawaited(stopLockedCast());
      });
    }
    // A title can become known as 18+ while its episode is on the TV: the
    // backend's list lands late, or a comment call is refused for it. The
    // watch page closes itself then; the TV has to be told here, because
    // the stream goes on by itself, with or without a watch page open.
    final titles = AdultTitles.loaded;
    if (titles != null) {
      _adultTitlesWorker =
          ever<int>(titles.revision, (_) => unawaited(stopLockedCast()));
    }
  }

  /// An episode of a title that is closed to this viewer (18+, with 18+
  /// mode off) and is on the TV stops there, and the TV leaves the app.
  /// Anything else carries on. Run when the mode is turned off and when the
  /// list of 18+ titles changes. Returns whether a cast was stopped.
  Future<bool> stopLockedCast() async {
    final m = media.value;
    if (m == null || !adultTitleLocked(isAdult: m.isAdult, path: m.titlePath)) {
      return false;
    }
    await disconnect();
    return true;
  }

  final devices = <CastDevice>[].obs;
  final session = CastSessionState.none.obs;
  final deviceName = RxnString();
  final status = CastStatus.empty.obs;
  final media = Rxn<CastMedia>();

  /// True from the load request until the TV reports the media.
  final loading = false.obs;

  /// The stream's video variants (labels in master order); empty when the
  /// stream has one, or is not known yet. [quality] indexes it; null = Auto.
  final qualities = <String>[].obs;

  /// The stream's own audio renditions (a multi-audio master), by name, and
  /// the one the TV was told to start on. Empty for one-audio streams.
  final audios = <String>[].obs;
  final audio = RxnString();
  final quality = RxnInt();

  /// Index into the media's subtitles; null = off.
  final subtitle = RxnInt();

  /// When the TV finishes an episode, start the next one by itself (its
  /// cast ad, if it needs one, is asked on the phone). Off: the up-next card
  /// waits for a tap. Remembered across sessions.
  final autoPlayNext =
      (GetStorage().read<bool>('castAutoPlayNext') ?? true).obs;

  void setAutoPlayNext(bool on) {
    autoPlayNext.value = on;
    GetStorage().write('castAutoPlayNext', on);
  }

  final textScale = 1.1.obs;

  // ── Outside the watch page ────────────────────────────────────────────────

  static const _kLastCast = 'castLast';
  static const _kCastActive = 'castActive';
  static const _kCastDevice = 'castDevice';
  static const _kCastPaid = 'castPaid';

  /// What was last put on the TV (restored at start): the Home bar's
  /// "Resume on TV" after a restart, and its "Up next".
  final lastCast =
      Rxn<LastCast>(LastCast.tryFrom(GetStorage().read<Map>(_kLastCast)));

  /// The TV finished an episode while no watch page was open.
  final finishedOffPage = false.obs;

  /// The Home bar's offer after a restart: the session came back, but not
  /// the stream (it ran through this phone, which restarted).
  ///
  /// Not for an episode of a title that is closed to this viewer now (18+,
  /// with 18+ mode off): the bar would put its poster and name on Home.
  bool get canResume {
    if (!resumeOffer.value || media.value != null) return false;
    followAdultLock();
    final last = lastCast.value;
    return last != null &&
        last.freshAt(DateTime.now()) &&
        !adultTitleLocked(isAdult: last.isAdult, path: last.titlePath);
  }

  /// The app was closed while it was casting: the last cast is offered
  /// back on Home, once. The TV's session does not come back by itself
  /// (the stream went through this phone and stopped with it), so the
  /// offer does not wait for one: taking it reconnects to that TV.
  final resumeOffer = false.obs;
  bool _resumeWanted = false;

  void dismissResume() => resumeOffer.value = false;

  /// The viewer took the offer: the watch page that opens next reconnects
  /// to the TV the last cast was on, and casts from where it stopped.
  void wantResume() {
    resumeOffer.value = false;
    _resumeWanted = true;
  }

  Future<void> _reconnectRemembered() async {
    if (!await start()) return;
    final name = GetStorage().read<String>(_kCastDevice);
    if (name == null || name.isEmpty) return;
    for (var i = 0; i < 24 && !connected; i++) {
      final d = devices.firstWhereOrNull((d) => d.name == name);
      if (d != null) {
        await connectWhenReady(d);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// Whether a session may still be live from before a restart: the SDK is
  /// started at launch only then, never otherwise.
  static bool get mayHaveSession =>
      GetStorage().read<bool>(_kCastActive) ?? false;

  /// The cast ad of [episodeKey] was watched within [kCastMemory].
  bool adPaid(String episodeKey) => freshCastPaid(
          GetStorage().read<Map>(_kCastPaid) ?? const {}, DateTime.now())
      .containsKey(episodeKey);

  void markAdPaid(String episodeKey) {
    final now = DateTime.now();
    final paid =
        freshCastPaid(GetStorage().read<Map>(_kCastPaid) ?? const {}, now);
    paid[episodeKey] = now.millisecondsSinceEpoch;
    GetStorage().write(_kCastPaid, paid);
  }

  /// The TV is playing [episodeKey] through this phone now: a watch page
  /// opening on it takes the cast over instead of loading it again.
  bool isOnTv(String episodeKey) =>
      connected &&
      media.value?.episodeKey == episodeKey &&
      _loadedUrl.isNotEmpty &&
      status.value.contentId == _loadedUrl &&
      status.value.player != CastPlayerState.idle;

  /// Progress of the episode on the TV while no watch page is open: the
  /// Continue watching bar keeps moving. Wired by the app (it owns the
  /// history); null in tests.
  void Function(String episodeKey, Duration position, Duration duration)?
      offPageProgress;

  DateTime _lastSaved = DateTime.fromMillisecondsSinceEpoch(0);

  void _remember(LastCast c, {bool now = false}) {
    lastCast.value = c;
    final t = DateTime.now();
    if (!now && t.difference(_lastSaved) < const Duration(seconds: 10)) {
      return;
    }
    _lastSaved = t;
    GetStorage().write(_kLastCast, c.toJson());
  }

  CastHost? _host;
  StreamProxy? _mediaProxy;
  StreamProxy? _subsProxy;
  String _loadedUrl = '';
  bool _finishedReported = false;

  bool get connected => session.value == CastSessionState.connected;
  bool get available => devices.isNotEmpty || connected;

  void attachHost(CastHost host) {
    _host = host;
    if (_resumeWanted) {
      _resumeWanted = false;
      unawaited(_reconnectRemembered());
    }
  }

  void detachHost(CastHost host) {
    if (identical(_host, host)) _host = null;
  }

  bool get hasHost => _host != null;

  /// The watch page that is casting, while it is open.
  CastHost? get host => _host;

  /// Starts the SDK once; false where there is no Cast (not Android, no Play
  /// services).
  Future<bool> start() => _starting ??= _start();

  Future<bool> _start() async {
    _sub = _platform.events.listen(_onEvent, onError: (_) {});
    final ok = await _platform.init();
    if (ok) unawaited(_platform.refresh());
    if (!ok) GetStorage().write(_kCastActive, false);
    return ok;
  }

  /// At launch, only when casting was on when the app last ran: starts the
  /// SDK, which rejoins a session the TV still holds. If none comes back
  /// soon, casting is taken to be over.
  Future<void> resumeAfterLaunch() async {
    if (!mayHaveSession) return;
    // Offered once: the next launch does not ask again.
    GetStorage().write(_kCastActive, false);
    if (!(lastCast.value?.freshAt(DateTime.now()) ?? false)) return;
    final name = GetStorage().read<String>(_kCastDevice);
    if (name == null || name.isEmpty) return;
    deviceName.value ??= name;
    resumeOffer.value = true;
  }

  void _onEvent(Map e) {
    switch (e['type']) {
      case 'devices':
        devices.assignAll([
          for (final d in (e['devices'] as List? ?? const []))
            if (CastDevice.tryFrom(d) case final device?) device,
        ]);
      case 'session':
        final before = session.value;
        final now = castSessionStateOf(e['state']);
        final name = e['device']?.toString();
        if (name != null && name.isNotEmpty) deviceName.value = name;
        session.value = now;
        // The connecting card comes down when the TV answers, either way.
        if (now == CastSessionState.connected) {
          _connectOver();
        } else if (connectingTo.value != null &&
            before == CastSessionState.connecting &&
            (now == CastSessionState.failed || now == CastSessionState.none)) {
          _connectOver(
              problem: 'Could not connect to ${connectingTo.value}. Check it '
                  'is on and on the same Wi-Fi, then try again.');
        }
        if (now == CastSessionState.connected &&
            before != CastSessionState.connected) {
          GetStorage().write(_kCastActive, true);
          GetStorage().write(_kCastDevice, deviceName.value ?? '');
          resumeOffer.value = false;
          _host?.castSessionStarted();
        }
        if (now == CastSessionState.none || now == CastSessionState.failed) {
          GetStorage().write(_kCastActive, false);
          finishedOffPage.value = false;
        }
        if ((now == CastSessionState.none || now == CastSessionState.failed) &&
            (before == CastSessionState.connected ||
                before == CastSessionState.ending ||
                before == CastSessionState.suspended)) {
          final at = status.value.position;
          unawaited(_reset());
          if (_inAd) {
            // Not the viewer: see duringAd. Reconnected after the ad.
            _droppedInAd = true;
            GetStorage().write(_kCastActive, true);
          } else {
            _host?.castSessionEnded(at);
          }
        }
      case 'status':
        _onStatus(CastStatus.from(e));
    }
  }

  void _onStatus(CastStatus s) {
    status.value = s;
    final mine = s.contentId.isNotEmpty && s.contentId == _loadedUrl;
    if (!mine) return;
    _pickStartAudio(s);
    if (s.player != CastPlayerState.idle &&
        s.player != CastPlayerState.unknown) {
      loading.value = false;
    }
    if (s.playing || s.player == CastPlayerState.paused) {
      final host = _host;
      if (host != null) {
        host.castProgress(s.position, s.duration);
      } else if (media.value case final m?) {
        offPageProgress?.call(m.episodeKey, s.position, s.duration);
      }
      if (lastCast.value case final c?
          when c.episodeKey == media.value?.episodeKey) {
        _remember(c.at(s.position, s.duration, DateTime.now()));
      }
    }
    if (s.finished && !_finishedReported) {
      _finishedReported = true;
      final host = _host;
      if (host != null) {
        host.castEpisodeFinished();
      } else {
        finishedOffPage.value = true;
      }
    }
    if (s.failed && loading.value) {
      loading.value = false;
      _host?.castLoadFailed("The TV couldn't play this server. Try another.");
    }
  }

  Future<void> scan(bool on) async {
    await start();
    on ? await _platform.startScan() : await _platform.stopScan();
  }

  /// Low-power background search for TVs, on while a watch page is open so
  /// the cast button can appear; off when it closes.
  /// Counted: a watch page replacing another opens before the old one
  /// closes, and that close must not switch the search off.
  Future<void> discover(bool on) async {
    _discoverers = (_discoverers + (on ? 1 : -1)).clamp(0, 1 << 20);
    if (!await start()) return;
    await _platform.discover(_discoverers > 0);
  }

  int _discoverers = 0;

  /// The device a connection is being set up for: from the picker's tap
  /// (the episode's cast ad included) until the TV answers. The watch page
  /// stands a "Connecting to …" card over its player meanwhile, so a tap on
  /// a device is never met with nothing.
  final connectingTo = RxnString();

  /// Whether a TV was picked and has not answered yet.
  bool get starting => connectingTo.value != null && !connected;

  /// A TV that never answers must not leave the card up for ever.
  static const connectTimeout = Duration(seconds: 25);
  Timer? _connectTimer;

  /// Why the last connection did not happen, for the viewer; the watch page
  /// shows it once and clears it.
  final connectProblem = RxnString();

  void _connectOver({String? problem}) {
    _connectTimer?.cancel();
    _connectTimer = null;
    connectingTo.value = null;
    if (problem != null) {
      connectProblem.value = problem;
      AppNotice.show(title: 'Cast', message: problem, icon: Icons.cast_rounded);
    }
  }

  Future<void> connect(CastDevice device) async {
    await start();
    connectingTo.value = device.name;
    connectProblem.value = null;
    session.value = CastSessionState.connecting;
    deviceName.value = device.name;
    _deviceId = device.id;
    _connectTimer?.cancel();
    _connectTimer = Timer(connectTimeout, () {
      if (!starting) return;
      final name = connectingTo.value ?? 'the TV';
      if (session.value == CastSessionState.connecting) {
        session.value = CastSessionState.failed;
      }
      _connectOver(
          problem: '$name did not answer. Check it is on and on '
              'the same Wi-Fi, then try again.');
      unawaited(disconnect());
    });
    await _platform.select(device.id);
  }

  /// The device picker's tap: the watch page's go-ahead first (its ad), then
  /// the connection.
  Future<void> connectWhenReady(CastDevice device) async {
    connectingTo.value = device.name;
    connectProblem.value = null;
    final host = _host;
    if (host != null && !await host.castBeforeConnect()) {
      _connectOver();
      return;
    }
    await connect(device);
  }

  /// The viewer gave up waiting on the connecting card.
  Future<void> cancelConnect() async {
    final wasConnecting = session.value == CastSessionState.connecting;
    _connectOver();
    if (wasConnecting) {
      session.value = CastSessionState.none;
      await disconnect();
    }
  }

  String? _deviceId;
  bool _inAd = false;
  bool _droppedInAd = false;

  /// Runs [ad] (an ad on the phone while the TV is connected). Some phones
  /// hand media output back to the phone when its audio starts, and the
  /// Cast SDK then ends the session: that is not the viewer stopping, so the
  /// phone does not take over, and the same TV is reconnected afterwards
  /// (the watch page then puts the episode back where it was).
  Future<T> duringAd<T>(Future<T> Function() ad) async {
    _inAd = true;
    _droppedInAd = false;
    try {
      return await ad();
    } finally {
      _inAd = false;
      if (_droppedInAd) {
        _droppedInAd = false;
        final d = devices.firstWhereOrNull((d) => d.id == _deviceId) ??
            devices.firstWhereOrNull((d) => d.name == deviceName.value);
        if (d != null) unawaited(connect(d));
      }
    }
  }

  /// Stops casting; the TV leaves the app.
  Future<void> disconnect() async {
    try {
      await _platform.end(stopTv: true);
    } catch (_) {}
  }

  /// Counts loads: one that finds a newer number after a wait was overtaken
  /// (or the session ended) and stops there, touching nothing.
  int _loadNo = 0;

  /// The stream the last load asked for, while it is still on its way too.
  String? _target;

  /// The stream the proxies and the quality and audio lists belong to.
  String? _preparedFor;

  /// The quality and audio the TV last accepted for [_preparedFor].
  ({int? quality, String? audio})? _accepted;

  /// Puts [m] on the TV from [startAt]. Throws [CastLoadError] with a
  /// message for the viewer. A load overtaken by a newer one just ends: the
  /// newer one has the TV, and its own caller hears how it went.
  Future<void> load(CastMedia m,
      {Duration startAt = Duration.zero,
      String? subtitlePref,
      double rate = 1.0,
      int? variant,
      String? audioName}) async {
    if (!connected) throw const CastLoadError('Not connected to a TV.');
    final no = ++_loadNo;
    _target = m.plan.url;
    try {
      await _load(m, () => no != _loadNo,
          startAt: startAt,
          subtitlePref: subtitlePref,
          rate: rate,
          variant: variant,
          audioName: audioName);
    } on CastLoadError {
      _target = media.value?.plan.url;
      rethrow;
    }
  }

  Future<void> _load(CastMedia m, bool Function() overtaken,
      {required Duration startAt,
      required String? subtitlePref,
      required double rate,
      required int? variant,
      required String? audioName}) async {
    final lan = await _lanAddress();
    if (overtaken()) return;
    if (lan == null) {
      throw const CastLoadError(
          'Connect the phone to the same Wi-Fi as the TV to cast.');
    }
    final sameMedia = _preparedFor == m.plan.url;
    if (!sameMedia) {
      await _closeProxies();
      qualities.clear();
      audios.clear();
      audio.value = null;
      quality.value = null;
      subtitle.value = castSubtitleIndex(m.plan.subtitles, subtitlePref);
      if (overtaken()) return;
    }
    // Held here, not read back from the fields: a newer load may close and
    // clear those during any wait below.
    var mediaProxy = _mediaProxy;
    var subsProxy = _subsProxy;
    try {
      if (mediaProxy == null) {
        mediaProxy = await StreamProxy.start(m.plan.headers, lanAddress: lan);
        if (overtaken()) {
          unawaited(mediaProxy.close());
          return;
        }
        _mediaProxy = mediaProxy;
      }
      // Subtitles are fetched without the stream's headers, as the phone's
      // own player does: they must not leak to another host.
      if (subsProxy == null) {
        subsProxy = await StreamProxy.start(const {}, lanAddress: lan);
        if (overtaken()) {
          unawaited(subsProxy.close());
          return;
        }
        _subsProxy = subsProxy;
      }
    } catch (e) {
      if (overtaken()) return;
      throw const CastLoadError(
          "Couldn't start casting on this network. Check the Wi-Fi.");
    }
    final upstream = Uri.parse(m.plan.url);
    // The master first: its qualities, and which audio the TV must start on
    // (the receiver plays the master's default rendition and cannot switch).
    if (!sameMedia) {
      await _readMaster(upstream);
      if (overtaken()) return;
      _preparedFor = m.plan.url;
    }
    if (audioName != null) audio.value = audioName;
    final url = mediaProxy
        .urlFor(upstream, variant: variant, audio: audio.value)
        .toString();
    final subs = [
      for (final t in m.plan.subtitles)
        {
          'url': subsProxy.urlFor(Uri.parse(t.url)).toString(),
          'lang': _langCode(t.lang),
          'label': t.lang.isEmpty ? 'Subtitles' : t.lang,
        },
    ];
    media.value = m;
    loading.value = true;
    _finishedReported = false;
    finishedOffPage.value = false;
    _remember(
        LastCast(
          episodeKey: m.episodeKey,
          series: m.series,
          episodeLabel: m.episodeLabel,
          poster: m.poster,
          position: startAt,
          duration: lastCast.value?.episodeKey == m.episodeKey
              ? lastCast.value!.duration
              : Duration.zero,
          savedAt: DateTime.now(),
          nextPath: m.nextPath,
          nextLabel: m.nextLabel,
          titlePath: m.titlePath,
          isAdult: m.isAdult,
        ),
        now: true);
    _loadedUrl = url;
    final sub = subtitle.value;
    try {
      await _platform.load({
        'url': url,
        'hls': true,
        'title': m.episodeLabel.isEmpty ? m.title : m.episodeLabel,
        'series': m.series,
        'subtitle': m.series,
        'poster': m.poster,
        'startMs': startAt.inMilliseconds,
        'rate': rate,
        'subtitles': subs,
        'activeSubtitle': sub == null ? 0 : sub + 1,
        'textScale': textScale.value,
      });
    } catch (e) {
      // The TV also answers "no" to a load that a newer one replaced.
      if (overtaken()) return;
      loading.value = false;
      throw const CastLoadError(
          "The TV couldn't play this server. Try another server.",
          refused: true);
    }
    if (overtaken()) return;
    _accepted = (quality: variant, audio: audio.value);
    unawaited(_platform.setTextScale(textScale.value).catchError((_) {}));
  }

  /// Another of the stream's audio renditions: the TV reloads the episode at
  /// the current position with that one as the default. A pick by hand is the
  /// viewer's for the session, as in the phone's player.
  Future<void> setAudio(String name) async {
    final m = media.value;
    if (m == null || _target != m.plan.url || audio.value == name) return;
    noteViewerAudioPick(AudioPick(language: _audioLang[name], label: name));
    // Now, not once the load gets there: a quality picked meanwhile must
    // take this audio along.
    audio.value = name;
    await _reload(m, name);
  }

  /// Reloads [m] where it is with the quality and audio now picked. Refused,
  /// the TV goes back to what it last played and the viewer is told; [what]
  /// names the pick. Never throws: the pickers do not wait for it.
  Future<void> _reload(CastMedia m, String what) async {
    final at = status.value.position;
    final rate = status.value.rate;
    Future<void> send() => load(m,
        startAt: at,
        rate: rate,
        variant: quality.value,
        audioName: audio.value);
    try {
      await send();
    } on CastLoadError catch (e) {
      final back = _accepted;
      if (back != null) {
        quality.value = back.quality;
        audio.value = back.audio;
      }
      AppNotice.show(
        title: 'Cast',
        message: e.refused ? "The TV couldn't switch to $what." : e.message,
        icon: Icons.cast_rounded,
      );
      if (!e.refused || back == null) return;
      try {
        await send();
      } on CastLoadError catch (e) {
        AppNotice.show(
            title: 'Cast', message: e.message, icon: Icons.cast_rounded);
      }
    }
  }

  final _audioLang = <String, String?>{};

  Future<void> _readMaster(Uri upstream) async {
    final proxy = _mediaProxy;
    if (proxy == null) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.getUrl(proxy.urlFor(upstream));
      final res = await req.close().timeout(const Duration(seconds: 6));
      final text = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 6));
      final master = HlsMaster.parse(text, upstream);
      if (!identical(proxy, _mediaProxy)) return;
      qualities.assignAll(master.variants.length > 1
          ? master.variants.map(variantLabel).toList()
          : const []);
      _audioLang
        ..clear()
        ..addEntries(master.audios
            .map((a) => MapEntry(a.name, audioLanguageCode(a.lang))));
      audios.assignAll(master.audios.length > 1
          ? master.audios.map((a) => a.name)
          : const []);
      final start = pickStartAudio(
        [
          for (final a in master.audios)
            AudioChoice(
                id: a.name, label: a.name, language: audioLanguageCode(a.lang)),
        ],
        sessionPick: sessionAudioPick,
        preferredLanguage: preferredAudioLanguage,
        hindiFirst: hindiAudioFirst,
      );
      audio.value = audios.isEmpty ? null : (start?.id ?? audios.first);
    } catch (e) {
      debugPrint('Cast: no quality list ($e)');
    } finally {
      client.close(force: true);
    }
  }

  static String _langCode(String lang) {
    final l = lang.toLowerCase();
    if (l.startsWith('english') || l == 'en' || l == 'eng') return 'en';
    if (l.startsWith('hindi')) return 'hi';
    if (l.startsWith('japanese')) return 'ja';
    if (l.startsWith('spanish')) return 'es';
    if (l.startsWith('portuguese')) return 'pt';
    if (l.startsWith('french')) return 'fr';
    if (l.startsWith('arabic')) return 'ar';
    return l.length == 2 ? l : 'und';
  }

  // ── Remote controls ───────────────────────────────────────────────────────

  Future<void> togglePlay() async {
    final s = status.value;
    s.playing ? await _safe(_platform.pause) : await _safe(_platform.play);
  }

  Future<void> seekTo(Duration to) async {
    final d = status.value.duration;
    var t = to < Duration.zero ? Duration.zero : to;
    if (d > Duration.zero && t > d) t = d;
    status.value = CastStatus(
      player: status.value.player,
      idleReason: status.value.idleReason,
      contentId: status.value.contentId,
      position: t,
      duration: d,
      rate: status.value.rate,
      volume: status.value.volume,
      muted: status.value.muted,
      tracks: status.value.tracks,
      active: status.value.active,
    );
    await _safe(() => _platform.seek(t));
  }

  Future<void> seekBy(Duration by) => seekTo(status.value.position + by);

  Future<void> setVolume(double v) =>
      _safe(() => _platform.setVolume(v.clamp(0.0, 1.0)));

  Future<void> setRate(double r) => _safe(() => _platform.setRate(r));

  Future<void> setTextScale(double scale) async {
    textScale.value = scale;
    await _safe(() => _platform.setTextScale(scale));
  }

  /// Subtitles: [index] into the media's subtitles, or null for off. Keeps
  /// the audio track the TV is on.
  Future<void> setSubtitle(int? index) async {
    subtitle.value = index;
    await _applyTracks();
  }

  /// One of the stream's own audio tracks (as the TV lists them). A pick by
  /// hand is the viewer's for the session, as in the phone's player.
  Future<void> setAudioTrack(int trackId) {
    final t = status.value.audioTracks.firstWhereOrNull((t) => t.id == trackId);
    if (t != null) {
      noteViewerAudioPick(
          AudioPick(language: audioLanguageCode(t.lang), label: t.label));
    }
    return _applyTracks(audio: trackId);
  }

  /// The stream the audio start was decided for (once per load).
  String? _audioPickedFor;

  /// The TV starts on the stream's default audio (often Japanese on a
  /// multi-audio Hindi stream); the phone's player asks for the track by the
  /// app's audio order ([pickStartAudio]). Do the same once the TV lists the
  /// tracks.
  void _pickStartAudio(CastStatus s) {
    final tracks = s.audioTracks;
    if (_audioPickedFor == _loadedUrl || tracks.length < 2) return;
    _audioPickedFor = _loadedUrl;
    final want = pickStartAudio(
      [
        for (final t in tracks)
          AudioChoice(
              id: '${t.id}',
              label: t.label,
              language: audioLanguageCode(t.lang)),
      ],
      sessionPick: sessionAudioPick,
      preferredLanguage: preferredAudioLanguage,
      hindiFirst: hindiAudioFirst,
    );
    final id = int.tryParse(want?.id ?? '');
    if (id == null || s.active.contains(id)) return;
    unawaited(_applyTracks(audio: id));
  }

  Future<void> _applyTracks({int? audio}) async {
    final s = status.value;
    final textIds = s.textTracks.map((t) => t.id).toSet();
    final audioIds = s.audioTracks.map((t) => t.id).toSet();
    final keepAudio =
        audio ?? s.active.firstWhereOrNull((id) => audioIds.contains(id));
    final sub = subtitle.value;
    final ids = <int>[
      if (keepAudio != null) keepAudio,
      if (sub != null && textIds.contains(sub + 1)) sub + 1,
    ];
    await _safe(() => _platform.setTracks(ids));
  }

  /// A fixed quality ([index] into [qualities]) or Auto (null): the TV
  /// reloads the episode at the current position with that variant only.
  Future<void> setQuality(int? index) async {
    final m = media.value;
    if (m == null || _target != m.plan.url || quality.value == index) return;
    quality.value = index;
    await _reload(
        m, index == null ? 'Auto' : qualities.elementAtOrNull(index) ?? 'that');
  }

  Future<void> _safe(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      debugPrint('Cast: $e');
    }
  }

  Future<void> _closeProxies() async {
    final m = _mediaProxy, s = _subsProxy;
    _mediaProxy = null;
    _subsProxy = null;
    _preparedFor = null;
    _accepted = null;
    await m?.close();
    await s?.close();
  }

  Future<void> _reset() async {
    // A load still on its way has no session to go to.
    _loadNo++;
    _target = null;
    media.value = null;
    loading.value = false;
    _loadedUrl = '';
    qualities.clear();
    audios.clear();
    audio.value = null;
    quality.value = null;
    status.value = CastStatus.empty;
    await _closeProxies();
  }

  @override
  void onClose() {
    _adultModeWorker?.dispose();
    _adultTitlesWorker?.dispose();
    _sub?.cancel();
    unawaited(_closeProxies());
    super.onClose();
  }
}
