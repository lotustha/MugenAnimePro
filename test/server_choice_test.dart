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

  group('audio: Sub or Dub', () {
    final info = _info(
      sub: [_s('sub', 'HD-1'), _s('sub', 'HD-2')],
      dub: [_s('dub', 'HD-2'), _s('dub', 'HD-3')],
    );

    test('offered only when the episode has both', () {
      expect(offersSubAndDub(info), isTrue);
      expect(offersSubAndDub(_info(sub: [_s('sub', 'A')])), isFalse);
      expect(offersSubAndDub(_info(dub: [_s('dub', 'A')])), isFalse);
      // A server whose stream is looked up on pick (no id yet) still counts:
      // the chips offer it too.
      expect(
          offersSubAndDub(_info(sub: [_s('sub', 'A')], dub: [
            Server(id: 'dub-x', serverId: '', label: 'x', type: 'dub')
          ])),
          isTrue);
    });

    test('which one a server plays', () {
      expect(audioOf(info, info.subServers[1]), SubDubAudio.sub);
      expect(audioOf(info, info.dubServers[0]), SubDubAudio.dub);
      expect(audioOf(info, _s('raw', 'R')), isNull);
    });

    test('switching keeps the server name when the other side has it', () {
      // HD-2 sub -> HD-2 dub, not the first dub.
      expect(serverForAudio(info, SubDubAudio.dub, current: info.subServers[1])
          ?.id, 'dub-HD-2');
      // HD-1 has no dub: the first dub server.
      expect(serverForAudio(info, SubDubAudio.dub, current: info.subServers[0])
          ?.id, 'dub-HD-2');
      expect(serverForAudio(info, SubDubAudio.sub)?.id, 'sub-HD-1');
    });

    test('skips servers already dead for this episode', () {
      expect(
          serverForAudio(info, SubDubAudio.dub,
                  current: info.subServers[1], dead: {'https://h/dub/HD-2'})
              ?.id,
          'dub-HD-3');
      expect(
          serverForAudio(info, SubDubAudio.dub,
              dead: {'https://h/dub/HD-2', 'https://h/dub/HD-3'}),
          isNull);
    });

    test('labels say the language as well as the word', () {
      expect(SubDubAudio.sub.label, 'Japanese');
      expect(SubDubAudio.dub.label, 'English');
      expect(SubDubAudio.sub.tag, 'SUB');
      expect(SubDubAudio.dub.tag, 'DUB');
    });
  });
}
