import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';

import 'support/storage_probe.dart';

/// When the watch page asks for the Continue Watching fraction to be saved.
///
/// The throttle itself is GlobalSettingsProvider's (progress_save_test.dart);
/// this pins who calls what: a report only asks for a save "soon", and the
/// moments a position must not be lost (pause, end of the episode, leaving
/// the app, closing the page) save at once.
class _Settings extends GetxService implements GlobalSettingsProvider {
  @override
  final RxDouble globalProgressBar = 0.0.obs;

  int soon = 0;

  /// The fraction each immediate save wrote.
  final saved = <double>[];

  @override
  void saveProgressBarSoon() => soon++;

  @override
  void saveProgressBar() => saved.add(globalProgressBar.value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api extends GetxService implements ApiServiceProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage extends GetxService implements LocalStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ads extends GetxService implements AdsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downloads extends GetxService implements DownloadService {
  @override
  bool get isDownloadActive => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// A helper, so the cast is not flagged as unnecessary.
WidgetsBindingObserver _observer(Object controller) =>
    controller as WidgetsBindingObserver;

void main() {
  late _Settings settings;

  setUpAll(() async {
    useTempStorageDir('gs_watch_wiring');
    await GetStorage.init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // The page takes the wakelock and the orientation in onInit and gives
    // them back in onClose; neither has a platform side in a test.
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
    settings = Get.put<GlobalSettingsProvider>(_Settings()) as _Settings;
    Get.put<ApiServiceProvider>(_Api());
    Get.put<LocalStorageService>(_Storage());
    Get.put<AdsService>(_Ads());
    Get.put<DownloadService>(_Downloads());
  });

  tearDown(() {
    TestWidgetsFlutterBinding.instance
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    Get.reset();
  });

  test('a position report asks for a save soon, never at once', () {
    final c = WatchAnimeController();
    // A minute of the web player's four reports a second.
    for (var i = 1; i <= 240; i++) {
      c.updateWatchProgress(i / 1000, positionSeconds: i / 4);
    }
    expect(settings.soon, 240);
    expect(settings.saved, isEmpty);
    expect(settings.globalProgressBar.value, 0.240,
        reason: 'the continue card still follows every report');
    expect(c.playheadSecondsRx.value, 60);
  });

  test('a report that is not a number saves nothing', () {
    final c = WatchAnimeController();
    c.updateWatchProgress(double.nan);
    c.updateWatchProgress(double.infinity);
    expect(settings.soon, 0);
    expect(settings.saved, isEmpty);
  });

  test('pausing saves the position at once; playing again does not', () {
    final c = WatchAnimeController();
    c.updateWatchProgress(0.31, positionSeconds: 400);
    c.onPlaybackStateChanged(true);
    expect(settings.saved, [0.31]);

    c.onPlaybackStateChanged(false);
    expect(settings.saved, [0.31]);
  });

  test('the end of the episode saves the position at once', () {
    final c = WatchAnimeController();
    c.updateWatchProgress(0.999, positionSeconds: 1439);
    c.onEpisodeFinished();
    expect(settings.saved, [0.999]);
  });

  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    test('the app leaving the foreground (${state.name}) saves at once', () {
      final c = WatchAnimeController();
      c.updateWatchProgress(0.5, positionSeconds: 700);
      _observer(c).didChangeAppLifecycleState(state);
      expect(settings.saved, [0.5]);
    });
  }

  test('coming back to the foreground saves nothing', () {
    final c = WatchAnimeController();
    c.updateWatchProgress(0.5, positionSeconds: 700);
    _observer(c).didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(settings.saved, isEmpty);
  });

  test('the page listens for the app lifecycle while it is open, and saves '
      'when it closes', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    final c = Get.put(WatchAnimeController());
    c.updateWatchProgress(0.25, positionSeconds: 360);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(settings.saved, isNotEmpty);
    expect(settings.saved.toSet(), {0.25});
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    c.updateWatchProgress(0.26, positionSeconds: 374);
    settings.saved.clear();
    await Get.delete<WatchAnimeController>();
    expect(settings.saved, [0.26], reason: 'closing the page saves');

    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(settings.saved, [0.26],
        reason: 'a closed page no longer listens');
    await pumpEventQueue();
  });
}
