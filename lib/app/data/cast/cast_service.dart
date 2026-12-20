import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_rules.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart'
    show variantLabel;
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/stream_proxy.dart';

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

  const CastMedia({
    required this.plan,
    required this.title,
    required this.series,
    required this.episodeLabel,
    required this.poster,
    required this.episodeKey,
    this.intro,
    this.outro,
  });
}

/// The watch page, while one is open: the remote's episode and server
/// controls go through it, and it hears when the TV finishes an episode.
abstract class CastHost {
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
  const CastLoadError(this.message);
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
  CastService({CastPlatform? platform})
      : _platform = platform ?? MethodChannelCast();

  static CastService get to => Get.isRegistered<CastService>()
      ? Get.find<CastService>()
      : Get.put(CastService(), permanent: true);

  final CastPlatform _platform;
  StreamSubscription<Map>? _sub;
  Future<bool>? _starting;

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

  CastHost? _host;
  StreamProxy? _mediaProxy;
  StreamProxy? _subsProxy;
  String _loadedUrl = '';
  bool _finishedReported = false;

  bool get connected => session.value == CastSessionState.connected;
  bool get available => devices.isNotEmpty || connected;

  void attachHost(CastHost host) => _host = host;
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
    return ok;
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
        if (now == CastSessionState.connected &&
            before != CastSessionState.connected) {
          _host?.castSessionStarted();
        }
        if ((now == CastSessionState.none || now == CastSessionState.failed) &&
            (before == CastSessionState.connected ||
                before == CastSessionState.ending ||
                before == CastSessionState.suspended)) {
          final at = status.value.position;
          unawaited(_reset());
          _host?.castSessionEnded(at);
        }
      case 'status':
        _onStatus(CastStatus.from(e));
    }
  }

  void _onStatus(CastStatus s) {
    status.value = s;
    final mine = s.contentId.isNotEmpty && s.contentId == _loadedUrl;
    if (!mine) return;
    if (s.player != CastPlayerState.idle &&
        s.player != CastPlayerState.unknown) {
      loading.value = false;
    }
    if (s.playing || s.player == CastPlayerState.paused) {
      _host?.castProgress(s.position, s.duration);
    }
    if (s.finished && !_finishedReported) {
      _finishedReported = true;
      _host?.castEpisodeFinished();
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

  Future<void> connect(CastDevice device) async {
    await start();
    session.value = CastSessionState.connecting;
    deviceName.value = device.name;
    await _platform.select(device.id);
  }

  /// Stops casting; the TV leaves the app.
  Future<void> disconnect() async {
    try {
      await _platform.end(stopTv: true);
    } catch (_) {}
  }

  /// Puts [m] on the TV from [startAt]. Throws [CastLoadError] with a
  /// message for the viewer.
  Future<void> load(CastMedia m,
      {Duration startAt = Duration.zero,
      String? subtitlePref,
      double rate = 1.0,
      int? variant}) async {
    if (!connected) throw const CastLoadError('Not connected to a TV.');
    final lan = await findLanAddress();
    if (lan == null) {
      throw const CastLoadError(
          'Connect the phone to the same Wi-Fi as the TV to cast.');
    }
    final sameMedia = media.value?.plan.url == m.plan.url;
    if (!sameMedia) {
      await _closeProxies();
      qualities.clear();
      quality.value = null;
      subtitle.value = castSubtitleIndex(m.plan.subtitles, subtitlePref);
    }
    try {
      _mediaProxy ??= await StreamProxy.start(m.plan.headers, lanAddress: lan);
      // Subtitles are fetched without the stream's headers, as the phone's
      // own player does: they must not leak to another host.
      _subsProxy ??= await StreamProxy.start(const {}, lanAddress: lan);
    } catch (e) {
      throw const CastLoadError(
          "Couldn't start casting on this network. Check the Wi-Fi.");
    }
    final upstream = Uri.parse(m.plan.url);
    final url = _mediaProxy!.urlFor(upstream, variant: variant).toString();
    final subs = [
      for (final t in m.plan.subtitles)
        {
          'url': _subsProxy!.urlFor(Uri.parse(t.url)).toString(),
          'lang': _langCode(t.lang),
          'label': t.lang.isEmpty ? 'Subtitles' : t.lang,
        },
    ];
    media.value = m;
    loading.value = true;
    _finishedReported = false;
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
      });
    } catch (e) {
      loading.value = false;
      throw const CastLoadError(
          "The TV couldn't play this server. Try another server.");
    }
    unawaited(_platform.setTextScale(textScale.value).catchError((_) {}));
    if (!sameMedia) unawaited(_readQualities(upstream));
  }

  Future<void> _readQualities(Uri upstream) async {
    final proxy = _mediaProxy;
    if (proxy == null) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(proxy.urlFor(upstream));
      final res = await req.close().timeout(const Duration(seconds: 12));
      final text = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
      final master = HlsMaster.parse(text, upstream);
      if (!identical(proxy, _mediaProxy)) return;
      qualities.assignAll(master.variants.length > 1
          ? master.variants.map(variantLabel).toList()
          : const []);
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

  /// One of the stream's own audio tracks (as the TV lists them).
  Future<void> setAudioTrack(int trackId) => _applyTracks(audio: trackId);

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
    if (m == null || quality.value == index) return;
    quality.value = index;
    await load(m,
        startAt: status.value.position,
        rate: status.value.rate,
        variant: index);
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
    await m?.close();
    await s?.close();
  }

  Future<void> _reset() async {
    media.value = null;
    loading.value = false;
    _loadedUrl = '';
    qualities.clear();
    quality.value = null;
    status.value = CastStatus.empty;
    await _closeProxies();
  }

  @override
  void onClose() {
    _sub?.cancel();
    unawaited(_closeProxies());
    super.onClose();
  }
}
