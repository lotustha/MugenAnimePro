import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/content/wallpaper_files.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/wallpapers/wallpaper_set_resume.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';
import 'package:suraj_anime/theme/theme.dart';

import 'content_test_support.dart';

/// A [WallpaperFiles] that only counts its sweeps. It has a fetch of its
/// own, so nothing of the app's real cache is behind it.
class _SweepCounter extends WallpaperFiles {
  _SweepCounter()
      : super(fetch: (url, onProgress) async => throw const SocketException('x'));

  int sweeps = 0;
  Object? error;

  @override
  Future<void> sweep() async {
    sweeps++;
    final e = error;
    if (e != null) throw e;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final t0 = DateTime(2026, 12, 4, 10);

  setUp(Get.reset);
  tearDown(Get.reset);

  /// A navigator with an overlay, which is all a notice needs.
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      home: const Scaffold(body: Text('the shell')),
    ));
    await tester.pump();
  }

  Future<GetStorage> box(WidgetTester tester) async =>
      (await tester.runAsync(() => tempBox('wallpaper_set_resume')))!;

  /// Lets the notice come in.
  Future<void> shown(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Past the notice's four seconds and its way out.
  Future<void> gone(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  testWidgets(
      'a fresh marker: the Wallpapers tab, the notice, the key gone, and '
      'the temp folders swept', (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter();
    final asked = <HomeTab>[];
    WallpaperSetMarker.write(b, WallpaperTarget.lock, now: t0);

    resumeAfterWallpaperSet(
      box: b,
      show: (tab) {
        asked.add(tab);
        return true;
      },
      files: files,
      now: t0.add(const Duration(seconds: 20)),
    );
    await shown(tester);

    expect(asked, [HomeTab.wallpapers]);
    expect(find.text('Wallpaper set'), findsOneWidget);
    expect(find.text('Lock screen'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    // No action on it: there is nothing to undo.
    expect(find.byType(TextButton), findsNothing);
    expect(b.hasData(WallpaperSetMarker.key), isFalse);
    expect(files.sweeps, 1);

    await gone(tester);
    expect(find.text('Wallpaper set'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each target has its own line in the notice', (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    const lines = {
      WallpaperTarget.home: 'Home screen',
      WallpaperTarget.lock: 'Lock screen',
      WallpaperTarget.both: 'Home and lock screen',
    };
    expect(lines.keys, WallpaperTarget.values);
    for (final entry in lines.entries) {
      WallpaperSetMarker.write(b, entry.key, now: t0);
      resumeAfterWallpaperSet(
          box: b, show: (_) => true, files: _SweepCounter(), now: t0);
      await shown(tester);
      expect(find.text('Wallpaper set'), findsOneWidget,
          reason: '${entry.key}');
      expect(find.text(entry.value), findsOneWidget, reason: '${entry.key}');
      await gone(tester);
    }
  });

  testWidgets('no marker: no notice, the tab is left alone, still swept',
      (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter();
    final asked = <HomeTab>[];

    resumeAfterWallpaperSet(
      box: b,
      show: (tab) {
        asked.add(tab);
        return true;
      },
      files: files,
      now: t0,
    );
    await shown(tester);

    expect(asked, isEmpty);
    expect(find.text('Wallpaper set'), findsNothing);
    expect(files.sweeps, 1);
  });

  testWidgets('a stale marker: no notice, the key gone, still swept',
      (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter();
    final asked = <HomeTab>[];
    WallpaperSetMarker.write(b, WallpaperTarget.both, now: t0);

    resumeAfterWallpaperSet(
      box: b,
      show: (tab) {
        asked.add(tab);
        return true;
      },
      files: files,
      now: t0.add(const Duration(minutes: 3)),
    );
    await shown(tester);

    expect(asked, isEmpty);
    expect(find.text('Wallpaper set'), findsNothing);
    expect(b.hasData(WallpaperSetMarker.key), isFalse);
    expect(files.sweeps, 1);
  });

  testWidgets('a malformed marker: no notice, the key gone, no throw',
      (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter();
    b.write(WallpaperSetMarker.key, 'x');

    resumeAfterWallpaperSet(
        box: b, show: (_) => true, files: files, now: t0);
    await shown(tester);

    expect(find.text('Wallpaper set'), findsNothing);
    expect(b.hasData(WallpaperSetMarker.key), isFalse);
    expect(files.sweeps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Wallpapers switched off (show answers false): the notice still '
      'shows', (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final asked = <HomeTab>[];
    WallpaperSetMarker.write(b, WallpaperTarget.home, now: t0);

    resumeAfterWallpaperSet(
      box: b,
      show: (tab) {
        asked.add(tab);
        return false;
      },
      files: _SweepCounter(),
      now: t0,
    );
    await shown(tester);

    expect(asked, [HomeTab.wallpapers]);
    expect(find.text('Wallpaper set'), findsOneWidget);
    expect(find.text('Home screen'), findsOneWidget);
    await gone(tester);
  });

  testWidgets('a show that throws: the notice still shows, and it is swept',
      (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter();
    WallpaperSetMarker.write(b, WallpaperTarget.both, now: t0);

    resumeAfterWallpaperSet(
      box: b,
      show: (_) => throw StateError('no shell'),
      files: files,
      now: t0,
    );
    await shown(tester);

    expect(find.text('Wallpaper set'), findsOneWidget);
    expect(find.text('Home and lock screen'), findsOneWidget);
    expect(files.sweeps, 1);
    expect(tester.takeException(), isNull);
    await gone(tester);
  });

  testWidgets('a sweep that fails is nobody’s problem', (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter()..error = const FileSystemException('busy');
    WallpaperSetMarker.write(b, WallpaperTarget.lock, now: t0);

    resumeAfterWallpaperSet(
        box: b, show: (_) => true, files: files, now: t0);
    await shown(tester);

    expect(files.sweeps, 1);
    expect(find.text('Wallpaper set'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await gone(tester);
  });

  testWidgets('called a second time: the marker was taken, so no second notice',
      (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    final files = _SweepCounter();
    WallpaperSetMarker.write(b, WallpaperTarget.lock, now: t0);

    resumeAfterWallpaperSet(
        box: b, show: (_) => true, files: files, now: t0);
    resumeAfterWallpaperSet(
        box: b, show: (_) => true, files: files, now: t0);
    await shown(tester);

    expect(find.text('Wallpaper set'), findsOneWidget);
    expect(files.sweeps, 2);
    await gone(tester);
  });

  testWidgets('with no overlay yet it does nothing and does not throw',
      (tester) async {
    final b = await box(tester);
    final files = _SweepCounter();
    WallpaperSetMarker.write(b, WallpaperTarget.lock, now: t0);

    resumeAfterWallpaperSet(
        box: b, show: (_) => true, files: files, now: t0);
    await tester.pump();

    expect(b.hasData(WallpaperSetMarker.key), isFalse);
    expect(files.sweeps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no ad service is registered, and nothing asked for one',
      (tester) async {
    await pumpApp(tester);
    final b = await box(tester);
    WallpaperSetMarker.write(b, WallpaperTarget.lock, now: t0);
    resumeAfterWallpaperSet(
        box: b, show: (_) => true, files: _SweepCounter(), now: t0);
    await shown(tester);
    expect(Get.isRegistered<AdsService>(), isFalse);
    expect(tester.takeException(), isNull);
    await gone(tester);
  });
}
