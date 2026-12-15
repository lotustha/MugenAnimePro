import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';

/// Shapes captured from https://api.mugenstream.fun/anime/anikoto on
/// 2026-09-08.
const _recent = {
  'currentPage': 1,
  'hasNextPage': true,
  'results': [
    {
      'id': 'flaming-dodgeball-girl-danko-394e2',
      'aniId': '8934',
      'title': 'Flaming Dodgeball Girl Danko',
      'image': 'https://cdn.anipixcdn.co/thumbnail/01d8.jpg',
      'type': 'TV',
      'sub': 10,
      'dub': 0,
    },
    {'id': 'x', 'title': 'Dubbed one', 'image': '', 'sub': 3, 'dub': 3},
  ],
};

const _spotlight = {
  'results': [
    {
      'id': 'bleach-tybw-752db',
      'title': 'Bleach: Thousand-Year Blood War',
      'banner': 'https://s4.anilist.co/banner.jpg',
      'type': '',
      'sub': 1,
      'dub': 1,
    }
  ]
};

const _info = {
  'id': 'flaming-dodgeball-girl-danko-394e2',
  'title': 'Flaming Dodgeball Girl Danko',
  'japaneseTitle': 'Honoo no Toukyuujyo Dodge Danko',
  'image': 'https://cdn.anipixcdn.co/thumbnail/01d8.jpg',
  'description': 'The sequel&nbsp;to the legend.',
  'url': 'https://anikoto.cz/watch/flaming-dodgeball-girl-danko-394e2',
  'hasSub': true,
  'hasDub': false,
  'episodes': [
    {
      'id': r'flaming-dodgeball-girl-danko-394e2$ep=1$id=8934',
      'number': 1,
      'title': 'Episode 1',
      'isFiller': false,
      'isSubbed': true,
      'isDubbed': false,
    },
    {
      'id': r'flaming-dodgeball-girl-danko-394e2$ep=2$id=8934',
      'number': 2,
      'title': '',
      'isFiller': true,
      'isSubbed': true,
      'isDubbed': false,
    },
  ],
  'type': 'TV',
  'season': 'SUMMER 2026',
  'aired': 'Jul 6, 2026 to ?',
  'status': 'Currently Airing',
  'genres': ['Sports', 'Shounen'],
  'score': '6.31',
  'duration': '? min',
  'studios': ['Studio A'],
  'producers': ['P1'],
  'recommendations': [
    {
      'id': 'the-prince-of-tennis-ii-gzokk',
      'title': 'Prince',
      'image': 'i',
      'type': 'Special'
    }
  ],
  'totalEpisodes': 10,
};

/// A real `/watch` payload, captured 2026-09-14 from
/// `api.mugenstream.fun/anime/anikoto/watch/...?type=softsub`. All three rows
/// are the same embed behind different CDNs; only the query string differs.
const _realWatch = {
  'isDub': false,
  'results': [
    {
      'name': 'Anikoto Vidstream-2 (SoftSub)',
      'iframe': 'https://megaplay.buzz/stream/s-2/169702/sub',
    },
    {
      'name': 'Anikoto HD-1 (SoftSub)',
      'iframe': 'https://megaplay.buzz/stream/s-2/169702/sub?s=tcdn',
    },
    {
      'name': 'Anikoto HD-2 (SoftSub)',
      'iframe': 'https://megaplay.buzz/stream/s-2/169702/sub?s=bcdn',
    },
  ]
};

const _watch = {
  'isDub': false,
  'results': [
    {
      'name': 'Anikoto Vidstream-2 (SoftSub)',
      'iframe': 'https://megaplay.buzz/stream/s-2/275243/sub',
      'sources': [
        {'type': 'hls', 'file': 'https://x/y.m3u8'}
      ],
      'subtitles': [],
    },
    {
      'name': 'Anikoto HD-3 (SoftSub)',
      'iframe': '',
      'sources': [
        {'type': 'hls', 'file': 'https://x/z.m3u8'}
      ],
    },
  ]
};

void main() {
  group('cards', () {
    test(
        'a recent-episodes row becomes a tagged card whose id is the series id',
        () {
      final cards = anikotoResults(_recent).map(anikotoCard).toList();
      expect(cards, hasLength(2));
      expect(cards.first.detailUrl, 'flaming-dodgeball-girl-danko-394e2');
      expect(cards.first.title, 'Flaming Dodgeball Girl Danko');
      expect(cards.first.subCount, 10);
      expect(cards.first.dubCount, 0);
      expect(cards.first.source, CatalogueId.anikoto.key);
    });

    test('spotlight uses the banner and no counts', () {
      final card = anikotoSpotlight(anikotoResults(_spotlight).first);
      expect(card.imageUrl, 'https://s4.anilist.co/banner.jpg');
      expect(card.subCount, 0);
      expect(card.source, 'anikoto');
    });
  });

  group('details', () {
    test('maps the record and carries the episode list', () {
      final bundle = anikotoDetails(_info, fallbackId: 'fallback');
      expect(bundle.anime.watchUrl, 'flaming-dodgeball-girl-danko-394e2');
      expect(bundle.anime.synopsis, 'The sequel to the legend.');
      expect(bundle.anime.aired, 'Jul 6, 2026');
      expect(bundle.anime.duration, '', reason: '"? min" is unknown');
      expect(bundle.anime.subbedEpisodes, 2);
      expect(bundle.anime.dubbedEpisodes, 0);
      expect(bundle.seasons, isEmpty);
      expect(bundle.recommended.single.source, 'anikoto');

      final episodes =
          bundle.anime.watchedEpisode!.whereType<Object>().toList();
      expect(episodes, hasLength(2));
    });

    test('episodes: number is id and order, blank titles get one, filler kept',
        () {
      final eps =
          anikotoResults(_info, 'episodes').map(anikotoEpisode).toList();
      expect(eps[0].id, 1);
      expect(eps[0].order, 1);
      expect(eps[0].episodeLink,
          r'flaming-dodgeball-girl-danko-394e2$ep=1$id=8934');
      expect(eps[1].title, 'Episode 2');
      expect(eps[1].isFiller, isTrue);
    });

    test('the sentinel end date is dropped', () {
      expect(anikotoCleanAired('Jul 7, 2026 to Nov 30, 1899'), 'Jul 7, 2026');
      expect(anikotoCleanAired('?'), '');
    });
  });

  group('servers', () {
    test('iframe servers only, labelled without the provider prefix', () {
      final servers = anikotoServers(_watch, type: 'softsub');
      expect(servers, hasLength(1), reason: 'the HLS-only row has no page');
      final s = servers.single;
      expect(s.serverId, 'https://megaplay.buzz/stream/s-2/275243/sub',
          reason: 'serverId is the embed URL, as for the Hindi API');
      expect(s.label, 'Vidstream-2');
      expect(s.type, 'sub');
    });

    test('dub group is typed dub', () {
      expect(anikotoServers(_watch, type: 'dub').single.type, 'dub');
    });

    test('sub and dub ids never collide', () {
      // The label strip turns both "Anikoto HD-1 (SoftSub)" and
      // "Anikoto HD-1 (Dub)" into "HD-1". The chip row decides what is
      // selected with `currentSelectedServer.id == server.id`, so a shared id
      // lit up the Sub row and the Dub row at once, and the preference saved
      // under that id could come back as the wrong one -- selection appeared
      // not to take.
      final sub = anikotoServers(_realWatch, type: 'softsub');
      final dub = anikotoServers(_realWatch, type: 'dub');

      expect(sub.map((s) => s.id), everyElement(startsWith('sub-')));
      expect(dub.map((s) => s.id), everyElement(startsWith('dub-')));
      expect(sub.map((s) => s.id).toSet().intersection(dub.map((s) => s.id).toSet()),
          isEmpty);
      // The display text is untouched: the group heading already says which.
      expect(sub.map((s) => s.label).toList(),
          ['HD-1', 'HD-2', 'Vidstream-2']);
    });

    test('a CDN-selected variant is offered before the bare embed', () {
      // The three "servers" megaplay returns are one embed with three CDN
      // backends: the bare URL, then ?s=tcdn and ?s=bcdn. On a real device the
      // bare one renders (HTTP 200) and then never starts playing, while
      // ?s=tcdn plays immediately -- and because the API lists the bare one
      // first, every viewer landed on the dead one. Nothing in the app can
      // tell: these are cross-origin iframe embeds, so no progress event ever
      // reaches Dart and no error fires to retire the server.
      final servers = anikotoServers(_realWatch, type: 'softsub');

      expect(servers.map((s) => s.label).toList(),
          ['HD-1', 'HD-2', 'Vidstream-2']);
      expect(servers.first.serverId, endsWith('?s=tcdn'));
    });

    test('ordering is stable when no variant carries a CDN selector', () {
      const bare = {
        'results': [
          {'name': 'Anikoto B (SoftSub)', 'iframe': 'https://h/b'},
          {'name': 'Anikoto A (SoftSub)', 'iframe': 'https://h/a'},
        ]
      };

      expect(anikotoServers(bare, type: 'softsub').map((s) => s.label).toList(),
          ['B', 'A'], reason: 'nothing to prefer, so leave the API order');
    });

    test('order within each group survives, for more rows than a sort would',
        () {
      // Dart's List.sort is not stable, so this is partitioned instead. Six
      // rows is past the point where an unstable sort would be free to
      // reshuffle equal elements.
      const many = {
        'results': [
          {'name': 'Anikoto A (SoftSub)', 'iframe': 'https://h/a'},
          {'name': 'Anikoto B (SoftSub)', 'iframe': 'https://h/b?s=x'},
          {'name': 'Anikoto C (SoftSub)', 'iframe': 'https://h/c'},
          {'name': 'Anikoto D (SoftSub)', 'iframe': 'https://h/d?s=y'},
          {'name': 'Anikoto E (SoftSub)', 'iframe': 'https://h/e'},
          {'name': 'Anikoto F (SoftSub)', 'iframe': 'https://h/f?s=z'},
        ]
      };

      expect(anikotoServers(many, type: 'softsub').map((s) => s.label).toList(),
          ['B', 'D', 'F', 'A', 'C', 'E']);
    });
  });

  test('genre filter string', () {
    expect(anikotoGenreFromFilter('&genres=action,comedy&type=tv'), 'action');
    expect(anikotoGenreFromFilter(''), '');
  });

  group('direct streams (live softsub fixture)', () {
    final live = jsonDecode(
        File('test/fixtures/anikoto_watch_softsub.json').readAsStringSync());

    test('servers carry sources, headers and subtitles', () {
      final servers = anikotoServers(live, type: 'softsub');
      expect(servers, hasLength(4));
      final s = servers.first;
      expect(s.sources.first.file, endsWith('master.m3u8'));
      expect(s.sources.first.type, 'hls');
      expect(s.headers['Referer'], 'https://megaplay.buzz/');
      expect(s.subtitles, hasLength(3));
      expect(s.subtitles.first.lang, 'English');
      // The web player still uses the iframe.
      expect(s.serverId, startsWith('https://megaplay.buzz/'));
    });

    test('servers() passes intro and outro up', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://x'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        final dub = o.queryParameters['type'] == 'dub';
        h.resolve(Response(
            requestOptions: o,
            data: dub ? {'results': []} : live));
      }));
      final info = await AnikotoSource(baseUrl: 'http://x', dio: dio)
          .servers(Episode(
              title: 't', id: 1, order: 1, episodeLink: 'a\$ep=1\$id=2'));
      expect(info.intro, const SkipRange(89, 176));
      expect(info.outro, const SkipRange(1324, 1413));
      expect(info.subServers, hasLength(4));
    });

    test('watchServers asks one group, and a failed request throws', () async {
      final asked = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'http://x'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
        asked.add('${o.path}?${o.queryParameters['type']}');
        if (o.queryParameters['type'] == 'dub') {
          h.reject(DioException.connectionError(
              requestOptions: o, reason: 'offline'));
          return;
        }
        h.resolve(Response(requestOptions: o, data: live));
      }));
      final source = AnikotoSource(baseUrl: 'http://x', dio: dio);
      final sub = await source.watchServers(r'a$ep=1$id=2', 'softsub');
      expect(sub, hasLength(4));
      expect(asked.single, '/watch/${Uri.encodeComponent(r'a$ep=1$id=2')}'
          '?softsub');
      // Unlike servers(), which shows an empty group: the downloader has to
      // tell "no connection" from "not there".
      await expectLater(source.watchServers(r'a$ep=1$id=2', 'dub'),
          throwsA(isA<DioException>()));
    });
  });

  test('Sub/Dub episodes can be downloaded', () {
    expect(AnikotoSource(baseUrl: 'http://x').supportsDownloads, isTrue);
  });

  test('Recently Added continues on /recent-added', () {
    final s = AnikotoSource(baseUrl: 'http://x');
    expect(s.viewMore(HomeShelf.recentlyAdded), '/recent-added');
  });
}
