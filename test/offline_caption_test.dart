import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/offline-player/controllers/offline_player_controller.dart';
import 'package:suraj_anime/app/modules/offline-player/views/offline_caption.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_caption.dart';
import 'package:suraj_anime/app/modules/offline-player/views/offline_player_view.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// What the page reads from its controller, without the controller: the real
/// one cannot be built in a test (Get.find fields, wakelock, secure screen).
/// The bars and the episode drawer are closed, so only the video and the
/// captions are on screen.
class _Page extends GetxController implements OfflinePlayerController {
  _Page(this.player);

  @override
  final VideoPlayerController player;
  @override
  final ready = true.obs;
  @override
  final error = RxnString();
  @override
  final fit = Rx<BoxFit>(BoxFit.contain);
  @override
  final subtitlesOn = true.obs;
  @override
  final upNext = Rxn<DownloadItem>();
  @override
  final controlsVisible = false.obs;
  @override
  final showEpisodes = false.obs;

  @override
  void toggleControls() {}

  @override
  void attachRoute(Route<dynamic>? route) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _vtt = '''WEBVTT

00:00:00.000 --> 00:00:10.000
Hello

00:00:20.000 --> 00:00:30.000
Goodbye
''';

/// The captions of a downloaded episode: the same look as the streaming
/// player's, with the box only for a viewer who turned it on there.
void main() {
  Future<void> pumpCaption(WidgetTester tester, String text,
      {required bool background}) async {
    // A phone on its side, as the page plays.
    await tester.binding.setSurfaceSize(const Size(800, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            PlacedCaption(
              video: const Size(1920, 1080),
              fit: BoxFit.contain,
              controlsVisible: true,
              child: OfflineCaption(text: text, background: background),
            ),
          ],
        ),
      ),
    ));
  }

  TextStyle style(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style!;
  Finder box() => find.descendant(
      of: find.byType(OfflineCaption), matching: find.byType(DecoratedBox));

  testWidgets('bare white text with a black outline, and no box',
      (tester) async {
    await pumpCaption(tester, 'Hello', background: false);

    expect(find.byType(ClosedCaption), findsNothing);
    expect(box(), findsNothing);
    final s = style(tester, 'Hello');
    expect(s.color, Colors.white);
    expect(s.fontWeight, FontWeight.w600);
    expect(s.fontSize, 18);
    // The streaming player's outline: a copy towards each corner, and one
    // soft shadow.
    expect(s.shadows, hasLength(5));
    expect(
        s.shadows!.where((s) => s.blurRadius < 3).map((s) => s.offset).toSet(),
        {
          const Offset(-1.5, -1.5),
          const Offset(1.5, -1.5),
          const Offset(-1.5, 1.5),
          const Offset(1.5, 1.5),
        });
  });

  testWidgets('the black box for a viewer who turned it on in the player',
      (tester) async {
    await pumpCaption(tester, 'Hello', background: true);

    expect(find.byType(ClosedCaption), findsNothing);
    final decoration =
        tester.widget<DecoratedBox>(box()).decoration as BoxDecoration;
    expect(decoration.color, const Color(0xB3000000));
    final s = style(tester, 'Hello');
    expect(s.color, Colors.white);
    expect(s.fontWeight, FontWeight.normal);
    expect(s.fontSize, 18);
    expect(s.shadows, isNull);
  });

  testWidgets('between two lines there is nothing, not an empty box',
      (tester) async {
    await pumpCaption(tester, '', background: true);

    expect(box(), findsNothing);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('centred above the bottom bar, clear of the screen edges',
      (tester) async {
    final long = List.filled(12, 'a long line of dialogue').join(' ');
    await pumpCaption(tester, long, background: false);

    expect(tester.takeException(), isNull);
    final rect = tester.getRect(find.text(long));
    expect(rect.center.dx, closeTo(400, 0.01));
    expect(rect.left, greaterThanOrEqualTo(24));
    expect(rect.right, lessThanOrEqualTo(800 - 24));
    // Controls showing: clear of the bottom bar.
    expect(rect.bottom, 360 - kCaptionControlsClearance);
    expect(tester.widget<Text>(find.text(long)).textAlign, TextAlign.center);
  });

  group('on the page', () {
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    // GetStorage needs a documents directory; keep it out of the repo. One
    // fixed folder, reused by every run: GetStorage holds its file open and
    // has no close, so a folder per run could never be removed.
    final docs = Directory('${Directory.systemTemp.path}'
        '${Platform.pathSeparator}offline_caption_test');
    late GetStorage settings;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      docs.createSync(recursive: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, (call) async => docs.path);
      await GetStorage.init();
    });

    tearDownAll(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProvider, null);
    });

    setUp(() async {
      VideoPlayerPlatform.instance = FakeVideoPlatform()
        ..autoInitDuration = const Duration(minutes: 24);
      // The box the streaming player saves its settings to.
      settings = GetStorage();
      await settings.erase();
    });

    tearDown(Get.reset);

    /// The page over a downloaded episode with a caption file, two seconds
    /// in: "Hello" is the line being spoken.
    Future<_Page> pumpPage(WidgetTester tester,
        {bool subtitlesOn = true, bool captionFile = true}) async {
      await tester.binding.setSurfaceSize(const Size(800, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // The player's calls are answered in the real zone, as in the other
      // player tests.
      final player = (await tester.runAsync(() async {
        final player = VideoPlayerController.networkUrl(
          Uri.parse('http://127.0.0.1:8080/ep/index.m3u8'),
          closedCaptionFile:
              captionFile ? Future.value(WebVTTCaptionFile(_vtt)) : null,
        );
        addTearDown(player.dispose);
        await player.initialize();
        await player.seekTo(const Duration(seconds: 2));
        return player;
      }))!;
      final page = _Page(player)..subtitlesOn.value = subtitlesOn;
      Get.put<OfflinePlayerController>(page);
      await tester.pumpWidget(const MaterialApp(home: OfflinePlayerView()));
      return page;
    }

    test('the box is off until the viewer turns it on in the player', () {
      expect(offlineCaptionBackground(settings), isFalse);

      NativePlayerPrefs(subtitleBackground: true).save(settings);
      expect(offlineCaptionBackground(settings), isTrue);

      NativePlayerPrefs().save(settings);
      expect(offlineCaptionBackground(settings), isFalse);
    });

    testWidgets('the line being spoken is drawn bare, outlined, with no box',
        (tester) async {
      await pumpPage(tester);

      expect(find.byType(ClosedCaption), findsNothing);
      expect(box(), findsNothing);
      final s = style(tester, 'Hello');
      expect(s.fontWeight, FontWeight.w600);
      expect(s.fontSize, 18);
      expect(s.shadows, hasLength(5));
      // Controls hidden: just inside the bottom of the picture, as on
      // streaming services, not up where the bar would be.
      expect(tester.getRect(find.text('Hello')).bottom,
          closeTo(360 - 360 * 0.05 - kCaptionRaise, 0.5));
    });

    testWidgets('the box for a viewer who turned it on in the player',
        (tester) async {
      NativePlayerPrefs(subtitleBackground: true).save(settings);

      await pumpPage(tester);

      expect(find.byType(ClosedCaption), findsNothing);
      expect(box(), findsOneWidget);
      final decoration =
          tester.widget<DecoratedBox>(box()).decoration as BoxDecoration;
      expect(decoration.color, const Color(0xB3000000));
      expect(style(tester, 'Hello').shadows, isNull);
    });

    testWidgets('the line changes as the episode plays on', (tester) async {
      final page = await pumpPage(tester);

      await tester
          .runAsync(() => page.player.seekTo(const Duration(seconds: 15)));
      await tester.pump();
      expect(find.byType(Text), findsNothing);

      await tester
          .runAsync(() => page.player.seekTo(const Duration(seconds: 21)));
      await tester.pump();
      expect(find.text('Goodbye'), findsOneWidget);
    });

    testWidgets('subtitles off: nothing is drawn, until they are turned on',
        (tester) async {
      final page = await pumpPage(tester, subtitlesOn: false);

      expect(find.byType(OfflineCaption), findsNothing);
      expect(find.byType(ClosedCaption), findsNothing);
      expect(find.byType(Text), findsNothing);

      page.subtitlesOn.value = true;
      await tester.pump();
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets(
        'turned on while paused: the line shows without the playhead moving',
        (tester) async {
      final page =
          await pumpPage(tester, subtitlesOn: false, captionFile: false);

      // As the CC button does it: on, then the file is read and handed to
      // the player.
      page.subtitlesOn.value = true;
      await tester.pump();
      expect(find.byType(Text), findsNothing);
      await tester.runAsync(() => page.player
          .setClosedCaptionFile(Future.value(WebVTTCaptionFile(_vtt))));
      await tester.pump();

      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets(
        'up next: Play now is Mugen Pro\'s primary action, as on Home',
        (tester) async {
      final page = await pumpPage(tester, subtitlesOn: false);

      page.upNext.value = DownloadItem(
        key: 'show-e2',
        animeTitle: 'Show',
        animeDetailUrl: '/show',
        posterUrl: '',
        episodeTitle: 'Two',
        episodeLink: '/show/episode-2',
        season: 1,
        episodeNumber: 2,
        resolution: '720p',
        audioName: '',
        audioLang: '',
        totalBytes: 0,
        videoSegmentCount: 0,
        audioSegmentCount: 0,
        status: DownloadStatus.done,
        createdAt: DateTime(2026),
      );
      await tester.pump();

      final play = tester.widget<ButtonStyleButton>(find.ancestor(
          of: find.text('Play now'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)));
      expect(play.style!.backgroundColor!.resolve(<WidgetState>{}),
          KiroTokens.primaryContainer);
      expect(play.style!.foregroundColor!.resolve(<WidgetState>{}),
          KiroTokens.onPrimaryContainer);
      expect(tester.widget<Text>(find.text('UP NEXT')).style!.color,
          KiroTokens.onSurfaceVariant);
    });
  });
}
