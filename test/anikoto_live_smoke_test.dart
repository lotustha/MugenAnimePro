@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/anikoto_source.dart';

/// Talks to the real anikoto API. Skipped unless LIVE=1 so the suite stays
/// offline; run with `LIVE=1 flutter test test/anikoto_live_smoke_test.dart`.
void main() {
  final live = Platform.environment['LIVE'] == '1';

  test('home -> details -> episodes -> servers -> search', () async {
    final src = AnikotoSource(baseUrl: AnikotoSource.defaultBaseUrl);
    final home = await src.home();
    print('home rows: ${home.map((r) => r.length).toList()}');
    expect(home[1], isNotEmpty);
    final first = home[1].first;
    print('first: ${first.title} [${first.detailUrl}] source=${first.source} '
        'sub=${first.subCount} dub=${first.dubCount}');
    expect(first.source, 'anikoto');

    final d = await src.details(first.detailUrl);
    print('details: ${d.anime.title} eps=${d.anime.totalEpisodes} '
        'seasons=${d.seasons.length} rec=${d.recommended.length}');
    expect(d.anime.totalEpisodes, greaterThan(0));

    final eps = await src.episodes(first.detailUrl);
    final ep = eps.first;
    print('episode: ${ep.title} link=${ep.episodeLink}');

    final info = await src.servers(ep);
    print('servers: status=${info.status} '
        'sub=${info.subServers.map((s) => '${s.label}:${s.serverId}').toList()} '
        'dub=${info.dubServers.length} referer=${info.referer}');
    expect(info.status, isTrue);

    final search = await src.search('naruto', page: 1);
    print('search naruto: ${search.length} '
        'first=${search.isNotEmpty ? search.first.title : '-'}');
    expect(search, isNotEmpty);
  }, skip: live ? false : 'live network; run with LIVE=1');
}
