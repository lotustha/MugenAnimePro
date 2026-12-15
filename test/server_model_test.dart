import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

void main() {
  test('a pre-change Server JSON parses with empty stream fields', () {
    final s = Server.fromJson(
        {'id': 'sub-HD-1', 'serverId': 'https://e/x', 'label': 'HD-1', 'type': 'sub'});
    expect(s.id, 'sub-HD-1');
    expect(s.sources, isEmpty);
    expect(s.subtitles, isEmpty);
    expect(s.headers, isEmpty);
  });

  test('tolerant parse ignores malformed stream fields', () {
    final s = Server.fromJson({
      'id': 'a',
      'sources': 'nope',
      'subtitles': [1, null, {'url': 'u'}],
      'headers': [1],
    });
    expect(s.sources, isEmpty);
    expect(s.headers, isEmpty);
    expect(s.subtitles.single.url, 'u');
  });

  test('toJson -> fromJson round-trips streams, subtitles and headers', () {
    final s = Server(
      id: 'sub-HD-1',
      serverId: 'https://e/x',
      label: 'HD-1',
      type: 'sub',
      sources: [StreamSource(file: 'https://h/master.m3u8', type: 'hls')],
      subtitles: [SubtitleTrack(url: 'https://s/eng.vtt', lang: 'English')],
      headers: {'Referer': 'https://megaplay.buzz/'},
    );
    final back = Server.fromJson(s.toJson());
    expect(back.sources.single.file, 'https://h/master.m3u8');
    expect(back.sources.single.type, 'hls');
    expect(back.subtitles.single.lang, 'English');
    expect(back.subtitles.single.url, 'https://s/eng.vtt');
    expect(back.headers, {'Referer': 'https://megaplay.buzz/'});
  });

  test('EpisodeInfo round-trips intro and outro', () {
    final info = EpisodeInfo(
      status: true,
      intro: const SkipRange(89, 176),
      outro: const SkipRange(1324, 1413),
    );
    final back = EpisodeInfo.fromJson(info.toJson());
    expect(back.intro, const SkipRange(89, 176));
    expect(back.outro, const SkipRange(1324, 1413));
    expect(EpisodeInfo.fromJson({'status': true}).intro, isNull);
  });
}
