import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';

/// Stands in for the real service, whose field initialisers reach Firebase.
class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Key art that is "still loading" for the whole test: it stands in the image
/// cache where the real download would, and counts who asks for it. Nothing
/// reaches the network or the disk cache.
class _HeldArt extends ImageStreamCompleter {
  int asks = 0;

  @override
  void addListener(ImageStreamListener listener) {
    asks++;
    super.addListener(listener);
  }
}

const _betaArt = 'https://img.example/beta.jpg';
const _gammaArt = 'https://img.example/gamma.jpg';

SmallAnimeDetail _item(String title, {String art = ''}) => SmallAnimeDetail(
      title: title,
      imageUrl: art,
      detailUrl: '/anikoto/${title.toLowerCase()}',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: 'anikoto',
    );

Widget _host(Widget child) => GetMaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

/// The billboard's next slide is first built when it starts to slide in, so
/// its key art used to be read and decoded during the slide and the card
/// came in as an empty box. The art is now asked for while the title before
/// it rests -- under the very key the slide's own image uses, so it is
/// decoded once and the slide finds it there.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_billboard_warm').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() {
    Get.reset();
    Get.put<LocalStorageService>(_FakeStorage());
    imageCache.clear();
    imageCache.clearLiveImages();
  });

  tearDown(() {
    imageCache.clear();
    imageCache.clearLiveImages();
  });

  /// A 400 dp phone at 1x: the card is 368 wide, and so is its decoded art.
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// Puts held art in the image cache where a [width] px decode of [url]
  /// goes (368, the phone card's): the key
  /// `CachedNetworkImage(imageUrl: url, memCacheWidth: width)` resolves.
  _HeldArt hold(String url, {int width = 368}) {
    final held = _HeldArt();
    late Object key;
    ResizeImage.resizeIfNeeded(width, null, CachedNetworkImageProvider(url))
        .obtainKey(ImageConfiguration.empty)
        .then((k) => key = k);
    imageCache.putIfAbsent(key, () => held);
    // The cache's own listener, which tracks the pending load.
    held.asks = 0;
    return held;
  }

  testWidgets(
      'the next title’s art is asked for while the first rests, before '
      'its slide exists', (tester) async {
    phone(tester);
    final beta = hold(_betaArt);
    await tester.pumpWidget(_host(HomeBillboard(
      items: [_item('Alpha'), _item('Beta', art: _betaArt), _item('Gamma')],
      showBadges: false,
    )));
    await tester.pump();

    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsNothing, reason: 'the slide is not built');
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(beta.asks, 1);
    // Under the slide's own key: no second load was started beside it.
    expect(imageCache.pendingImageCount, 1);
  });

  testWidgets('the slide then draws from the art that was asked for',
      (tester) async {
    phone(tester);
    final beta = hold(_betaArt);
    await tester.pumpWidget(_host(HomeBillboard(
      items: [_item('Alpha'), _item('Beta', art: _betaArt), _item('Gamma')],
      showBadges: false,
    )));
    await tester.pump();
    expect(beta.asks, 1);

    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Beta'), findsOneWidget);
    final image =
        tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.imageUrl, _betaArt);
    expect(image.memCacheWidth, 368);
    // The slide's image joined the same load: one decode, not two.
    expect(beta.asks, 2);
    expect(imageCache.pendingImageCount, 1);
  });

  testWidgets('each new title asks for the one after it', (tester) async {
    phone(tester);
    final beta = hold(_betaArt);
    final gamma = hold(_gammaArt);
    await tester.pumpWidget(_host(HomeBillboard(
      items: [
        _item('Alpha'),
        _item('Beta', art: _betaArt),
        _item('Gamma', art: _gammaArt),
      ],
      showBadges: false,
    )));
    await tester.pump();
    expect(beta.asks, 1);
    expect(gamma.asks, 0);

    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Gamma'), findsNothing);
    expect(gamma.asks, 1);
  });

  testWidgets('a rebuild at rest does not ask again', (tester) async {
    phone(tester);
    final beta = hold(_betaArt);
    final items = [_item('Alpha'), _item('Beta', art: _betaArt)];
    await tester.pumpWidget(_host(HomeBillboard(
      key: const ValueKey('bb'),
      items: items,
      showBadges: false,
    )));
    await tester.pump();
    expect(beta.asks, 1);

    await tester.pumpWidget(_host(HomeBillboard(
      key: const ValueKey('bb'),
      items: [...items],
      showBadges: true,
    )));
    await tester.pump();
    expect(beta.asks, 1);
  });

  testWidgets('titles with no art ask for nothing', (tester) async {
    phone(tester);
    await tester.pumpWidget(_host(HomeBillboard(
      items: [_item('Alpha'), _item('Beta'), _item('Gamma')],
      showBadges: false,
    )));
    await tester.pump();
    expect(imageCache.pendingImageCount, 0);
    expect(imageCache.currentSize, 0);
  });

  testWidgets('a single title has no next to ask for', (tester) async {
    phone(tester);
    await tester.pumpWidget(_host(HomeBillboard(
      items: [_item('Alpha')],
      showBadges: false,
    )));
    await tester.pump();
    expect(imageCache.pendingImageCount, 0);
  });

  testWidgets(
      'on a tablet the art is decoded as wide as the poster box it is drawn '
      'in, not as wide as the card, and warmed at that width', (tester) async {
    // A Pad 7 upright at 2x: the card is 728 dp wide and 360 tall, and the
    // poster beside the text is 328 dp tall and two thirds as wide.
    tester.view.physicalSize = const Size(776, 1242) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const posterWidth = 328 * 2 / 3;
    final decoded = (posterWidth * 2).round();
    expect(decoded, 437);

    final beta = hold(_betaArt, width: decoded);
    await tester.pumpWidget(_host(HomeBillboard(
      items: [_item('Alpha'), _item('Beta', art: _betaArt), _item('Gamma')],
      showBadges: false,
    )));
    await tester.pump();
    expect(beta.asks, 1);
    expect(imageCache.pendingImageCount, 1);

    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Beta'), findsOneWidget);
    final art = find.byType(CachedNetworkImage);
    expect(tester.widget<CachedNetworkImage>(art).imageUrl, _betaArt);
    expect(tester.widget<CachedNetworkImage>(art).memCacheWidth, decoded);
    expect(tester.widget<CachedNetworkImage>(art).fit, BoxFit.cover);
    // The slide's image joined the load that was warmed: one decode.
    expect(beta.asks, 2);
    expect(imageCache.pendingImageCount, 1);
    // Drawn inside its box: no wider, whatever shape the file is.
    final box = tester.getRect(find.ancestor(
        of: art,
        matching: find.byWidgetPredicate(
            (w) => w is AspectRatio && (w.aspectRatio - 2 / 3).abs() < 1e-6)));
    expect(box.width, closeTo(posterWidth, 0.01));
    expect(tester.getRect(art).width, lessThanOrEqualTo(box.width));
    expect(tester.getRect(art).height, lessThanOrEqualTo(box.height));
    expect(
        find.ancestor(of: art, matching: find.byType(ClipRRect)), findsWidgets);
  });
}
