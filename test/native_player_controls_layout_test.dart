import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_servers.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// The control bars after the settings menu went: every option a button of
/// its own, icons upright and icons with words sideways, at the sizes of the
/// phones Kiro is watched on -- with every option present (two audio tracks,
/// subtitles, two servers, the web player, a next episode, qualities).
Server _server(String id, String label, String type) =>
    Server(id: id, serverId: 's$id', label: label, type: type);

final _sub1 = _server('1', 'HD-1', 'sub');
final _dub1 = _server('3', 'HD-1', 'dub');

/// Every button, by its control key, with its tooltip.
const _controls = {
  'audio': 'Audio',
  'subtitles': 'Subtitles',
  'server': 'Server',
  'web': 'Switch to web player',
  'lock': 'Lock controls',
  'speed': 'Speed',
  'quality': 'Quality',
  'aspect': 'Aspect',
  'next': 'Next episode',
};

/// What each button says sideways (the quality's height comes from the
/// stream: the fake one draws 1920x1080).
const _landscapeWords = [
  'Audio Hindi',
  'Subtitles English',
  'Dub HD-1',
  'Web player',
  'Lock',
  'Speed 1×',
  'Quality Auto (1080p)',
  'Aspect Fit',
  'Next ep',
];

Future<void> _loadMulish() async {
  ByteData bytes(String file) =>
      ByteData.view(File('assets/fonts/$file').readAsBytesSync().buffer);
  final loader = FontLoader('Mulish')
    ..addFont(Future.value(bytes('Mulish-Regular.ttf')))
    ..addFont(Future.value(bytes('Mulish-Bold.ttf')));
  await loader.load();
}

void main() {
  late FakeVideoPlatform platform;
  var switchedToWeb = 0;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    // Real glyph widths: the test font draws every letter a full square.
    await _loadMulish();
  });

  setUp(() {
    afterNextFrame = (action) => action();
    resetSessionAudioPick();
    switchedToWeb = 0;
    platform = FakeVideoPlatform()
      ..audioSupported = true
      ..audioTracks = const [
        VideoAudioTrack(
            id: '1_0', label: 'Japanese', language: 'ja', isSelected: true),
        VideoAudioTrack(
            id: '2_0', label: 'Hindi', language: 'hi', isSelected: false),
      ];
    VideoPlayerPlatform.instance = platform;
  });

  Future<NativePlaybackController> start(WidgetTester tester) async =>
      (await tester.runAsync(() => startNativePlayer(platform, subtitles: const [
            SubtitleTrack(url: 'https://x/en.vtt', lang: 'English')
          ])))!;

  NativePlayerHostUi hostUi({required bool fullscreen}) => NativePlayerHostUi(
        title: 'Shin Chan: The Spicy Kasukabe Dancers in India',
        episodeLine: 'E12 · A very long episode title that has to give way',
        onBack: () {},
        fullscreen: fullscreen,
        onToggleFullscreen: () {},
        onSwitchToWeb: () => switchedToWeb++,
        servers: [
          PlayerServerChoice(_sub1, 'Sub HD-1'),
          PlayerServerChoice(_dub1, 'Dub HD-1'),
        ],
        selectedServerId: _dub1.id,
        onSelectServer: (_) {},
        onNextEpisode: () {},
      );

  /// The player as the watch page lays it out: 16:9 at the top of an
  /// upright screen, or filling a sideways one (fullscreen).
  Future<void> pumpPlayer(
    WidgetTester tester,
    NativePlaybackController c, {
    required Size screen,
    double devicePixelRatio = 1,
    EdgeInsets padding = EdgeInsets.zero,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.physicalSize = screen * devicePixelRatio;
    tester.view.padding = FakeViewPadding(
      left: padding.left * devicePixelRatio,
      right: padding.right * devicePixelRatio,
    );
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final sideways = screen.width > screen.height;
    final player = NativePlayerView(
      player: c,
      hostUi: hostUi(fullscreen: sideways),
      controlsVisible: true.obs,
      onToggleControls: () {},
      onInteract: () {},
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: sideways
            ? SizedBox.expand(child: player)
            : Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                    width: screen.width,
                    height: screen.width * 9 / 16,
                    child: player),
              ),
      ),
    ));
    await tester.pump();
  }

  Finder control(String key) => find.byKey(ValueKey('control-$key'));

  void expectEveryOptionReachable(WidgetTester tester, Size screen) {
    for (final entry in _controls.entries) {
      final button = control(entry.key);
      expect(button.hitTestable(), findsOneWidget, reason: entry.key);
      expect(find.byTooltip(entry.value), findsOneWidget, reason: entry.key);
      final r = tester.getRect(button);
      expect(r.left, greaterThanOrEqualTo(0), reason: entry.key);
      expect(r.right, lessThanOrEqualTo(screen.width + 0.01),
          reason: entry.key);
      // A full touch target.
      expect(r.height, greaterThanOrEqualTo(44), reason: entry.key);
      expect(r.width, greaterThanOrEqualTo(44), reason: entry.key);
    }
    for (final t in ['Back', 'Fullscreen', 'Exit fullscreen']) {
      if (find.byTooltip(t).evaluate().isEmpty) continue;
      expect(find.byTooltip(t).hitTestable(), findsOneWidget, reason: t);
    }
    // No settings menu any more.
    expect(find.byTooltip('Player settings'), findsNothing);
    expect(find.byIcon(Icons.settings_rounded), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    // No two buttons on top of each other.
    final rects = [for (final k in _controls.keys) tester.getRect(control(k))];
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(rects[i].intersect(rects[j]).width > 0.5 &&
                rects[i].intersect(rects[j]).height > 0.5,
            isFalse,
            reason: '${_controls.keys.elementAt(i)} vs '
                '${_controls.keys.elementAt(j)}');
      }
    }
  }

  for (final (name, screen) in const [
    ('360x800', Size(360, 800)),
    ('393x852', Size(393, 852)),
  ]) {
    for (final scale in const [1.0, 1.3]) {
      testWidgets('portrait $name at ${scale}x text: icons only, all reachable',
          (tester) async {
        final c = await start(tester);
        await pumpPlayer(tester, c, screen: screen, textScale: scale);
        expect(tester.takeException(), isNull);
        expectEveryOptionReachable(tester, screen);
        for (final words in _landscapeWords) {
          expect(find.text(words), findsNothing, reason: words);
        }
        // Small value badges where they help.
        expect(find.text('HI'), findsOneWidget);
        expect(find.text('AUTO'), findsOneWidget);
      });
    }
  }

  for (final (name, screen, dpr, cutout) in const [
    ('915x412', Size(915, 412), 1.0, 0.0),
    // 2340x1080 px at 2.625: a Galaxy S25 sideways, camera cutout on one side.
    ('2340x1080 px', Size(2340 / 2.625, 1080 / 2.625), 2.625, 36.0),
  ]) {
    testWidgets('landscape $name: icons with words, all reachable',
        (tester) async {
      final c = await start(tester);
      await pumpPlayer(tester, c,
          screen: screen,
          devicePixelRatio: dpr,
          padding: EdgeInsets.only(left: cutout));
      expect(tester.takeException(), isNull);
      expectEveryOptionReachable(tester, screen);
      for (final words in _landscapeWords) {
        expect(find.text(words).hitTestable(), findsOneWidget, reason: words);
      }
      // Badges are the upright form only.
      expect(find.text('HI'), findsNothing);
    });

    testWidgets('landscape $name at 1.3x text: no overflow, all reachable',
        (tester) async {
      final c = await start(tester);
      await pumpPlayer(tester, c,
          screen: screen,
          devicePixelRatio: dpr,
          padding: EdgeInsets.only(left: cutout),
          textScale: 1.3);
      expect(tester.takeException(), isNull);
      expectEveryOptionReachable(tester, screen);
      // The most useful words stay when room runs short.
      expect(find.text('Quality Auto (1080p)'), findsOneWidget);
    });
  }

  group('pickers', () {
    testWidgets('upright: each button opens its own bottom sheet',
        (tester) async {
      final c = await start(tester);
      await pumpPlayer(tester, c, screen: const Size(360, 800));
      for (final (key, title, row) in const [
        ('quality', 'Quality', '720p'),
        ('audio', 'Audio', 'Japanese'),
        ('subtitles', 'Subtitles', 'Off'),
        ('speed', 'Speed', '1.5×'),
        ('server', 'Server', 'Sub HD-1'),
      ]) {
        await tester.tap(control(key));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget, reason: key);
        expect(
            find.descendant(
                of: find.byType(BottomSheet), matching: find.text(title)),
            findsOneWidget,
            reason: key);
        expect(find.text(row), findsWidgets, reason: key);
        expect(c.sheetOpen.value, isTrue);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(c.sheetOpen.value, isFalse);
      }
    });

    testWidgets('sideways: a panel at the right edge, not a bottom sheet',
        (tester) async {
      final c = await start(tester);
      await pumpPlayer(tester, c, screen: const Size(915, 412));
      await tester.tap(control('speed'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      final normal = tester.getRect(find.text('Normal'));
      expect(normal.left, greaterThan(915 / 2));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('1.5×'));
      await tester.pumpAndSettle();
      expect(c.speed.value, 1.5);
      expect(find.text('Normal'), findsNothing);
      expect(find.text('Speed 1.5×'), findsOneWidget);
    });

    testWidgets('quality lists Auto first, with what it plays', (tester) async {
      final c = await start(tester);
      await pumpPlayer(tester, c, screen: const Size(360, 800));
      await tester.tap(control('quality'));
      await tester.pumpAndSettle();
      final rows = ['Auto (1080p)', '1080p', '720p', '480p'];
      for (final r in rows) {
        expect(find.text(r), findsOneWidget, reason: r);
      }
      for (var i = 1; i < rows.length; i++) {
        expect(tester.getTopLeft(find.text(rows[i])).dy,
            greaterThan(tester.getTopLeft(find.text(rows[i - 1])).dy));
      }
    });

    testWidgets('the web player button hands over at once', (tester) async {
      final c = await start(tester);
      await pumpPlayer(tester, c, screen: const Size(915, 412));
      await tester.tap(find.text('Web player'));
      await tester.pump();
      expect(switchedToWeb, 1);
    });
  });
}
