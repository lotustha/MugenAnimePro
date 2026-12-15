import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_continue_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// Stand-ins for the real services, whose field initialisers reach Firebase.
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

  int cleared = 0;

  @override
  clearContinueWatching() {
    cleared++;
    globalMainAnime.value = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title) => SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: '/anikoto/${title.toLowerCase().replaceAll(' ', '-')}',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: 'anikoto',
    );

Widget _host() => const GetMaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: HomeContinueRow())),
    );

void main() {
  late _FakeSettings settings;
  late _FakeStorage storage;

  setUp(() {
    Get.reset();
    settings =
        Get.put<GlobalSettingsProvider>(_FakeSettings()) as _FakeSettings;
    storage = Get.put<LocalStorageService>(_FakeStorage()) as _FakeStorage;
  });

  void startWatching(String title) {
    settings.globalMainAnime.value = Anime.empty().copyWithTitleForTest(title);
    settings.globalShortAnimeDetail.value = _item(title);
    settings.globalAnimeEpisode.value = Episode(order: 4, title: 'Ep');
    settings.globalProgressBar.value = 0.4;
  }

  testWidgets('renders nothing without progress or history', (tester) async {
    await tester.pumpWidget(_host());
    expect(find.text('Continue watching'), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('in-progress first with a bar and E<n>; history deduped by title',
      (tester) async {
    startWatching('Naruto');
    storage.myWatchedHistoryList.addAll([_item('Naruto'), _item('Bleach')]);
    await tester.pumpWidget(_host());

    expect(find.text('Continue watching'), findsOneWidget);
    expect(
        tester.widget<ListView>(find.byType(ListView)).semanticChildCount, 2);
    expect(find.byType(HomePosterCard), findsOneWidget);
    expect(find.byKey(const ValueKey('continue-progress')), findsOneWidget);
    // Hairline track, accent fill: the track sits on the page, not on art.
    expect(
        tester
            .widget<Container>(find.byKey(const ValueKey('continue-progress')))
            .color,
        AppColors.border);
    expect(find.text('E4'), findsOneWidget);
    expect(find.text('Naruto'), findsOneWidget);
    expect(find.text('Bleach'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
  });

  testWidgets('history only: no bar and no clear button', (tester) async {
    storage.myWatchedHistoryList.add(_item('Bleach'));
    await tester.pumpWidget(_host());
    expect(find.byType(HomePosterCard), findsOneWidget);
    expect(find.byKey(const ValueKey('continue-progress')), findsNothing);
    expect(find.byKey(const ValueKey('continue-clear')), findsNothing);
  });

  testWidgets('caps history at 15', (tester) async {
    storage.myWatchedHistoryList
        .addAll([for (var i = 0; i < 20; i++) _item('Show $i')]);
    await tester.pumpWidget(_host());
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.semanticChildCount, 15);
  });

  testWidgets('x tap target is at least 44x44', (tester) async {
    startWatching('Naruto');
    await tester.pumpWidget(_host());
    final size = tester.getSize(find.byKey(const ValueKey('continue-clear')));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('progress bar and episode follow playback after first paint',
      (tester) async {
    startWatching('Naruto');
    await tester.pumpWidget(_host());
    double factor() => tester
        .widget<FractionallySizedBox>(find.descendant(
            of: find.byKey(const ValueKey('continue-progress')),
            matching: find.byType(FractionallySizedBox)))
        .widthFactor!;
    expect(factor(), closeTo(0.4, 1e-9));

    settings.globalProgressBar.value = 0.75;
    settings.globalAnimeEpisode.value = Episode(order: 5, title: 'Ep');
    await tester.pump();
    expect(factor(), closeTo(0.75, 1e-9));
    expect(find.text('E5'), findsOneWidget);
  });

  testWidgets('x clears the in-progress item', (tester) async {
    startWatching('Naruto');
    await tester.pumpWidget(_host());
    await tester.tap(find.byKey(const ValueKey('continue-clear')));
    await tester.pump();
    expect(settings.cleared, 1);
    expect(find.text('Continue watching'), findsNothing);
  });

  // Where the row starts and how big its cards are, by window: a tablet (a
  // Xiaomi Pad 7, upright and sideways) has the 24 gutter and 132 x 188
  // posters; a phone keeps what it had, turned sideways too.
  for (final (size, gutter, poster) in const [
    (Size(390, 844), 16.0, Size(112, 160)),
    (Size(832, 384), 20.0, Size(140, 200)),
    (Size(776, 1242), 24.0, Size(132, 188)),
    (Size(1164, 776), 24.0, Size(132, 188)),
  ]) {
    testWidgets(
        '${size.width.toInt()}x${size.height.toInt()}: the row starts '
        '${gutter.toInt()} in, with ${poster.width.toInt()} wide cards',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      startWatching('Naruto');
      storage.myWatchedHistoryList.addAll([_item('Naruto'), _item('Bleach')]);
      await tester.pumpWidget(_host());
      expect(tester.takeException(), isNull);

      expect(tester.getRect(find.text('Continue watching')).left, gutter);
      // The title in progress leads, then the history, both one size.
      final progress =
          tester.getRect(find.byKey(const ValueKey('continue-progress')));
      expect(progress.left, gutter);
      expect(progress.width, poster.width);
      final history = tester.getRect(find.byType(HomePosterCard));
      expect(history.left, gutter + poster.width + 8);
      expect(history.width, poster.width);
      expect(tester.getSize(find.byType(ListView)).height, poster.height + 28);
      expect(tester.getRect(find.text('See all')).right,
          closeTo(size.width - gutter, 0.5));
    });
  }
}

extension on Anime {
  Anime copyWithTitleForTest(String t) => Anime(
        title: t,
        japaneseTitle: '',
        imageUrl: '',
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
      );
}
