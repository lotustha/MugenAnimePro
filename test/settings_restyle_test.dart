import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/kiro_fonts.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/data/mugen_api_service.dart';
import 'package:suraj_anime/app/model/catalog_app.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/modules/settings/controllers/settings_controller.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/modules/settings/views/settings_view.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(
        backgroundColor: KiroTokens.background,
        body: SingleChildScrollView(child: child),
      ),
    );

Future<void> _loadMulish() async {
  final loader = FontLoader('Mulish');
  for (final f in ['Regular', 'Bold']) {
    loader.addFont(rootBundle.load('assets/fonts/Mulish-$f.ttf'));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _loadMulish();
    await loadKiroFonts();
  });
  testWidgets('SettingsSection: a Mugen Pro label-md caption over one grouped card',
      (tester) async {
    await tester.pumpWidget(_host(const SettingsSection(
      title: 'Playback',
      rows: [KiroListRow(title: 'A'), KiroListRow(title: 'B')],
    )));
    final caption = tester.widget<Text>(find.text('Playback'));
    expect(caption.style!.fontFamily, KiroTokens.bodyFont);
    expect(caption.style!.fontSize, 12);
    expect(caption.style!.fontWeight, FontWeight.w600);
    expect(caption.style!.color, KiroTokens.onSurfaceVariant);
    expect(find.byType(KiroListGroup), findsOneWidget);
    expect(find.byType(Divider), findsOneWidget);
    // 24 above the caption, 8 between caption and card.
    final top = tester.getTopLeft(find.text('Playback')).dy;
    final card = tester.getTopLeft(find.byType(KiroListGroup)).dy;
    expect(top, greaterThanOrEqualTo(24));
    expect(card - tester.getBottomLeft(find.text('Playback')).dy, 8);
  });

  testWidgets('PlayerSelector: two pills, current selected, tap reports',
      (tester) async {
    PlayerPreference? got;
    await tester.pumpWidget(_host(PlayerSelector(
      value: PlayerPreference.native,
      onChanged: (v) => got = v,
    )));
    expect(find.byType(KiroPill), findsNWidgets(2));
    final native = tester.widget<KiroPill>(
        find.widgetWithText(KiroPill, 'Native (recommended)'));
    final web =
        tester.widget<KiroPill>(find.widgetWithText(KiroPill, 'Web player'));
    expect(native.selected, isTrue);
    expect(web.selected, isFalse);
    // The explanation is still there.
    expect(find.textContaining('Native is faster'), findsOneWidget);
    await tester.tap(find.text('Web player'));
    expect(got, PlayerPreference.web);
  });

  testWidgets('PlayerSelector: pills hug their labels, side by side from the start',
      (tester) async {
    // A KiroPill centres itself in the width it is given; in a Wrap that is
    // the whole line, which stacked the two pills down the middle of the
    // card on a phone (seen on a Mi, 393 dp wide).
    tester.view.physicalSize = const Size(900, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(PlayerSelector(
        value: PlayerPreference.native, onChanged: (_) {})));
    final native = find.widgetWithText(KiroPill, 'Native (recommended)');
    final web = find.widgetWithText(KiroPill, 'Web player');
    expect(tester.getTopLeft(native).dy, tester.getTopLeft(web).dy);
    expect(tester.getTopLeft(native).dx, tester.getTopLeft(find.text('Player')).dx);
    expect(tester.getTopLeft(web).dx, greaterThan(tester.getTopRight(native).dx));
  });

  testWidgets('PlayerSelector wraps its pills on a narrow screen',
      (tester) async {
    // Tests render with the Ahem font (1em per glyph), far wider than Mulish,
    // so 1.3x text scale is not checkable here; 360 wide is.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        _host(PlayerSelector(value: PlayerPreference.web, onChanged: (_) {})));
    expect(tester.takeException(), isNull);
  });

  group('SettingsView rows', () {
    late _Settings settings;
    late _Billing billing;
    late _Profile profile;
    late _Auth auth;

    setUp(() {
      Get.reset();
      settings = _Settings();
      billing = _Billing();
      profile = _Profile();
      auth = _Auth();
      Get.put<SettingsController>(settings);
      Get.put<BillingService>(billing);
      Get.put<ProfileController>(profile);
      Get.put<AuthServiceProvider>(auth);
      Get.put<MugenApiService>(_Mugen());
      // The 18+ row reads its flag from memory here, not GetStorage.
      final flags = <String, Object?>{};
      AdultMode.debugInstance =
          AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    });
    tearDown(() {
      AdultMode.debugInstance = null;
      Get.reset();
    });

    Future<void> pump(WidgetTester tester, {double width = 360}) async {
      tester.view.physicalSize = Size(width, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        home: const SettingsView(),
        getPages: [
          GetPage(
              name: Routes.VIP_PAGE,
              page: () => const Scaffold(body: Text('vip page'))),
        ],
      ));
      await tester.pump();
    }

    for (final size in const [Size(360, 800), Size(800, 360)]) {
      testWidgets('Mugen Pro page at $size: no overflow, navy page, 44 dp back',
          (tester) async {
        billing.storeAvailable.value = true;
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(GetMaterialApp(
          home: Builder(
              builder: (context) => Scaffold(
                  body: Center(
                      child: TextButton(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => const SettingsView())),
                          child: const Text('open'))))),
        ));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
            tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
            KiroTokens.background);
        expect(tester.getSize(find.byTooltip('Back')), const Size(44, 44));
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a switch row runs its toggle handler', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Anime Recommendations'));
      await tester.pump();
      expect(settings.calls, ['recs:false']);
    });

    testWidgets('the player pills still change the player', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Web player'));
      await tester.pump();
      expect(settings.calls, ['player:web']);
    });

    testWidgets('VIP row is hidden without a store', (tester) async {
      await pump(tester);
      expect(find.text('Go VIP'), findsNothing);
    });

    testWidgets('VIP row shows with a store and opens VIP_PAGE',
        (tester) async {
      billing.storeAvailable.value = true;
      await pump(tester);
      await tester.tap(find.text('Go VIP'));
      await tester.pumpAndSettle();
      expect(find.text('vip page'), findsOneWidget);
    });

    testWidgets('VIP subtitle keeps its price, with no ellipsis at 360',
        (tester) async {
      billing.storeAvailable.value = true;
      billing.teaser = vipTeaserFor('\u20B9149.00');
      await pump(tester);
      final finder = find.text(billing.teaser);
      expect(finder, findsOneWidget);
      final para = tester.renderObject<RenderParagraph>(finder);
      expect(para.didExceedMaxLines, isFalse);
      expect(find.textContaining('149.00'), findsOneWidget);
    });

    testWidgets('clear data, delete account and logout open their confirms',
        (tester) async {
      await pump(tester);
      await tester.tap(find.text('Clear watch history'));
      await tester.pumpAndSettle();
      expect(find.text('Clear history?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(profile.cleared, isEmpty);

      await tester.tap(find.text('Clear My List'));
      await tester.pumpAndSettle();
      expect(find.text('Clear My List?'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(profile.cleared, ['favourites']);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete Account'));
      await tester.pumpAndSettle();
      expect(find.text('Are you sure?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Logout'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Logout'), findsOneWidget);
      await tester.tap(find.text('Yes, Logout'));
      await tester.pumpAndSettle();
      expect(auth.signedOut, 1);
      expect(settings.calls, contains('clearCache'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('long subtitles are not cut at 360', (tester) async {
      await pump(tester);
      for (final t in [
        'Permanently delete your account and data.',
        'https://discord.gg/NFzXVHS4Q9',
        'https://hindianime.mugenstream.fun/privacy/mugen-pro.html',
      ]) {
        final para = tester.renderObject<RenderParagraph>(find.text(t));
        expect(para.didExceedMaxLines, isFalse, reason: t);
      }
    });

    // On a tablet the rows are a centred column of 640; the list itself
    // keeps the width of the page, so it scrolls from the margins too.
    group('the column', () {
      /// [rail] puts the page in a pane that much narrower than the window,
      /// as the shell's side bar does.
      Future<void> pumpAt(WidgetTester tester, Size size,
          {double rail = 0}) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const page = SettingsView();
        await tester.pumpWidget(GetMaterialApp(
          home: rail == 0
              ? page
              : Row(children: [
                  SizedBox(width: rail),
                  const Expanded(child: page),
                ]),
        ));
        await tester.pump();
      }

      List<Rect> groups(WidgetTester tester) => [
            for (final box in tester
                .renderObjectList<RenderBox>(find.byType(KiroListGroup)))
              box.localToGlobal(Offset.zero) & box.size,
          ];

      for (final size in const [Size(776, 1242), Size(1164, 776)]) {
        testWidgets('is 640 wide and centred at $size', (tester) async {
          await pumpAt(tester, size);
          expect(tester.takeException(), isNull);

          final cards = groups(tester);
          expect(cards, isNotEmpty);
          for (final card in cards) {
            expect(card.width, 640);
            expect(card.center.dx, size.width / 2);
          }
          // A caption starts where its card does (4 in, as on a phone).
          expect(
              tester.getRect(find.text('Playback')).left, cards.first.left + 4);
          // The list spans the page: a drag in the margin still scrolls it.
          expect(tester.getSize(find.byType(ListView)).width, size.width);
          final scroll =
              tester.state<ScrollableState>(find.byType(Scrollable).first);
          await tester.dragFrom(const Offset(20, 400), const Offset(0, -200));
          await tester.pump();
          expect(scroll.position.pixels, greaterThan(0));
        });
      }

      testWidgets(
          'in a pane narrower than the column it is the pane, '
          'less the tablet gutter', (tester) async {
        await pumpAt(tester, const Size(776, 1242), rail: 220);

        for (final card in groups(tester)) {
          expect(card.left, 220 + 24);
          expect(card.right, 776 - 24);
        }
      });

      testWidgets('turning the tablet keeps the list where it was scrolled',
          (tester) async {
        await pumpAt(tester, const Size(776, 1242));
        final scroll =
            tester.state<ScrollableState>(find.byType(Scrollable).first);
        scroll.position.jumpTo(180);
        await tester.pump();

        tester.view.physicalSize = const Size(1164, 776);
        await tester.pump();

        expect(
            identical(
                tester.state<ScrollableState>(find.byType(Scrollable).first),
                scroll),
            isTrue);
        expect(scroll.position.pixels, 180);
      });

      testWidgets('a phone keeps its 16 gutter', (tester) async {
        await pumpAt(tester, const Size(390, 844));

        for (final card in groups(tester)) {
          expect(card.left, 16);
          expect(card.right, 390 - 16);
        }
      });

      testWidgets('a phone on its side keeps its 20 gutter', (tester) async {
        await pumpAt(tester, const Size(832, 384));

        final cards = groups(tester);
        expect(cards, isNotEmpty);
        for (final card in cards) {
          expect(card.left, 20);
          expect(card.right, 832 - 20);
        }
      });
    });
  });
}

class _Settings extends GetxController implements SettingsController {
  final calls = <String>[];
  @override
  Rx<AppSettings> appSettings = AppSettings(
    general: GeneralSettings(
        forcedExternalServer: false, language: 'en', show18PlusContent: false),
    notifications: NotificationSettings(
        newEpisodeAlerts: true, animeRecommendations: true),
    advanced: AdvancedSettings(
        cacheEnabled: true, reportIssues: true, watchHistoryEnabled: true),
  ).obs;
  @override
  final appVersion = '1.0'.obs;
  @override
  void toggleAnimeRecommendations(bool v) => calls.add('recs:$v');
  @override
  void setPlayer(PlayerPreference v) => calls.add('player:${v.name}');
  @override
  void clearCache() => calls.add('clearCache');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Billing extends GetxService implements BillingService {
  @override
  final storeAvailable = false.obs;
  final _teaser = 'Every episode unlocked, no ads'.obs;
  set teaser(String v) => _teaser.value = v;
  String get teaser => _teaser.value;
  @override
  String get vipTeaser => _teaser.value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Profile extends GetxController implements ProfileController {
  final cleared = <String>[];
  @override
  final profileRevision = 0.obs;
  @override
  final loadingStats = false.obs;
  @override
  final stats = const ProfileStats().obs;
  @override
  int get favouriteCount => 0;
  @override
  int get historyCount => 0;
  @override
  String get displayName => 'Tester';
  @override
  String? get photoUrl => null;
  @override
  String? get email => null;
  @override
  String? get uid => 'u1';
  @override
  Future<void> clearHistory() async => cleared.add('history');
  @override
  Future<void> clearFavourites() async => cleared.add('favourites');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends GetxService implements AuthServiceProvider {
  int signedOut = 0;
  @override
  dynamic signOut() => signedOut++;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mugen extends GetxService implements MugenApiService {
  @override
  Future<List<CatalogApp>> getCatalogApps() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
