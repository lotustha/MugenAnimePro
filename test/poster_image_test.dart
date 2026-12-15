import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_continue_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_preview_sheet.dart';
import 'package:suraj_anime/widget/latestEpisodeContainer.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

// Posters used to be asked for as `CachedNetworkImageProvider(url, maxWidth:,
// maxHeight:)`. Those two arguments are a disk instruction: the cache manager
// decodes the file, re-encodes it as a PNG at that size and stores it as a
// second file, one per slot size. These tests pin the replacement: the plain
// url on disk, and the size applied when the picture is decoded.

const _url = 'https://x.test/poster.jpg';

void _expectDecodedToSize(ImageProvider p, {int? width, int? height}) {
  expect(p, isA<ResizeImage>());
  final r = p as ResizeImage;
  expect(r.width, width);
  expect(r.height, height);
  // Keeps the shape and never enlarges: the rule the disk resize followed.
  expect(r.policy, ResizeImagePolicy.fit);
  expect(r.allowUpscaling, isFalse);
  final inner = r.imageProvider;
  expect(inner, isA<CachedNetworkImageProvider>());
  inner as CachedNetworkImageProvider;
  expect(inner.url, _url);
  expect(inner.maxWidth, isNull, reason: 'no resized copy on disk');
  expect(inner.maxHeight, isNull, reason: 'no resized copy on disk');
}

ImageProvider _onlyImage(WidgetTester t) =>
    t.widget<Image>(find.byType(Image)).image;

class _FakeSettings extends GetxService implements GlobalSettingsProvider {
  @override
  final Rx<Anime?> globalMainAnime = Rx<Anime?>(null);
  @override
  final Rx<Episode?> globalAnimeEpisode = Rx<Episode?>(null);
  @override
  final RxDouble globalProgressBar = 0.0.obs;
  @override
  final Rx<SmallAnimeDetail?> globalShortAnimeDetail =
      Rx<SmallAnimeDetail?>(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

SmallAnimeDetail _item(String title) => SmallAnimeDetail(
      title: title,
      imageUrl: _url,
      detailUrl: '/anikoto/$title',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: 'anikoto',
    );

void main() {
  tearDown(Get.reset);

  group('posterImage', () {
    test('plain url on disk, bounds applied at decode', () {
      _expectDecodedToSize(posterImage(_url, width: 231, height: 329),
          width: 231, height: 329);
      _expectDecodedToSize(posterImage(_url, width: 720), width: 720);
    });

    test('two slot sizes of one poster share one file', () {
      final row = posterImage(_url, width: 249, height: 355) as ResizeImage;
      final grid = posterImage(_url, width: 231, height: 329) as ResizeImage;
      // What the cache manager is asked for is the same in both...
      expect(row.imageProvider, grid.imageProvider);
      // ...while each slot still decodes at its own size.
      expect(row, isNot(grid));
    });

    test('equal for equal arguments, so a rebuilt Image keeps its stream', () {
      expect(posterImage(_url, width: 231, height: 329),
          posterImage(_url, width: 231, height: 329));
    });
  });

  group('PosterCard', () {
    testWidgets('sized (rows): the 400x570-per-180 caps, in memory', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PosterCard(
              imageUrl: _url,
              title: 'Naruto',
              width: 112,
              height: 160,
              onTap: () {}),
        ),
      ));
      _expectDecodedToSize(_onlyImage(t), width: 249, height: 355);
      final image = t.widget<Image>(find.byType(Image));
      expect(image.fit, BoxFit.cover);
      expect(t.getSize(find.byType(Image)), const Size(112, 160));
    });

    testWidgets('unsized (grids): caps follow the slot width', (t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 104,
              child: PosterCard(imageUrl: _url, title: 'Naruto', onTap: () {}),
            ),
          ),
        ),
      ));
      _expectDecodedToSize(_onlyImage(t), width: 231, height: 329);
      final size = t.getSize(find.byType(Image));
      expect(size.width, 104);
      expect(size.width / size.height, closeTo(kPosterAspect, 0.01));
    });
  });

  testWidgets('detail summary poster: decoded at its drawn width, in memory',
      (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: KiroDetailSummary(
              item: SmallAnimeDetail(
                  title: 'Naruto',
                  imageUrl: _url,
                  detailUrl: '/n',
                  subCount: 0),
              anime: Anime(
                title: 'Naruto',
                japaneseTitle: '',
                imageUrl: _url,
                watchUrl: '',
                ageRating: '',
                quality: '',
                subbedEpisodes: 0,
                dubbedEpisodes: 0,
                totalEpisodes: 0,
                type: '',
                duration: '',
                status: '',
                aired: '',
                premiered: '',
                malScore: 0,
                genres: const [],
                studio: '',
                producers: const [],
                synopsis: '',
                shareCount: 0,
                watch2getherUrl: '',
              ),
              seasonCount: 0,
              loading: false,
              rating: const RatingSummary.empty(),
            ),
          ),
        ),
      ),
    ));
    final art = find.descendant(
        of: find.byKey(KiroDetailSummary.posterKey),
        matching: find.byType(Image));
    final image = t.widget<Image>(art);
    expect(image.fit, BoxFit.cover);
    final p = image.image as ResizeImage;
    // Five of twelve columns of 328: 129.7 wide.
    expect(p.width, 130);
    expect(p.height, isNull);
    expect(p.allowUpscaling, isFalse);
    final inner = p.imageProvider as CachedNetworkImageProvider;
    expect(inner.url, _url);
    expect(inner.maxWidth, isNull, reason: 'no resized copy on disk');
  });

  testWidgets('continue watching, in-progress card: same caps as a poster',
      (t) async {
    final settings =
        Get.put<GlobalSettingsProvider>(_FakeSettings()) as _FakeSettings;
    Get.put<LocalStorageService>(_FakeStorage());
    settings.globalMainAnime.value = Anime.empty();
    settings.globalShortAnimeDetail.value = _item('Naruto');
    settings.globalAnimeEpisode.value = Episode(order: 4, title: 'Ep');
    await t.pumpWidget(const GetMaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: HomeContinueRow())),
    ));
    final width = t.getSize(find.byType(Image)).width;
    _expectDecodedToSize(_onlyImage(t),
        width: (400 * width / 180).round(),
        height: (570 * width / 180).round());
    expect(t.widget<Image>(find.byType(Image)).fit, BoxFit.cover);
  });

  testWidgets('preview sheet art: 300x430, in memory', (t) async {
    Get.put<LocalStorageService>(_FakeStorage());
    await t.pumpWidget(const GetMaterialApp(home: Scaffold()));
    showHomePreview(MixedCard(_item('Naruto')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    _expectDecodedToSize(_onlyImage(t), width: 300, height: 430);
    // Four of the sheet's twelve columns, at 3:4 (less the hairline).
    final size = t.getSize(find.byType(Image));
    expect(size.width, closeTo(128.7, 0.1));
    expect(size.height / size.width, closeTo(4 / 3, 0.02));
    expect(t.widget<Image>(find.byType(Image)).fit, BoxFit.cover);
  });

  testWidgets('LatestEpisodeContainer: same caps, in memory', (t) async {
    await t.pumpWidget(GetMaterialApp(
      home: Scaffold(body: LatestEpisodeContainer(animeList: [_item('A')])),
    ));
    final art = t
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .map((d) => d.image)
        .whereType<DecorationImage>()
        .single;
    final cardWidth = t.getSize(find.byType(InkWell)).width;
    _expectDecodedToSize(art.image,
        width: (400 * cardWidth / 180).round(),
        height: (570 * cardWidth / 180).round());
    expect(art.fit, BoxFit.cover);
  });
}
