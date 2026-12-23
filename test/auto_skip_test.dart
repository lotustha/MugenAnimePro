import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/auto_skip.dart';

void main() {
  group('isAutoSkipLabel', () {
    test('the buttons the players actually draw', () {
      expect(isAutoSkipLabel('Skip Intro'), isTrue);
      expect(isAutoSkipLabel('Skip Outro'), isTrue);
      expect(isAutoSkipLabel('  SKIP OPENING '), isTrue);
      expect(isAutoSkipLabel('Skip Ending'), isTrue);
      expect(isAutoSkipLabel('skip recap'), isTrue);
      expect(isAutoSkipLabel('Skip OP'), isTrue);
    });

    test('never an ad', () {
      expect(isAutoSkipLabel('Skip Ad'), isFalse);
      expect(isAutoSkipLabel('Skip Ads'), isFalse);
      expect(isAutoSkipLabel('Skip ad in 5'), isFalse);
      expect(isAutoSkipLabel('Skip Intro Advertisement'), isFalse);
      expect(isAutoSkipLabel('Skip advert'), isFalse);
    });

    test('not a bare skip, a seek, or a sentence', () {
      expect(isAutoSkipLabel('Skip'), isFalse);
      expect(isAutoSkipLabel('Skip 10s'), isFalse);
      expect(isAutoSkipLabel('Skip forward'), isFalse);
      expect(isAutoSkipLabel('Introduction'), isFalse);
      expect(isAutoSkipLabel(''), isFalse);
      expect(
          isAutoSkipLabel(
              'Skip intro and outro automatically for the whole season'),
          isFalse,
          reason: 'over 40 chars is prose, not a button');
    });
  });

  group('autoSkipProbeJs', () {
    test('carries the switch state and the shared patterns', () {
      final on = autoSkipProbeJs(enabled: true);
      expect(on, contains('window.__noonAutoSkip = true'));
      expect(
          on,
          contains(
              r"'^\\s*skip\\s+(intro|outro|opening|ending|recap|op|ed)\\b'"));
      expect(on, contains("callHandler('onAutoSkipped'"));
      expect(autoSkipProbeJs(enabled: false),
          contains('window.__noonAutoSkip = false'));
    });
  });
}
