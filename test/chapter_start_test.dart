import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/chapter_start.dart';

/// The manga chapter gate: the same rule as the episode gate
/// (episode_start.dart / episodeGateFor), applied to opening a chapter.
void main() {
  group('chapterGateFor', () {
    test('a VIP (ads off) is never asked', () {
      for (final automatic in [false, true]) {
        for (final adFree in [false, true]) {
          expect(
            chapterGateFor(
                adsEnabled: false, adFreeNow: adFree, automatic: automatic),
            ChapterGate.open,
          );
        }
      }
    });

    test('inside the ad-free window nobody is asked', () {
      expect(
          chapterGateFor(adsEnabled: true, adFreeNow: true, automatic: false),
          ChapterGate.open);
      expect(
          chapterGateFor(adsEnabled: true, adFreeNow: true, automatic: true),
          ChapterGate.open);
    });

    test('a free reader outside the window is asked on a tap', () {
      expect(
          chapterGateFor(adsEnabled: true, adFreeNow: false, automatic: false),
          ChapterGate.prompt);
    });

    test('an automatic advance never raises the dialog: it waits for a tap',
        () {
      expect(
          chapterGateFor(adsEnabled: true, adFreeNow: false, automatic: true),
          ChapterGate.waitForTap);
    });
  });

  group('chapterUnlockLabel', () {
    test('"Ch N" from a numbered title', () {
      expect(chapterUnlockLabel('Chapter 12'), 'Ch 12');
      expect(chapterUnlockLabel('Chapter 115.5'), 'Ch 115.5');
      expect(chapterUnlockLabel('12'), 'Ch 12');
    });

    test('the title itself when it carries no number', () {
      expect(chapterUnlockLabel('Oneshot'), 'Oneshot');
      expect(chapterUnlockLabel(''), '');
    });
  });

  group('runChapterStart', () {
    late List<String> calls;
    setUp(() => calls = []);

    Future<ChapterStartOutcome> run({
      required ChapterGate gate,
      bool hasPages = true,
      bool unlocked = true,
      bool Function()? stillWanted,
    }) =>
        runChapterStart(
          gate: gate,
          hasPages: () async {
            calls.add('pages');
            return hasPages;
          },
          unlock: () async {
            calls.add('unlock');
            return unlocked;
          },
          open: () {
            calls.add('open');
          },
          unavailable: () {
            calls.add('unavailable');
          },
          stillWanted: stillWanted,
        );

    test('open: the reader opens at once, nothing fetched, nothing asked',
        () async {
      expect(await run(gate: ChapterGate.open), ChapterStartOutcome.opened);
      expect(calls, ['open']);
    });

    test('prompt: pages are checked BEFORE the ad is asked for', () async {
      expect(await run(gate: ChapterGate.prompt), ChapterStartOutcome.opened);
      expect(calls, ['pages', 'unlock', 'open']);
    });

    test('prompt: no ad for a chapter with nothing to read', () async {
      expect(await run(gate: ChapterGate.prompt, hasPages: false),
          ChapterStartOutcome.unavailable);
      expect(calls, ['pages', 'unavailable'],
          reason: 'no ad, and no reader that a Retry could open for free');
    });

    test('prompt: turned down -> nothing opens', () async {
      expect(await run(gate: ChapterGate.prompt, unlocked: false),
          ChapterStartOutcome.declined);
      expect(calls, ['pages', 'unlock']);
    });

    test('prompt: left while the pages were being checked -> no ad',
        () async {
      expect(
          await run(gate: ChapterGate.prompt, stillWanted: () => false),
          ChapterStartOutcome.abandoned);
      expect(calls, ['pages']);
    });

    test('prompt: left during the ad -> nothing opens', () async {
      var wanted = true;
      final outcome = await runChapterStart(
        gate: ChapterGate.prompt,
        hasPages: () async => true,
        unlock: () async {
          wanted = false;
          return true;
        },
        open: () => calls.add('open'),
        unavailable: () => calls.add('unavailable'),
        stillWanted: () => wanted,
      );
      expect(outcome, ChapterStartOutcome.abandoned);
      expect(calls, isEmpty);
    });

    test('waitForTap: nothing fetched, nothing asked, nothing opened',
        () async {
      expect(await run(gate: ChapterGate.waitForTap),
          ChapterStartOutcome.waiting);
      expect(calls, isEmpty);
    });
  });
}
