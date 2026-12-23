import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart'
    show extraLanguageNameLookup;
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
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

// The Hindi catalogue's servers, as the backend sends them: every one in the
// dub list with type `iframe`, the id a bare position ("Server 5") and the
// label that position plus the language, when the host says one.
const _fire = 'https://as-cdn21.top/video/0123456789abcdef0123456789abcdef';
const _abyss = 'https://abyssplayer.com/?v=K8R6OOjS7';
const _megaSub = 'https://megaplay.buzz/stream/s-2/141568/sub';
const _megaDub = 'https://megaplay.buzz/stream/s-2/141568/dub';

Server _h(int n, [String language = '', String url = _abyss]) => Server(
    id: 'Server $n',
    serverId: url,
    label: language.isEmpty ? 'Server $n' : 'Server $n $language',
    type: 'iframe');

EpisodeInfo _hindi(List<Server> servers) => _info(dub: servers);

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

  // The Hindi catalogue. Its ids are positions, renumbered with the labels
  // whenever a host is dropped or re-ranked, and the source lists a different
  // set of languages per episode: a position says nothing about what plays.
  group('the preferred language picks the server', () {
    final subDub = _info(
      sub: [_s('sub', 'HD-1'), _s('sub', 'HD-2')],
      dub: [_s('dub', 'HD-1'), _s('dub', 'HD-2')],
    );

    test('Sub/Dub: Japanese opens Sub, English opens Dub', () {
      expect(chooseServer(subDub, null, preferredLanguage: 'ja')?.id,
          'sub-HD-1');
      expect(chooseServer(subDub, null, preferredLanguage: 'en')?.id,
          'dub-HD-1');
    });

    test('Sub/Dub: any other language falls back to English Dub', () {
      for (final code in ['hi', 'ta', 'te', 'ml', 'bn', 'kn', 'mr']) {
        expect(chooseServer(subDub, null, preferredLanguage: code)?.id,
            'dub-HD-1',
            reason: code);
      }
    });

    test('Sub/Dub: the other side when the wanted one is missing', () {
      final subOnly = _info(sub: [_s('sub', 'HD-1')]);
      final dubOnly = _info(dub: [_s('dub', 'HD-1')]);
      expect(chooseServer(subOnly, null, preferredLanguage: 'en')?.id,
          'sub-HD-1');
      expect(chooseServer(dubOnly, null, preferredLanguage: 'ja')?.id,
          'dub-HD-1');
    });

    test('Sub/Dub: a server saved by hand for the title still wins', () {
      expect(
          chooseServer(subDub, _s('sub', 'HD-2'), preferredLanguage: 'en')?.id,
          'sub-HD-2');
      // A saved server no longer offered falls to the language, not to Sub.
      expect(
          chooseServer(subDub, _s('sub', 'HD-9'), preferredLanguage: 'en')?.id,
          'dub-HD-1');
    });

    test('no language chosen: the first sub server, as before', () {
      expect(chooseServer(subDub, null)?.id, 'sub-HD-1');
      expect(serverForLanguage(subDub, null, hindiCatalogue: false), isNull);
    });

    test('Hindi title: the server listed in that language', () {
      final info =
          _hindi([_h(1, 'Hindi'), _h(2, 'English'), _h(3, 'Tamil')]);
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'ta')
              ?.label,
          'Server 3 Tamil');
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'en')
              ?.label,
          'Server 2 English');
    });

    test('Hindi title: the multi-audio server counts when it carries it', () {
      final info = _hindi([_h(1, '', _fire), _h(2, 'Malayalam')]);
      for (final code in ['hi', 'en', 'ja', 'ta', 'te']) {
        expect(
            chooseServer(info, null,
                    hindiCatalogue: true, preferredLanguage: code)
                ?.label,
            'Server 1',
            reason: code);
      }
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'ml')
              ?.label,
          'Server 2 Malayalam');
    });

    test('Hindi title: a server named in the language beats the multi-audio '
        'one listed before it', () {
      final info = _hindi([_h(1, '', _fire), _h(2, 'Hindi'), _h(3, 'Tamil')]);
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'ta')
              ?.label,
          'Server 3 Tamil');
      // Hindi keeps the first of the two: the multi-audio server has it.
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'hi')
              ?.label,
          'Server 1');
    });

    group('Hindi title, for the built-in player (preferDirect)', () {
      // What the backend sends for most episodes: the multi-audio stream,
      // then one web-only server per language.
      const abyss = 'https://player.abyssplayer.com/G7JIrbOhL?p=1';
      final info = _hindi([
        _h(1, '', _fire),
        _h(2, 'Hindi', abyss),
        _h(3, 'Tamil', abyss),
        _h(4, 'Telugu', abyss),
        _h(5, 'English', abyss),
        _h(6, 'Japanese', abyss),
        _h(7, 'Malayalam', abyss),
      ]);
      String? pick(EpisodeInfo info, String? code,
              {bool direct = true, Server? saved}) =>
          chooseServer(info, saved,
                  hindiCatalogue: true,
                  preferredLanguage: code,
                  preferDirect: direct)
              ?.label;

      test('the multi-audio stream, not the web-only server of the language',
          () {
        for (final code in ['en', 'ta', 'te', 'hi', null]) {
          expect(pick(info, code), 'Server 1', reason: '$code');
        }
      });

      test('Japanese and languages the stream may lack keep their server', () {
        expect(pick(info, 'ja'), 'Server 6 Japanese');
        expect(pick(info, 'ml'), 'Server 7 Malayalam');
      });

      test('the web player keeps the server named in the language', () {
        expect(pick(info, 'en', direct: false), 'Server 5 English');
      });

      test('a server picked by hand still wins', () {
        expect(pick(info, 'en', saved: _h(5, 'English', abyss)),
            'Server 5 English');
      });

      test('a named server that has a direct stream itself is kept', () {
        final named = _hindi([_h(1, '', _fire), _h(2, 'English', _fire)]);
        expect(pick(named, 'en'), 'Server 2 English');
      });

      test('a multi-audio server on a web-only host does not jump ahead', () {
        final web = _hindi([_h(1, '', abyss), _h(2, 'English', abyss)]);
        expect(pick(web, 'en'), 'Server 2 English');
      });

      test('it plays in the built-in player', () async {
        final server = chooseServer(info, null,
            hindiCatalogue: true, preferredLanguage: 'en', preferDirect: true)!;
        final plan = await resolvePlayback(server, PlayerPreference.native,
            fireplayerLink: (_) async => 'https://cdn.example/master.m3u8');
        expect(plan, isA<NativePlan>());
      });
    });

    test('Hindi title: Gujarati, a language newer than the first list', () {
      final info =
          _hindi([_h(1, '', _fire), _h(2, 'Hindi'), _h(4, 'Gujarati')]);
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'gu')
              ?.label,
          'Server 4 Gujarati');
    });

    test('Hindi title: a language only the server list names', () {
      addTearDown(() => extraLanguageNameLookup = null);
      final info = _hindi([_h(1, '', _fire), _h(2, 'Hindi'), _h(5, 'Odia')]);
      extraLanguageNameLookup = (c) => c == 'or' ? 'Odia (India)' : null;
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'or')
              ?.label,
          'Server 5 Odia');
    });

    test('Hindi title: nothing in that language keeps the default', () {
      final info = _hindi([_h(1, 'Hindi'), _h(2, 'English')]);
      expect(
          chooseServer(info, null,
                  hindiCatalogue: true, preferredLanguage: 'bn')
              ?.label,
          'Server 1 Hindi');
    });

    test('Hindi title: a server saved by hand still wins', () {
      final info =
          _hindi([_h(1, 'Hindi'), _h(2, 'English'), _h(3, 'Tamil')]);
      expect(
          chooseServer(info, _h(2, 'English'),
                  hindiCatalogue: true, preferredLanguage: 'ta')
              ?.label,
          'Server 2 English');
    });

    test('Hindi title: the stopgap pick still opens a no-Hindi episode', () {
      final noHindi = _hindi([
        _h(1, 'Japanese (Sub)', _megaSub),
        _h(2, 'English (Dub)', _megaDub),
      ]);
      expect(
          chooseServer(noHindi, null,
                  stopgap: _h(1, 'Japanese (Sub)', _megaSub),
                  hindiCatalogue: true,
                  preferredLanguage: 'en')
              ?.label,
          'Server 1 Japanese (Sub)');
      // With no stopgap the language picks among them.
      expect(
          chooseServer(noHindi, null,
                  hindiCatalogue: true, preferredLanguage: 'en')
              ?.label,
          'Server 2 English (Dub)');
    });
  });

  group('chooseServer, Hindi catalogue', () {
    test('a saved language is found again when its position moved', () {
      // The reported bug: "Server 5 English" was saved, and on the next
      // episode position 5 is Telugu. English is at 3.
      final next = _hindi([
        _h(1, '', _fire),
        _h(2, 'Hindi'),
        _h(3, 'English'),
        _h(4, 'Tamil'),
        _h(5, 'Telugu'),
      ]);

      expect(chooseServer(next, _h(5, 'English'))?.label, 'Server 3 English');
    });

    test('a position alone is never a match', () {
      // Same id ("Server 2"), another language, and the saved language is not
      // on this episode at all: the default, not whatever sits at 2.
      final next = _hindi([_h(1, 'Hindi'), _h(2, 'Tamil')]);

      expect(chooseServer(next, _h(2, 'English'))?.label, 'Server 1 Hindi');
    });

    test('the exact label comes first', () {
      final next = _hindi([
        _h(1, 'Hindi', _abyss),
        _h(2, 'Hindi', 'https://other.example/e/abc'),
      ]);

      // Saved on abyss, and "Server 1 Hindi" is the abyss one here -- but the
      // very label that was saved is offered, so that is the one.
      expect(chooseServer(next, _h(2, 'Hindi', _abyss))?.label,
          'Server 2 Hindi');
    });

    test('then the same language on the same kind of host', () {
      final next = _hindi([
        _h(1, 'Hindi'),
        _h(2, 'English (Dub)', _megaDub),
        _h(3, 'English', _abyss),
      ]);

      expect(chooseServer(next, _h(5, 'English', _abyss))?.label,
          'Server 3 English');
      expect(chooseServer(next, _h(4, 'English (Dub)', _megaDub))?.label,
          'Server 2 English (Dub)');
    });

    test('then the same language on any host', () {
      // "English (Dub)" on megaplay and "English" on abyss are one language.
      final next = _hindi([
        _h(1, 'Hindi'),
        _h(2, 'Japanese (Sub)', _megaSub),
        _h(3, 'English (Dub)', _megaDub),
      ]);

      expect(chooseServer(next, _h(5, 'English', _abyss))?.label,
          'Server 3 English (Dub)');
    });

    test('a bare "Server N" matches only a server with no language', () {
      // The multi-audio stream moved from 1 to 2. Position 1 is now Hindi
      // only: not the same server.
      final moved = _hindi([_h(1, 'Hindi'), _h(2, '', _fire)]);
      expect(chooseServer(moved, _h(1, '', _fire))?.label, 'Server 2');

      // No bare server on this episode: the default, even though its id is
      // the saved one's.
      final gone = _hindi([_h(1, 'Tamil'), _h(2, 'Hindi')]);
      expect(chooseServer(gone, _h(2, '', _fire))?.label, 'Server 1 Tamil');
    });

    test('a language this episode does not have falls back to the default',
        () {
      final next = _hindi([_h(1, '', _fire), _h(2, 'Hindi'), _h(3, 'Tamil')]);

      expect(chooseServer(next, _h(3, 'English'))?.label, 'Server 1');
    });

    test('a word the app has no language for still finds its server', () {
      final next = _hindi([_h(1, 'Hindi'), _h(2, 'Backup')]);

      expect(chooseServer(next, _h(4, 'Backup'))?.label, 'Server 2 Backup');
    });

    test('a choice stored by an older build is still read', () {
      // What is in storage is the whole Server as JSON. An old row may carry
      // no embed url; the label is enough.
      final stored = Server.fromJson(
          {'id': 'Server 5', 'label': 'Server 5 English', 'type': 'iframe'});
      final next = _hindi([_h(1, 'Hindi'), _h(2, 'English')]);

      expect(chooseServer(next, stored)?.label, 'Server 2 English');
      // And one that went through toJson and back, as every saved row does.
      final round = Server.fromJson(_h(5, 'English').toJson());
      expect(chooseServer(next, round)?.label, 'Server 2 English');
    });

    test('Sub/Dub ids are still matched as ids', () {
      // "HD-1" is the label of both; only the id tells them apart.
      final info = _info(
        sub: [_s('sub', 'HD-1'), _s('sub', 'HD-2')],
        dub: [_s('dub', 'HD-1')],
      );

      expect(chooseServer(info, _s('dub', 'HD-1'))?.id, 'dub-HD-1');
    });
  });

  // A tap on an episode that has no Hindi to offer says what the viewer
  // wants where there is none. Found again by its language like any other
  // pick, it opened the Hindi episodes that followed in English.
  group('chooseServer, a pick made where there is no Hindi', () {
    // What the source puts on an episode it has no Hindi video for.
    final megaplayOnly = _hindi([
      _h(1, 'Japanese (Sub)', _megaSub),
      _h(2, 'English (Dub)', _megaDub),
    ]);
    final normal = _hindi([
      _h(1, '', _fire),
      _h(2, 'Hindi'),
      _h(3, 'English'),
      _h(4, 'Tamil'),
    ]);
    // Megaplay listed beside Hindi.
    final mixed = _hindi([
      _h(1, 'Hindi'),
      _h(2, 'Japanese (Sub)', _megaSub),
      _h(3, 'English (Dub)', _megaDub),
    ]);
    final tappedDub = _h(2, 'English (Dub)', _megaDub);

    test('which taps are stopgaps', () {
      expect(isStopgapPick(megaplayOnly, hindiCatalogue: true), isTrue);
      // Hindi is on offer, or may be (the bare multi-audio "Server 1").
      expect(isStopgapPick(normal, hindiCatalogue: true), isFalse);
      expect(isStopgapPick(mixed, hindiCatalogue: true), isFalse);
      expect(isStopgapPick(_info(), hindiCatalogue: true), isFalse);
    });

    test('a megaplay-only episode followed by a normal one opens the '
        'default, not English', () {
      // The tap on the megaplay-only episode was filed as a stopgap, so
      // nothing sits under the ordinary key.
      expect(
          chooseServer(normal, null, stopgap: tappedDub, hindiCatalogue: true)
              ?.label,
          'Server 1');
      expect(
          chooseServer(mixed, null, stopgap: tappedDub, hindiCatalogue: true)
              ?.label,
          'Server 1 Hindi');
    });

    test('megaplay beside Hindi is an ordinary pick', () {
      // Tapped with Hindi on offer: that is a choice of language, and it
      // follows the viewer like any other.
      final picked = _h(3, 'English (Dub)', _megaDub);

      expect(chooseServer(normal, picked, hindiCatalogue: true)?.label,
          'Server 3 English');
      expect(chooseServer(mixed, picked, hindiCatalogue: true)?.label,
          'Server 3 English (Dub)');
      expect(chooseServer(megaplayOnly, picked, hindiCatalogue: true)?.label,
          'Server 2 English (Dub)');
    });

    test('the next megaplay-only episode reuses the stopgap', () {
      // Saved at position 1; the dub is at 2 here.
      final saved = _h(1, 'English (Dub)', _megaDub);

      expect(
          chooseServer(megaplayOnly, null,
                  stopgap: saved, hindiCatalogue: true)
              ?.label,
          'Server 2 English (Dub)');
    });

    test('both picks are kept, each for its own kind of episode', () {
      final tamil = _h(4, 'Tamil');

      Server? open(EpisodeInfo info) => chooseServer(info, tamil,
          stopgap: tappedDub, hindiCatalogue: true);

      expect(open(normal)?.label, 'Server 4 Tamil');
      expect(open(megaplayOnly)?.label, 'Server 2 English (Dub)');
      // Back on an episode with Hindi on offer: Tamil again, not English.
      expect(open(normal)?.label, 'Server 4 Tamil');
    });

    test('a stopgap whose language this episode lacks gives way', () {
      final subOnly = _hindi([
        _h(1, 'Korean'),
        _h(2, 'Japanese (Sub)', _megaSub),
      ]);

      // To the ordinary pick when its language is here...
      expect(
          chooseServer(subOnly, _h(3, 'Japanese (Sub)', _megaSub),
                  stopgap: tappedDub, hindiCatalogue: true)
              ?.label,
          'Server 2 Japanese (Sub)');
      // ...and to the default when it is not.
      final other = _hindi([
        _h(1, 'Japanese (Sub)', _megaSub),
        _h(2, 'Korean', _megaDub),
      ]);
      expect(
          chooseServer(other, _h(4, 'Tamil'),
                  stopgap: tappedDub, hindiCatalogue: true)
              ?.label,
          'Server 1 Japanese (Sub)');
    });

    test('an old build\u2019s megaplay pick, never marked, is a stopgap', () {
      // Released builds kept one pick for everything and wrote no marker.
      // A megaplay one is what was tapped where there was nothing else.
      Server? open(EpisodeInfo info) => chooseServer(info, tappedDub,
          savedIsFiled: false, hindiCatalogue: true);

      expect(open(normal)?.label, 'Server 1');
      expect(open(mixed)?.label, 'Server 1 Hindi');
      expect(open(megaplayOnly)?.label, 'Server 2 English (Dub)');
    });

    test('an old build\u2019s pick on another host is still that pick', () {
      expect(
          chooseServer(normal, _h(5, 'English'),
                  savedIsFiled: false, hindiCatalogue: true)
              ?.label,
          'Server 3 English');
      expect(
          chooseServer(normal, _h(1, '', _fire),
                  savedIsFiled: false, hindiCatalogue: true)
              ?.label,
          'Server 1');
    });

    test('a stopgap saved by this build comes before an old megaplay pick',
        () {
      final oldSub = _h(1, 'Japanese (Sub)', _megaSub);

      Server? open(EpisodeInfo info) => chooseServer(info, oldSub,
          stopgap: tappedDub, savedIsFiled: false, hindiCatalogue: true);

      expect(open(megaplayOnly)?.label, 'Server 2 English (Dub)');
      expect(open(normal)?.label, 'Server 1');
    });
  });

  // Every Sub/Dub (anikoto) episode is megaplay, sub and dub. None of the
  // above is for them.
  group('chooseServer, Sub/Dub is as it was', () {
    Server sd(String type, String label) => Server(
        id: '$type-$label',
        serverId: type == 'sub' ? _megaSub : _megaDub,
        label: label,
        type: type);
    final info = _info(
      sub: [sd('sub', 'HD-1'), sd('sub', 'HD-2')],
      dub: [sd('dub', 'HD-1'), sd('dub', 'HD-2')],
    );

    test('no tap there is a stopgap', () {
      expect(isStopgapPick(info, hindiCatalogue: false), isFalse);
      // Nor by its labels alone, whatever the caller says the catalogue is.
      expect(isStopgapPick(info, hindiCatalogue: true), isFalse);
      // Not even an episode that reads as megaplay-only Hindi.
      final megaplayOnly = _hindi([
        _h(1, 'Japanese (Sub)', _megaSub),
        _h(2, 'English (Dub)', _megaDub),
      ]);
      expect(isStopgapPick(megaplayOnly, hindiCatalogue: false), isFalse);
    });

    test('a megaplay pick with no marker is honoured as before', () {
      // Every pick on phones today: megaplay, and written before the marker.
      expect(
          chooseServer(info, sd('dub', 'HD-2'), savedIsFiled: false)?.id,
          'dub-HD-2');
      expect(
          chooseServer(info, sd('dub', 'HD-2'),
                  savedIsFiled: false, hindiCatalogue: false)
              ?.id,
          'dub-HD-2');
      expect(chooseServer(info, sd('dub', 'HD-2'))?.id, 'dub-HD-2');
    });

    test('a pick that is gone still falls back to the first sub', () {
      expect(chooseServer(info, sd('dub', 'HD-9'), savedIsFiled: false)?.id,
          'sub-HD-1');
    });

    test('a stopgap key is not read for it', () {
      expect(
          chooseServer(info, sd('dub', 'HD-2'),
                  stopgap: sd('sub', 'HD-1'), savedIsFiled: false)
              ?.id,
          'dub-HD-2');
      expect(chooseServer(info, null, stopgap: sd('dub', 'HD-2'))?.id,
          'sub-HD-1');
    });

    test('a title in both catalogues: its Sub/Dub pick opens a Hindi '
        'episode on the default, as before', () {
      final hindiEpisode = _hindi([_h(1, '', _fire), _h(2, 'Hindi')]);
      final megaplayOnly = _hindi([
        _h(1, 'Japanese (Sub)', _megaSub),
        _h(2, 'English (Dub)', _megaDub),
      ]);

      for (final filed in [true, false]) {
        expect(
            chooseServer(hindiEpisode, sd('dub', 'HD-2'),
                    savedIsFiled: filed, hindiCatalogue: true)
                ?.label,
            'Server 1');
        expect(
            chooseServer(megaplayOnly, sd('dub', 'HD-2'),
                    savedIsFiled: filed, hindiCatalogue: true)
                ?.label,
            'Server 1 Japanese (Sub)');
      }
    });
  });

  group('serverLanguage', () {
    test('the language a label names, whatever its position', () {
      expect(serverLanguage(_h(2, 'Hindi')), 'hindi');
      expect(serverLanguage(_h(9, 'Hindi')), 'hindi');
      expect(serverLanguage(_h(5, 'English')), 'english');
      expect(serverLanguage(_h(2, 'English (Dub)', _megaDub)), 'english');
      expect(serverLanguage(_h(1, 'Japanese (Sub)', _megaSub)), 'japanese');
    });

    test('none for a bare label or a Sub/Dub one', () {
      expect(serverLanguage(_h(1)), '');
      expect(serverLanguage(_s('sub', 'HD-1')), '');
      expect(serverLanguage(_s('dub', 'Vidstream-2')), '');
    });
  });

  group('serverChipLabel', () {
    test('a label that names its audio stands alone', () {
      // Everything from the Hindi backend arrives in the dub list: "Dub
      // Server 1 Japanese (Sub)" was a chip that contradicted itself.
      expect(serverChipLabel(_h(2, 'Hindi'), 'Dub'), 'Server 2 Hindi');
      expect(serverChipLabel(_h(1, 'Japanese (Sub)', _megaSub), 'Dub'),
          'Server 1 Japanese (Sub)');
      expect(serverChipLabel(_h(2, 'English (Dub)', _megaDub), 'Dub'),
          'Server 2 English (Dub)');
    });

    test('Sub/Dub servers keep the prefix: it is their only cue', () {
      expect(serverChipLabel(_s('sub', 'HD-1'), 'Sub'), 'Sub HD-1');
      expect(serverChipLabel(_s('dub', 'HD-1'), 'Dub'), 'Dub HD-1');
      expect(serverChipLabel(_s('raw', '1'), 'Raw'), 'Raw 1');
    });

    test('so does a label that says nothing about its audio', () {
      expect(serverChipLabel(_h(1, '', _fire), 'Dub'), 'Dub Server 1');
      expect(serverChipLabel(_h(4, 'Backup'), 'Dub'), 'Dub Server 4 Backup');
    });
  });

  group('noHindiAudioLineFor', () {
    final megaplayOnly = _hindi([
      _h(1, 'Japanese (Sub)', _megaSub),
      _h(2, 'English (Dub)', _megaDub),
    ]);

    test('every server names a language and none is Hindi', () {
      expect(noHindiAudioLineFor(megaplayOnly, hindiCatalogue: true),
          'No Hindi audio for this episode right now');
      expect(noHindiAudioLine, 'No Hindi audio for this episode right now');
      expect(noHindiAudioLine.contains('\u2014'), isFalse);
    });

    test('never on the Sub/Dub catalogue', () {
      expect(noHindiAudioLineFor(megaplayOnly, hindiCatalogue: false), isNull);
    });

    test('not keyed on the host: a Sub/Dub episode is all megaplay', () {
      // Its labels name no language, so nothing is known about its audio --
      // whichever catalogue the caller says it is.
      final subDub = _info(sub: [
        Server(id: 'sub-HD-1', serverId: _megaSub, label: 'HD-1', type: 'sub')
      ], dub: [
        Server(id: 'dub-HD-1', serverId: _megaDub, label: 'HD-1', type: 'dub')
      ]);

      expect(noHindiAudioLineFor(subDub, hindiCatalogue: false), isNull);
      expect(noHindiAudioLineFor(subDub, hindiCatalogue: true), isNull);
    });

    test('not while one server could still be Hindi', () {
      // The bare "Server 1" is the multi-audio stream: it may well be Hindi.
      expect(
          noHindiAudioLineFor(
              _hindi([_h(1, '', _fire), _h(2, 'English (Dub)', _megaDub)]),
              hindiCatalogue: true),
          isNull);
      // A word the app has no language for is not known either.
      expect(
          noHindiAudioLineFor(_hindi([_h(1, 'Backup'), _h(2, 'English')]),
              hindiCatalogue: true),
          isNull);
    });

    test('not when Hindi is there, and not for an episode with no servers',
        () {
      expect(
          noHindiAudioLineFor(_hindi([_h(1, 'Japanese (Sub)'), _h(2, 'Hindi')]),
              hindiCatalogue: true),
          isNull);
      expect(noHindiAudioLineFor(_info(), hindiCatalogue: true), isNull);
      expect(
          noHindiAudioLineFor(EpisodeInfo.unavailable(), hindiCatalogue: true),
          isNull);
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
