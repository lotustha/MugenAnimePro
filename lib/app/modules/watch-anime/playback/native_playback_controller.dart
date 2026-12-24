import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_page.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/data/offline/offline_captions.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:video_player/video_player.dart';

import 'audio_track_picker.dart';
import 'playback_resolver.dart';
import 'playback_surface.dart';
import 'player_format.dart';
import 'stream_proxy.dart';

/// Shown when the native player gives up and the episode moves to the web
/// player. Copy fixed by the native-player spec.
const kNativeFallbackNotice =
    "Playing in the web player — this server's stream didn't load";

/// "Switch to built-in player" could not reach the server's stream host: the
/// web player plays on while it is asked again.
const kNativeRetryingNotice =
    "Couldn't reach the built-in player's stream — trying again";

/// Runs [action] once the next frame has been drawn. A disposed
/// [VideoPlayerController] must not be painted, and the frame that drops its
/// [VideoPlayer] from the tree is still built against it. Tests replace this
/// to run [action] at once.
@visibleForTesting
void Function(VoidCallback action) afterNextFrame = (action) {
  SchedulerBinding.instance
    ..addPostFrameCallback((_) => action())
    ..scheduleFrame();
};

/// How long a native load may go without its first frame before the episode
/// falls back to the web player.
const kFirstFrameTimeout = Duration(seconds: 8);

/// How long binding the loopback stream proxy may take before the stream is
/// played from its own URL instead. Binding is local and takes milliseconds.
const kProxyStartTimeout = Duration(seconds: 2);

const kQualityAuto = 'Auto';

const kPlaybackSpeeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// How long to wait before each background lookup for a web plan whose
/// stream lookup never reached the host ([WebPlan.nativeRetryable]): the
/// first wait runs from the plan being shown, each later one from the answer
/// to the attempt before. Five attempts, then the web player keeps the
/// episode.
const kNativeRetryDelays = <Duration>[
  Duration(seconds: 3),
  Duration(seconds: 6),
  Duration(seconds: 12),
  Duration(seconds: 20),
  Duration(seconds: 30),
];

/// The watch page entry points the native player reports into -- the same
/// ones the web player's JavaScript bridge calls -- plus [onFailed], which
/// asks for the web player.
class NativePlaybackHost {
  const NativePlaybackHost({
    required this.updateWatchProgress,
    required this.onPlaybackStateChanged,
    required this.onEpisodeFinished,
    required this.autoSkip,
    required this.noteAutoSkipped,
    required this.onFailed,
  });

  final void Function(double fraction, {double? positionSeconds})
      updateWatchProgress;
  final void Function(bool paused) onPlaybackStateChanged;
  final void Function() onEpisodeFinished;
  final bool Function() autoSkip;
  final void Function(String label) noteAutoSkipped;
  final void Function() onFailed;
}

/// How the video fills the player box.
enum VideoFit {
  fit('Fit', BoxFit.contain),
  fill('Fill', BoxFit.fill),
  zoom('Zoom', BoxFit.cover);

  const VideoFit(this.label, this.boxFit);
  final String label;
  final BoxFit boxFit;
}

/// Subtitle text size.
enum SubtitleSize {
  small('Small', 14),
  medium('Medium', 17),
  large('Large', 21);

  const SubtitleSize(this.label, this.fontSize);
  final String label;
  final double fontSize;
}

/// One audio track of the stream on screen.
///
/// [id] is the platform's id. It only means something to the video
/// controller it was read from: a reload hands out new ones. [label] is
/// [audioTrackLabel]'s, [language] [audioLanguageCode]'s (null when the track
/// does not say).
class PlayerAudioTrack extends AudioChoice {
  const PlayerAudioTrack(
      {required super.id, required super.label, super.language});
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// The viewer's subtitle / speed / fit choices, kept across episodes, and the
/// quality to start on.
///
/// Quality is NOT kept across launches or episodes: every video starts on
/// Auto. The watch page hands in [quality] only for a pick the viewer made
/// in the episode on screen (a server switch or a player switch keeps it).
class NativePlayerPrefs {
  NativePlayerPrefs({
    this.quality = kQualityAuto,
    this.subtitle,
    this.speed = 1.0,
    this.fit = VideoFit.fit,
    this.subtitleSize = SubtitleSize.medium,
    this.subtitleBackground = false,
    this.audioLanguage,
  });

  /// `Auto` or a label such as `720p`: what this player starts on. Never
  /// loaded from storage ([load] always gives Auto).
  String quality;

  /// A track's `lang`, `off`, or null for "English when there is one".
  String? subtitle;

  double speed;

  VideoFit fit;
  SubtitleSize subtitleSize;

  /// The black box behind captions. Off unless the viewer turns it on: bare
  /// white text with a black outline is the default look.
  bool subtitleBackground;

  /// The audio language the viewer last picked, as [audioLanguageCode] spells
  /// it (`hi`); null until they pick one. Every stream that has it plays it.
  String? audioLanguage;

  static const _kFit = 'nativePlayerFit';
  static const _kSubtitleSize = 'nativePlayerSubtitleSize';
  static const _kSubtitleBg = 'nativePlayerSubtitleBox';

  /// Where the box was saved while it was on by default. Every save wrote
  /// `true` there whether or not the viewer had chosen it, so it is not read:
  /// everyone starts without the box, and [save] drops the key.
  static const _kOldSubtitleBg = 'nativePlayerSubtitleBg';

  /// Where a fixed quality used to be remembered across episodes. No longer
  /// read; [save] drops it.
  static const _kOldQuality = 'nativePlayerQuality';
  static const _kSubtitle = 'nativePlayerSubtitle';
  static const _kSpeed = 'nativePlayerSpeed';
  static const _kAudioLanguage = 'nativePlayerAudioLanguage';

  static NativePlayerPrefs load(GetStorage box) {
    final speed = box.read(_kSpeed);
    return NativePlayerPrefs(
      // Every video starts on Auto: a fixed quality saved by an older
      // version is ignored.
      quality: kQualityAuto,
      subtitle: box.read(_kSubtitle) as String?,
      speed: speed is num && kPlaybackSpeeds.contains(speed.toDouble())
          ? speed.toDouble()
          : 1.0,
      fit: _enumByName(VideoFit.values, box.read(_kFit), VideoFit.fit),
      subtitleSize: _enumByName(
          SubtitleSize.values, box.read(_kSubtitleSize), SubtitleSize.medium),
      subtitleBackground: box.read(_kSubtitleBg) == true,
      audioLanguage:
          audioLanguageCode(_stringOrNull(box.read(_kAudioLanguage))),
    );
  }

  static String? _stringOrNull(Object? value) => value is String ? value : null;

  void save(GetStorage box) {
    if (box.hasData(_kOldQuality)) box.remove(_kOldQuality);
    if (subtitle == null) {
      box.remove(_kSubtitle);
    } else {
      box.write(_kSubtitle, subtitle);
    }
    box.write(_kSpeed, speed);
    box.write(_kFit, fit.name);
    box.write(_kSubtitleSize, subtitleSize.name);
    box.write(_kSubtitleBg, subtitleBackground);
    if (box.hasData(_kOldSubtitleBg)) box.remove(_kOldSubtitleBg);
    if (audioLanguage == null) {
      box.remove(_kAudioLanguage);
    } else {
      box.write(_kAudioLanguage, audioLanguage);
    }
  }
}

/// Fetches a text resource (a playlist or a VTT file) with [headers].
typedef TextFetcher = Future<String> Function(
    Uri url, Map<String, String> headers);

final Dio _textDio = Dio(BaseOptions(
  connectTimeout: const Duration(seconds: 8),
  receiveTimeout: const Duration(seconds: 8),
  responseType: ResponseType.plain,
));

Future<String> _fetchText(Uri url, Map<String, String> headers) async {
  final res = await _textDio.getUri<String>(url,
      options: Options(headers: headers, responseType: ResponseType.plain));
  return res.data ?? '';
}

/// Forwards app lifecycle changes to the native player's watchdog.
class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver(this.onChange);
  final void Function(AppLifecycleState state) onChange;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onChange(state);
}

/// One request to the player for an audio track, until it is answered.
class _AudioAsk {
  _AudioAsk(this.track, {this.byViewer = false});
  final PlayerAudioTrack track;

  /// The viewer picked it (not Hindi-first, not a saved language): once the
  /// player takes it, it is the session's pick ([noteViewerAudioPick]).
  final bool byViewer;
}

class _NoCaptions extends ClosedCaptionFile {
  @override
  List<Caption> get captions => const [];
}

/// One episode in the native player: wraps the current
/// [VideoPlayerController] (replaced on a quality switch) and reports into the
/// watch page through [host].
class NativePlaybackController implements PlaybackSurface {
  NativePlaybackController({
    required this.plan,
    required this.host,
    this.intro,
    this.outro,
    this.startAt = 0,
    NativePlayerPrefs? prefs,
    this.onPrefsChanged,
    TextFetcher? fetchText,
    StreamProxyStarter? startProxy,
    this.firstFrameTimeout = kFirstFrameTimeout,
  })  : prefs = prefs ?? NativePlayerPrefs(),
        _fetch = fetchText ?? _fetchText,
        _startProxy = startProxy ?? StreamProxy.start {
    speed.value = this.prefs.speed;
    fit.value = this.prefs.fit;
    subtitleSize.value = this.prefs.subtitleSize;
    subtitleBackground.value = this.prefs.subtitleBackground;
  }

  final NativePlan plan;
  final NativePlaybackHost host;
  final SkipRange? intro;
  final SkipRange? outro;

  /// Where to start, in seconds (the watch page's current playhead).
  final int startAt;
  final NativePlayerPrefs prefs;
  final void Function(NativePlayerPrefs prefs)? onPrefsChanged;
  final Duration firstFrameTimeout;
  final TextFetcher _fetch;
  final StreamProxyStarter _startProxy;

  /// The loopback proxy a [NativePlan.viaProxy] plan plays through; null for
  /// any other plan, until it has started, and when it could not start.
  StreamProxy? _proxy;

  /// What the player is given, and what the master is fetched from, with
  /// [_sourceHeaders]: the plan's own URL and headers, or once [_proxy] is up
  /// its local URL for the plan's URL and no headers (the proxy sends the
  /// plan's headers upstream itself).
  late Uri _source = Uri.parse(plan.url);
  late Map<String, String> _sourceHeaders = plan.headers;

  /// The video controller on screen; replaced on a quality switch.
  final player = Rxn<VideoPlayerController>();

  /// `Auto` plus each variant of the master playlist; empty until parsed, and
  /// stays empty when the master cannot offer a switch that keeps the sound.
  final qualities = <String>[].obs;
  final quality = kQualityAuto.obs;

  /// The chosen subtitle track's `lang`; null is off.
  final subtitle = RxnString();
  final speed = 1.0.obs;

  final fit = VideoFit.fit.obs;
  final subtitleSize = SubtitleSize.medium.obs;
  final subtitleBackground = false.obs;

  /// The stream's audio tracks when there are two or more to choose from,
  /// else empty. Read again on every load: a quality switch is a new player.
  final audioTracks = <PlayerAudioTrack>[].obs;

  /// The id of the one of [audioTracks] that is playing, or that the player
  /// has been asked for and has not answered yet; null with no choice.
  final audioTrack = RxnString();

  /// The label of the track that is playing; null with no choice.
  String? get audioLabel =>
      audioTracks.firstWhereOrNull((t) => t.id == audioTrack.value)?.label;

  /// The track that is playing (or asked for); null with no choice.
  PlayerAudioTrack? get audioChoice =>
      audioTracks.firstWhereOrNull((t) => t.id == audioTrack.value);

  /// What Auto is drawing at now, as one of [qualities]' labels when one is
  /// close (`720p`), else the frame's own height; null before the first
  /// frame size is known. For the picker's `Auto (720p)`.
  String? get playingQualityLabel {
    final v = _value;
    if (v == null || !v.isInitialized) return null;
    return qualityLabelForHeight(v.size.height, qualities);
  }

  /// Brightness a fullscreen swipe set; survives quality reloads (the gesture
  /// widget is rebuilt) and is dropped on leaving fullscreen.
  double? swipeBrightness;

  /// Controls locked against touches; not persisted.
  final locked = false.obs;

  /// The 2x hold is active.
  final boosting = false.obs;

  /// A settings sheet is open over the player.
  final sheetOpen = false.obs;

  /// `Skip intro` / `Skip outro` while the playhead is inside one, else null.
  final skipLabel = RxnString();

  List<SubtitleTrack> get subtitleTracks => plan.subtitles;

  /// What each quality label plays: the variant's own playlist, or for a
  /// master with separate audio an inline master cut down to that variant.
  final Map<String, Uri> _variantUris = {};
  final Map<String, Future<ClosedCaptionFile>> _captions = {};
  final Set<SkipRange> _autoSkipped = {};

  /// The track this episode is meant to play: the viewer's latest pick (or
  /// the one their saved language found), unless the player refused it. A
  /// reload looks for it again among the new player's tracks, ahead of the
  /// saved language.
  PlayerAudioTrack? _pickedAudio;

  /// The last of those a player took: what [_pickedAudio] goes back to when
  /// a later one is refused.
  PlayerAudioTrack? _acceptedAudio;

  /// The id of the track the player on screen is known to be playing: its
  /// own choice when its tracks were read, then each request it took.
  /// [audioTrack] runs ahead of it while a request is unanswered.
  String? _audioPlaying;

  /// What the player on screen has been asked for and has not answered,
  /// oldest first. A reload empties it, and so does [dispose]: an answer
  /// from a player that is gone changes nothing.
  final List<_AudioAsk> _audioAsks = [];

  /// The player [audioTracks] were read from. Their ids mean nothing to any
  /// other.
  VideoPlayerController? _audioTracksOf;

  Timer? _ticker;
  Timer? _watchdog;

  /// The app is not in the foreground: ExoPlayer cannot draw a frame, so the
  /// first-frame watchdog is held and re-armed with a fresh window on resume.
  bool _backgrounded = false;
  bool _watchdogHeld = false;
  _LifecycleObserver? _lifecycle;
  int _generation = 0;
  bool _disposed = false;
  bool _failed = false;
  bool _firstFrame = false;

  /// A fixed quality hit an error before it drew anything and the master is
  /// being tried in its place. Whether the saved quality was at fault is only
  /// known once the master plays: then it is forgotten. If the master does
  /// not play either, it was the stream, and the choice is kept.
  bool _forgetQualityOnceMasterPlays = false;
  bool _pauseRequested = false;
  bool _completedSeen = false;
  bool _reporting = false;
  bool? _lastPaused;

  /// The first-frame mark: where the playhead rests while nothing has been
  /// drawn. The first frame is the playhead passing it. A load starts it at
  /// its own position and every seek before the first frame moves it
  /// ([_seek]).
  Duration _loadedAt = Duration.zero;

  /// How many seeks have been sent to a player; see [_seek].
  int _seeks = 0;
  int? _pendingSeek;
  late int _lastSeconds = startAt;

  /// The last playhead this player actually played at (or [startAt] before
  /// its first frame). Survives an error, which wipes [playheadSeconds].
  int get lastPlayedSeconds => _lastSeconds;

  VideoPlayerValue? get _value => player.value?.value;

  bool get _initialized => _value?.isInitialized ?? false;

  /// Starts the episode: master URL, or what the remembered quality plays.
  /// Either way the first frame is due [firstFrameTimeout] from here.
  Future<void> start() async {
    final state = WidgetsBinding.instance.lifecycleState;
    _backgrounded = state != null && state != AppLifecycleState.resumed;
    _lifecycle = _LifecycleObserver(_onLifecycle);
    WidgetsBinding.instance.addObserver(_lifecycle!);
    _pickInitialSubtitle();
    if (plan.viaProxy) {
      await _openProxy();
      if (_disposed) return;
    }
    Uri uri = _source;
    if (prefs.quality != kQualityAuto) {
      // Only then is the master needed before the first frame. Fetching it
      // is part of the wait: the load below does not get a window of its own.
      _armWatchdog();
      await _loadQualities();
      if (_disposed || _failed) return;
      final variant = _variantUris[prefs.quality];
      if (variant != null) {
        uri = variant;
        quality.value = prefs.quality;
      }
    } else {
      unawaited(_loadQualities());
    }
    await _load(uri,
        at: Duration(seconds: startAt),
        play: true,
        rearm: prefs.quality == kQualityAuto);
  }

  /// Starts the proxy for a [NativePlan.viaProxy] plan and points the player
  /// at it. Bounded, and never fatal: a proxy that cannot bind, or has not
  /// within [kProxyStartTimeout], leaves the stream playing from its own URL.
  Future<void> _openProxy() async {
    final starting = Future.sync(() => _startProxy(plan.headers));
    final StreamProxy proxy;
    try {
      proxy = await starting.timeout(kProxyStartTimeout);
    } on TimeoutException {
      // Not waited for any longer; closed if it still comes up.
      unawaited(
          starting.then<void>((tardy) => tardy.close(), onError: (_) {}));
      return;
    } catch (_) {
      return;
    }
    if (_disposed) {
      unawaited(proxy.close());
      return;
    }
    _proxy = proxy;
    _source = proxy.urlFor(Uri.parse(plan.url));
    _sourceHeaders = const {};
  }

  Future<void> _loadQualities() async {
    try {
      // Under the proxy this is the rewritten master: every URI in it, and so
      // in a one-variant copy cut from it, is already a proxy URL.
      final base = _source;
      final text = await _fetch(base, _sourceHeaders);
      final master = HlsMaster.parse(text, base);
      if (master.variants.length < 2) return;
      // Separate audio renditions (every Hindi stream) mean video-only
      // variants: a variant's own playlist would play without sound.
      final separateAudio = master.audios.isNotEmpty;
      // Only ExoPlayer is known to take a playlist inline; elsewhere such a
      // master only ever plays as Auto.
      if (separateAudio && defaultTargetPlatform != TargetPlatform.android) {
        return;
      }
      final ranked = [...master.variants]..sort((a, b) =>
          _height(b).compareTo(_height(a)) != 0
              ? _height(b).compareTo(_height(a))
              : b.bandwidth.compareTo(a.bandwidth));
      for (final v in ranked) {
        final label = _label(v);
        if (_variantUris.containsKey(label)) continue;
        final plays = separateAudio ? _inlineMaster(text, base, v) : v.uri;
        if (plays != null) _variantUris[label] = plays;
      }
      if (_disposed || _variantUris.isEmpty) return;
      qualities.assignAll([kQualityAuto, ..._variantUris.keys]);
    } catch (_) {
      // No menu, playback unaffected.
    }
  }

  /// [variant] of a master with separate audio, as something that plays with
  /// sound: the master cut down to it, still naming every audio rendition,
  /// as a `data:` URI. ExoPlayer reads the playlist from the URI itself and
  /// fetches the variant and audio playlists it names with [_sourceHeaders]
  /// (under the proxy they are proxy URLs already, fetched with none).
  static Uri? _inlineMaster(String masterText, Uri base, HlsVariant variant) {
    final cut = singleVariantMaster(masterText, base, variant.uri);
    if (cut == null) return null;
    return Uri.dataFromString(cut,
        mimeType: 'application/vnd.apple.mpegurl',
        encoding: utf8,
        base64: true);
  }

  static int _height(HlsVariant v) {
    final r = v.resolution;
    if (r == null) return 0;
    final parts = r.toLowerCase().split('x');
    return parts.length == 2 ? int.tryParse(parts[1]) ?? 0 : 0;
  }

  static String _label(HlsVariant v) {
    final h = _height(v);
    if (h > 0) return '${h}p';
    final name = v.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    return '${(v.bandwidth / 1000).round()} kbps';
  }

  void _armWatchdog() {
    _watchdog?.cancel();
    if (_backgrounded) {
      _watchdogHeld = true;
      return;
    }
    _watchdogHeld = false;
    // Nothing drawn in time is the stream (or the connection), whatever the
    // quality: the web player, with no second attempt and the choice kept.
    _watchdog = Timer(firstFrameTimeout, () {
      if (!_firstFrame) _fail();
    });
  }

  void _onLifecycle(AppLifecycleState state) {
    if (_disposed || _failed) return;
    final away = state != AppLifecycleState.resumed;
    if (away == _backgrounded) return;
    _backgrounded = away;
    if (away) {
      if (_watchdog?.isActive ?? false) {
        _watchdog!.cancel();
        _watchdogHeld = true;
      }
    } else if (_watchdogHeld && !_firstFrame) {
      _armWatchdog();
    } else {
      _watchdogHeld = false;
    }
  }

  Future<void> _load(Uri uri,
      {required Duration at, required bool play, bool rearm = true}) async {
    final gen = ++_generation;
    final seeksBefore = _seeks;
    _firstFrame = false;
    _loadedAt = at;
    // Silent while the new controller initialises: its not-yet-playing state
    // is not the viewer pausing.
    _reporting = false;
    // A reload applies speed.value below, which ends any 2x hold.
    boosting.value = false;
    if (rearm) _armWatchdog();
    final old = player.value;
    old?.removeListener(_onValue);
    final c = VideoPlayerController.networkUrl(
      uri,
      httpHeaders: _sourceHeaders,
      formatHint: VideoFormat.hls,
    );
    player.value = c;
    _audioAsks.clear();
    if (old != null) {
      unawaited(old.pause());
      afterNextFrame(() => unawaited(old.dispose()));
    }
    c.addListener(_onValue);
    try {
      await c.initialize();
    } catch (_) {
      if (gen == _generation) _loadFailed();
      return;
    }
    if (gen != _generation || _disposed || _failed) return;
    final pending = _pendingSeek;
    _pendingSeek = null;
    final target = pending != null ? Duration(seconds: pending) : at;
    // Sent before anything else is waited for. [seekTo] goes straight to the
    // player from here on, and the player takes its calls in order: a seek
    // from outside (a watch party, a gesture) during the rest of this load
    // lands after this one, and wins.
    if (target > Duration.zero) {
      await _seek(c, target);
    } else if (_seeks == seeksBefore) {
      _loadedAt = Duration.zero;
    }
    // With neither, [c] plays from 0:00 but was sent a seek while it was
    // being made ready (an intro at 0:00, skipped by itself): the mark is
    // that seek's to move.
    if (gen != _generation || _disposed || _failed) return;
    await _loadAudioTracks(c, gen);
    if (gen != _generation || _disposed || _failed) return;
    await c.setPlaybackSpeed(speed.value);
    if (gen != _generation || _disposed || _failed) return;
    if (plan.fireplayerSubtitles && prefs.subtitle == null) {
      _pickInitialSubtitle(); // now that the audio is known
    }
    if (subtitle.value != null) unawaited(_showSubtitle());
    if (gen != _generation || _disposed) return;
    _reporting = true;
    if (play && !_pauseRequested) {
      await c.play();
    } else {
      // Deliberately paused: there will be no frames to wait for.
      _firstFrame = true;
      _watchdog?.cancel();
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _onValue() {
    final v = _value;
    if (v == null || _disposed || _failed) return;
    if (v.hasError) {
      _loadFailed();
      return;
    }
    if (!v.isInitialized) return;
    if (v.position > _loadedAt) {
      if (!_firstFrame) {
        _firstFrame = true;
        _watchdog?.cancel();
      }
      if (_forgetQualityOnceMasterPlays) {
        _forgetQualityOnceMasterPlays = false;
        prefs.quality = kQualityAuto;
        onPrefsChanged?.call(prefs);
      }
    }
    if (_firstFrame) _lastSeconds = v.position.inSeconds;
    final paused = !v.isPlaying;
    if (_reporting && paused != _lastPaused) {
      _lastPaused = paused;
      host.onPlaybackStateChanged(paused);
    }
    if (v.isCompleted && !_completedSeen) {
      _completedSeen = true;
      host.onEpisodeFinished();
    } else if (!v.isCompleted && v.isPlaying) {
      _completedSeen = false;
    }
    _checkSkip(v.position);
  }

  void _tick() {
    final v = _value;
    if (v == null || !v.isInitialized || _disposed || _failed) return;
    final ms = v.duration.inMilliseconds;
    if (ms <= 0) return;
    final pos = v.position.inMilliseconds;
    host.updateWatchProgress(pos / ms, positionSeconds: pos / 1000);
    _checkSkip(v.position);
  }

  (SkipRange, String)? _rangeAt(Duration position) {
    final s = position.inMilliseconds / 1000;
    final i = intro;
    if (i != null && s >= i.start && s < i.end) return (i, 'Skip intro');
    final o = outro;
    if (o != null && s >= o.start && s < o.end) return (o, 'Skip outro');
    return null;
  }

  void _checkSkip(Duration position) {
    final hit = _rangeAt(position);
    skipLabel.value = hit?.$2;
    if (hit == null || !host.autoSkip()) return;
    if (!_autoSkipped.add(hit.$1)) return;
    unawaited(seekTo(hit.$1.end));
    host.noteAutoSkipped(hit.$2);
  }

  /// Presses the on-screen Skip intro / Skip outro.
  Future<void> skip() async {
    final v = _value;
    if (v == null) return;
    final hit = _rangeAt(v.position);
    if (hit == null) return;
    _autoSkipped.add(hit.$1);
    await seekTo(hit.$1.end);
  }

  /// What is on screen hit an error (init or player). A fixed quality
  /// erroring may be the viewer's choice failing rather than the stream: the
  /// master takes over where the viewer was, once. The master erroring, or
  /// nothing drawn in time (the watchdog), sends the episode to the web
  /// player.
  void _loadFailed() {
    if (_failed || _disposed) return;
    if (quality.value == kQualityAuto) {
      _fail();
      return;
    }
    final played = _firstFrame;
    final at = played ? Duration(seconds: _lastSeconds) : _loadedAt;
    quality.value = kQualityAuto;
    // One that never played would, left saved, start every later episode the
    // same way -- but only if the quality is what is wrong, which the master
    // playing shows. One that was playing and then broke (a dropped
    // connection) is kept.
    _forgetQualityOnceMasterPlays = !played;
    _completedSeen = false;
    // Before its first frame the watchdog is still counting (or held in the
    // background): the master gets what is left of that window, so the web
    // player is never further than [firstFrameTimeout] from the load the
    // viewer asked for. After it, this is a reload like any other.
    unawaited(
        _load(_source, at: at, play: !_pauseRequested, rearm: played));
  }

  void _fail() {
    if (_failed || _disposed) return;
    _failed = true;
    _forgetQualityOnceMasterPlays = false;
    _watchdog?.cancel();
    _ticker?.cancel();
    host.onFailed();
  }

  // ── Viewer choices ─────────────────────────────────────────────────────────

  /// Reloads what [label] plays (the master for Auto) at the current
  /// position, keeping play/pause.
  Future<void> selectQuality(String label) async {
    if (label == quality.value || !qualities.contains(label)) return;
    final uri =
        label == kQualityAuto ? _source : _variantUris[label];
    if (uri == null) return;
    final at = _value?.position ?? Duration.zero;
    quality.value = label;
    prefs.quality = label;
    // Picked just now: nothing that failed before it speaks against it.
    _forgetQualityOnceMasterPlays = false;
    onPrefsChanged?.call(prefs);
    _completedSeen = false;
    await _load(uri, at: at, play: !_pauseRequested);
  }

  /// Reads [c]'s audio tracks and, when the viewer has a language, asks for
  /// it. Runs on every load, before the stream is played.
  Future<void> _loadAudioTracks(VideoPlayerController c, int gen) async {
    var tracks = const <VideoAudioTrack>[];
    try {
      if (c.isAudioTrackSupportAvailable()) tracks = await c.getAudioTracks();
    } catch (_) {
      // No list, no menu: the stream plays its default.
    }
    if (gen != _generation || _disposed) return;
    _audioTracksOf = c;
    if (tracks.length < 2) {
      audioTracks.clear();
      audioTrack.value = null;
      _audioPlaying = null;
      return;
    }
    final choices = [
      for (var i = 0; i < tracks.length; i++)
        PlayerAudioTrack(
          id: tracks[i].id,
          label: audioTrackLabel(
              label: tracks[i].label, language: tracks[i].language, index: i),
          language: audioLanguageCode(tracks[i].language),
        ),
    ];
    final playing = tracks.firstWhereOrNull((t) => t.isSelected)?.id;
    _audioPlaying = playing;
    audioTracks.assignAll(choices);
    audioTrack.value = playing;
    final wanted = _wantedAudio(choices);
    if (wanted == null) return;
    if (wanted.id != playing) {
      // Not waited for: the platform takes its calls in order, so this is
      // ahead of the play that follows, and ExoPlayer's answer (which the
      // plugin waits up to 5 s for) must not hold the first frame back.
      unawaited(_askForAudio(c, wanted));
      return;
    }
    // Playing already. A pick the last player had not answered when it was
    // replaced is settled here.
    _pickedAudio = wanted;
    _acceptedAudio = wanted;
    _rememberAudioLanguage(wanted);
  }

  /// Which of [tracks] to play, by the app's one audio order
  /// ([audioWantOrder]): this episode's pick, the preferred language, the
  /// last hand pick, English; with no preferred language, Hindi first as
  /// before. Null leaves the stream's own.
  PlayerAudioTrack? _wantedAudio(List<PlayerAudioTrack> tracks) {
    final picked = _pickedAudio;
    return pickStartAudio(
      tracks,
      episodePick: picked == null
          ? null
          : AudioPick(language: picked.language, label: picked.label),
      sessionPick: sessionAudioPick,
      preferredLanguage: preferredAudioLanguage,
      savedLanguage: prefs.audioLanguage,
      hindiFirst: hindiAudioFirst,
    );
  }

  /// Plays the track [id] of [audioTracks] and remembers its language for
  /// later streams. A track with no language is only kept for this episode.
  Future<void> selectAudioTrack(String id) async {
    final c = player.value;
    final track = audioTracks.firstWhereOrNull((t) => t.id == id);
    if (_disposed || c == null || track == null) return;
    // Ticked already: it is playing, or asked for and on its way.
    if (id == audioTrack.value) return;
    if (!identical(_audioTracksOf, c)) {
      // Mid-reload: [audioTracks] are still the last player's. Ticked, so
      // that it can be picked back, and left to the load, which asks the new
      // player for [track] once it has read its own.
      audioTrack.value = id;
      _pickedAudio = track;
      _rememberAudioLanguage(track);
      noteViewerAudioPick(
          AudioPick(language: track.language, label: track.label));
      return;
    }
    await _askForAudio(c, track, byViewer: true);
  }

  /// Asks [c], the player [track] was read from, to play it. It is ticked at
  /// once, ahead of the answer. Once every request is answered the tick is
  /// on what the player took last -- on its own track when it refused them
  /// all -- and only that one's language is saved.
  Future<void> _askForAudio(VideoPlayerController c, PlayerAudioTrack track,
      {bool byViewer = false}) async {
    final ask = _AudioAsk(track, byViewer: byViewer);
    _audioAsks.add(ask);
    audioTrack.value = track.id;
    _pickedAudio = track;
    var taken = true;
    try {
      await c.selectAudioTrack(track.id);
    } catch (_) {
      taken = false;
    }
    final at = _audioAsks.indexOf(ask);
    // Not waited on any more: a reload replaced [c], or [c] has already
    // taken a later request.
    if (at < 0) return;
    if (taken) {
      // The player takes its requests in order: the ones before this are
      // behind it, whatever they come back with.
      _audioAsks.removeRange(0, at + 1);
      _audioPlaying = track.id;
      _acceptedAudio = track;
      if (byViewer) {
        noteViewerAudioPick(
            AudioPick(language: track.language, label: track.label));
      }
    } else {
      _audioAsks.removeAt(at);
    }
    final next = _audioAsks.lastOrNull?.track;
    if (next != null) {
      audioTrack.value = next.id;
      _pickedAudio = next;
      return;
    }
    audioTrack.value = _audioPlaying;
    final kept = _acceptedAudio;
    _pickedAudio = kept;
    if (kept != null) _rememberAudioLanguage(kept);
    _subtitleFollowsAudio();
  }

  void _rememberAudioLanguage(PlayerAudioTrack track) {
    final language = track.language;
    if (language == null || language == prefs.audioLanguage) return;
    prefs.audioLanguage = language;
    onPrefsChanged?.call(prefs);
  }

  void _pickInitialSubtitle() {
    final tracks = plan.subtitles;
    final pref = prefs.subtitle;
    if (pref == 'off' || tracks.isEmpty) {
      subtitle.value = null;
      return;
    }
    if (plan.fireplayerSubtitles) {
      // The viewer's own pick, or English under Japanese audio. Nothing in
      // place of a language that is not there: over a dub that is not help.
      final want =
          pref ?? (audioChoice?.language == 'ja' ? 'English' : null);
      subtitle.value = want == null
          ? null
          : (tracks.firstWhereOrNull((t) => t.lang == want) ??
                  tracks.firstWhereOrNull(
                      (t) => _trackName(t.lang) == _trackName(want)))
              ?.lang;
      return;
    }
    final chosen = tracks.firstWhereOrNull((t) => t.lang == pref) ??
        tracks.firstWhereOrNull((t) => _isEnglish(t.lang));
    subtitle.value = chosen?.lang;
  }

  /// `English 2` -> `English`: the number tells tracks of one name apart
  /// ([fireplayerSubtitles]).
  static String _trackName(String lang) =>
      lang.replaceFirst(RegExp(r' \d+$'), '');

  /// The audio changed: subtitles nobody picked follow it.
  void _subtitleFollowsAudio() {
    if (!plan.fireplayerSubtitles || prefs.subtitle != null || _disposed) {
      return;
    }
    final before = subtitle.value;
    _pickInitialSubtitle();
    if (subtitle.value == before) return;
    unawaited(_showSubtitle());
  }

  /// The cues of fireplayer [track]. Some of its files are empty: then those
  /// of the next track of the same name.
  Future<ClosedCaptionFile> _fireplayerCaptions(SubtitleTrack track) async {
    final name = _trackName(track.lang);
    final from = plan.subtitles.indexOf(track);
    for (final t in plan.subtitles.skip(from)) {
      if (_trackName(t.lang) != name) continue;
      final text = await _fetch(Uri.parse(t.url), const {});
      final file = await parseOfflineCaptions(fireplayerCaptionsToVtt(text));
      if (file.captions.isNotEmpty) return file;
    }
    return _NoCaptions();
  }

  static bool _isEnglish(String lang) {
    final l = lang.toLowerCase();
    return l.startsWith('english') || l == 'en' || l == 'eng';
  }

  /// The caption file for [lang], fetched once; null for off.
  Future<ClosedCaptionFile>? _captionFor(String? lang) {
    if (lang == null) return null;
    final track = plan.subtitles.firstWhereOrNull((t) => t.lang == lang);
    if (track == null) return null;
    return _captions.putIfAbsent(lang, () async {
      try {
        if (plan.fireplayerSubtitles) return await _fireplayerCaptions(track);
        // Mugen's proxy needs no header, and the stream's headers must not
        // leak to another host.
        final text = await _fetch(Uri.parse(track.url), const {});
        return WebVTTCaptionFile(text);
      } catch (_) {
        return _NoCaptions();
      }
    });
  }

  /// Puts the chosen subtitles on the player on screen. The file is waited
  /// for here, not by the player: one that arrives after the player has gone,
  /// or after the viewer chose something else, is dropped.
  Future<void> _showSubtitle() async {
    final c = player.value;
    final lang = subtitle.value;
    final file = await _captionFor(lang);
    if (_disposed || c == null) return;
    if (!identical(c, player.value) || subtitle.value != lang) return;
    await c.setClosedCaptionFile(file == null ? null : Future.value(file));
  }

  /// [lang] null turns subtitles off.
  Future<void> selectSubtitle(String? lang) async {
    subtitle.value = lang;
    prefs.subtitle = lang ?? 'off';
    onPrefsChanged?.call(prefs);
    await _showSubtitle();
  }

  Future<void> setSpeed(double value) async {
    speed.value = value;
    prefs.speed = value;
    onPrefsChanged?.call(prefs);
    await player.value?.setPlaybackSpeed(value);
  }

  void setFit(VideoFit value) {
    fit.value = value;
    prefs.fit = value;
    onPrefsChanged?.call(prefs);
  }

  /// fit -> fill -> zoom -> fit; returns the new one.
  VideoFit cycleFit() {
    final next =
        VideoFit.values[(fit.value.index + 1) % VideoFit.values.length];
    setFit(next);
    return next;
  }

  void setSubtitleSize(SubtitleSize value) {
    subtitleSize.value = value;
    prefs.subtitleSize = value;
    onPrefsChanged?.call(prefs);
  }

  void setSubtitleBackground(bool value) {
    subtitleBackground.value = value;
    prefs.subtitleBackground = value;
    onPrefsChanged?.call(prefs);
  }

  void toggleLock() => locked.value = !locked.value;

  /// Press-and-hold 2x: only while playing; [speed] and prefs are untouched.
  Future<void> startBoost() async {
    final c = player.value;
    if (_disposed || c == null || !_initialized || paused || boosting.value) {
      return;
    }
    boosting.value = true;
    // The platform call goes out before this await, to [c] while it is
    // still the one on screen; nothing touches [c] after it. A reload during
    // the await has already ended the hold and gives the new controller
    // [speed], so a late return here changes nothing.
    await c.setPlaybackSpeed(2.0);
  }

  Future<void> endBoost() async {
    if (!boosting.value) return;
    boosting.value = false;
    await player.value?.setPlaybackSpeed(speed.value);
  }

  Future<void> seekBy(int seconds) async {
    final v = _value;
    if (v == null || !v.isInitialized) return;
    await seekTo(clampSeekSeconds(v.position.inSeconds + seconds, v.duration));
  }

  Future<void> togglePlay() async => paused ? play() : pause();

  // ── PlaybackSurface ────────────────────────────────────────────────────────

  @override
  Future<void> play() async {
    _pauseRequested = false;
    await player.value?.play();
  }

  @override
  Future<void> pause() async {
    _pauseRequested = true;
    if (_initialized) {
      // Paused on purpose before the playhead moved: no frame is coming,
      // and that is not the stream failing.
      _firstFrame = true;
      _watchdog?.cancel();
    }
    await player.value?.pause();
  }

  @override
  Future<void> seekTo(int seconds) async {
    final c = player.value;
    if (c == null || !_initialized) {
      _pendingSeek = seconds;
      return;
    }
    await _seek(c, Duration(seconds: seconds < 0 ? 0 : seconds));
  }

  /// Seeks [c], the player on screen, and takes the first-frame mark along
  /// while nothing has been drawn: the first frame is then the playhead
  /// moving on from where the seek leaves it. The playhead jumping to [to]
  /// when the player answers is not a frame, and after a seek back, waiting
  /// for it to pass where the load began would call a stream that draws one
  /// that never did.
  Future<void> _seek(VideoPlayerController c, Duration to) async {
    final seek = ++_seeks;
    // Forward: up at once, so the answer does not find the playhead past the
    // mark. Not for a seek to the end. That is the episode finishing, not a
    // place to draw from: the player's next play starts over at 0:00.
    if (!_firstFrame && to > _loadedAt && to < c.value.duration) {
      _loadedAt = to;
    }
    await c.seekTo(to);
    // Back: down only now. Until the player answers, the playhead is still
    // where it was, and everything else it reports (playing, buffering, the
    // answer to a seek before this one) would find it past a mark lowered
    // early. Only the last seek sent says where the playhead rests.
    if (seek == _seeks && !_firstFrame && identical(player.value, c)) {
      _loadedAt = to;
    }
  }

  @override
  int? get playheadSeconds => _initialized ? _value!.position.inSeconds : null;

  @override
  bool get paused => _initialized ? !(_value!.isPlaying) : _pauseRequested;

  @override
  bool get canSeek => true;

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _watchdog?.cancel();
    _ticker?.cancel();
    // A track the player has not answered for is not waited on any more.
    // Each player saves its own copy of every setting: an answer after this
    // one is gone would write that copy over what the next player saved.
    _audioAsks.clear();
    final observer = _lifecycle;
    if (observer != null) WidgetsBinding.instance.removeObserver(observer);
    final proxy = _proxy;
    _proxy = null;
    final c = player.value;
    if (c == null) {
      await proxy?.close();
      return;
    }
    c.removeListener(_onValue);
    // Silent now; released once the frame without it has been drawn.
    await c.pause();
    afterNextFrame(() => unawaited(c.dispose()));
    // Nothing is played through it any more.
    await proxy?.close();
  }
}

/// The native-or-web half of the watch controller, split out (like
/// [PlaybackSurfaceDriver]) so fallback is testable without the controller's
/// heavy dependencies. The host supplies the web surface, the notice and how
/// a native player is built.
mixin NativePlaybackDriver on PlaybackSurfaceDriver {
  /// Non-null while the native player is the one on screen.
  final nativePlayer = Rxn<NativePlaybackController>();

  PlaybackSurface get webSurface;

  void showPlaybackNotice(String message);

  NativePlaybackController createNativePlayer(NativePlan plan,
      {required int startAt, required void Function() onFailed});

  /// Ids of the servers whose native stream failed: they stay on the web
  /// player until the host clears this (a new episode, or the viewer asking
  /// for native again).
  final Set<String> nativeFailedServerIds = <String>{};

  /// The server the native player on screen was resolved from.
  String? _nativeServerId;

  /// Where the web player should pick up after a mid-episode handover from
  /// native: it loads at 0:00, so it is seeked here once it can be.
  int? _webResumeAt;

  /// Seeks the web player to [seconds] on its first seekable progress
  /// update. Positions inside the first 5 s are not worth a seek.
  void resumeWebAt(int seconds) => _webResumeAt = seconds > 5 ? seconds : null;

  /// The second a web player taking over mid-episode must START at, until
  /// it reports progress: see [handOverToWeb] and [pendingWebHandover].
  int? _webHandoverAt;

  /// The web player takes over at [seconds] from the built-in one (or from
  /// another server): it is to be started there, not left to start itself.
  /// [resumeWebAt] alone only seeks once the page's video is already
  /// playing, and after a handover in fullscreen the page never started it
  /// (see webHandoverJs).
  void handOverToWeb(int seconds) {
    _webHandoverAt = seconds < 0 ? 0 : seconds;
    resumeWebAt(seconds);
  }

  /// The second the web player on screen should be started at by the page
  /// script (webHandoverJs), or null when nothing is pending: no handover,
  /// it is playing already, or the web player is not the one on screen.
  int? get pendingWebHandover =>
      identical(activeSurface, webSurface) ? _webHandoverAt : null;

  /// Forgets a pending [resumeWebAt] and [handOverToWeb] (a new episode or
  /// plan).
  void cancelWebResume() {
    _webResumeAt = null;
    _webHandoverAt = null;
  }

  /// How a fireplayer embed's stream link is looked up: by the host's
  /// resolver call and by the background retries. Tests replace it.
  Future<String?> Function(String embedUrl) fireplayerLookup =
      fetchFireplayerLink;

  /// The subtitles a fireplayer embed's own page offers: asked for with the
  /// stream link, by the resolver call and by the background retries.
  Future<List<SubtitleTrack>> fireplayerSubtitlesOf(String embedUrl) async =>
      const [];

  /// See [kNativeRetryDelays]. Tests replace it.
  List<Duration> nativeRetryDelays = kNativeRetryDelays;

  /// Whether the viewer wants the native player right now: this episode's
  /// own choice when they made one, the Settings preference otherwise.
  bool get viewerWantsNative;

  /// The web view is about to leave the tree for a native player: nothing
  /// may script it any more, and its HTML5 fullscreen goes with it.
  void leaveWebForNative();

  /// Whether the server with [embedUrl] and [serverId] could still be played
  /// natively by asking for its stream again: it is a fireplayer embed, the
  /// viewer wants native, and its native stream has not failed already.
  bool canRetryNative(String embedUrl, String? serverId) =>
      fireplayerVideoId(embedUrl) != null &&
      viewerWantsNative &&
      !nativeFailedServerIds.contains(serverId);

  /// The background retries under way for the web plan on screen, if any.
  _NativeRetry? _nativeRetry;
  Timer? _nativeRetryTimer;

  /// Stops the background retries for good. An answer still on its way is
  /// dropped when it arrives.
  void cancelNativeRetry() {
    _nativeRetryTimer?.cancel();
    _nativeRetryTimer = null;
    _nativeRetry = null;
  }

  /// Whether [retry] may still ask, and may still take the screen.
  bool _nativeRetryWanted(_NativeRetry retry) =>
      identical(_nativeRetry, retry) &&
      (retry.stillCurrent?.call() ?? true) &&
      nativePlayer.value == null &&
      canRetryNative(retry.embedUrl, retry.serverId);

  void _scheduleNativeRetry(_NativeRetry retry) {
    if (retry.attempt >= retry.delays.length) {
      cancelNativeRetry();
      _toldGaveUp(retry);
      return;
    }
    _nativeRetryTimer = Timer(retry.delays[retry.attempt++], () {
      _nativeRetryTimer = null;
      unawaited(_retryNative(retry));
    });
  }

  Future<void> _retryNative(_NativeRetry retry) async {
    if (!_nativeRetryWanted(retry)) {
      if (identical(_nativeRetry, retry)) cancelNativeRetry();
      return;
    }
    final page = retry.subtitles.isEmpty
        ? startFireplayerPage(retry.embedUrl, fireplayerSubtitlesOf)
        : null;
    final found = await lookUpFireplayer(retry.embedUrl,
        fireplayerLink: fireplayerLookup);
    final link = found.link;
    final plan = link == null
        ? null
        : await fireplayerPlan(link, retry.embedUrl,
            own: retry.subtitles, page: page);
    // Checked again: the lookup took time, and the viewer may have moved on,
    // chosen the web player, or be watching it by now.
    if (!_nativeRetryWanted(retry)) {
      if (identical(_nativeRetry, retry)) cancelNativeRetry();
      return;
    }
    if (plan != null) {
      cancelNativeRetry();
      leaveWebForNative();
      showPlan(
        plan,
        startAt: webSurface.playheadSeconds ?? 0,
        serverId: retry.serverId,
        subtitles: retry.subtitles,
        stillCurrent: retry.stillCurrent,
      );
    } else if (found.unreachable) {
      _scheduleNativeRetry(retry);
    } else {
      // The host answered and has no stream to give: nothing to wait for.
      cancelNativeRetry();
      _toldGaveUp(retry);
    }
  }

  /// The retries for a switch the viewer asked for ended without a native
  /// player: they were told it was being tried, so they are told it was not
  /// to be had. Background retries nobody asked for end silently.
  void _toldGaveUp(_NativeRetry retry) {
    if (retry.viewerAsked) showPlaybackNotice(kNativeFallbackNotice);
  }

  /// What the viewer's own "Switch to built-in player" is told once its plan
  /// is on screen without a native player: that it is being tried again
  /// (the host was out of reach and [showPlan] was given `viewerAsked`), or
  /// that the web player stays. Nothing while a native player is showing.
  void noticeViewerAskedNative() {
    if (nativePlayer.value != null) return;
    showPlaybackNotice((_nativeRetry?.viewerAsked ?? false)
        ? kNativeRetryingNotice
        : kNativeFallbackNotice);
  }

  /// Called on every progress update from the web player's bridge, with
  /// the second it reports ([positionSeconds]): performs a pending
  /// [resumeWebAt] once the web surface is on screen and seekable -- unless
  /// the handover script has already put the video there.
  ///
  /// A progress update also means the web player's video is running, so the
  /// background retries end here (a video that plays is never taken away),
  /// and so does a pending [handOverToWeb] -- except the retries of a
  /// "Switch to built-in player" the viewer asked for themselves.
  void onWebProgress({double? positionSeconds}) {
    // Not the retries of a switch the viewer asked for: a web player playing
    // is the reason they asked, not an answer to it.
    if (!(_nativeRetry?.viewerAsked ?? false)) cancelNativeRetry();
    if (identical(activeSurface, webSurface)) _webHandoverAt = null;
    final at = _webResumeAt;
    if (at == null || !identical(activeSurface, webSurface)) return;
    if (!webSurface.canSeek) return;
    _webResumeAt = null;
    if (positionSeconds != null && (positionSeconds - at).abs() <= 3) return;
    unawaited(webSurface.seekTo(at));
  }

  /// Puts [plan] on screen: a native plan builds and starts the native player
  /// at [startAt] seconds; a web plan hands back to the web surface.
  /// [serverId] is the id of the (fresh) server [plan] was resolved from --
  /// what a failure is recorded against.
  ///
  /// A web plan that is [WebPlan.nativeRetryable] also starts the background
  /// retries ([kNativeRetryDelays]): each asks [fireplayerLookup] again and,
  /// on a link, shows the native plan with [subtitles] at the web playhead.
  /// They stop for good when another plan is shown or the player released,
  /// when [stillCurrent] says the host has moved on, when the viewer wants
  /// the web player, when the server's native stream has failed, when a
  /// native player is on screen, when the web player reports progress, when
  /// the host answers without a link, and after the last delay.
  ///
  /// [viewerAsked]: the plan comes from the viewer's own "Switch to built-in
  /// player". Its retries go on while the web player plays (that is why they
  /// asked), and the viewer is told if they all fail.
  void showPlan(
    PlaybackPlan plan, {
    int startAt = 0,
    String? serverId,
    List<SubtitleTrack> subtitles = const [],
    bool Function()? stillCurrent,
    bool viewerAsked = false,
  }) {
    releaseNativePlayer();
    cancelWebResume();
    if (plan is NativePlan) {
      _nativeServerId = serverId;
      late final NativePlaybackController c;
      c = createNativePlayer(plan,
          startAt: startAt, onFailed: () => fallBackToWeb(c));
      nativePlayer.value = c;
      activeSurface = c;
      unawaited(c.start());
    } else {
      activeSurface = webSurface;
      if (plan is WebPlan && plan.nativeRetryable) {
        final retry = _NativeRetry(
          embedUrl: plan.embedUrl,
          serverId: serverId,
          subtitles: subtitles,
          stillCurrent: stillCurrent,
          delays: nativeRetryDelays,
          viewerAsked: viewerAsked,
        );
        _nativeRetry = retry;
        _scheduleNativeRetry(retry);
      }
    }
  }

  /// [failed] could not play: the web player takes this episode over, the
  /// viewer is told, and the player preference is left alone.
  void fallBackToWeb(NativePlaybackController failed) {
    if (nativePlayer.value != failed) return;
    final id = _nativeServerId;
    if (id != null && id.isNotEmpty) nativeFailedServerIds.add(id);
    releaseNativePlayer();
    activeSurface = webSurface;
    handOverToWeb(failed.lastPlayedSeconds);
    showPlaybackNotice(kNativeFallbackNotice);
  }

  /// Stops and drops the native player, if any, and ends the background
  /// retries for the plan that was on screen.
  void releaseNativePlayer() {
    cancelNativeRetry();
    final c = nativePlayer.value;
    if (c == null) return;
    nativePlayer.value = null;
    if (identical(activeSurface, c)) activeSurface = webSurface;
    unawaited(c.dispose());
  }
}

/// One web plan's background retries: what to ask for, what to play it with,
/// and how far through the schedule it is.
class _NativeRetry {
  _NativeRetry({
    required this.embedUrl,
    required this.serverId,
    required this.subtitles,
    required this.stillCurrent,
    required this.delays,
    this.viewerAsked = false,
  });

  final String embedUrl;
  final String? serverId;
  final List<SubtitleTrack> subtitles;
  final bool Function()? stillCurrent;
  final List<Duration> delays;

  /// Started by the viewer's own "Switch to built-in player" rather than by
  /// a plan that could not reach the host: the web player playing does not
  /// end them.
  final bool viewerAsked;

  /// How many attempts have been scheduled so far.
  int attempt = 0;
}
