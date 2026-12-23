import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/reader_extras.dart';

void main() {
  group('tapTurnDelta', () {
    test('LTR: left edge back, right edge forward, middle toggles chrome', () {
      expect(tapTurnDelta(0.1, rtl: false), -1);
      expect(tapTurnDelta(0.9, rtl: false), 1);
      expect(tapTurnDelta(0.5, rtl: false), isNull);
      expect(tapTurnDelta(0.3, rtl: false), isNull);
      expect(tapTurnDelta(0.7, rtl: false), isNull);
    });

    test('RTL flips the edges', () {
      expect(tapTurnDelta(0.1, rtl: true), 1);
      expect(tapTurnDelta(0.9, rtl: true), -1);
      expect(tapTurnDelta(0.5, rtl: true), isNull);
    });
  });

  group('volume keys', () {
    test('parse native payloads', () {
      expect(parseVolumeKey('up'), ReaderVolumeKey.up);
      expect(parseVolumeKey('down'), ReaderVolumeKey.down);
      expect(parseVolumeKey('mute'), isNull);
      expect(parseVolumeKey(null), isNull);
      expect(parseVolumeKey(1), isNull);
    });

    test('down = next, up = previous, in reading order', () {
      // RTL needs no flip here: the paged reader is PageView(reverse: true),
      // so index + 1 already is the next page for an RTL reader.
      expect(volumeTurnDelta(ReaderVolumeKey.down), 1);
      expect(volumeTurnDelta(ReaderVolumeKey.up), -1);
    });

    test('vertical scroll is ~85% of the viewport', () {
      expect(verticalKeyScroll(ReaderVolumeKey.down, 800), closeTo(680, 1e-9));
      expect(verticalKeyScroll(ReaderVolumeKey.up, 800), closeTo(-680, 1e-9));
      expect(verticalKeyScroll(ReaderVolumeKey.down, 0), 0);
    });
  });

  group('pagedTurnTarget', () {
    test('moves within the chapter, end card included', () {
      expect(pagedTurnTarget(current: 0, pageCount: 10, delta: 1), 1);
      expect(pagedTurnTarget(current: 5, pageCount: 10, delta: -1), 4);
      // Index 10 is the end card after the last page.
      expect(pagedTurnTarget(current: 9, pageCount: 10, delta: 1), 10);
    });

    test('refuses to leave the chapter', () {
      expect(pagedTurnTarget(current: 0, pageCount: 10, delta: -1), isNull);
      expect(pagedTurnTarget(current: 10, pageCount: 10, delta: 1), isNull);
      expect(pagedTurnTarget(current: 0, pageCount: 0, delta: 1), isNull);
    });

    test('RTL: tapping the left edge advances like volume-down', () {
      final tap = tapTurnDelta(0.05, rtl: true)!;
      final vol = volumeTurnDelta(ReaderVolumeKey.down);
      expect(pagedTurnTarget(current: 3, pageCount: 10, delta: tap), 4);
      expect(pagedTurnTarget(current: 3, pageCount: 10, delta: vol), 4);
      final back = tapTurnDelta(0.95, rtl: true)!;
      expect(pagedTurnTarget(current: 3, pageCount: 10, delta: back), 2);
    });
  });

  group('shouldPrefetchNext', () {
    test('10 pages: triggers from the 7th page (index 6)', () {
      expect(shouldPrefetchNext(5, 10), isFalse);
      expect(shouldPrefetchNext(6, 10), isTrue);
      expect(shouldPrefetchNext(9, 10), isTrue);
    });

    test('edges', () {
      expect(shouldPrefetchNext(0, 1), isTrue);
      expect(shouldPrefetchNext(0, 0), isFalse);
      expect(shouldPrefetchNext(-1, 10), isFalse);
      // 3 pages: 70% of 3 = 2.1 → the 3rd page.
      expect(shouldPrefetchNext(1, 3), isFalse);
      expect(shouldPrefetchNext(2, 3), isTrue);
      // 100 pages: index 69 is the 70th page.
      expect(shouldPrefetchNext(68, 100), isFalse);
      expect(shouldPrefetchNext(69, 100), isTrue);
    });
  });

  test('fullChapterPrefetchAllowed: only Wi-Fi-only on metered blocks', () {
    expect(
      fullChapterPrefetchAllowed(wifiOnly: false, unmetered: false),
      isTrue,
    );
    expect(fullChapterPrefetchAllowed(wifiOnly: true, unmetered: true), isTrue);
    expect(
      fullChapterPrefetchAllowed(wifiOnly: true, unmetered: false),
      isFalse,
    );
  });

  group('BoundedPrefetcher', () {
    test('never runs more than 3 at once and runs everything', () async {
      var inFlight = 0, peak = 0;
      final done = <int>[];
      final gates = <int, Completer<void>>{};
      final p = BoundedPrefetcher<int>(
        task: (i) async {
          inFlight++;
          peak = inFlight > peak ? inFlight : peak;
          final c = gates[i] = Completer<void>();
          await c.future;
          inFlight--;
          done.add(i);
        },
      );
      final run = p.run(List.generate(10, (i) => i));
      while (done.length < 10) {
        await Future<void>.delayed(Duration.zero);
        expect(inFlight, lessThanOrEqualTo(3));
        for (final c in gates.values) {
          if (!c.isCompleted) {
            c.complete();
            break;
          }
        }
      }
      await run;
      expect(peak, 3);
      expect(done.toSet(), Set.of(List.generate(10, (i) => i)));
    });

    test('cancel stops new tasks; errors do not stop the rest', () async {
      final started = <int>[];
      late BoundedPrefetcher<int> p;
      p = BoundedPrefetcher<int>(
        task: (i) async {
          started.add(i);
          await Future<void>.delayed(Duration.zero);
          if (i == 0) throw StateError('bad page');
          if (i == 3) p.cancel();
        },
      );
      await p.run(List.generate(20, (i) => i));
      expect(p.cancelled, isTrue);
      expect(started, contains(1)); // kept going after page 0 failed
      expect(started.length, lessThan(20));
      expect(started.length, lessThanOrEqualTo(6));
    });
  });

  test('imageExtForBytes sniffs the format', () {
    Uint8List b(List<int> l) =>
        Uint8List.fromList([...l, ...List.filled(12, 0)]);
    expect(imageExtForBytes(b([0xFF, 0xD8, 0xFF])), 'jpg');
    expect(imageExtForBytes(b([0x89, 0x50, 0x4E, 0x47])), 'png');
    expect(imageExtForBytes(b([0x47, 0x49, 0x46, 0x38])), 'gif');
    expect(
      imageExtForBytes(
        b([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]),
      ),
      'webp',
    );
    expect(imageExtForBytes(Uint8List(0)), 'jpg');
    expect(imageMimeForExt('webp'), 'image/webp');
    expect(imageMimeForExt('jpg'), 'image/jpeg');
  });
}
