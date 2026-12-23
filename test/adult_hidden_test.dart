import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/adult_hidden.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

SmallAnimeDetail _title(String name, String path) =>
    SmallAnimeDetail(title: name, detailUrl: path, imageUrl: '', subCount: 0);

AdultMode _mode({bool on = false}) {
  final box = <String, Object?>{kAdultModeKey: on};
  return AdultMode(read: (k) => box[k], write: (k, v) => box[k] = v);
}

void main() {
  group('titlesShown', () {
    final saved = [
      _title('Naruto', '/series/naruto/'),
      _title('Overflow', '/series/overflow/'),
      _title('Bleach', '/series/bleach/'),
    ];

    test('leaves out a title known to be 18+ while 18+ mode is off', () {
      final titles = AdultTitles.memory()
        ..mark('/series/overflow/', adult: true);
      final shown = titlesShown(saved, mode: _mode(), titles: titles);
      expect(shown.map((t) => t.title), ['Naruto', 'Bleach']);
    });

    test('shows everything while 18+ mode is on', () {
      final titles = AdultTitles.memory()
        ..mark('/series/overflow/', adult: true);
      final shown = titlesShown(saved, mode: _mode(on: true), titles: titles);
      expect(shown.map((t) => t.title), ['Naruto', 'Overflow', 'Bleach']);
    });

    test('matches the title whatever the spelling of its stored link', () {
      final titles = AdultTitles.memory()
        ..mark('/series/overflow/', adult: true);
      final shown = titlesShown(
        [_title('Overflow', 'https://host.example/series/Overflow?x=1')],
        mode: _mode(),
        titles: titles,
      );
      expect(shown, isEmpty);
    });

    test('a title nobody has called 18+ stays, and the list is not changed',
        () {
      final copy = List.of(saved);
      final shown =
          titlesShown(saved, mode: _mode(), titles: AdultTitles.memory());
      expect(shown, hasLength(3));
      expect(saved, copy);
    });
  });

  group('downloadsShown', () {
    DownloadItem item(String key, {bool adult = false}) => DownloadItem(
          key: key,
          animeTitle: key,
          animeDetailUrl: '/series/$key/',
          posterUrl: '',
          episodeTitle: 'E1',
          episodeLink: '/episode/$key-1x1/',
          season: 1,
          episodeNumber: 1,
          resolution: '720p',
          audioName: 'Hindi',
          audioLang: 'hi',
          totalBytes: 1,
          videoSegmentCount: 1,
          audioSegmentCount: 0,
          status: DownloadStatus.done,
          createdAt: DateTime(2026),
          isAdult: adult,
        );

    test('leaves out the episodes the rule calls locked', () {
      final shown = downloadsShown(
        [item('a'), item('b', adult: true), item('c')],
        locked: (i) => i.isAdult,
      );
      expect(shown.map((i) => i.key), ['a', 'c']);
    });

    test('an empty list stays empty', () {
      expect(downloadsShown(const [], locked: (_) => true), isEmpty);
    });
  });

  group('followAdultLock', () {
    testWidgets('an Obx that calls it is built again on every change',
        (tester) async {
      final mode = _mode();
      final titles = AdultTitles.memory();
      var builds = 0;
      await tester.pumpWidget(Obx(() {
        builds++;
        followAdultLock(mode: mode, titles: titles);
        return const SizedBox.shrink();
      }));
      expect(builds, 1);

      mode.setEnabled(true);
      await tester.pump();
      expect(builds, 2);

      titles.mark('/series/overflow/', adult: true);
      await tester.pump();
      expect(builds, 3);
    });
  });

  group('reorderShown', () {
    bool hidden(String s) => s.startsWith('x');

    test('with nothing hidden it is the plain move', () {
      final all = ['a', 'b', 'c', 'd'];
      expect(reorderShown(all, hidden, 0, 2), isTrue);
      expect(all, ['b', 'c', 'a', 'd']);
    });

    test('moving down keeps a hidden entry where it was among the others', () {
      // Shown: a b c. Drag a to the end.
      final all = ['a', 'x1', 'b', 'c'];
      expect(reorderShown(all, hidden, 0, 2), isTrue);
      expect(all.where((s) => !hidden(s)), ['b', 'c', 'a']);
      expect(all, ['x1', 'b', 'c', 'a']);
    });

    test('moving up lands right before the shown entry it was dropped on', () {
      // Shown: a b c. Drag c to the front.
      final all = ['x1', 'a', 'b', 'x2', 'c'];
      expect(reorderShown(all, hidden, 2, 0), isTrue);
      expect(all.where((s) => !hidden(s)), ['c', 'a', 'b']);
      expect(all, ['x1', 'c', 'a', 'b', 'x2']);
    });

    test('a move to the middle', () {
      // Shown: a b c d. Drag d to second place.
      final all = ['a', 'x1', 'b', 'c', 'd', 'x2'];
      expect(reorderShown(all, hidden, 3, 1), isTrue);
      expect(all.where((s) => !hidden(s)), ['a', 'd', 'b', 'c']);
      expect(all.where(hidden), ['x1', 'x2']);
      expect(all, hasLength(6));
    });

    test('dropped where it was: nothing moves', () {
      final all = ['a', 'x1', 'b'];
      expect(reorderShown(all, hidden, 1, 1), isTrue);
      expect(all, ['a', 'x1', 'b']);
    });

    test('a position the shown list does not have changes nothing', () {
      final all = ['a', 'x1', 'b'];
      expect(reorderShown(all, hidden, 2, 0), isFalse);
      expect(reorderShown(all, hidden, 0, 2), isFalse);
      expect(reorderShown(all, hidden, -1, 0), isFalse);
      expect(all, ['a', 'x1', 'b']);
    });

    test('every drag gives the order a plain list would, hidden ones kept', () {
      for (var from = 0; from < 4; from++) {
        for (var to = 0; to < 4; to++) {
          final all = ['x0', 'a', 'x1', 'b', 'c', 'x2', 'd'];
          final plain = ['a', 'b', 'c', 'd'];
          plain.insert(to, plain.removeAt(from));
          expect(reorderShown(all, hidden, from, to), isTrue);
          expect(all.where((s) => !hidden(s)).toList(), plain,
              reason: 'from $from to $to');
          expect(all.where(hidden).toList(), ['x0', 'x1', 'x2']);
        }
      }
    });
  });
}
