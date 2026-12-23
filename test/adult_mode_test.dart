import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/adult_mode_actions.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/onboarding/controllers/onboarding_controller.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';

import 'support/fake_device_lock.dart';
import 'support/storage_probe.dart';

/// Answers every request with `{}` and remembers the uri it was asked for.
class _RecordingAdapter implements HttpClientAdapter {
  final List<Uri> seen = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen.add(options.uri);
    return ResponseBody.fromString(jsonEncode({}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// A catalogue whose home answers with [feed], or throws while [fail].
class _Source implements CatalogueSource {
  _Source(this.id, this.feed);

  @override
  final CatalogueId id;
  HomeFeed feed;
  bool fail = false;

  @override
  Future<HomeFeed> home() async {
    if (fail) throw StateError('offline');
    return feed;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AdultMode memoryMode(Map<String, Object?> box) => AdultMode(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
    );

SmallAnimeDetail _card(String title) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: '/series/$title/',
    subCount: 1,
    source: CatalogueId.hindi.key);

void main() {
  // Kiro's two hosts: our backend (hindiAnimeApi) and the anikoto Sub/Dub
  // catalogue, a sibling host with no adult filter.
  const backend = 'https://hindianime.mugenstream.fun';
  const anikoto = 'https://api.mugenstream.fun/anime/anikoto';

  // Turning the mode on drops the lists cached under the old mode, so every
  // group that turns it on needs a box to drop them from.
  setUpAll(() async {
    useTempStorageDir('gs_adult_mode');
    await GetStorage.init();
  });

  group('AdultMode flag', () {
    test('is OFF by default and not yet asked', () {
      final mode = memoryMode({});
      expect(mode.isOn, isFalse);
      expect(mode.enabled.value, isFalse);
      expect(mode.asked, isFalse);
    });

    test('reads a stored ON', () {
      expect(memoryMode({kAdultModeKey: true}).isOn, isTrue);
    });

    test('treats anything but true as OFF', () {
      expect(memoryMode({kAdultModeKey: 'true'}).isOn, isFalse);
      expect(memoryMode({kAdultModeKey: 1}).isOn, isFalse);
    });

    test('setEnabled persists without marking the question asked', () {
      final box = <String, Object?>{};
      memoryMode(box).setEnabled(true);
      expect(box[kAdultModeKey], true);
      expect(box.containsKey(kAdultModeAskedKey), isFalse);
      expect(memoryMode(box).isOn, isTrue);
    });

    test('answer persists the choice and marks the question asked', () {
      final box = <String, Object?>{};
      memoryMode(box).answer(false);
      final reloaded = memoryMode(box);
      expect(reloaded.isOn, isFalse);
      expect(reloaded.asked, isTrue);
    });
  });

  group('isBackendRequest', () {
    test('matches the backend host only', () {
      expect(isBackendRequest(Uri.parse('$backend/home'), backend), isTrue);
      expect(
          isBackendRequest(
              Uri.parse('https://HindiAnime.MugenStream.fun/x'), backend),
          isTrue);
      expect(isBackendRequest(Uri.parse('https://graphql.anilist.co'), backend),
          isFalse);
      expect(isBackendRequest(Uri.parse('$anikoto/spotlight'), backend),
          isFalse,
          reason: 'anikoto is a sibling host with no adult filter');
      expect(isBackendRequest(Uri.parse('https://mugenstream.fun/api'), backend),
          isFalse);
    });

    test('matches nothing without a backend url', () {
      final uri = Uri.parse('$backend/home');
      expect(isBackendRequest(uri, null), isFalse);
      expect(isBackendRequest(uri, ''), isFalse);
      expect(isBackendRequest(uri, 'not a url'), isFalse);
    });
  });

  group('AdultModeInterceptor', () {
    late bool on;
    late _RecordingAdapter adapter;
    late Dio dio;

    setUp(() {
      on = false;
      adapter = _RecordingAdapter();
      dio = Dio(BaseOptions(baseUrl: backend))
        ..httpClientAdapter = adapter
        ..interceptors.add(AdultModeInterceptor(
          isOn: () => on,
          backendBase: () => backend,
          subDubBase: () => anikoto,
        ));
    });

    test('adds nothing while OFF', () async {
      await dio.get('/home', queryParameters: {'page': 2});
      expect(adapter.seen.single.queryParameters, {'page': '2'});
    });

    test('adds adult=1 to backend requests while ON', () async {
      on = true;
      await dio.get('/home', queryParameters: {'page': 2});
      await dio.post('/user', data: {'a': 1});
      expect(adapter.seen[0].queryParameters, {'page': '2', 'adult': '1'});
      expect(adapter.seen[1].queryParameters, {'adult': '1'});
    });

    test('keeps a query written into the path', () async {
      on = true;
      await dio.get('/search?q=naruto');
      expect(adapter.seen.single.queryParameters,
          {'q': 'naruto', 'adult': '1'});
    });

    test('leaves other hosts alone while ON', () async {
      on = true;
      await dio.post('https://graphql.anilist.co', data: {});
      await dio.get('https://mugenstream.fun/api/posts');
      await dio.get('https://api.mugenstream.fun/anime/other/spotlight');
      expect(adapter.seen, hasLength(3));
      for (final uri in adapter.seen) {
        expect(uri.queryParameters.containsKey(kAdultQueryParam), isFalse,
            reason: '$uri');
      }
    });

    test('the Sub/Dub service gets adult=1 too, only under its own path',
        () async {
      on = true;
      await dio.get('$anikoto/spotlight');
      await dio.get('$anikoto/search/naruto', queryParameters: {'page': 1});
      expect(adapter.seen[0].queryParameters, {'adult': '1'});
      expect(adapter.seen[1].queryParameters, {'page': '1', 'adult': '1'});
      on = false;
      await dio.get('$anikoto/spotlight');
      expect(adapter.seen[2].queryParameters, isEmpty);
    });

    test('follows the flag per request, no rebuild needed', () async {
      await dio.get('/home');
      on = true;
      await dio.get('/home');
      on = false;
      await dio.get('/home');
      expect(adapter.seen.map((u) => u.queryParameters['adult']).toList(),
          [null, '1', null]);
    });
  });

  test('every apiDio client carries the 18+ interceptor', () {
    final dio = apiDio(BaseOptions(baseUrl: backend));
    expect(dio.interceptors.whereType<AdultModeInterceptor>(), hasLength(1));
  });

  group('onboarding asks on the way out', () {
    test('Yes is stored and the question marked asked', () async {
      final box = <String, Object?>{};
      var prompts = 0;
      final controller = OnboardingController(
          adultMode: memoryMode(box),
          askAdultMode: () async => true,
          // Yes alone no longer turns the mode on: the phone confirms it.
          unlock: () async {
            prompts++;
            return DeviceLockResult.success;
          });
      await controller.askAdultModeIfNeeded();
      expect(prompts, 1);
      expect(box[kAdultModeKey], true);
      expect(box[kAdultModeAskedKey], true);
      controller.pageController.dispose();
    });

    test('No (or a dismissed sheet) stores OFF and marks it asked', () async {
      final box = <String, Object?>{};
      final controller = OnboardingController(
          adultMode: memoryMode(box), askAdultMode: () async => false);
      await controller.askAdultModeIfNeeded();
      expect(box[kAdultModeKey], false);
      expect(box[kAdultModeAskedKey], true);
      controller.pageController.dispose();
    });

    test('with no screen to ask on, nothing is stored and home asks later',
        () async {
      final box = <String, Object?>{};
      final controller = OnboardingController(
          adultMode: memoryMode(box), askAdultMode: () async => null);
      await controller.askAdultModeIfNeeded();
      expect(box, isEmpty);
      controller.pageController.dispose();
    });

    test('an answered question is not asked again', () async {
      final box = <String, Object?>{};
      memoryMode(box).answer(true);
      var asks = 0;
      final controller = OnboardingController(
          adultMode: memoryMode(box),
          askAdultMode: () async {
            asks++;
            return false;
          });
      await controller.askAdultModeIfNeeded();
      expect(asks, 0);
      expect(box[kAdultModeKey], true);
      controller.pageController.dispose();
    });
  });

  group('the question sheet', () {
    Future<BuildContext> pumpHost(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        }),
      ));
      return ctx;
    }

    testWidgets('No is preselected; Continue answers No', (tester) async {
      final ctx = await pumpHost(tester);
      final answer = askAdultModeQuestion(ctx);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(kAdultModeQuestion), findsOneWidget);
      expect(find.text(kAdultModeExplainer), findsOneWidget);
      expect(
          find.byIcon(Icons.radio_button_checked_rounded), findsOneWidget);
      final noRow = tester.getRect(find.text(kAdultModeNoLabel));
      final checked =
          tester.getRect(find.byIcon(Icons.radio_button_checked_rounded));
      expect((checked.center.dy - noRow.center.dy).abs(), lessThan(12),
          reason: 'the checked mark is on the No row');

      await tester.tap(find.text(kAdultModeContinueLabel));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });

    testWidgets('picking Yes then Continue answers Yes', (tester) async {
      final ctx = await pumpHost(tester);
      final answer = askAdultModeQuestion(ctx);
      await tester.pumpAndSettle();
      await tester.tap(find.text(kAdultModeYesLabel));
      await tester.pump();
      await tester.tap(find.text(kAdultModeContinueLabel));
      await tester.pumpAndSettle();
      expect(await answer, isTrue);
    });

    testWidgets('dismissing the sheet counts as No', (tester) async {
      final ctx = await pumpHost(tester);
      final answer = askAdultModeQuestion(ctx);
      await tester.pumpAndSettle();
      await tester.tap(find.text(kAdultModeYesLabel));
      await tester.pump();
      // A tap on the barrier above the sheet.
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });

    testWidgets('large text: nothing overflows', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2.0)),
          child: child!,
        ),
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        }),
      ));
      askAdultModeQuestion(ctx);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('one-time question for existing viewers', () {
    late Map<String, Object?> box;

    setUpAll(() async {
      useTempStorageDir('gs_adult_once');
      await GetStorage.init();
    });

    late FakeDeviceLock phone;

    setUp(() {
      box = {};
      AdultMode.debugInstance = memoryMode(box);
      // The phone's lock, confirming whoever asks.
      phone = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = phone;
    });
    tearDown(() {
      AdultMode.debugInstance = null;
      DeviceLock.debugInstance = null;
      Get.reset();
    });

    Future<BuildContext> pumpHome(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        }),
      ));
      return ctx;
    }

    testWidgets('is shown once; Continue on No keeps it OFF and is remembered',
        (tester) async {
      final ctx = await pumpHome(tester);
      final asking = maybeAskAdultModeOnce(ctx);
      await tester.pumpAndSettle();
      expect(find.text(kAdultModeQuestion), findsOneWidget);

      await tester.tap(find.text(kAdultModeContinueLabel));
      await tester.pumpAndSettle();
      await asking;
      expect(box[kAdultModeAskedKey], true);
      expect(box[kAdultModeKey], false);

      final again = maybeAskAdultModeOnce(ctx);
      await tester.pumpAndSettle();
      await again;
      expect(find.text(kAdultModeQuestion), findsNothing);
    });

    testWidgets('the Settings row flips the mode and confirms with a notice',
        (tester) async {
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(body: AdultModeRow()),
      ));
      expect(find.text('18+ mode'), findsOneWidget);
      expect(find.text(kAdultModeSummary), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      await tester.tap(find.byType(Switch));
      await tester.pump();
      // The phone's answer arrives a beat after the tap.
      await tester.pump();
      expect(phone.prompts, 1);
      expect(box[kAdultModeKey], true);
      expect(box[kAdultModeAskedKey], true);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('18+ mode on'), findsOneWidget);

      await tester.tap(find.text('18+ mode'));
      await tester.pump();
      expect(phone.prompts, 1, reason: 'turning off asks nothing');
      expect(box[kAdultModeKey], false);
      expect(find.text('18+ mode off'), findsOneWidget);
      // Let the notices time out.
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('opened from the banner, the row is scrolled to and lit',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: const [
              SizedBox(height: 1500),
              AdultModeRow(highlight: true),
            ]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('adult-mode-row'));
      final rect = tester.getRect(row);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(640));
      Color wash() => (tester.widget<AnimatedContainer>(row).decoration
              as BoxDecoration?)
          ?.color ??
          Colors.transparent;
      expect(wash(), kAdultModeRowHighlight);
      await tester.pump(AdultModeRow.highlightFor);
      await tester.pumpAndSettle();
      expect(wash(), Colors.transparent);
    });

    testWidgets('is never shown to a viewer who answered at onboarding',
        (tester) async {
      memoryMode(box).answer(false);
      final ctx = await pumpHome(tester);
      final asking = maybeAskAdultModeOnce(ctx);
      await tester.pumpAndSettle();
      await asking;
      expect(find.text(kAdultModeQuestion), findsNothing);
    });
  });

  group('turning the mode on or off', () {
    late GetStorage box;
    late Map<String, Object?> flags;
    late AdultMode mode;
    late _Source hindi;
    late _Source sub;
    late List<SmallAnimeDetail> best;
    late bool bestFails;
    late HiAnimeHomeController home;

    setUpAll(() async {
      useTempStorageDir('gs_adult_apply');
      await GetStorage.init();
    });

    setUp(() async {
      box = GetStorage();
      await box.erase();
      flags = {};
      mode = memoryMode(flags);
      hindi = _Source(CatalogueId.hindi, [
        [_card('h-adult'), _card('h-safe')],
        [_card('r-adult')],
        [],
        [],
      ]);
      sub = _Source(CatalogueId.anikoto, [
        [_card('s1')],
        [],
        [],
      ]);
      best = [_card('b-adult')];
      bestFails = false;
      home = HiAnimeHomeController(
        sourceOf: (id) => id == CatalogueId.anikoto ? sub : hindi,
        filter: HomeFilter(box: box),
        box: box,
        bestFetcher: (_) async {
          if (bestFails) throw StateError('offline');
          return best;
        },
      );
      await home.refreshHome();
      // What the old mode left in storage.
      for (final key in [...kAdultFilteredCacheKeys, 'homeFeed_anikoto']) {
        await box.write(key, ['old']);
      }
    });

    test('the cached lists of both catalogues are dropped',
        () async {
      mode.setEnabled(true);
      final changed = await applyAdultMode(false,
          mode: mode, box: box, home: () => null);
      expect(changed, isTrue);
      for (final key in kAdultFilteredCacheKeys) {
        expect(box.hasData(key), isFalse, reason: key);
      }
      expect(kAdultFilteredCacheKeys,
          containsAll(['homeFeed_hindi', 'homeFeed_anikoto', 'bestWeekList',
            'bestMonthList']));
    });

    test('an unchanged mode touches nothing', () async {
      final changed = await applyAdultMode(false,
          answered: true, mode: mode, box: box, home: () => home);
      expect(changed, isFalse);
      expect(flags[kAdultModeAskedKey], true);
      for (final key in kAdultFilteredCacheKeys) {
        expect(box.read(key), ['old'], reason: key);
      }
    });

    test('turning OFF reloads the Hindi shelves and empties best-of in place',
        () async {
      mode.setEnabled(true);
      expect(home.hinHero.map((e) => e.title), ['h-adult', 'h-safe']);
      hindi.feed = [
        [_card('h-safe')],
        [],
        [],
        [],
      ];
      best = [];
      await applyAdultMode(false, mode: mode, box: box, home: () => home);
      expect(home.hinHero.map((e) => e.title), ['h-safe']);
      expect(home.hinRecent, isEmpty);
      expect(home.bestWeek, isEmpty);
      expect(home.bestMonth, isEmpty);
      expect(home.subHero.map((e) => e.title), ['s1'],
          reason: 'Sub/Dub is refetched, here with the same answer');
      expect(mode.isOn, isFalse);
    });

    test('turning OFF offline empties the shelves rather than keep old titles',
        () async {
      mode.setEnabled(true);
      hindi.fail = true;
      bestFails = true;
      await applyAdultMode(false, mode: mode, box: box, home: () => home);
      expect(home.hinHero, isEmpty);
      expect(home.hinRecent, isEmpty);
      expect(home.bestWeek, isEmpty);
      expect(home.subHero, isNotEmpty);
    });

    test('turning ON offline keeps the shelves as they are', () async {
      hindi.fail = true;
      bestFails = true;
      final changed = await applyAdultMode(true,
          mode: mode,
          box: box,
          home: () => home,
          unlock: () async => DeviceLockResult.success);
      expect(changed, isTrue);
      expect(home.hinHero, isNotEmpty);
      expect(home.bestWeek, isNotEmpty);
      expect(mode.isOn, isTrue);
    });
  });
}
