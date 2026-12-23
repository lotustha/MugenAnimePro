import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

AdultMode _mode(bool on) {
  final box = <String, Object?>{kAdultModeKey: on};
  return AdultMode(read: (k) => box[k], write: (k, v) => box[k] = v);
}

/// The backend's hand-checked list on 2026-12-22.
const _seed = [
  '/series/overflow/',
  '/series/adams-sweet-agony/',
  '/series/yoasobi-gurashi/',
  '/series/the-share-houses-secret-rule/',
  '/series/yowayowa-sensei/',
  '/series/high-school-dxd/',
];

void main() {
  group('adultTitleKey', () {
    // The ids the backend's own key function was checked with, and what it
    // makes of each.
    const vectors = <String, String>{
      '/series/overflow/': '/series/overflow/',
      '/series/overflow': '/series/overflow/',
      '/series/Overflow/': '/series/overflow/',
      'https://animesalt.cx/series/overflow/': '/series/overflow/',
      '/series//overflow/': '/series/overflow/',
      '/episode/overflow-1x3/': '/episode/overflow-1x3/',
      '/episode/overflow-1x3': '/episode/overflow-1x3/',
      '/episode/high-school-dxd-1x1/': '/episode/high-school-dxd-1x1/',
      '/episode/the-share-houses-secret-rule-1x8/':
          '/episode/the-share-houses-secret-rule-1x8/',
      '/episode/adams-sweet-agony-1x1/?x=1': '/episode/adams-sweet-agony-1x1/',
      '/series/one-piece/': '/series/one-piece/',
      '/episode/one-piece-1x1/': '/episode/one-piece-1x1/',
      '/episode/overflow-2-1x1/': '/episode/overflow-2-1x1/',
      '/movies/jujutsu-kaisen-0/': '/movies/jujutsu-kaisen-0/',
      '/movies/overflow/': '/movies/overflow/',
      // Sub/Dub ids and manga slugs have no slash: left alone.
      'solo-leveling-9ebd7': 'solo-leveling-9ebd7',
      r'solo-leveling-9ebd7$ep=1$id=1': r'solo-leveling-9ebd7$ep=1$id=1',
      'overflow': 'overflow',
      '/?post_type=series&p=1862': '/',
      '1': '1',
      '': '',
    };

    for (final entry in vectors.entries) {
      test('"${entry.key}" -> "${entry.value}"', () {
        expect(adultTitleKey(entry.key), entry.value);
      });
    }

    test('scheme and host, query, fragment and stray slashes all go', () {
      expect(adultTitleKey('http://x.test/Series/A-B/#top'), '/series/a-b/');
      expect(adultTitleKey('https://x.test/series/a-b?x=1#y'), '/series/a-b/');
      expect(adultTitleKey('series/a-b'), '/series/a-b/');
      expect(adultTitleKey('///series///a-b///'), '/series/a-b/');
      expect(adultTitleKey('https://x.test'), '/');
    });

    test('a bare id is trimmed and lower-cased, nothing else', () {
      expect(adultTitleKey('  Grand-Blue-Season-3 '), 'grand-blue-season-3');
      expect(adultTitleKey('   '), '');
    });

    test('is stable: a key keys to itself', () {
      for (final key in vectors.values) {
        expect(adultTitleKey(key), key);
      }
    });
  });

  group('parseAdultKnown', () {
    test('reads the paths of a success answer, in key form', () {
      expect(
        parseAdultKnown({
          'status': 'success',
          'paths': ['/series/overflow/', '/series/High-School-DxD']
        }),
        {'/series/overflow/', '/series/high-school-dxd/'},
      );
    });

    test('an empty list is an answer: nothing is 18+', () {
      expect(parseAdultKnown({'status': 'success', 'paths': []}), isEmpty);
    });

    test('anything else is no answer', () {
      for (final Object? body in [
        null,
        '<html></html>',
        <Object?>[],
        <String, Object?>{},
        {'status': 'error', 'paths': <Object?>[]},
        {'status': 'success'},
        {'status': 'success', 'paths': 'x'},
        {
          'status': 'success',
          'paths': ['/series/a/', 7]
        },
        {'paths': <Object?>['/series/a/']},
      ]) {
        expect(parseAdultKnown(body), isNull, reason: '$body');
      }
    });
  });

  group('AdultTitles', () {
    late Map<String, Object?> box;

    setUp(() => box = {});

    test('nothing is adult to begin with', () {
      final titles = AdultTitles.memory(box: box, mode: _mode(false));
      expect(titles.isAdult('/series/overflow/'), isFalse);
      expect(titles.isAdult(''), isFalse);
      expect(titles.blocks('/series/overflow/'), isFalse);
      expect(box, isEmpty, reason: 'reading writes nothing');
    });

    test('a marked title is adult in every spelling of its path', () {
      final titles = AdultTitles.memory(box: box, mode: _mode(false));
      titles.mark('https://animesalt.cx/series/Overflow', adult: true);
      expect(titles.isAdult('/series/overflow/'), isTrue);
      expect(titles.isAdult('/series/overflow'), isTrue);
      expect(titles.isAdult('/series//OVERFLOW/?x=1'), isTrue);
      expect(titles.isAdult('/series/overflow-2/'), isFalse);
      expect(box[AdultTitles.learnedKey], ['/series/overflow/']);
    });

    test('a Sub/Dub id is kept as an id', () {
      final titles = AdultTitles.memory(box: box, mode: _mode(false));
      titles.mark('Some-Show-12ab', adult: true);
      expect(titles.isAdult('some-show-12ab'), isTrue);
      expect(titles.isAdult('/some-show-12ab/'), isFalse);
    });

    test('an empty path, or one that is only a query, is never recorded', () {
      final titles = AdultTitles.memory(box: box, mode: _mode(false));
      titles.mark('', adult: true);
      titles.mark('  ', adult: true);
      titles.mark('/?post_type=series&p=1862', adult: true);
      expect(box, isEmpty);
      expect(titles.isAdult('/'), isFalse);
      expect(titles.revision.value, 0);
    });

    test('storage is written only when the set changes', () {
      var writes = 0;
      final titles = AdultTitles(
        read: (k) => box[k],
        write: (k, v) {
          writes++;
          box[k] = v;
        },
        mode: _mode(false),
      );
      titles.mark('/series/a/', adult: true);
      titles.mark('/series/a', adult: true);
      titles.mark('/series/A/', adult: true);
      titles.mark('/series/b/', adult: false);
      expect(writes, 1);
      titles.mark('/series/a/', adult: false);
      expect(writes, 2);
      expect(box[AdultTitles.learnedKey], isEmpty);
    });

    test('what was learned is there on the next launch', () {
      AdultTitles.memory(box: box).mark('/series/a/', adult: true);
      final next = AdultTitles.memory(box: box, mode: _mode(false));
      expect(next.isAdult('/series/a/'), isTrue);
      expect(next.blocks('/series/a/'), isTrue);
    });

    test('a later answer that says not adult clears what was learned', () {
      final titles = AdultTitles.memory(box: box, mode: _mode(false));
      titles.mark('/series/a/', adult: true);
      titles.mark('/series/a/', adult: false);
      expect(titles.isAdult('/series/a/'), isFalse);
    });

    test('blocks follows 18+ mode live', () {
      final mode = _mode(false);
      final titles = AdultTitles.memory(box: box, mode: mode);
      titles.mark('/series/a/', adult: true);
      expect(titles.blocks('/series/a/'), isTrue);
      expect(titles.blocks('/series/safe/'), isFalse);
      mode.setEnabled(true);
      expect(titles.blocks('/series/a/'), isFalse);
      expect(titles.isAdult('/series/a/'), isTrue,
          reason: 'still known adult while the mode is on');
    });

    test('revision goes up on a change and only then', () {
      final titles = AdultTitles.memory(box: box);
      expect(titles.revision.value, 0);
      titles.mark('/series/a/', adult: true);
      expect(titles.revision.value, 1);
      titles.mark('/series/a/', adult: true);
      expect(titles.revision.value, 1);
      titles.mark('/series/a/', adult: false);
      expect(titles.revision.value, 2);
    });

    group('the backend list', () {
      test('is fetched once, stored, and its titles are adult', () async {
        var fetches = 0;
        final titles = AdultTitles.memory(
          box: box,
          mode: _mode(false),
          fetchKnown: () async {
            fetches++;
            return {'status': 'success', 'paths': _seed};
          },
        );
        await titles.refreshFromServer();
        await titles.refreshFromServer();
        expect(fetches, 1, reason: 'once per launch');
        expect(box[AdultTitles.serverKey], unorderedEquals(_seed));
        expect(titles.revision.value, 1);

        for (final path in [
          '/series/overflow/',
          '/series/overflow',
          '/series/Overflow/',
          'https://animesalt.cx/series/overflow/',
          '/series//overflow/',
          '/series/high-school-dxd/',
        ]) {
          expect(titles.blocks(path), isTrue, reason: path);
        }
        for (final path in [
          '/series/one-piece/',
          '/movies/overflow/',
          '/movies/jujutsu-kaisen-0/',
          'solo-leveling-9ebd7',
          'overflow',
          '/?post_type=series&p=1862',
          '1',
          '',
        ]) {
          expect(titles.isAdult(path), isFalse, reason: path);
        }
      });

      test('two calls at once share one request', () async {
        var fetches = 0;
        final gate = Completer<Object?>();
        final titles = AdultTitles.memory(
            box: box,
            fetchKnown: () {
              fetches++;
              return gate.future;
            });
        final a = titles.refreshFromServer();
        final b = titles.refreshFromServer();
        gate.complete({'status': 'success', 'paths': _seed});
        await Future.wait([a, b]);
        expect(fetches, 1);
      });

      test('is there on the next launch, before any request', () {
        box[AdultTitles.serverKey] = ['/series/overflow/'];
        final titles = AdultTitles.memory(box: box, mode: _mode(false));
        expect(titles.blocks('/series/overflow'), isTrue);
      });

      test('replaces the stored list whole: a removed title is free again',
          () async {
        box[AdultTitles.serverKey] = ['/series/overflow/', '/series/gone/'];
        final titles = AdultTitles.memory(
            box: box,
            mode: _mode(false),
            fetchKnown: () async => {
                  'status': 'success',
                  'paths': ['/series/overflow/', '/series/new/']
                });
        await titles.refreshFromServer();
        expect(titles.isAdult('/series/gone/'), isFalse);
        expect(titles.isAdult('/series/new/'), isTrue);
        expect(box[AdultTitles.serverKey],
            unorderedEquals(['/series/overflow/', '/series/new/']));
      });

      test('an unchanged list is not written again', () async {
        box[AdultTitles.serverKey] = List.of(_seed);
        var writes = 0;
        final titles = AdultTitles(
          read: (k) => box[k],
          write: (k, v) {
            writes++;
            box[k] = v;
          },
          fetchKnown: () async =>
              {'status': 'success', 'paths': _seed.reversed.toList()},
        );
        await titles.refreshFromServer();
        expect(writes, 0);
        expect(titles.revision.value, 0);
      });

      test('a failure or an odd body leaves the stored list as it was',
          () async {
        final answers = <Future<Object?> Function()>[
          () async => throw StateError('offline'),
          () async => '<html>404</html>',
          () async => {'status': 'error', 'message': 'no such route'},
          () async => {
                'status': 'success',
                'paths': [1, 2]
              },
          () async => null,
        ];
        for (final answer in answers) {
          box = {
            AdultTitles.serverKey: ['/series/overflow/']
          };
          final titles = AdultTitles.memory(
              box: box, mode: _mode(false), fetchKnown: answer);
          await titles.refreshFromServer();
          expect(titles.isAdult('/series/overflow/'), isTrue);
          expect(box[AdultTitles.serverKey], ['/series/overflow/']);
          expect(titles.revision.value, 0);
        }
      });

      test('a failed fetch may be tried again; a good one is not repeated',
          () async {
        var fetches = 0;
        final titles = AdultTitles.memory(
            box: box,
            fetchKnown: () async {
              fetches++;
              if (fetches == 1) throw StateError('offline');
              return {'status': 'success', 'paths': _seed};
            });
        await titles.refreshFromServer();
        await titles.refreshFromServer();
        await titles.refreshFromServer();
        expect(fetches, 2);
      });

      test(
          'a learned path the list no longer holds is forgotten; a Sub/Dub '
          'id, which the list never covers, is kept', () async {
        box[AdultTitles.learnedKey] = [
          '/series/unmarked/',
          '/series/overflow/',
          'solo-leveling-9ebd7',
        ];
        final titles = AdultTitles.memory(
            box: box,
            mode: _mode(false),
            fetchKnown: () async => {'status': 'success', 'paths': _seed});
        expect(titles.blocks('/series/unmarked/'), isTrue);

        await titles.refreshFromServer();
        expect(titles.isAdult('/series/unmarked/'), isFalse,
            reason: 'taken off the 18+ list since it was learned');
        expect(titles.isAdult('/series/overflow/'), isTrue);
        expect(titles.isAdult('solo-leveling-9ebd7'), isTrue);
        expect(box[AdultTitles.learnedKey],
            unorderedEquals(['/series/overflow/', 'solo-leveling-9ebd7']));
        expect(titles.revision.value, 1);
      });

      test('forgetting alone, with the list unchanged, still tells the pages',
          () async {
        box[AdultTitles.serverKey] = List.of(_seed);
        box[AdultTitles.learnedKey] = ['/series/unmarked/'];
        final titles = AdultTitles.memory(
            box: box,
            mode: _mode(false),
            fetchKnown: () async => {'status': 'success', 'paths': _seed});
        await titles.refreshFromServer();
        expect(titles.isAdult('/series/unmarked/'), isFalse);
        expect(titles.revision.value, 1);
      });

      test('a failed fetch forgets nothing', () async {
        box[AdultTitles.learnedKey] = ['/series/unmarked/'];
        final titles = AdultTitles.memory(
            box: box,
            mode: _mode(false),
            fetchKnown: () async => throw StateError('offline'));
        await titles.refreshFromServer();
        expect(titles.isAdult('/series/unmarked/'), isTrue);
      });

      testWidgets(
          'a launch with no network asks again when the app is back on '
          'screen, a minute apart at most, until the list lands',
          (tester) async {
        addTearDown(() => tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed));
        var clock = DateTime.utc(2026, 12, 23, 10);
        var fetches = 0;
        var online = false;
        final titles = AdultTitles.memory(
          box: box,
          mode: _mode(false),
          now: () => clock,
          fetchKnown: () async {
            fetches++;
            if (!online) throw StateError('offline');
            return {'status': 'success', 'paths': _seed};
          },
        );
        void backOnScreen() {
          tester.binding
              .handleAppLifecycleStateChanged(AppLifecycleState.paused);
          tester.binding
              .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        }

        await titles.refreshFromServer();
        titles.retryOnResume();
        expect(fetches, 1);
        expect(titles.refreshed, isFalse);

        backOnScreen();
        await tester.pump();
        expect(fetches, 1, reason: 'asked a moment ago');

        clock = clock.add(AdultTitles.retryGap);
        backOnScreen();
        await tester.pump();
        expect(fetches, 2);
        expect(titles.blocks('/series/overflow/'), isFalse);

        online = true;
        clock = clock.add(AdultTitles.retryGap);
        backOnScreen();
        await tester.pump();
        expect(fetches, 3);
        expect(titles.refreshed, isTrue);
        expect(titles.blocks('/series/overflow/'), isTrue);

        clock = clock.add(const Duration(hours: 1));
        backOnScreen();
        await tester.pump();
        expect(fetches, 3, reason: 'landed: never asked again this launch');
      });

      test('"not adult" from details does not free a title on the list',
          () async {
        final titles = AdultTitles.memory(
            box: box,
            mode: _mode(false),
            fetchKnown: () async => {'status': 'success', 'paths': _seed});
        await titles.refreshFromServer();
        titles.mark('/series/overflow/', adult: true);
        titles.mark('/series/overflow/', adult: false);
        expect(titles.blocks('/series/overflow/'), isTrue);
        expect(box[AdultTitles.learnedKey], isEmpty);
      });
    });

    test('the app-wide holder can be replaced, and "loaded" never creates it',
        () {
      AdultTitles.debugInstance = null;
      expect(AdultTitles.loaded, isNull);
      final fake = AdultTitles.memory();
      AdultTitles.debugInstance = fake;
      expect(AdultTitles.loaded, same(fake));
      expect(AdultTitles.instance, same(fake));
      AdultTitles.debugInstance = null;
    });
  });
}
