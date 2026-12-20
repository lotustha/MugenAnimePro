import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_view.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_servers.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

Server _server(String id, String label, String type) =>
    Server(id: id, serverId: 's$id', label: label, type: type);

void main() {
  late FakeVideoPlatform platform;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() {
    afterNextFrame = (action) => action();
    resetSessionAudioPick();
    platform = FakeVideoPlatform();
    VideoPlayerPlatform.instance = platform;
  });

  test('playerServerChoices lists sub, dub, raw with prefixed labels', () {
    final info = EpisodeInfo(
      status: true,
      subServers: [_server('1', 'HD-1', 'sub'), _server('2', 'HD-2', 'sub')],
      dubServers: [_server('3', 'HD-1', 'dub')],
    );
    expect(playerServerChoices(info).map((c) => c.label),
        ['Sub HD-1', 'Sub HD-2', 'Dub HD-1']);
    expect(playerServerChoices(info).map((c) => c.group),
        ['Sub', 'Sub', 'Dub']);
    expect(playerServerChoices(EpisodeInfo.unavailable()), isEmpty);
  });

  test('a Hindi server that names its language carries no Dub prefix', () {
    // Everything from the Hindi backend is in the dub list. The label says
    // the audio; the group is still there for a caller to sort on.
    final info = EpisodeInfo(status: true, dubServers: [
      _server('Server 1', 'Server 1', 'iframe'),
      _server('Server 2', 'Server 2 Hindi', 'iframe'),
      _server('Server 3', 'Server 3 Japanese (Sub)', 'iframe'),
    ]);
    final choices = playerServerChoices(info);
    expect(choices.map((c) => c.label),
        ['Dub Server 1', 'Server 2 Hindi', 'Server 3 Japanese (Sub)']);
    expect(choices.map((c) => c.group), ['Dub', 'Dub', 'Dub']);
  });

  test('playingGroupFirst goes by the group, not the label', () {
    final info = EpisodeInfo(
      status: true,
      subServers: [_server('1', 'HD-1', 'sub'), _server('2', 'HD-2', 'sub')],
      dubServers: [_server('3', 'HD-1', 'dub')],
    );
    final all = playerServerChoices(info);
    // Dub is playing: it leads, and the order inside a group is kept.
    expect(playingGroupFirst(all, '3').map((c) => c.label),
        ['Dub HD-1', 'Sub HD-1', 'Sub HD-2']);
    expect(playingGroupFirst(all, '2').map((c) => c.label),
        ['Sub HD-1', 'Sub HD-2', 'Dub HD-1']);
    // Nothing playing from this list: as it came.
    expect(playingGroupFirst(all, 'gone').map((c) => c.label),
        ['Sub HD-1', 'Sub HD-2', 'Dub HD-1']);

    // One group whose labels start with different words: grouping by the
    // label's first word used to pull "Server 2 Hindi" to the front and
    // leave "Dub Server 1" behind it.
    final hindi = playerServerChoices(EpisodeInfo(status: true, dubServers: [
      _server('Server 1', 'Server 1', 'iframe'),
      _server('Server 2', 'Server 2 Hindi', 'iframe'),
      _server('Server 3', 'Server 3 English', 'iframe'),
    ]));
    expect(playingGroupFirst(hindi, 'Server 2').map((c) => c.label),
        ['Dub Server 1', 'Server 2 Hindi', 'Server 3 English']);
  });

  final sub1 = _server('1', 'HD-1', 'sub');
  final sub2 = _server('2', 'HD-2', 'sub');
  final dub1 = _server('3', 'HD-1', 'dub');
  const tracks = [SubtitleTrack(url: 'https://x/en.vtt', lang: 'English')];

  Future<NativePlaybackController> start(WidgetTester tester,
          {List<SubtitleTrack> subtitles = tracks,
          void Function(NativePlayerPrefs)? onPrefsChanged}) async =>
      (await tester.runAsync(() => startNativePlayer(platform,
          subtitles: subtitles, onPrefsChanged: onPrefsChanged)))!;

  Future<void> pumpView(
    WidgetTester tester,
    NativePlaybackController c, {
    List<PlayerServerChoice>? servers,
    void Function(Server)? onSelect,
    RxBool? visible,
    double width = 400,
    SubDubAudio? audio,
    void Function(SubDubAudio)? onSelectAudio,
    String? serverNote,
  }) async {
    // An upright phone: the pickers are bottom sheets.
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NativePlayerView(
          player: c,
          hostUi: NativePlayerHostUi(
            title: 'T',
            onBack: () {},
            fullscreen: false,
            onToggleFullscreen: () {},
            servers: servers ??
                [
                  PlayerServerChoice(sub1, 'Sub HD-1'),
                  PlayerServerChoice(dub1, 'Dub HD-1'),
                ],
            selectedServerId: sub1.id,
            onSelectServer: onSelect,
            serverNote: serverNote,
            audio: audio,
            onSelectAudio: onSelectAudio,
          ),
          controlsVisible: (visible ?? true.obs),
          onToggleControls: () {},
          onInteract: () {},
        ),
      ),
    ));
    await tester.pump();
  }

  Finder control(String key) => find.byKey(ValueKey('control-$key'));

  /// Opens the picker behind the control bar button [key].
  Future<void> openPicker(WidgetTester tester, String key) async {
    await tester.tap(control(key));
    await tester.pumpAndSettle();
  }

  /// The button's TalkBack name and value: what it is set to.
  void expectValue(WidgetTester tester, String key, String name, String value) {
    final handle = tester.ensureSemantics();
    expect(tester.getSemantics(control(key)),
        isSemantics(label: name, value: value),
        reason: key);
    handle.dispose();
  }

  Finder rowOf(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(InkWell));

  Finder checkIn(String label) => find.descendant(
      of: rowOf(label), matching: find.byIcon(Icons.check_rounded));

  testWidgets('each button says what it is set to', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c);
    expectValue(tester, 'quality', 'Quality', 'Auto (1080p)');
    expectValue(tester, 'subtitles', 'Subtitles', 'English');
    expectValue(tester, 'speed', 'Speed', '1×');
    expectValue(tester, 'server', 'Server', 'Sub HD-1');
  });

  testWidgets('a picker has a title and a Close button, and no menu above it',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c);
    await openPicker(tester, 'speed');
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('Speed')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.byTooltip('Close')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.byTooltip('Back')),
        findsNothing);
    expect(find.descendant(of: sheet, matching: find.text('Quality')),
        findsNothing);
    expect(c.sheetOpen.value, isTrue);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(c.sheetOpen.value, isFalse);
  });

  testWidgets('a very long server name is cut short on a 320 dp screen',
      (tester) async {
    const long = 'Sub a server whose name goes on and on and on and on and '
        'on and on, far past the row';
    final c = await start(tester);
    await pumpView(tester, c, width: 320, servers: [
      PlayerServerChoice(sub1, long),
      PlayerServerChoice(dub1, 'Dub HD-1'),
    ]);
    expect(tester.takeException(), isNull);
    await openPicker(tester, 'server');
    expect(tester.takeException(), isNull);
    expect(tester.getSize(rowOf(long)).width, 320);
    expect(tester.getSize(find.text(long)).width, lessThan(320 - 32));
    expect(checkIn(long), findsOneWidget);
  });

  testWidgets('speed: pick 1.5x, the picker closes, it is kept',
      (tester) async {
    NativePlayerPrefs? saved;
    final c = await start(tester, onPrefsChanged: (p) => saved = p);
    await pumpView(tester, c);
    await openPicker(tester, 'speed');
    await tester.runAsync(() async {
      await tester.tap(find.text('1.5×'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expectValue(tester, 'speed', 'Speed', '1.5×');
    expect(platform.speeds.last, 1.5);
    expect(saved?.speed, 1.5);
  });

  testWidgets('quality: 720p swaps the controller, for this episode only',
      (tester) async {
    NativePlayerPrefs? saved;
    final c = await start(tester, onPrefsChanged: (p) => saved = p);
    await pumpView(tester, c);
    await openPicker(tester, 'quality');
    await tester.runAsync(() async {
      await tester.tap(find.text('720p'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(
        platform.created.last.uri, 'https://cdn.example/stream/720/index.m3u8');
    expectValue(tester, 'quality', 'Quality', '720p');
    // Handed to the page, which keeps it for this episode (and does not
    // store it: NativePlayerPrefs.load always starts on Auto).
    expect(saved?.quality, '720p');
  });

  testWidgets('subtitles: Off, size and background', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c);
    expect(c.subtitle.value, 'English');
    await openPicker(tester, 'subtitles');
    await tester.tap(find.text('Large'));
    await tester.pump();
    expect(c.subtitleSize.value, SubtitleSize.large);
    // The picked size is the off-white action pill with dark text; the
    // others rest on the sheet.
    BoxDecoration chip(String label) => tester
        .widget<Container>(find
            .ancestor(of: find.text(label), matching: find.byType(Container))
            .first)
        .decoration as BoxDecoration;
    expect(chip('Large').color, AppColors.action);
    expect(tester.widget<Text>(find.text('Large')).style!.color,
        AppColors.onAction);
    expect(chip('Small').color, AppColors.surfaceElevated);
    expect(tester.widget<Text>(find.text('Small')).style!.color,
        AppColors.text);
    // A size chip is a touch target of its own.
    expect(tester.getSize(find.ancestor(
            of: find.text('Small'), matching: find.byType(Container)).first)
        .height, greaterThanOrEqualTo(44));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(c.subtitleBackground.value, isTrue);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(c.subtitle.value, isNull);
    expectValue(tester, 'subtitles', 'Subtitles', 'Off');
  });

  group('captions', () {
    Future<NativePlaybackController> pumpCaption(WidgetTester tester,
        {NativePlayerPrefs? prefs}) async {
      final c = (await tester
          .runAsync(() => startNativePlayer(platform, prefs: prefs)))!;
      await tester.pumpWidget(MaterialApp(
          home: Material(child: Center(child: PlayerCaption(c, 'Hello')))));
      return c;
    }

    TextStyle style(WidgetTester tester) =>
        tester.widget<Text>(find.text('Hello')).style!;
    Finder box() => find.descendant(
        of: find.byType(PlayerCaption), matching: find.byType(DecoratedBox));

    testWidgets('by default: white w600 text, no box, a black outline',
        (tester) async {
      await pumpCaption(tester);
      expect(box(), findsNothing);
      final s = style(tester);
      expect(s.color, Colors.white);
      expect(s.fontWeight, FontWeight.w600);
      expect(s.fontSize, 17);

      final shadows = s.shadows!;
      for (final shadow in shadows) {
        expect(shadow.color.withValues(alpha: 1), const Color(0xFF000000));
        expect(shadow.color.a, closeTo(0.9, 0.02));
      }
      // An outline: one copy 1.5 px towards each corner.
      final corners = shadows.where((s) => s.blurRadius < 3).toList();
      expect(corners.map((s) => s.offset).toSet(), {
        const Offset(-1.5, -1.5),
        const Offset(1.5, -1.5),
        const Offset(-1.5, 1.5),
        const Offset(1.5, 1.5),
      });
      expect(corners, hasLength(4));
      // Plus one soft shadow under it.
      expect(shadows.where((s) => s.blurRadius == 3), hasLength(1));
      expect(shadows, hasLength(5));
    });

    testWidgets(
        'with the background on: the black 70% box, normal weight, no outline',
        (tester) async {
      await pumpCaption(tester,
          prefs: NativePlayerPrefs(subtitleBackground: true));
      final decoration =
          tester.widget<DecoratedBox>(box()).decoration as BoxDecoration;
      expect(decoration.color, const Color(0xB3000000));
      final s = style(tester);
      expect(s.color, Colors.white);
      // Mulish ships 400 and 700 only: w600 would draw bold on the box.
      expect(s.fontWeight, FontWeight.normal);
      expect(s.shadows, isNull);
    });

    testWidgets('follow the size and the background toggle live',
        (tester) async {
      final c = await pumpCaption(tester);
      c.setSubtitleSize(SubtitleSize.large);
      c.setSubtitleBackground(true);
      await tester.pump();
      expect(style(tester).fontSize, 21);
      expect(box(), findsOneWidget);
      expect(style(tester).shadows, isNull);
      expect(style(tester).fontWeight, FontWeight.normal);

      c.setSubtitleBackground(false);
      await tester.pump();
      expect(box(), findsNothing);
      expect(style(tester).shadows, hasLength(5));
      expect(style(tester).fontWeight, FontWeight.w600);
    });
  });

  testWidgets('server: pick Dub HD-1 calls back and closes', (tester) async {
    Server? picked;
    final c = await start(tester);
    await pumpView(tester, c, onSelect: (s) => picked = s);
    await openPicker(tester, 'server');
    await tester.tap(find.text('Dub HD-1'));
    await tester.pumpAndSettle();
    expect(picked, same(dub1));
    expect(find.byType(BottomSheet), findsNothing);
    expect(c.sheetOpen.value, isFalse);
  });

  testWidgets('server: the page\'s note sits under the rows', (tester) async {
    const note = 'No Hindi audio for this episode right now';
    final c = await start(tester);
    await pumpView(tester, c, serverNote: note);
    await openPicker(tester, 'server');
    expect(find.text(note), findsOneWidget);
    // Under the last server, and not something to tap.
    expect(tester.getTopLeft(find.text(note)).dy,
        greaterThan(tester.getBottomLeft(find.text('Dub HD-1')).dy));
    expect(rowOf(note), findsNothing);
    await tester.tap(find.text('Dub HD-1'));
    await tester.pumpAndSettle();

    // It belongs to the servers: no other picker shows it.
    await openPicker(tester, 'speed');
    expect(find.text(note), findsNothing);
  });

  testWidgets('server: no note, no line', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c);
    await openPicker(tester, 'server');
    expect(find.textContaining('No Hindi audio'), findsNothing);
  });

  testWidgets('one server and no tracks: no Server and no Subtitles button',
      (tester) async {
    final c = await start(tester, subtitles: const []);
    await pumpView(tester, c, servers: [PlayerServerChoice(sub2, 'Sub HD-2')]);
    expect(find.byTooltip('Subtitles'), findsNothing);
    expect(find.byTooltip('Server'), findsNothing);
    expect(find.byTooltip('Speed'), findsOneWidget);
  });

  testWidgets('CC opens Subtitles; a tap outside closes; Speed opens Speed',
      (tester) async {
    final c = await start(tester);
    await pumpView(tester, c);
    await tester.tap(find.byTooltip('Subtitles'));
    await tester.pumpAndSettle();
    expect(find.text('Text size'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(c.sheetOpen.value, isFalse);
    await tester.tap(find.byTooltip('Speed'));
    await tester.pumpAndSettle();
    expect(find.text('0.75×'), findsOneWidget);
  });

  testWidgets('controls stay up while a picker is open', (tester) async {
    final c = await start(tester);
    final visible = false.obs;
    await pumpView(tester, c, visible: visible);
    await tester.pump(const Duration(milliseconds: 300));
    // The controls' own fade, found from one of their buttons.
    double controlsOpacity() => tester
        .widget<AnimatedOpacity>(find
            .ancestor(
                of: find.byTooltip('Speed'),
                matching: find.byType(AnimatedOpacity))
            .first)
        .opacity;
    expect(c.player.value!.value.isPlaying, isTrue);
    expect(c.sheetOpen.value, isFalse);
    expect(controlsOpacity(), 0.0);
    c.sheetOpen.value = true;
    await tester.pumpAndSettle();
    expect(controlsOpacity(), 1.0);
  });

  group('audio', () {
    const japanese = VideoAudioTrack(
        id: '1_0', label: 'Japanese', language: 'ja', isSelected: true);
    const hindi = VideoAudioTrack(
        id: '2_0', label: 'Hindi', language: 'hi', isSelected: false);

    testWidgets('the Audio button says what plays: Hindi, picked for the viewer',
        (tester) async {
      platform
        ..audioSupported = true
        ..audioTracks = const [japanese, hindi];
      final c = await start(tester);
      await pumpView(tester, c);
      expectValue(tester, 'audio', 'Audio', 'Hindi');
      expect(find.text('HI'), findsOneWidget);
    });

    testWidgets('one track, no tracks, or a platform without them: no button',
        (tester) async {
      platform
        ..audioSupported = true
        ..audioTracks = const [hindi];
      var c = await start(tester);
      await pumpView(tester, c);
      expect(find.byTooltip('Audio'), findsNothing);

      platform.audioTracks = const [];
      c = await start(tester);
      await pumpView(tester, c);
      expect(find.byTooltip('Audio'), findsNothing);
    });

    testWidgets('the Audio picker lists the tracks with a check',
        (tester) async {
      platform
        ..audioSupported = true
        ..audioTracks = const [japanese, hindi];
      final c = await start(tester);
      await pumpView(tester, c);
      await openPicker(tester, 'audio');

      expect(tester.getSize(rowOf('Japanese')).height, 52);
      expect(tester.getSize(rowOf('Hindi')).height, 52);
      expect(tester.widget<Icon>(checkIn('Hindi')).color, AppColors.text);
      expect(checkIn('Japanese'), findsNothing);
      final handle = tester.ensureSemantics();
      expect(tester.getSemantics(find.text('Hindi')),
          isSemantics(isSelected: true));
      expect(tester.getSemantics(find.text('Japanese')),
          isNot(isSemantics(isSelected: true)));
      handle.dispose();
    });

    testWidgets('picking a track selects it, saves the language, closes',
        (tester) async {
      platform
        ..audioSupported = true
        ..audioTracks = const [japanese, hindi];
      final saved = <String?>[];
      final c = await start(tester,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      await pumpView(tester, c);
      await openPicker(tester, 'audio');
      await tester.runAsync(() async {
        await tester.tap(find.text('Japanese'));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      });
      await tester.pumpAndSettle();

      // Hindi asked for at the start, then the viewer's Japanese.
      expect(platform.audioSelections, [(0, '2_0'), (0, '1_0')]);
      expect(saved.last, 'ja');
      expect(sessionAudioPick,
          const AudioPick(language: 'ja', label: 'Japanese'));
      expect(c.sheetOpen.value, isFalse);
      expectValue(tester, 'audio', 'Audio', 'Japanese');

      await openPicker(tester, 'audio');
      expect(checkIn('Japanese'), findsOneWidget);
      expect(checkIn('Hindi'), findsNothing);
    });

    testWidgets('a long track name is cut short, at large text too',
        (tester) async {
      const long =
          'Hindi (Dolby Digital Plus 5.1 Surround, Director Commentary)';
      platform
        ..audioSupported = true
        ..audioTracks = const [
          VideoAudioTrack(
              id: '1_0', label: long, language: 'hi', isSelected: true),
          japanese,
        ];
      final c = await start(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpView(tester, c);
      expect(tester.takeException(), isNull);
      expectValue(tester, 'audio', 'Audio', long);

      await openPicker(tester, 'audio');
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.text(long)).width, lessThan(400));
      expect(checkIn(long), findsOneWidget);
    });

    testWidgets('the Audio picker says so when the stream is down to one track',
        (tester) async {
      platform
        ..audioSupported = true
        ..audioTracks = const [japanese, hindi];
      final c = await start(tester);
      await pumpView(tester, c);
      await openPicker(tester, 'audio');

      // What a reload onto a one-track quality leaves behind.
      c.audioTracks.clear();
      c.audioTrack.value = null;
      await tester.pumpAndSettle();

      expect(find.text('This stream has one audio track'), findsOneWidget);
      expect(find.text('Hindi'), findsNothing);
    });
  });

  group('Sub or Dub (one track per stream)', () {
    testWidgets(
        'the Audio button names the language, and its picker switches group',
        (tester) async {
      final picked = <SubDubAudio>[];
      final c = await start(tester);
      await pumpView(tester, c,
          audio: SubDubAudio.sub, onSelectAudio: picked.add);
      expect(control('audio'), findsOneWidget);
      expect(find.text('This stream has one audio track'), findsNothing);
      expectValue(tester, 'audio', 'Audio', 'Japanese');

      await openPicker(tester, 'audio');
      expect(checkIn('Japanese (Sub)'), findsOneWidget);
      expect(find.text('English (Dub)'), findsOneWidget);
      await tester.tap(find.text('English (Dub)'));
      await tester.pumpAndSettle();
      expect(picked, [SubDubAudio.dub]);
    });

    testWidgets('the one playing: closes, picks nothing', (tester) async {
      final picked = <SubDubAudio>[];
      final c = await start(tester);
      await pumpView(tester, c,
          audio: SubDubAudio.sub, onSelectAudio: picked.add);
      await openPicker(tester, 'audio');
      await tester.tap(find.text('Japanese (Sub)'));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
      expect(find.text('English (Dub)'), findsNothing);
    });

    testWidgets('no switch without both groups: no Audio button',
        (tester) async {
      final c = await start(tester);
      await pumpView(tester, c);
      expect(control('audio'), findsNothing);
    });
  });

  testWidgets('the selected row is announced as selected', (tester) async {
    final c = await start(tester);
    await pumpView(tester, c);
    await openPicker(tester, 'speed');
    final handle = tester.ensureSemantics();
    expect(tester.getSemantics(find.text('Normal')),
        isSemantics(isSelected: true));
    expect(tester.getSemantics(find.text('1.5×')),
        isNot(isSemantics(isSelected: true)));
    handle.dispose();
  });
}
