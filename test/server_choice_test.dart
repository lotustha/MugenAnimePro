import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

Server _s(String type, String label) =>
    Server(id: '$type-$label', serverId: 'https://h/$type/$label',
        label: label, type: type);

EpisodeInfo _info({
  List<Server> sub = const [],
  List<Server> dub = const [],
  List<Server> raw = const [],
}) =>
    EpisodeInfo(
        status: true, subServers: sub, dubServers: dub, rawServers: raw);

void main() {
  group('defaultServer', () {
    test('the first sub server, in the order the source gave them', () {
      final info = _info(
        sub: [_s('sub', 'HD-1'), _s('sub', 'HD-2')],
        dub: [_s('dub', 'HD-1')],
      );

      // Not sorted, not "whichever group is non-empty first" -- the first sub.
      expect(defaultServer(info)?.id, 'sub-HD-1');
    });

    test('sub wins over raw', () {
      // This is the Hindi case: that catalogue populates rawServers, and the
      // old order took raw ahead of sub.
      final info = _info(sub: [_s('sub', 'A')], raw: [_s('raw', 'B')]);

      expect(defaultServer(info)?.id, 'sub-A');
    });

    test('falls through sub -> dub -> raw so an episode still plays', () {
      expect(defaultServer(_info(dub: [_s('dub', 'A')], raw: [_s('raw', 'B')]))?.id,
          'dub-A');
      expect(defaultServer(_info(raw: [_s('raw', 'B')]))?.id, 'raw-B');
      expect(defaultServer(_info()), isNull);
    });
  });

  group('chooseServer', () {
    final info = _info(
      sub: [_s('sub', 'HD-1'), _s('sub', 'HD-2')],
      dub: [_s('dub', 'HD-1'), _s('dub', 'HD-2')],
    );

    test('no saved choice means the default', () {
      expect(chooseServer(info, null)?.id, 'sub-HD-1');
    });

    test("a saved choice that is still offered is honoured", () {
      expect(chooseServer(info, _s('dub', 'HD-2'))?.id, 'dub-HD-2');
    });

    test('a saved choice that is gone falls back to the default, not to its '
        'own group', () {
      // The whole point of the rule: "Dub HD-9" is not offered any more, so
      // playback returns to the first sub server rather than guessing at
      // another dub.
      expect(chooseServer(info, _s('dub', 'HD-9'))?.id, 'sub-HD-1');
    });

    test('a preference saved before ids were scoped still matches', () {
      // Ids used to be the bare label, so "HD-2" was stored for both groups.
      // Matching falls back to type+label, which is what those older rows
      // actually identify -- otherwise every existing install silently lost
      // its server the first time it updated.
      final legacy =
          Server(id: 'HD-2', serverId: 'https://h/sub/HD-2', label: 'HD-2',
              type: 'sub');

      expect(chooseServer(info, legacy)?.id, 'sub-HD-2');
    });

    test('an empty episode has nothing to choose', () {
      expect(chooseServer(_info(), _s('sub', 'HD-1')), isNull);
    });
  });

  // What decides whether a free viewer is asked for an ad: there is no point
  // unlocking an episode that has nothing to play.
  group('hasPlayableServer', () {
    test('any one server in any group is enough', () {
      expect(hasPlayableServer(_info(sub: [_s('sub', 'A')])), isTrue);
      expect(hasPlayableServer(_info(dub: [_s('dub', 'A')])), isTrue);
      expect(hasPlayableServer(_info(raw: [_s('raw', 'A')])), isTrue);
    });

    test('an empty episode has nothing, whatever its status says', () {
      expect(hasPlayableServer(_info()), isFalse);
      expect(hasPlayableServer(EpisodeInfo.unavailable()), isFalse);
    });

    test('a server with no url is not something to play', () {
      final blank = Server(id: 'sub-A', serverId: '', label: 'A', type: 'sub');

      expect(hasPlayableServer(_info(sub: [blank])), isFalse);
      expect(hasPlayableServer(_info(sub: [blank], dub: [_s('dub', 'B')])),
          isTrue);
    });

    test('agrees with chooseServer: playable means a server is chosen', () {
      final info = _info(raw: [_s('raw', 'B')]);

      expect(hasPlayableServer(info), isTrue);
      expect(chooseServer(info, null), isNotNull);
    });
  });
}
