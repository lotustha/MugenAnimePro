import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_party_shelf.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';

/// A party list with the flag on and no service behind it.
class _FakeParties extends GetxController implements WatchPartyListController {
  _FakeParties({this.on = true});
  final bool on;

  @override
  final RxBool loading = false.obs;
  @override
  bool loadedOnce = false;
  final RxList<WatchParty> live = <WatchParty>[].obs;

  @override
  bool get enabled => on;
  @override
  List<WatchParty> get stripParties => live.toList();
  @override
  Future<void> refreshParties() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _party = WatchParty(
  id: 1,
  hostUid: 'h',
  title: 'Room',
  animeTitle: 'Naruto',
  detailUrl: '/series/naruto/',
  episodePath: '/episode/naruto-1x1/',
  posterUrl: '',
  memberCount: 3,
);

/// Android 14+ style nonlinear font scaling at the top system setting:
/// small sizes grow by more than large ones (11 -> 22, 14 -> 26).
class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();
  @override
  double scale(double fontSize) =>
      fontSize <= 11 ? fontSize * 2 : fontSize * 26 / 14;
  @override
  double get textScaleFactor => 26 / 14;
  @override
  TextScaler clamp(
          {double minScaleFactor = 0,
          double maxScaleFactor = double.infinity}) =>
      this;
}

/// Stands in for the party list page.
class _ListPage extends StatelessWidget {
  const _ListPage();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Text('party list page'));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async =>
          Directory.systemTemp.createTempSync('gs_party_shelf').path,
    );
    await GetStorage.init();
  });

  setUp(Get.reset);

  Future<void> pumpShelf(WidgetTester tester,
      {Size size = const Size(420, 800), TextScaler? textScaler}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      getPages: [
        GetPage(name: Routes.WATCH_PARTIES, page: () => const _ListPage()),
      ],
      builder: textScaler == null
          ? null
          : (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: textScaler),
                child: child!,
              ),
      home: const Scaffold(body: HomePartyShelf()),
    ));
    await tester.pump();
  }

  // ---- The flag off: the whole section is absent. ----

  testWidgets('flag-off shelf renders SizedBox.shrink without throwing',
      (tester) async {
    // The real controller, flag off (no serverConfig written): the Obx must
    // still read an observable before returning, or GetX throws.
    Get.put(WatchPartyListController());

    final errors = <FlutterErrorDetails>[];
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details);
    addTearDown(() => FlutterError.onError = originalOnError);

    await pumpShelf(tester);

    expect(errors, isEmpty,
        reason:
            'the disabled Obx path must not throw "improper use of a GetX"');
    expect(find.text('Watch parties'), findsNothing);

    final shrink = find.descendant(
      of: find.byType(HomePartyShelf),
      matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.width == 0.0 && w.height == 0.0),
    );
    expect(shrink, findsOneWidget,
        reason: 'disabled shelf must render exactly SizedBox.shrink()');
  });

  testWidgets('flag off with parties known still renders nothing',
      (tester) async {
    Get.put<WatchPartyListController>(
        _FakeParties(on: false)..live.add(_party));
    await pumpShelf(tester);
    expect(find.text('Watch parties'), findsNothing);
    expect(find.text('Room'), findsNothing);
    expect(find.text('Join with a code'), findsNothing);
  });

  testWidgets('renders nothing when the controller is not registered',
      (tester) async {
    await pumpShelf(tester);
    expect(find.text('Watch parties'), findsNothing);
  });

  testWidgets('nothing while the first load is in flight', (tester) async {
    Get.put<WatchPartyListController>(_FakeParties()..loading.value = true);
    await pumpShelf(tester);
    expect(find.text('Watch parties'), findsNothing);
    expect(find.text('Join with a code'), findsNothing);
  });

  testWidgets('a refresh with nothing live keeps the heading and card',
      (tester) async {
    // Pull-to-refresh, the first-load retry, opening the list page: none
    // of them may pull the section out from under the viewer.
    Get.put<WatchPartyListController>(_FakeParties()
      ..loadedOnce = true
      ..loading.value = true);
    await pumpShelf(tester);
    expect(find.text('Watch parties'), findsOneWidget);
    expect(find.text('Join with a code'), findsOneWidget);
    expect(find.text('Browse parties'), findsOneWidget);
  });

  // ---- The heading. ----

  testWidgets('heading: title, muted subtitle and See all opening the list',
      (tester) async {
    Get.put<WatchPartyListController>(_FakeParties());
    await pumpShelf(tester);

    expect(find.text('Watch parties'), findsOneWidget);
    expect(find.text('Watch an episode live with friends'), findsOneWidget);
    // The old unlabelled circles are gone.
    expect(find.text('View all'), findsNothing);
    expect(find.text('Join'), findsNothing);

    // The subtitle sits under the title, both at the same left edge.
    final title = tester.getRect(find.text('Watch parties'));
    final sub = tester.getRect(find.text('Watch an episode live with friends'));
    expect(sub.top, greaterThanOrEqualTo(title.bottom));
    expect(sub.left, title.left);

    expect(find.bySemanticsLabel('See all Watch parties'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('seeAll:Watch parties')));
    await tester.pumpAndSettle();
    expect(find.text('party list page'), findsOneWidget);
  });

  // ---- Nothing live: the empty-state card. ----

  testWidgets('no live parties: one card with both buttons, no lone circle',
      (tester) async {
    Get.put<WatchPartyListController>(_FakeParties());
    await pumpShelf(tester);

    expect(find.text('No live parties right now — start one from any episode'),
        findsOneWidget);
    expect(find.text('Join with a code'), findsOneWidget);
    expect(find.text('Browse parties'), findsOneWidget);
    // No strip of circles.
    expect(find.byType(ListView), findsNothing);
    expect(find.bySemanticsLabel('Join a watch party with a code'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Browse live watch parties'), findsOneWidget);
    for (final label in [
      'Join a watch party with a code',
      'Browse live watch parties'
    ]) {
      expect(
          tester
              .getSemantics(find.bySemanticsLabel(label))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
          reason: label);
    }

    // Both buttons are at least 44 dp tall.
    for (final label in ['Join with a code', 'Browse parties']) {
      final target = find.ancestor(
          of: find.text(label), matching: find.byType(GestureDetector));
      expect(tester.getSize(target.first).height, greaterThanOrEqualTo(44),
          reason: label);
    }

    await tester.tap(find.text('Browse parties'));
    await tester.pumpAndSettle();
    expect(find.text('party list page'), findsOneWidget);
  });

  testWidgets('empty card: Join with a code opens the join-by-code sheet',
      (tester) async {
    Get.put<WatchPartyListController>(_FakeParties());
    await pumpShelf(tester);

    await tester.tap(find.text('Join with a code'));
    await tester.pumpAndSettle();
    expect(find.text('Ask the host for their 6-character invite code.'),
        findsOneWidget);
  });

  // ---- Live parties. ----

  testWidgets('live parties: poster circles, then the Join with a code circle',
      (tester) async {
    Get.put<WatchPartyListController>(_FakeParties()..live.add(_party));
    await pumpShelf(tester);

    expect(find.text('Watch parties'), findsOneWidget);
    expect(find.text('Room'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // member count
    expect(find.text('Ep 1'), findsOneWidget); // episode chip
    expect(find.text('Browse parties'), findsNothing);
    expect(find.text('No live parties right now — start one from any episode'),
        findsNothing);

    final join = find.text('Join with a code');
    expect(join, findsOneWidget);
    expect(find.byIcon(Icons.key_rounded), findsOneWidget);
    expect(tester.getTopLeft(join).dx,
        greaterThan(tester.getTopLeft(find.text('Room')).dx));
    // The label may take two lines.
    expect(tester.widget<Text>(join).maxLines, 2);
    expect(find.bySemanticsLabel(RegExp(r'^Join Room watch party')),
        findsOneWidget);
    expect(find.bySemanticsLabel('Join a watch party with a code'),
        findsOneWidget);

    // A screen reader can activate both circles.
    for (final label in [
      RegExp(r'^Join Room watch party'),
      'Join a watch party with a code'
    ]) {
      expect(
          tester
              .getSemantics(find.bySemanticsLabel(label))
              .getSemanticsData()
              .hasAction(SemanticsAction.tap),
          isTrue,
          reason: '$label');
    }

    // Touch targets of the circles: at least 44 x 44.
    final tile = tester.getSize(find.byKey(const ValueKey(1)));
    expect(tile.width, greaterThanOrEqualTo(44));
    expect(tile.height, greaterThanOrEqualTo(44));

    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.text('Ask the host for their 6-character invite code.'),
        findsOneWidget);
  });

  // ---- Small screens and large text. ----

  for (final live in [false, true]) {
    testWidgets(
        'no overflow at 360x800 and 1.3x text (${live ? 'live' : 'empty'})',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final parties = _FakeParties();
      if (live) {
        for (var i = 1; i <= 6; i++) {
          parties.live.add(WatchParty(
            id: i,
            hostUid: 'h$i',
            title: 'A rather long party name $i',
            animeTitle: 'Naruto',
            detailUrl: '/series/naruto/',
            episodePath: '/episode/naruto-1x$i/',
            posterUrl: '',
            memberCount: 12,
          ));
        }
      }
      Get.put<WatchPartyListController>(parties);
      await pumpShelf(tester, size: const Size(360, 800));

      expect(tester.takeException(), isNull);
      expect(find.text('Watch parties'), findsOneWidget);
      final shelf = tester.getRect(find.byType(HomePartyShelf));
      expect(shelf.right, lessThanOrEqualTo(360));
    });
  }

  testWidgets('join label fits under nonlinear (Android 14) font scaling',
      (tester) async {
    final parties = _FakeParties()..live.add(_party);
    Get.put<WatchPartyListController>(parties);
    await pumpShelf(tester,
        size: const Size(360, 800), textScaler: const _NonlinearScaler());

    expect(tester.takeException(), isNull);
    final strip = tester.getRect(find.byType(ListView));
    final label = tester.getRect(find.text('Join with a code'));
    expect(label.bottom, lessThanOrEqualTo(strip.bottom),
        reason: 'the two-line label must not be clipped by the strip');
  });
}
