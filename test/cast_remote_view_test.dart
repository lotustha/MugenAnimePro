import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/cast/cast_channel.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/modules/cast/cast_ui.dart';

/// Answers every call with nothing; the remote only reads CastService.
class _QuietCast implements CastPlatform {
  final _events = StreamController<Map>.broadcast();
  @override
  Stream<Map> get events => _events.stream;
  @override
  Future<bool> init() async => true;
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_cast').path,
    );
    await GetStorage.init();
  });

  setUp(() {
    Get.testMode = true;
    Get.put(CastService(platform: _QuietCast()), permanent: true);
  });
  tearDown(Get.reset);

  for (final size in const [Size(411, 914), Size(360, 640)]) {
    testWidgets(
        'the remote builds with no error at ${size.width}x${size.height}',
        (tester) async {
      tester.view.physicalSize = size * 2.625;
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final cast = CastService.to;
      cast.session.value = CastSessionState.connected;
      cast.deviceName.value = 'TV';
      cast.status.value = CastStatus.from(const {
        'player': 'playing',
        'positionMs': 60000,
        'durationMs': 1420000,
        'rate': 1.0,
        'volume': 0.4,
      });
      await tester.pumpWidget(const GetMaterialApp(home: CastRemoteView()));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.text('Speed'), findsOneWidget);
      expect(find.text('Auto-play next episode'), findsOneWidget);
      // The current speed is highlighted.
      final bar = find.byKey(const ValueKey('castSpeed'));
      final pill = tester.widget<AnimatedOpacity>(
          find.descendant(of: bar, matching: find.byType(AnimatedOpacity)));
      expect(pill.opacity, 1);
      final box = tester.getSize(
          find.descendant(of: bar, matching: find.byType(DecoratedBox)).first);
      expect(box.width, greaterThan(20));
      expect(box.height, greaterThan(20));
    });
  }

  group('the remote leaves the stack', () {
    Future<GlobalKey<NavigatorState>> open(WidgetTester tester) async {
      final cast = CastService.to;
      cast.session.value = CastSessionState.connected;
      cast.deviceName.value = 'TV';
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(GetMaterialApp(
          navigatorKey: nav, home: const Scaffold(body: Text('home'))));
      nav.currentState!.push(PageRouteBuilder<void>(
          pageBuilder: (_, __, ___) => const CastRemoteView()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CastRemoteView), findsOneWidget);
      return nav;
    }

    testWidgets('when the session ends', (tester) async {
      await open(tester);
      CastService.to.session.value = CastSessionState.none;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CastRemoteView), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // maybePop took the page on top instead, or nothing: Back from the
    // episode then landed on a remote with no TV behind it.
    testWidgets('and only the remote, when an episode is open over it',
        (tester) async {
      final nav = await open(tester);
      nav.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('episode'))));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      CastService.to.session.value = CastSessionState.none;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('episode'), findsOneWidget);
      nav.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('home'), findsOneWidget);
      expect(find.byType(CastRemoteView, skipOffstage: false), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('connecting card', () {
    testWidgets('says what is happening and offers a way out', (tester) async {
      final cast = CastService.to;
      cast.connectingTo.value = 'Bedroom display';
      await tester.pumpWidget(const GetMaterialApp(
          home: Scaffold(
              body: SizedBox(
                  width: 411, height: 231, child: CastConnectingCard()))));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.text('Getting ready to cast to Bedroom display…'),
          findsOneWidget);
      expect(find.byType(CastWaveIcon), findsOneWidget);

      cast.session.value = CastSessionState.connecting;
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Connecting to Bedroom display…'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('castConnectCancel')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(cast.starting, isFalse);
      expect(cast.session.value, CastSessionState.none);
    });

    testWidgets('the casting card words the TV\'s state', (tester) async {
      expect(
          castStateWord(CastStatus.from(const {'player': 'buffering'}),
              loading: false),
          'Buffering…');
      expect(
          castStateWord(CastStatus.from(const {'player': 'playing'}),
              loading: true),
          'Loading on TV…');
      expect(
          castStateWord(CastStatus.from(const {'player': 'paused'}),
              loading: false),
          'Paused');
    });
  });

  group('Home cast bar', () {
    Future<void> pumpBar(WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(
          home: Scaffold(
              body: Align(
                  alignment: Alignment.bottomCenter, child: MiniCastBar()))));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('hidden when no TV is connected', (tester) async {
      await pumpBar(tester);
      expect(find.byKey(const ValueKey('miniCastBar')), findsNothing);
    });

    testWidgets('after a restart it offers to resume the episode on the TV',
        (tester) async {
      final cast = CastService.to;
      cast.lastCast.value = LastCast(
        episodeKey: 'https://x.io/episode/solo-leveling-1x5',
        series: 'Solo Leveling',
        episodeLabel: 'E5',
        poster: '',
        position: const Duration(minutes: 7, seconds: 11),
        duration: const Duration(minutes: 23, seconds: 40),
        savedAt: DateTime.now(),
      );
      cast.deviceName.value = 'TV';
      // No session: the TV's does not come back by itself after a restart.
      cast.session.value = CastSessionState.none;
      cast.resumeOffer.value = true;
      await pumpBar(tester);
      expect(find.text('Solo Leveling · E5'), findsOneWidget);
      expect(find.text('TV · 7:11'), findsOneWidget);
      expect(find.byKey(const ValueKey('castResume')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('castResumeDismiss')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('castResume')), findsNothing);
    });

    testWidgets('a stale last cast is not offered', (tester) async {
      final cast = CastService.to;
      cast.lastCast.value = LastCast(
        episodeKey: 'k',
        series: 'Solo Leveling',
        episodeLabel: 'E5',
        poster: '',
        position: const Duration(minutes: 7),
        duration: Duration.zero,
        savedAt: DateTime.now().subtract(const Duration(hours: 7)),
      );
      cast.session.value = CastSessionState.none;
      cast.resumeOffer.value = true;
      await pumpBar(tester);
      expect(find.byKey(const ValueKey('castResume')), findsNothing);
      expect(find.byKey(const ValueKey('miniCastBar')), findsNothing);
    });
  });
}
