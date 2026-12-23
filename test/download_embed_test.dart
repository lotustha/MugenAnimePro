import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/download_embed.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

// A fireplayer embed is `/video/<32 hex>`; anything else (abyss, a bare page)
// cannot be downloaded. Same shapes test/fireplayer_client_test.dart uses.
const _fire = 'https://as-cdn26.top/video/0123456789abcdef0123456789abcdef';
const _fire2 = 'https://zephyrix.top/video/fedcba9876543210fedcba9876543210';
const _abyss = 'https://abysscdn.com/?v=K8R6OOjS7';

Server _server(String url) =>
    Server(id: '1', serverId: url, label: 'S', type: 'dub');

/// What the download flows ask before the download ad. Both used to ask it
/// after: a free viewer watched the video and was then told the episode had
/// nothing to download.
void main() {
  group('downloadableEmbed', () {
    test('the first fireplayer embed, searched sub, then dub, then raw', () {
      expect(
          downloadableEmbed(EpisodeInfo(
            status: true,
            subServers: [_server(_abyss)],
            dubServers: [_server(_fire2)],
            rawServers: [_server(_fire)],
          )),
          _fire2);
      expect(
          downloadableEmbed(EpisodeInfo(
            status: true,
            subServers: [_server(_fire)],
            dubServers: [_server(_fire2)],
          )),
          _fire);
    });

    test('servers the downloader cannot use are not picked', () {
      expect(
          downloadableEmbed(
              EpisodeInfo(status: true, dubServers: [_server(_abyss)])),
          isNull);
    });

    test('nothing to pick from an episode with no servers', () {
      expect(downloadableEmbed(EpisodeInfo.unavailable()), isNull);
      expect(
          downloadableEmbed(EpisodeInfo(status: false, videoMissing: true)),
          isNull);
    });
  });

  /// Shown instead of the download ad, never after it.
  group('noDownloadMessage', () {
    test('a video the host has not got is not a connection problem', () {
      final message =
          noDownloadMessage(EpisodeInfo(status: false, videoMissing: true));
      expect(message, contains('no video on the host'));
      expect(message, isNot(contains('connection')));
    });

    test('a host that is down is named as that', () {
      final message =
          noDownloadMessage(EpisodeInfo(status: false, hostsDown: true));
      expect(message, contains('host is down'));
      expect(message, isNot(contains('connection')));
    });

    /// Same precedence as the player's failure panel (failureForEpisodeInfo):
    /// a missing file will not come back when the host does.
    test('missing outranks down when the backend sends both', () {
      final message = noDownloadMessage(
          EpisodeInfo(status: false, hostsDown: true, videoMissing: true));
      expect(message, contains('no video on the host'));
    });

    test('no answer at all: the connection is the thing to check', () {
      expect(noDownloadMessage(EpisodeInfo.unavailable()),
          contains('Check your connection'));
    });

    /// The same answer the player's panel calls a problem on our side
    /// (PlayerFailure.serverFault): the API replied, so the viewer's
    /// connection carried it.
    test('our API answered with nothing: not the connection', () {
      final message =
          noDownloadMessage(EpisodeInfo.unavailable(serverAnswered: true));
      expect(message, contains('on our side'));
      expect(message.toLowerCase(), isNot(contains('connection')));
      expect(message, isNot(contains('\u2014')));
    });

    test('servers, but none the downloader can use', () {
      final message = noDownloadMessage(
          EpisodeInfo(status: true, dubServers: [_server(_abyss)]));
      expect(message, contains("can't be downloaded"));
      expect(message, isNot(contains('connection')));
    });

    /// The two are used together: whenever no embed was picked there has to
    /// be something to say.
    test('every answer without a downloadable server has a message', () {
      for (final info in [
        EpisodeInfo.unavailable(),
        EpisodeInfo.unavailable(serverAnswered: true),
        EpisodeInfo(status: true),
        EpisodeInfo(status: false, hostsDown: true),
        EpisodeInfo(status: false, videoMissing: true),
        EpisodeInfo(status: true, subServers: [_server(_abyss)]),
      ]) {
        expect(downloadableEmbed(info), isNull);
        expect(noDownloadMessage(info), isNotEmpty);
      }
    });
  });

  group('serverDownloadable (the watch page tile)', () {
    final subDub = Server(
      id: 'sub-HD-1',
      serverId: 'https://megaplay.buzz/stream/s-2/1/sub?s=tcdn',
      label: 'HD-1',
      type: 'sub',
      sources: const [
        StreamSource(
            file: 'https://fetch1.nexabloom.top/a/b/master.m3u8', type: 'hls')
      ],
    );

    test('Hindi: a fireplayer embed, as before', () {
      expect(serverDownloadable(_server(_fire), anikoto: false), isTrue);
      expect(serverDownloadable(_server(_abyss), anikoto: false), isFalse);
    });

    test('Sub/Dub: a server with a direct stream', () {
      expect(serverDownloadable(subDub, anikoto: true), isTrue);
      expect(
          serverDownloadable(
              Server(
                  id: 'x', serverId: subDub.serverId, label: 'x', type: 'sub'),
              anikoto: true),
          isFalse);
    });

    test('each catalogue only by its own rule', () {
      expect(serverDownloadable(subDub, anikoto: false), isFalse);
      expect(serverDownloadable(_server(_fire), anikoto: true), isFalse);
    });
  });
}
