import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_files.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:video_player/video_player.dart';

/// Which of the preview's actions is running. One at a time.
enum WallpaperBusy { none, saving, sharing, setting }

/// The lines the preview's panel can show under the picture.
abstract final class WallpaperCaptions {
  static const pictureFailed = 'Couldn’t load the full picture.';
  static const tooLarge = 'This picture is too large to preview. Save and Set '
      'as wallpaper still use the full picture.';
  static const cantPlay =
      'Preview can’t play on this device. You can still save it.';
  static const liveHint = 'Live wallpapers can’t be set from here yet. Save '
      'the video and set it from your gallery.';
  static const saved =
      'Saved to gallery. Look in the ${WallpaperFiles.album} album.';
  static const denied =
      'Photo access needed. Allow photo access in Settings to save wallpapers.';
  static const downloadFailed =
      'Couldn’t download. Check your connection and try again.';
  static const saveFailed = 'Couldn’t save. Something went wrong. Try again.';
  static const shareFailed = 'Couldn’t share. Something went wrong. Try again.';
  static const setFailed =
      'Couldn’t set wallpaper. Save it and set it from your gallery instead.';
}

String _percent(String words, double? fraction) =>
    fraction == null ? words : '$words ${(fraction * 100).round()}%';

/// What the panel says while an action waits for the file.
String downloadCaption(double? fraction) => _percent('Downloading…', fraction);

/// What the panel says while the picture itself loads.
String loadingCaption(double? fraction) =>
    _percent('Loading full quality…', fraction);

/// One wallpaper, full screen: the picture (or the looping video), Set as
/// wallpaper, Save, Share, Hide and the page it came from.
///
/// It is owned by its page (`WallpaperPreviewView` starts and deletes it) and
/// is never registered in Get, so a second preview never meets the first
/// one's player.
///
/// A picture is downloaded once: [fileFor] is the only place this page
/// downloads from, and the preview, Set, Save and Share all go through it.
///
/// What it fetched it holds in the originals cache until it closes (or, when
/// an action is still running then, until that action ends): a download
/// nobody waits for is stopped, and a file no page holds may be dropped.
class WallpaperPreviewController extends GetxController
    with WidgetsBindingObserver {
  /// [wallpaper] defaults to the route's argument (the grid's item), and
  /// [box] to the app's own: where the shell looks for the pending marker
  /// when the app starts (`resumeAfterWallpaperSet`). [settle] is the wait
  /// after Android has taken a wallpaper, before that marker is removed; by
  /// default [WallpaperSetMarker.settleAfter].
  WallpaperPreviewController({
    Wallpaper? wallpaper,
    WallpaperFiles? files,
    VideoPlayerController Function(Uri uri)? videoFactory,
    Future<bool> Function(String url)? launch,
    WallpaperSetter? setter,
    GetStorage? box,
    Future<void> Function()? settle,
  })  : files = files ?? WallpaperFiles(),
        setter = setter ?? const WallpaperSetter(),
        _box = box,
        _settle = settle ?? _settleAfterSet,
        _videoFactory = videoFactory ?? _networkPlayer,
        _launch = launch ?? openExternalUrl {
    final argument = Get.arguments;
    this.wallpaper = wallpaper ?? (argument is Wallpaper ? argument : _none);
  }

  /// What the page holds when it was opened with no wallpaper: nothing to
  /// load, nothing to act on.
  static const _none = Wallpaper(id: '', title: '', fileUrl: '');

  static VideoPlayerController _networkPlayer(Uri uri) =>
      VideoPlayerController.networkUrl(uri,
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));

  final WallpaperFiles files;
  final VideoPlayerController Function(Uri uri) _videoFactory;
  final Future<bool> Function(String url) _launch;
  final WallpaperSetter setter;
  final GetStorage? _box;
  final Future<void> Function() _settle;

  static Future<void> _settleAfterSet() =>
      Future<void>.delayed(WallpaperSetMarker.settleAfter);

  /// This is a picture and the device can set wallpapers: the page offers
  /// Set as wallpaper. False until the device has answered.
  final canSet = false.obs;

  late final Wallpaper wallpaper;

  /// There is a wallpaper to show. False only for a page opened with none.
  bool get isUsable => wallpaper.isValid;

  final busy = WallpaperBusy.none.obs;

  /// A download is running, for the picture or for an action.
  final fetching = false.obs;

  /// How far it is, in whole percents; null while the size is not known.
  final progress = RxnDouble();

  /// The last action's result, for four seconds.
  final status = Rxn<String>();

  /// The downloaded picture, once it is there and fit to decode.
  final picture = Rxn<File>();
  final pictureFailed = false.obs;

  /// The picture is there, and too large to unpack for a look at it.
  final tooLarge = false.obs;
  final chromeVisible = true.obs;

  /// The player, once it has started.
  final video = Rxn<VideoPlayerController>();
  final videoFailed = false.obs;
  final muted = true.obs;

  final Map<String, Future<File>> _downloads = {};
  int _running = 0;
  int _pictureLoad = 0;
  bool _retrying = false;
  Timer? _statusTimer;
  VideoPlayerController? _player;
  bool _appPaused = false;

  /// The one line under the picture, by priority: an action waiting for the
  /// file; the last action's result; the picture loading; a picture that
  /// failed or is too large; a player that cannot start; the live hint.
  String? get caption {
    final acting = busy.value != WallpaperBusy.none;
    if (acting && fetching.value) return downloadCaption(progress.value);
    final said = status.value;
    if (said != null) return said;
    if (fetching.value) return loadingCaption(progress.value);
    if (pictureFailed.value) return WallpaperCaptions.pictureFailed;
    if (tooLarge.value) return WallpaperCaptions.tooLarge;
    if (videoFailed.value) return WallpaperCaptions.cantPlay;
    if (wallpaper.isVideo) return WallpaperCaptions.liveHint;
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    if (!isUsable) return;
    WidgetsBinding.instance.addObserver(this);
    if (wallpaper.isVideo) {
      // Nothing is downloaded for a live preview until Save or Share.
      _startVideo();
    } else {
      loadPicture();
      unawaited(_askCanSet());
    }
  }

  // Asked once for each preview: the answer can change between two of them
  // (a work profile's owner may forbid it).
  Future<void> _askCanSet() async {
    var can = false;
    try {
      can = await setter.isSupported();
    } catch (_) {
      // A setter that throws cannot set.
    }
    if (!isClosed) canSet.value = can;
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    final player = _player;
    _player = null;
    if (player != null) {
      player.removeListener(_onPlayerValue);
      // Waits for a player that is still being created, then lets it go.
      unawaited(player.dispose().catchError((Object _) {}));
    }
    // An action that is still running goes on to its end with the file it
    // has, or is waiting for, and lets go then.
    if (busy.value == WallpaperBusy.none) _letGo();
    super.onClose();
  }

  /// Gives back everything this page fetched: a download that is still
  /// running is stopped unless somebody else waits for it, and the files may
  /// be dropped from the cache.
  void _letGo() {
    final urls = _downloads.keys.toList();
    _downloads.clear();
    for (final url in urls) {
      files.releaseUrl(url);
    }
  }

  // ---- the file -----------------------------------------------------------

  /// The originals-cache file for [url].
  ///
  /// Asking again for a URL gives the same download, running or finished, so
  /// nothing is downloaded twice. A download that fails is forgotten, so the
  /// next call tries again; so is a file that is no longer on disk (the
  /// cache is in the temp folder, which the system may empty).
  Future<File> fileFor(String url) {
    final known = _downloads[url];
    return known == null ? _fetch(url) : _unlessGone(url, known);
  }

  Future<File> _fetch(String url) {
    final done = Completer<File>();
    final future = done.future;
    // Its callers hear of a failure; a page that closed has none left.
    future.ignore();
    _downloads[url] = future;
    _running++;
    if (_running == 1) progress.value = null;
    fetching.value = true;
    unawaited(_download(url, done));
    return future;
  }

  Future<File> _unlessGone(String url, Future<File> known) async {
    final file = await known;
    if (await file.exists()) return file;
    // Only the first caller to find it gone lets go of it; the others join
    // the new download.
    if (identical(_downloads[url], known)) {
      _downloads.remove(url);
      files.releaseUrl(url);
    }
    return fileFor(url);
  }

  // Started before fileFor returns, so `fetching` is true at once. Its
  // result, good or bad, goes to [done]: every caller holds that future.
  Future<void> _download(String url, Completer<File> done) async {
    try {
      done.complete(await files.cachedUrl(url, onProgress: _onProgress));
    } catch (error, stack) {
      if (identical(_downloads[url], done.future)) _downloads.remove(url);
      done.completeError(error, stack);
    } finally {
      _running--;
      if (_running == 0 && !isClosed) {
        fetching.value = false;
        progress.value = null;
      }
    }
  }

  // Whole percents: a 20 MB file arrives in hundreds of chunks, and the
  // panel is redrawn for each new value.
  void _onProgress(double? fraction) {
    if (isClosed) return;
    progress.value = fraction == null || fraction.isNaN
        ? null
        : (fraction.clamp(0.0, 1.0) * 100).round() / 100;
  }

  /// Downloads the picture of an image preview ([wallpaperPreviewUrl]) and
  /// shows it, unless it is too large to decode ([headTooLargeToPreview]).
  Future<void> loadPicture() async {
    if (!isUsable || wallpaper.isVideo || isClosed) return;
    final load = ++_pictureLoad;
    pictureFailed.value = false;
    tooLarge.value = false;
    File? file;
    var large = false;
    try {
      file = await fileFor(wallpaperPreviewUrl(wallpaper));
      large = await _tooLargeToDecode(file);
    } catch (_) {
      file = null;
    }
    // A page that closed, or a Retry that started meanwhile.
    if (isClosed || load != _pictureLoad) return;
    if (file == null) {
      picture.value = null;
      pictureFailed.value = true;
    } else if (large) {
      picture.value = null;
      tooLarge.value = true;
    } else {
      picture.value = file;
    }
  }

  static Future<bool> _tooLargeToDecode(File file) async {
    try {
      return headTooLargeToPreview(await readFileHead(file, kImageHeadBytes));
    } catch (_) {
      // A file that cannot be read: the decoder will say so.
      return false;
    }
  }

  /// Tries the picture again from the network: the cached file is dropped
  /// first, so a damaged one is downloaded again and not read again.
  Future<void> retryPicture() async {
    if (!isUsable || wallpaper.isVideo || isClosed) return;
    // Not under an action that may be reading that file.
    if (_retrying || busy.value != WallpaperBusy.none) return;
    _retrying = true;
    final url = wallpaperPreviewUrl(wallpaper);
    try {
      await files.forgetUrl(url);
    } finally {
      _retrying = false;
    }
    if (isClosed) return;
    _drop(url);
    picture.value = null;
    await loadPicture();
  }

  /// Forgets this page's download of [url], and gives back its hold on it.
  void _drop(String url) {
    if (_downloads.remove(url) != null) files.releaseUrl(url);
  }

  /// The view's picture could not be decoded: the thumbnail stays.
  ///
  /// The file that is there is not a picture, so it is dropped, here and in
  /// the cache: Retry, and a Save or a Share of this same file, download it
  /// again and do not read (or put in the gallery) the one that failed.
  void onPictureDecodeFailed() {
    if (isClosed) return;
    picture.value = null;
    pictureFailed.value = true;
    final url = wallpaperPreviewUrl(wallpaper);
    _drop(url);
    unawaited(files.forgetUrl(url));
  }

  // ---- the player ---------------------------------------------------------

  void _startVideo() {
    final uri =
        Uri.tryParse(wallpaper.hlsReady ? wallpaper.hlsUrl : wallpaper.fileUrl);
    if (uri == null) {
      videoFailed.value = true;
      return;
    }
    try {
      final player = _videoFactory(uri);
      _player = player;
      unawaited(_run(player));
    } catch (_) {
      videoFailed.value = true;
    }
  }

  Future<void> _run(VideoPlayerController player) async {
    try {
      await player.initialize();
      if (isClosed) return;
      await player.setLooping(true);
      await player.setVolume(muted.value ? 0 : 1);
      if (isClosed) return;
      player.addListener(_onPlayerValue);
      video.value = player;
      if (!_appPaused) await player.play();
    } catch (_) {
      _failVideo();
    }
  }

  // An error after it started (the stream went away): back to the poster.
  void _onPlayerValue() {
    if (_player?.value.hasError ?? false) _failVideo();
  }

  void _failVideo() {
    if (isClosed) return;
    video.value = null;
    videoFailed.value = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _appPaused = true;
      _command(video.value?.pause());
    } else if (state == AppLifecycleState.resumed) {
      _appPaused = false;
      _command(video.value?.play());
    }
  }

  /// A command to the player whose failure changes nothing here.
  static void _command(Future<void>? sent) {
    if (sent != null) unawaited(sent.catchError((Object _) {}));
  }

  void toggleMute() {
    muted.toggle();
    _command(video.value?.setVolume(muted.value ? 0 : 1));
  }

  // ---- actions ------------------------------------------------------------

  /// Saves the original to the gallery. The result is a line in [status].
  Future<void> save() => _act(
        WallpaperBusy.saving,
        WallpaperCaptions.saveFailed,
        () async => switch (await files.save(wallpaper, source: _original)) {
          SaveOutcome.saved => WallpaperCaptions.saved,
          SaveOutcome.denied => WallpaperCaptions.denied,
          SaveOutcome.downloadFailed => WallpaperCaptions.downloadFailed,
          SaveOutcome.failed => WallpaperCaptions.saveFailed,
        },
      );

  /// Hands the original to the share sheet. A good share says nothing.
  Future<void> share() => _act(
        WallpaperBusy.sharing,
        WallpaperCaptions.shareFailed,
        () async => switch (await files.share(wallpaper, source: _original)) {
          ShareOutcome.shared => null,
          ShareOutcome.downloadFailed => WallpaperCaptions.downloadFailed,
          ShareOutcome.failed => WallpaperCaptions.shareFailed,
        },
      );

  /// Sets the original as the wallpaper of [t]. The result is a line in
  /// [status]. A live wallpaper cannot be set from here.
  ///
  /// Android reads the originals-cache file where it is: the one the preview
  /// has already downloaded, as a rule, so nothing is fetched and nothing is
  /// copied or deleted. Without it this waits for the download first, and
  /// does not call Android when that fails.
  ///
  /// Android 12 and later may restart the app when the wallpaper changes,
  /// and then nothing after `setImage` runs. The restart can also come a
  /// moment after Android has answered (it re-themes once the wallpaper is
  /// in), when this page has already said so and is about to be thrown away.
  /// So the pending marker is in the box while the call runs and, when
  /// Android took the picture, for a short wait after it: an app that starts
  /// and finds it says what this page could not (`resumeAfterWallpaperSet`).
  /// The wait outlives the page, and ends only its own marker.
  Future<void> setAs(WallpaperTarget t) {
    if (wallpaper.isVideo) return Future<void>.value();
    return _act(
      WallpaperBusy.setting,
      WallpaperCaptions.setFailed,
      () async {
        final File file;
        try {
          file = await _original();
        } catch (_) {
          return WallpaperCaptions.downloadFailed;
        }
        final box = _box ?? GetStorage();
        var set = false;
        final at = WallpaperSetMarker.write(box, t);
        try {
          set = await setter.setImage(file.path, t);
        } catch (_) {
          // The same as an answer of false.
        }
        if (!set) {
          WallpaperSetMarker.clear(box);
          return WallpaperCaptions.setFailed;
        }
        unawaited(_settle()
            .then((_) => WallpaperSetMarker.clearIfWrittenAt(box, at))
            .catchError((Object _) {}));
        return wallpaperSetCaption(t);
      },
    );
  }

  /// The original, from the download this page already has when it has one.
  Future<File> _original() => fileFor(wallpaper.fileUrl);

  /// Runs one action: ignored while another runs, [busy] meanwhile, and its
  /// result line ([failed] if it throws) shown for four seconds.
  Future<void> _act(
      WallpaperBusy kind, String failed, Future<String?> Function() run) async {
    if (!isUsable || isClosed || _retrying) return;
    if (busy.value != WallpaperBusy.none) return;
    busy.value = kind;
    _statusTimer?.cancel();
    status.value = null;
    String? line;
    try {
      line = await run();
    } catch (_) {
      line = failed;
    }
    if (isClosed) {
      // The page closed under the action: what it kept for it goes now.
      _letGo();
      return;
    }
    busy.value = WallpaperBusy.none;
    _say(line);
    // The picture had failed (on the way here, or in the decoder), and this
    // action has just fetched that same file anew: show it, with no request
    // of its own.
    if (pictureFailed.value &&
        _downloads.containsKey(wallpaperPreviewUrl(wallpaper))) {
      unawaited(loadPicture());
    }
  }

  void _say(String? line) {
    _statusTimer?.cancel();
    status.value = line;
    if (line == null) return;
    _statusTimer = Timer(const Duration(seconds: 4), () {
      if (!isClosed) status.value = null;
    });
  }

  void toggleChrome() => chromeVisible.toggle();

  /// Hides the wallpaper on this device, closes the page, and offers Undo.
  void hide() {
    final grid = Get.isRegistered<WallpapersController>()
        ? Get.find<WallpapersController>()
        : null;
    grid?.hide(wallpaper);
    // Get.back() throws when there is no navigator; this does nothing.
    final navigator = Get.key.currentState;
    if (navigator != null && navigator.canPop()) navigator.pop();
    // With no grid nothing was hidden, and the notice would not be true.
    if (grid == null) return;
    final id = wallpaper.id;
    AppNotice.show(
      title: 'Wallpaper hidden',
      message: 'You won’t see it on this device again.',
      icon: Icons.visibility_off_outlined,
      actionLabel: 'Undo',
      onAction: () => grid.unhide(id),
    );
  }

  /// Opens the page the wallpaper came from, when that is known.
  void openSource() {
    final source = wallpaperSource(wallpaper);
    if (source == null) return;
    unawaited(_launch(source.url).catchError((Object _) => false));
  }
}
