import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/filter_pill.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Stands in for the real service, whose field initialisers reach Firebase.
class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;
  int toggles = 0;

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) =>
      myAnimeList.any((a) => a.title == anime.title);

  @override
  void toggleFavorite(SmallAnimeDetail anime) {
    toggles++;
    if (isAnimeInMyList(anime)) {
      myAnimeList.removeWhere((a) => a.title == anime.title);
    } else {
      myAnimeList.add(anime);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title, {String source = 'anikoto'}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: '', // no network in tests
      detailUrl: '/$source/${title.toLowerCase().replaceAll(' ', '-')}',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: source,
    );

Widget _host(Widget child) => GetMaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

/// [_host] with the system text size at [scale].
Widget _hostScaled(Widget child, double scale) => GetMaterialApp(
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: page!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

/// A VIP account: the header shows its badge.
class _VipSettings extends GetxService implements GlobalSettingsProvider {
  @override
  RxBool globalShowAds = false.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// The windows the layouts are judged in. The tablet is a Xiaomi Pad 7. The
// test binding's own window (800 x 600) is a tablet too, by its short side,
// so a test about the phone layout says which window it means.
const _phone = Size(390, 844);
const _phoneSideways = Size(832, 384);
const _tabletUpright = Size(776, 1242);
const _tabletSideways = Size(1164, 776);

String _name(Size s) => '${s.width.toInt()}x${s.height.toInt()}';

/// Makes the test's window [size] at 1x, from a `setUp` or a test.
void _window(Size size, {double pixelRatio = 1}) {
  final view =
      TestWidgetsFlutterBinding.instance.platformDispatcher.implicitView!;
  view.physicalSize = size * pixelRatio;
  view.devicePixelRatio = pixelRatio;
  addTearDown(view.reset);
}

/// A swipe to the next title: most of the card's width, whatever that is.
Future<void> _swipeNext(WidgetTester tester) async {
  final width = tester.getSize(find.byType(PageView)).width;
  await tester.drag(find.byType(PageView), Offset(-width * 0.7, 0));
}

/// The tablet card's poster: a 2:3 box.
Finder _posterBox() => find.descendant(
      of: find.byType(HomeBillboard),
      matching: find.byWidgetPredicate(
          (w) => w is AspectRatio && (w.aspectRatio - 2 / 3).abs() < 1e-6),
    );

/// Whether the one-line text found by [f] is drawn whole: not cut to an
/// ellipsis and not squeezed narrower than its words.
bool _whole(WidgetTester tester, Finder f) {
  final p = tester.renderObject<RenderParagraph>(f);
  return !p.didExceedMaxLines &&
      p.size.width >= p.getMaxIntrinsicWidth(double.infinity).floorToDouble();
}

void main() {
  var n = 0;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_billboard').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(Get.reset);

  group('spotlightMeta', () {
    test('type, episodes and age rating', () {
      final a = SmallAnimeDetail(
        title: 'x',
        imageUrl: '',
        detailUrl: '/x',
        subCount: 0,
        type: 'TV',
        episodeCount: 12,
        ageRating: '13+',
      );
      expect(spotlightMeta(a), 'TV  ·  12 eps  ·  13+');
    });

    test('capitalises a lower-case type', () {
      final a = SmallAnimeDetail(
        title: 'x',
        imageUrl: '',
        detailUrl: '/x',
        subCount: 0,
        type: 'series',
        episodeCount: 19,
      );
      expect(spotlightMeta(a), 'Series  ·  19 eps');
    });

    test('omits missing parts', () {
      final a = SmallAnimeDetail(
        title: 'x',
        imageUrl: '',
        detailUrl: '/x',
        subCount: 0,
        type: '',
        ageRating: '18+',
      );
      expect(spotlightMeta(a), '18+');
      expect(
        spotlightMeta(SmallAnimeDetail(
            title: 'x', imageUrl: '', detailUrl: '/x', subCount: 0)),
        '',
      );
    });

    test('a movie adds its duration', () {
      final a = SmallAnimeDetail(
        title: 'x',
        imageUrl: '',
        detailUrl: '/x',
        subCount: 0,
        type: 'Movie',
        episodeCount: 1,
        duration: '1h 50m',
      );
      expect(spotlightMeta(a), 'Movie  ·  1 ep  ·  1h 50m');
    });
  });

  // What the billboard does is the same on a phone and on a tablet, whatever
  // the card looks like: every case runs in each window.
  for (final window in const [_phone, _tabletUpright, _tabletSideways]) {
  group('HomeBillboard in a ${_name(window)} window', () {
    late _FakeStorage storage;

    setUp(() {
      _window(window);
      storage = _FakeStorage();
      Get.put<LocalStorageService>(storage);
    });

    testWidgets('shows the first title, Play and My List', (tester) async {
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta'), _item('Gamma')],
        showBadges: false,
      )));
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('My List'), findsOneWidget);
      expect(find.byType(LanguageBadge), findsNothing);
    });

    testWidgets('My List toggles the favourite and flips its label',
        (tester) async {
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta')],
        showBadges: false,
      )));
      await tester.tap(find.text('My List'));
      await tester.pump();
      expect(storage.toggles, 1);
      expect(find.text('In My List'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });

    testWidgets('with showBadges a hindi item carries the Hindi badge',
        (tester) async {
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha', source: 'hindi'), _item('Beta')],
        showBadges: true,
      )));
      expect(find.byType(LanguageBadge), findsOneWidget);
      expect(find.text('Hindi'), findsOneWidget);
    });

    testWidgets('a late catalogue appending items keeps the visible title',
        (tester) async {
      final first = [_item('Alpha'), _item('Beta'), _item('Gamma')];
      await tester.pumpWidget(_host(HomeBillboard(
        key: const ValueKey('bb'),
        items: first,
        showBadges: true,
      )));
      // Swipe to the second title.
      await _swipeNext(tester);
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);

      await tester.pumpWidget(_host(HomeBillboard(
        key: const ValueKey('bb'),
        items: [...first, _item('Hin One', source: 'hindi')],
        showBadges: true,
      )));
      await tester.pump();
      expect(find.text('Beta'), findsOneWidget);
    });

    testWidgets('interleaved late items keep the visible title too',
        (tester) async {
      final a = _item('Alpha'), b = _item('Beta'), c = _item('Gamma');
      await tester.pumpWidget(_host(HomeBillboard(
        key: const ValueKey('bb'),
        items: [a, b, c],
        showBadges: true,
      )));
      await _swipeNext(tester);
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);

      // All mode alternates: a, h0, b, h1, c -- Beta moves to index 2.
      await tester.pumpWidget(_host(HomeBillboard(
        key: const ValueKey('bb'),
        items: [
          a,
          _item('Hin Zero', source: 'hindi'),
          b,
          _item('Hin One', source: 'hindi'),
          c,
        ],
        showBadges: true,
      )));
      // The very next frame already shows Beta: no flash of Hin Zero.
      await tester.pump();
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Hin Zero'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
    });

    testWidgets('a zero-width pass renders a spacer, not a crash',
        (tester) async {
      await tester.pumpWidget(_host(SizedBox(
        width: 0,
        child: HomeBillboard(
          items: [_item('Alpha'), _item('Beta')],
          showBadges: false,
        ),
      )));
      expect(tester.takeException(), isNull);
      expect(find.byType(PageView), findsNothing);
    });

    testWidgets('empty list holds the same height without throwing',
        (tester) async {
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta')],
        showBadges: false,
      )));
      final full = tester.getSize(find.byType(HomeBillboard)).height;

      await tester.pumpWidget(_host(const HomeBillboard(
        items: [],
        showBadges: false,
      )));
      expect(tester.takeException(), isNull);
      expect(find.text('Play'), findsNothing);
      expect(tester.getSize(find.byType(HomeBillboard)).height, full);
    });

    testWidgets('auto-advances after 7 s, not while held', (tester) async {
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta'), _item('Gamma')],
        showBadges: false,
      )));
      final gesture =
          await tester.startGesture(tester.getCenter(find.byType(PageView)));
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      // Cancel rather than lift: a lift is a tap, which opens the detail page.
      await gesture.cancel();
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
    });
    testWidgets('does not auto-advance while off-screen', (tester) async {
      final onScreen = ValueNotifier(false);
      addTearDown(onScreen.dispose);
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta'), _item('Gamma')],
        showBadges: false,
        onScreen: onScreen,
      )));
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);

      onScreen.value = true;
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);

      // Leaving mid-interval cancels the pending advance.
      await tester.pump(const Duration(seconds: 3));
      onScreen.value = false;
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
    });

    testWidgets('auto-advance survives a frame with no page view',
        (tester) async {
      // Same instance both times, so didUpdateWidget never reschedules.
      final billboard = HomeBillboard(
        items: [_item('Alpha'), _item('Beta'), _item('Gamma')],
        showBadges: false,
      );
      Widget at(double width) => _host(Center(
            child: SizedBox(width: width, child: billboard),
          ));

      await tester.pumpWidget(at(0));
      expect(find.byType(PageView), findsNothing);
      // The timer fires while the page view is not laid out.
      await tester.pump(const Duration(seconds: 8));

      await tester.pumpWidget(at(400));
      expect(find.text('Alpha'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
    });
  });
  }

  group('tabletBillboardHeight', () {
    test('360 at the usual text sizes', () {
      expect(tabletBillboardHeight(TextScaler.noScaling), 360);
      expect(tabletBillboardHeight(const TextScaler.linear(0.85)), 360);
      expect(tabletBillboardHeight(const TextScaler.linear(1.3)), 360);
    });

    test('taller only when the text needs it, and whole pixels', () {
      final big = tabletBillboardHeight(const TextScaler.linear(2));
      expect(big, greaterThan(360));
      expect(big, lessThan(480));
      expect(big, big.roundToDouble());
      expect(tabletBillboardHeight(const TextScaler.linear(3)),
          greaterThan(big));
    });
  });

  // The phone card, pinned: the tablet layouts must not move it.
  group('HomeBillboard on a phone', () {
    setUp(() => Get.put<LocalStorageService>(_FakeStorage()));

    Text title(WidgetTester tester) => tester.widget<Text>(find.text('Alpha'));

    testWidgets(
        'upright (390x844): the poster card, 358 wide and 1.32 times as '
        'tall, text centred over the art, dots under the card',
        (tester) async {
      final semantics = tester.ensureSemantics();
      _window(_phone);
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta')],
        showBadges: false,
      )));
      final card = tester.getRect(find.byType(PageView));
      expect(card.left, 16);
      expect(card.width, 358);
      expect(card.height, closeTo(358 * 1.32, 0.01));
      final clip = tester.widget<ClipRRect>(find
          .ancestor(of: find.byType(PageView), matching: find.byType(ClipRRect))
          .first);
      expect(clip.borderRadius, BorderRadius.circular(14));
      expect(_posterBox(), findsNothing);

      expect(title(tester).textAlign, TextAlign.center);
      expect(title(tester).style!.fontSize, 26);
      expect(tester.getRect(find.text('Alpha')).center.dx,
          closeTo(card.center.dx, 0.5));
      // Play and My List share the foot of the card, 16 in from its edges.
      final play = tester.getRect(find.widgetWithText(FilledButton, 'Play'));
      final list = tester.getRect(find.widgetWithText(FilledButton, 'My List'));
      expect(play.left, card.left + 16);
      expect(list.right, card.right - 16);
      expect(play.top, list.top);
      expect(play.bottom, card.bottom - 16);

      // The dots are on the page, in the 26 px under the card.
      final dots = tester.getRect(find.bySemanticsLabel('Title 1 of 2'));
      expect(dots.top, greaterThanOrEqualTo(card.bottom));
      expect(tester.getSize(find.byType(HomeBillboard)).height,
          closeTo(358 * 1.32 + 26, 0.01));
      semantics.dispose();
    });

    testWidgets(
        'turned sideways (832x384) it is still the phone card: 640 wide, '
        'centred, no poster box beside the text', (tester) async {
      final semantics = tester.ensureSemantics();
      _window(_phoneSideways);
      await tester.pumpWidget(_host(HomeBillboard(
        items: [_item('Alpha'), _item('Beta')],
        showBadges: false,
      )));
      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byType(PageView));
      expect(card.width, 640);
      expect(card.left, (832 - 640) / 2);
      // Never more than 62% of the screen, never under 240.
      expect(card.height, 240);
      expect(_posterBox(), findsNothing);
      expect(title(tester).textAlign, TextAlign.center);
      expect(title(tester).style!.fontSize, 30);
      final dots = tester.getRect(find.bySemanticsLabel('Title 1 of 2'));
      expect(dots.top, greaterThanOrEqualTo(card.bottom));
      expect(tester.getSize(find.byType(HomeBillboard)).height, 240 + 26);
      semantics.dispose();
    });
  });

  group('HomeFilterPills', () {
    late HomeFilter filter;

    setUp(() async {
      final name = 'billboard_pills_${n++}';
      await GetStorage.init(name);
      final box = GetStorage(name);
      await box.erase();
      filter = Get.put(HomeFilter(box: box));
    });

    testWidgets('tapping Hindi sets the filter', (tester) async {
      await tester.pumpWidget(_host(const HomeFilterPills()));
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Sub/Dub'), findsOneWidget);
      expect(find.text('Categories'), findsOneWidget);
      await tester.tap(find.text('Hindi'));
      await tester.pump();
      expect(filter.filter.value, LanguageFilter.hindi);
    });

    testWidgets('Categories is absent under Sub/Dub', (tester) async {
      filter.set(LanguageFilter.subDub);
      await tester.pumpWidget(_host(const HomeFilterPills()));
      expect(find.text('Categories'), findsNothing);
      await tester.tap(find.text('All'));
      await tester.pump();
      expect(find.text('Categories'), findsOneWidget);
    });

    for (final (window, gutter) in const [
      (_phone, 16.0),
      (_phoneSideways, 16.0),
      (_tabletUpright, 24.0),
      (_tabletSideways, 24.0),
    ]) {
      testWidgets(
          '${_name(window)}: the first pill starts ${gutter.toInt()} in',
          (tester) async {
        _window(window);
        await tester.pumpWidget(_host(const HomeFilterPills()));
        expect(tester.getRect(find.byType(FilterPill).first).left, gutter);
      });
    }
  });

  group('LanguageBadge', () {
    testWidgets('labels each catalogue', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Row(children: [
          LanguageBadge(CatalogueId.anikoto),
          LanguageBadge(CatalogueId.hindi),
        ]),
      ));
      expect(find.text('Sub/Dub'), findsOneWidget);
      expect(find.text('Hindi'), findsOneWidget);
    });
  });

  group('HomeHeaderBar', () {
    testWidgets('is transparent at the top and solid after scrolling',
        (tester) async {
      _window(_phone);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          extendBodyBehindAppBar: true,
          appBar: HomeHeaderBar(scroll: scroll),
          body: ListView(
            controller: scroll,
            children: const [SizedBox(height: 3000)],
          ),
        ),
      ));
      expect(find.text('Mugen Pro'), findsOneWidget);
      expect(headerOpacity(tester), 0);

      scroll.jumpTo(400);
      await tester.pump();
      expect(headerOpacity(tester), 1);
    });

    testWidgets('the logo beside the name is the Mugen Pro mark, 32 x 20 as drawn',
        (tester) async {
      _window(_phone);
      final semantics = tester.ensureSemantics();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(appBar: HomeHeaderBar(scroll: scroll)),
      ));
      final header = find.byType(HomeHeaderBar);
      final mark =
          find.descendant(of: header, matching: find.byType(KiroMark));
      expect(mark, findsOneWidget);
      // No picture: the old logo was an image asset.
      expect(find.descendant(of: header, matching: find.byType(Image)),
          findsNothing);

      final size = tester.getSize(mark);
      expect(size.width, 32);
      expect(size.height, closeTo(19.64, 0.1));
      final name = tester.getRect(find.text('Mugen Pro'));
      expect(name.left - tester.getRect(mark).right, 8);
      expect(tester.getRect(mark).center.dy, closeTo(name.center.dy, 1));

      // The name is read once: the mark beside it is decoration.
      expect(find.bySemanticsLabel('Mugen Pro'), findsOneWidget);
      semantics.dispose();
    });

    Future<void> pumpHeader(WidgetTester tester, Size window) async {
      _window(window);
      Get.put<GlobalSettingsProvider>(_VipSettings());
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(appBar: HomeHeaderBar(scroll: scroll)),
      ));
    }

    Finder inHeader(Finder f) =>
        find.descendant(of: find.byType(HomeHeaderBar), matching: f);

    /// The dark band at the top of the bar, there so the icons read over
    /// the phone's full-bleed key art.
    Finder scrim() => inHeader(find.byWidgetPredicate((w) =>
        w is DecoratedBox &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).gradient != null));

    for (final window in const [_tabletUpright, _tabletSideways]) {
      testWidgets(
          'on a tablet (${_name(window)}) the rail carries the logo: no mark '
          'and no name here, the VIP badge and search stay', (tester) async {
        await pumpHeader(tester, window);
        expect(tester.takeException(), isNull);
        expect(inHeader(find.byType(KiroMark)), findsNothing);
        expect(inHeader(find.text('Mugen Pro')), findsNothing);
        expect(inHeader(find.byType(VipBadge)), findsOneWidget);
        // The badge leads the bar, where the logo was.
        final badge = tester.getRect(inHeader(find.text('VIP')));
        expect(badge.left, lessThan(60));
        expect(inHeader(find.byTooltip('Search')), findsOneWidget);
        final search = tester.getRect(
            inHeader(find.widgetWithIcon(IconButton, Icons.search_rounded)));
        expect(search.right, greaterThan(window.width - 16));
        expect(search.width, greaterThanOrEqualTo(48));
        // No scrim: nothing bright runs under the bar here, and a dark band
        // that stops at the rail beside it reads as a box.
        expect(scrim(), findsNothing);
        expect(headerOpacity(tester), 0);
      });
    }

    for (final window in const [_phone, _phoneSideways]) {
      testWidgets(
          'a phone (${_name(window)}) keeps its mark, its name, the badge '
          'and search', (tester) async {
        await pumpHeader(tester, window);
        expect(tester.takeException(), isNull);
        final mark = tester.getRect(inHeader(find.byType(KiroMark)));
        final name = tester.getRect(inHeader(find.text('Mugen Pro')));
        final badge = tester.getRect(inHeader(find.text('VIP')));
        expect(mark.left, 16);
        expect(name.left - mark.right, 8);
        expect(badge.left, greaterThan(name.right));
        expect(inHeader(find.byTooltip('Search')), findsOneWidget);
        expect(scrim(), findsOneWidget);
      });
    }
  });

  // Last in the file: this group loads the app's fonts, and the groups
  // above were written against the test font.
  group('HomeBillboard on a tablet', () {
    late _FakeStorage storage;
    final alpha = _item('Alpha', source: 'hindi');

    setUpAll(() async {
      // The app's own fonts: whether a label fits is a matter of how wide
      // its letters are, and in the test font every letter is a full em.
      for (final (family, files) in const [
        ('Mulish', ['Mulish-Regular', 'Mulish-Bold']),
        ('Poppins', ['Poppins-SemiBold', 'Poppins-Bold']),
      ]) {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
        }
        await loader.load();
      }
    });

    setUp(() {
      storage = _FakeStorage();
      Get.put<LocalStorageService>(storage);
    });

    tearDown(() {
      openAnimeDetailOverride = null;
      openWatchDirectOverride = null;
    });

    Future<void> pump(
      WidgetTester tester,
      Size window, {
      double scale = 1,
      double? paneWidth,
      bool showBadges = true,
    }) async {
      _window(window);
      final Widget board = HomeBillboard(
        items: [alpha, _item('Beta'), _item('Gamma')],
        showBadges: showBadges,
      );
      await tester.pumpWidget(_hostScaled(
        paneWidth == null ? board : SizedBox(width: paneWidth, child: board),
        scale,
      ));
    }

    Rect card(WidgetTester tester) => tester.getRect(find.byType(PageView));
    Finder button(String label) => find.widgetWithText(FilledButton, label);

    /// Everything the card says, each inside the card and clear of the
    /// poster beside it.
    void expectTextSideWhole(WidgetTester tester, {required int count}) {
      final c = card(tester);
      final poster = tester.getRect(_posterBox());
      final parts = <String, Finder>{
        'badge': find.byType(LanguageBadge),
        'title': find.text('Alpha'),
        'facts': find.text('TV  ·  12 eps'),
        'Play': button('Play'),
        'My List': button('My List'),
        'dots': find.bySemanticsLabel('Title 1 of $count'),
      };
      for (final e in parts.entries) {
        final r = tester.getRect(e.value);
        expect(r.left, greaterThanOrEqualTo(c.left + 20), reason: e.key);
        expect(r.right, lessThanOrEqualTo(poster.left - 16), reason: e.key);
        expect(r.top, greaterThanOrEqualTo(c.top + 16), reason: e.key);
        expect(r.bottom, lessThanOrEqualTo(c.bottom - 16), reason: e.key);
      }
      // Read from the top: badge, title, facts, the actions, the dots.
      double top(String k) => tester.getRect(parts[k]!).top;
      double bottom(String k) => tester.getRect(parts[k]!).bottom;
      expect(top('title'), greaterThanOrEqualTo(bottom('badge')));
      expect(top('facts'), greaterThanOrEqualTo(bottom('title')));
      expect(top('Play'), greaterThanOrEqualTo(bottom('facts')));
      expect(top('My List'), greaterThanOrEqualTo(top('Play')));
      expect(top('dots'), greaterThanOrEqualTo(bottom('My List')));
      // The poster keeps its own shape, inside the card.
      expect(poster.width / poster.height, closeTo(2 / 3, 0.001));
      expect(poster.right, c.right - 16);
      expect(poster.top, greaterThanOrEqualTo(c.top + 16));
      expect(poster.bottom, lessThanOrEqualTo(c.bottom - 16));
      // Nothing is cut to an ellipsis.
      for (final l in ['Alpha', 'TV  ·  12 eps', 'Play', 'My List']) {
        expect(_whole(tester, find.text(l)), isTrue, reason: l);
      }
    }

    for (final window in const [_tabletUpright, _tabletSideways]) {
      testWidgets(
          '${_name(window)}: one card 360 tall on surface, the poster 2:3 at '
          'the trailing side, the text and the dots at the leading side',
          (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, window);
        expect(tester.takeException(), isNull);
        final c = card(tester);
        expect(c.left, 24);
        expect(c.right, window.width - 24);
        expect(c.height, 360);
        final clip = tester.widget<ClipRRect>(find
            .ancestor(
                of: find.byType(PageView), matching: find.byType(ClipRRect))
            .first);
        expect(clip.borderRadius, BorderRadius.circular(kCardRadius));
        expect(
            find.ancestor(
                of: find.byType(PageView),
                matching: find.byWidgetPredicate(
                    (w) => w is ColoredBox && w.color == AppColors.surface)),
            findsOneWidget);

        final poster = tester.getRect(_posterBox());
        expect(poster.height, 360 - 32);
        expect(poster.top, c.top + 16);
        expectTextSideWhole(tester, count: 3);

        // The text is set from the leading edge, not centred over art.
        final title = tester.widget<Text>(find.text('Alpha'));
        expect(title.textAlign, isNot(TextAlign.center));
        expect(tester.getRect(find.text('Alpha')).left, c.left + 24);
        expect(tester.getRect(find.byType(LanguageBadge)).left, c.left + 24);
        expect(tester.getRect(button('Play')).left, c.left + 24);
        // Side by side, as on the phone, and no wider than a button reads.
        expect(tester.getRect(button('My List')).top,
            tester.getRect(button('Play')).top);
        expect(tester.getRect(button('Play')).width, lessThanOrEqualTo(240));
        expect(tester.getRect(button('Play')).height,
            greaterThanOrEqualTo(48));

        // The dots are in the card, so nothing but a little air is under it.
        final board = tester.getRect(find.byType(HomeBillboard));
        expect(board.height, greaterThanOrEqualTo(360));
        expect(board.height, lessThan(360 + 26));
        semantics.dispose();
      });

      testWidgets(
          '${_name(window)}: the poster and the title open the title; Play '
          'plays it and My List saves it', (tester) async {
        final opened = <SmallAnimeDetail>[];
        final played = <SmallAnimeDetail>[];
        openAnimeDetailOverride = opened.add;
        openWatchDirectOverride = played.add;
        await pump(tester, window);

        await tester.tap(_posterBox());
        expect(opened, [alpha]);
        await tester.tap(find.text('Alpha'));
        expect(opened, [alpha, alpha]);

        await tester.tap(find.text('Play'));
        await tester.pump();
        expect(played, [alpha]);
        await tester.tap(find.text('My List'));
        await tester.pump();
        expect(storage.toggles, 1);
        expect(find.text('In My List'), findsOneWidget);
        expect(_whole(tester, find.text('In My List')), isTrue);
        // Neither button opened the title as well.
        expect(opened, hasLength(2));
      });

      testWidgets(
          '${_name(window)}: a swipe brings the next title; the dots follow '
          'and stay where they are while the card slides', (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, window);
        final dots = tester.getRect(find.bySemanticsLabel('Title 1 of 3'));
        final titleAt = tester.getRect(find.text('Alpha')).left;

        final gesture = await tester.startGesture(card(tester).center);
        await gesture.moveBy(const Offset(-60, 0));
        await gesture.moveBy(const Offset(-200, 0));
        await tester.pump();
        expect(tester.getRect(find.text('Alpha')).left, lessThan(titleAt - 100));
        expect(tester.getRect(find.bySemanticsLabel('Title 1 of 3')), dots);
        await gesture.moveBy(Offset(-card(tester).width * 0.5, 0));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(find.text('Beta'), findsOneWidget);
        expect(find.text('Alpha'), findsNothing);
        expect(tester.getRect(find.bySemanticsLabel('Title 2 of 3')), dots);
        // The next title is laid out the same way.
        expect(tester.getRect(find.text('Beta')).left, titleAt);
        expect(_posterBox(), findsOneWidget);
        semantics.dispose();
      });

      for (final scale in [1.3, 2.0]) {
        testWidgets(
            '${_name(window)} at text scale $scale: nothing overflows and '
            'nothing is cut; the card grows only if the text needs it',
            (tester) async {
          final semantics = tester.ensureSemantics();
          await pump(tester, window, scale: scale);
          expect(tester.takeException(), isNull);
          final c = card(tester);
          expect(c.height, greaterThanOrEqualTo(360));
          if (scale <= 1.3) expect(c.height, 360);
          expectTextSideWhole(tester, count: 3);

          // The longer labels the buttons can take fit as well, and the
          // card does not change size under them.
          storage.myWatchedHistoryList.add(alpha);
          await tester.tap(find.text('My List'));
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(_whole(tester, find.text('Continue')), isTrue);
          expect(_whole(tester, find.text('In My List')), isTrue);
          expect(card(tester), c);
          semantics.dispose();
        });
      }
    }

    testWidgets(
        'the empty card holds the same shape, with a place for the poster',
        (tester) async {
      await pump(tester, _tabletUpright);
      final full = tester.getSize(find.byType(HomeBillboard));
      await tester.pumpWidget(_hostScaled(
          const HomeBillboard(items: [], showBadges: true), 1));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(HomeBillboard)), full);
      final poster = tester.getRect(_posterBox());
      expect(poster.width / poster.height, closeTo(2 / 3, 0.001));
      expect(poster.right, _tabletUpright.width - 24 - 16);
    });

    for (final (window, pane) in const [
      // The smallest tablet, alone and beside the shell's rail.
      (Size(600, 960), null),
      (Size(600, 960), 520.0),
      // The Pad 7's panes beside the rail, upright and sideways.
      (_tabletUpright, 696.0),
      (_tabletSideways, 944.0),
    ]) {
      testWidgets(
          '${_name(window)}, a pane ${pane?.toInt() ?? 'as wide as the '
              'window'}: the card takes the pane less the gutters and '
          'everything on it is whole', (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, window, paneWidth: pane);
        expect(tester.takeException(), isNull);
        final c = card(tester);
        expect(c.left, 24);
        expect(c.width, (pane ?? window.width) - 48);
        expect(c.height, 360);
        expectTextSideWhole(tester, count: 3);
        // The text keeps the larger share of a narrow card.
        final poster = tester.getRect(_posterBox());
        expect(poster.width, lessThanOrEqualTo(c.width * 0.4));
        semantics.dispose();
      });
    }

    testWidgets('turning the tablet keeps the title that was showing',
        (tester) async {
      await pump(tester, _tabletUpright);
      await _swipeNext(tester);
      await tester.pumpAndSettle();
      expect(find.text('Beta'), findsOneWidget);
      final state = tester.state(find.byType(HomeBillboard));

      tester.view.physicalSize = _tabletSideways;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(identical(tester.state(find.byType(HomeBillboard)), state), isTrue);
      expect(find.text('Beta'), findsOneWidget);
      expect(card(tester).width, _tabletSideways.width - 48);
      // And it goes on from there.
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Gamma'), findsOneWidget);
    });
  });
}

double headerOpacity(WidgetTester tester) {
  final box =
      tester.widget<ColoredBox>(find.byKey(HomeHeaderBar.backgroundKey));
  return box.color.a;
}
