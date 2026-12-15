import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/manga_downloads.dart';
import 'package:suraj_anime/app/data/offline/offline_home_model.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_policy.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/home_screen/views/offline_home_view.dart';
import 'package:suraj_anime/app/views/views/download_poster.dart';

const _mb = 1024 * 1024;

DownloadItem dl(
  String show,
  int ep, {
  DownloadStatus status = DownloadStatus.done,
  String poster = '',
  int day = 1,
  String? subDub,
}) =>
    DownloadItem(
      key: '$show-${subDub ?? 'hi'}-1x$ep',
      animeTitle: show,
      animeDetailUrl:
          subDub == null ? '/series/$show/' : '${show.toLowerCase()}-9ebd7',
      posterUrl: poster,
      episodeTitle: '',
      episodeLink: '/episode/$show-1x$ep/',
      season: 1,
      episodeNumber: ep,
      resolution: '720p',
      audioName: subDub ?? 'Hindi',
      audioLang: '',
      totalBytes: 300 * _mb,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime.utc(2026, 12, day),
    );

MangaDlTitle mangaTitle(String title, {String thumbnail = ''}) => MangaDlTitle(
      slug: title.toLowerCase(),
      title: title,
      thumbnail: thumbnail,
      chapters: [
        MangaDlChapter(
          id: '${title.toLowerCase()}/c1',
          slug: title.toLowerCase(),
          title: 'Chapter 84',
          number: 84,
          bytes: 22 * _mb,
          state: MangaDlState.done,
        ),
      ],
    );

OfflineHomeModel model(List<DownloadItem> items,
        {List<MangaDlTitle> manga = const [], String query = ''}) =>
    buildOfflineHome(
      items: items,
      manga: manga,
      spotOf: (_) => null,
      watchedOf: (_) => false,
      query: query,
    );

class RecordedCalls {
  final played = <DownloadItem>[];
  final unfinished = <DownloadItem>[];
  final removed = <DownloadItem>[];
  final openedManga = <OfflineManga>[];
}

/// The body under test, holding the filter the way the live home does.
Future<RecordedCalls> pumpBody(
  WidgetTester tester,
  OfflineHomeModel m, {
  OfflineFilter filter = OfflineFilter.all,
  String query = '',
}) async {
  final calls = RecordedCalls();
  var current = filter;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => OfflineDownloadsBody(
          model: m,
          filter: current,
          query: query,
          banner: const SizedBox(height: 64, key: ValueKey('banner')),
          onFilter: (f) => setState(() => current = f),
          onPlay: calls.played.add,
          onUnfinished: calls.unfinished.add,
          onRemove: calls.removed.add,
          onOpenManga: calls.openedManga.add,
        ),
      ),
    ),
  ));
  // Poster lookups resolve on the next microtasks.
  await tester.pump();
  await tester.pump();
  return calls;
}

void main() {
  setUp(() {
    DownloadPoster.resetForTest();
    // Nothing in the image cache unless a test says otherwise.
    DownloadPoster.lookup = (_) async => null;
  });

  group('downloads', () {
    testWidgets('empty: says how to get downloads, no sections or chips',
        (tester) async {
      await pumpBody(tester, model(const []));
      expect(find.byKey(const ValueKey('banner')), findsOneWidget);
      expect(find.text('No downloads yet'), findsOneWidget);
      expect(find.text('Downloaded anime'), findsNothing);
      expect(find.text('Saved manga'), findsNothing);
      expect(find.text('All'), findsNothing);
    });

    testWidgets('one series: header, badge, open by default, plays',
        (tester) async {
      final calls = await pumpBody(
          tester, model([dl('Solo Leveling', 12, subDub: 'Sub')]));
      expect(find.text('Downloaded anime'), findsOneWidget);
      expect(find.text('1 SERIES · 1 EP'), findsOneWidget);
      expect(find.text('SUB'), findsOneWidget);
      expect(find.text('1 episode · 300 MB'), findsOneWidget);
      expect(find.text('300 MB used'), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      await tester.tap(find.text('Ep 12'));
      expect(calls.played.single.episodeNumber, 12);
      // No manga saved: that section is left out of "All".
      expect(find.text('Saved manga'), findsNothing);
    });

    testWidgets('many series: newest first, only the first open',
        (tester) async {
      await pumpBody(
          tester,
          model([
            dl('Apothecary', 19, day: 1),
            dl('Wind Breaker', 7, day: 2, subDub: 'Dub'),
            dl('Solo Leveling', 12, day: 3, subDub: 'Sub'),
            dl('Solo Leveling', 11, day: 3, subDub: 'Sub'),
          ]));
      expect(find.text('3 SERIES · 4 EPS'), findsOneWidget);
      // (Each title is written twice: on the card and on its title tile.)
      final soloCard =
          find.byKey(const ValueKey('offline-series-solo leveling-9ebd7#sub'));
      final windCard =
          find.byKey(const ValueKey('offline-series-wind breaker-9ebd7#dub'));
      final apoCard =
          find.byKey(const ValueKey('offline-series-/series/Apothecary/#hindi'));
      final solo = tester.getTopLeft(soloCard);
      final wind = tester.getTopLeft(windCard);
      final apo = tester.getTopLeft(apoCard);
      expect(solo.dy, lessThan(wind.dy));
      expect(wind.dy, lessThan(apo.dy));
      expect(find.text('DUB'), findsOneWidget);
      expect(find.text('HINDI'), findsOneWidget);
      // Solo Leveling's episodes show; the collapsed cards' do not.
      expect(find.text('Ep 11'), findsOneWidget);
      expect(find.text('Ep 07'), findsNothing);
      await tester.tap(
          find.descendant(of: windCard, matching: find.byIcon(Icons.expand_more)));
      await tester.pump();
      expect(find.text('Ep 07'), findsOneWidget);
      // And closes again.
      await tester.tap(
          find.descendant(of: soloCard, matching: find.byIcon(Icons.expand_less)));
      await tester.pump();
      expect(find.text('Ep 11'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('remove asks for the episode it is on', (tester) async {
      final calls = await pumpBody(
          tester, model([dl('Solo', 11), dl('Solo', 12)]));
      await tester.tap(find.byKey(const ValueKey('offline-remove-Solo-hi-1x12')));
      expect(calls.removed.single.episodeNumber, 12);
      expect(calls.played, isEmpty);
      expect(
          find.bySemanticsLabel('Remove Solo Ep 12'), findsOneWidget);
    });

    testWidgets('an unfinished download does not play', (tester) async {
      final calls = await pumpBody(
          tester, model([dl('Solo', 3, status: DownloadStatus.paused)]));
      expect(find.text('Paused · needs internet to finish'), findsOneWidget);
      expect(find.byIcon(Icons.downloading), findsOneWidget);
      await tester.tap(find.text('Ep 03'));
      expect(calls.played, isEmpty);
      expect(calls.unfinished.single.episodeNumber, 3);
    });

    testWidgets('a poster never cached is a title tile, not a broken image',
        (tester) async {
      await pumpBody(tester,
          model([dl('Kaiju No. 8', 1, poster: 'https://img.example/k8.jpg')]));
      expect(find.byType(TitleTile), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('a cached poster is read from the cache, sized to its box',
        (tester) async {
      // Real file IO never completes inside testWidgets' fake async, so the
      // file is only named: what is checked is that the cache answer is used
      // (an Image from the file, decoded small) instead of the network.
      final asked = <String>[];
      DownloadPoster.lookup = (url) async {
        asked.add(url);
        return File('cache/poster-n.jpg');
      };
      await pumpBody(
          tester, model([dl('Naruto', 1, poster: 'https://img.example/n.jpg')]));
      expect(asked, ['https://img.example/n.jpg']);
      final image = tester.widget<Image>(find.byType(Image).first);
      expect(image.image, isA<ResizeImage>());
      final resized = image.image as ResizeImage;
      expect(resized.imageProvider, isA<FileImage>());
      // 62 dp inside the 1 dp border, at the test's pixel ratio of 3.
      expect(resized.width, 62 * 3);
    });
  });

  group('chips', () {
    final items = [dl('Solo', 1), dl('Wind', 2)];
    final manga = [mangaTitle('Frieren')];

    testWidgets('All shows both sections; Anime and Manga one each',
        (tester) async {
      await pumpBody(tester, model(items, manga: manga));
      expect(find.text('Downloaded anime'), findsOneWidget);
      expect(find.text('Saved manga'), findsOneWidget);

      await tester.tap(find.text('Manga'));
      await tester.pump();
      expect(find.text('Downloaded anime'), findsNothing);
      expect(find.text('Saved manga'), findsOneWidget);

      await tester.tap(find.text('Anime'));
      await tester.pump();
      expect(find.text('Downloaded anime'), findsOneWidget);
      expect(find.text('Saved manga'), findsNothing);

      await tester.tap(find.text('All'));
      await tester.pump();
      expect(find.text('Saved manga'), findsOneWidget);
    });

    testWidgets('the selected chip is the inverse one', (tester) async {
      await pumpBody(tester, model(items, manga: manga),
          filter: OfflineFilter.anime);
      final chip = tester.widget<OfflineFilterChip>(find.ancestor(
          of: find.text('Anime'), matching: find.byType(OfflineFilterChip)));
      expect(chip.selected, isTrue);
      final all = tester.widget<OfflineFilterChip>(find.ancestor(
          of: find.text('All'), matching: find.byType(OfflineFilterChip)));
      expect(all.selected, isFalse);
    });

    testWidgets('Anime with no anime saved says so', (tester) async {
      await pumpBody(tester, model(const [], manga: manga),
          filter: OfflineFilter.anime);
      expect(find.text('No downloaded anime'), findsOneWidget);
    });

    testWidgets('a search that matches nothing says so', (tester) async {
      await pumpBody(tester, model(items, manga: manga, query: 'zzz'),
          query: 'zzz');
      expect(find.byKey(const ValueKey('offline-no-match')), findsOneWidget);
      expect(find.textContaining('zzz'), findsOneWidget);
    });
  });

  group('saved manga', () {
    testWidgets('one title: range, size, opens the reader', (tester) async {
      final calls =
          await pumpBody(tester, model(const [], manga: [mangaTitle('Frieren')]));
      expect(find.text('Saved manga'), findsOneWidget);
      expect(find.text('1 SERIES'), findsOneWidget);
      expect(find.text('Ch. 84'), findsOneWidget);
      expect(find.text('22 MB'), findsOneWidget);
      // No cover cached: the title tile.
      expect(find.byType(TitleTile), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('offline-manga-frieren')));
      expect(calls.openedManga.single.slug, 'frieren');
    });

    testWidgets('many titles: two to a row', (tester) async {
      await pumpBody(
          tester,
          model(const [], manga: [
            mangaTitle('A'),
            mangaTitle('B'),
            mangaTitle('C'),
          ]));
      expect(find.text('3 SERIES'), findsOneWidget);
      final a = tester.getTopLeft(find.byKey(const ValueKey('offline-manga-a')));
      final b = tester.getTopLeft(find.byKey(const ValueKey('offline-manga-b')));
      final c = tester.getTopLeft(find.byKey(const ValueKey('offline-manga-c')));
      expect(a.dy, b.dy);
      expect(b.dx, greaterThan(a.dx));
      expect(c.dy, greaterThan(a.dy));
      expect(c.dx, a.dx);
      expect(tester.takeException(), isNull);
    });
  });

  group('status card', () {
    Future<void> pumpBanner(WidgetTester tester, OfflineBar bar,
        {Future<void> Function()? retry,
        VoidCallback? goHome,
        VoidCallback? goOnline}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OfflineStatusBanner(
            bar: bar,
            onRetry: retry ?? () async {},
            onGoOnline: goOnline ?? () {},
            onGoHome: goHome ?? () {},
          ),
        ),
      ));
    }

    testWidgets("offline: You're offline · Retry, Checking... meanwhile",
        (tester) async {
      final done = Completer<void>();
      await pumpBanner(tester, OfflineBar.offline, retry: () => done.future);
      expect(find.text("You're offline"), findsOneWidget);
      expect(find.text('Showing saved episodes and manga.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(find.text('Checking...'), findsOneWidget);
      done.complete();
      await tester.pump();
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('back online: Go to home', (tester) async {
      var tapped = false;
      await pumpBanner(tester, OfflineBar.backOnline,
          goHome: () => tapped = true);
      expect(find.text('Back online'), findsOneWidget);
      await tester.tap(find.text('Go to home'));
      expect(tapped, isTrue);
    });

    testWidgets('manual: Go online turns the switch off', (tester) async {
      var tapped = false;
      await pumpBanner(tester, OfflineBar.manual,
          goOnline: () => tapped = true);
      expect(find.text('Offline mode is on'), findsOneWidget);
      await tester.tap(find.text('Go online'));
      expect(tapped, isTrue);
    });
  });

  group('shell pieces', () {
    testWidgets('the bar: three tabs, the selected one marked',
        (tester) async {
      var index = 0;
      await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            bottomNavigationBar: OfflineNavBar(
              index: index,
              onTap: (i) => setState(() => index = i),
            ),
          ),
        ),
      ));
      expect(find.text('Downloads'), findsOneWidget);
      expect(find.text('Saved Manga'), findsOneWidget);
      expect(find.text('Storage'), findsOneWidget);
      expect(find.byIcon(Icons.download_done), findsOneWidget);
      await tester.tap(find.text('Storage'));
      await tester.pump();
      expect(index, 2);
      expect(find.byIcon(Icons.sd_storage), findsOneWidget);
      expect(find.byIcon(Icons.download_done_outlined), findsOneWidget);
    });

    testWidgets('the header: the name and the search button', (tester) async {
      var searched = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OfflineHeader(searchOpen: false, onSearch: () => searched++),
        ),
      ));
      expect(find.text('Mugen Pro'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Search downloaded titles'));
      expect(searched, 1);
    });

    testWidgets('storage: what is used, the switch, manage downloads',
        (tester) async {
      bool? manual;
      var managed = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OfflineStorageTab(
            model: model([dl('Solo', 1), dl('Solo', 2)],
                manga: [mangaTitle('Frieren')]),
            manual: false,
            onManual: (v) => manual = v,
            onManage: () => managed = true,
          ),
        ),
      ));
      expect(find.text('622 MB used'), findsOneWidget);
      expect(find.text('2 episodes · 1 series'), findsOneWidget);
      expect(find.text('600 MB'), findsOneWidget);
      expect(find.text('1 chapter · 1 series'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      expect(manual, isTrue);
      await tester.tap(find.byKey(const ValueKey('offline-manage-downloads')));
      expect(managed, isTrue);
    });
  });
}
