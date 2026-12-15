import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';

const _ja = AudioChoice(id: 'ja', label: 'Japanese', language: 'ja');
const _hi = AudioChoice(id: 'hi', label: 'Hindi', language: 'hi');
const _en = AudioChoice(id: 'en', label: 'English', language: 'en');
const _ta = AudioChoice(id: 'ta', label: 'Tamil', language: 'ta');

void main() {
  group('isHindiAudio', () {
    test('by language code: hi, hin, with a region, any case', () {
      expect(isHindiAudio(language: 'hi'), isTrue);
      expect(isHindiAudio(language: 'hin'), isTrue);
      expect(isHindiAudio(language: 'HI-in'), isTrue);
      expect(isHindiAudio(language: 'hi_IN'), isTrue);
    });

    test('by label, in English or Devanagari, any case', () {
      expect(isHindiAudio(label: 'Hindi'), isTrue);
      expect(isHindiAudio(label: 'HINDI (Dolby 5.1)'), isTrue);
      expect(isHindiAudio(label: 'Audio - hindi dub'), isTrue);
      expect(isHindiAudio(label: 'हिन्दी'), isTrue);
      expect(isHindiAudio(label: 'हिंदी'), isTrue);
    });

    test('anything else is not', () {
      expect(isHindiAudio(language: 'ja', label: 'Japanese'), isFalse);
      expect(isHindiAudio(language: 'und', label: 'Track 1'), isFalse);
      expect(isHindiAudio(), isFalse);
      // "hi" inside another word, or another language starting with h.
      expect(isHindiAudio(label: 'Chinese'), isFalse);
      expect(isHindiAudio(language: 'hu'), isFalse);
    });
  });

  group('pickStartAudio', () {
    test('Hindi first, wherever it is listed', () {
      expect(pickStartAudio([_ja, _hi]), same(_hi));
      expect(pickStartAudio([_hi, _ja]), same(_hi));
      expect(pickStartAudio([_en, _ja, _hi, _ta]), same(_hi));
    });

    test('Hindi found by label when the stream gives no code', () {
      const hiByLabel = AudioChoice(id: 'x', label: 'Hindi Dub');
      const devanagari = AudioChoice(id: 'y', label: 'हिन्दी');
      expect(pickStartAudio([_ja, hiByLabel]), same(hiByLabel));
      expect(pickStartAudio([_ja, devanagari]), same(devanagari));
    });

    test("the viewer's pick in this session beats Hindi", () {
      expect(
          pickStartAudio([_ja, _hi],
              sessionPick: const AudioPick(language: 'ja', label: 'Japanese')),
          same(_ja));
    });

    test("this episode's pick beats the session's", () {
      expect(
          pickStartAudio([_ja, _hi, _en],
              episodePick: const AudioPick(language: 'en', label: 'English'),
              sessionPick: const AudioPick(language: 'ja', label: 'Japanese')),
          same(_en));
    });

    test('a pick is found again by language when the label differs', () {
      const jaOther = AudioChoice(id: 'j2', label: '日本語', language: 'ja');
      expect(
          pickStartAudio([_hi, jaOther],
              sessionPick: const AudioPick(language: 'ja', label: 'Japanese')),
          same(jaOther));
    });

    test('the same track first when a language has two', () {
      const hiCommentary =
          AudioChoice(id: 'hc', label: 'Hindi Commentary', language: 'hi');
      expect(
          pickStartAudio([_hi, hiCommentary],
              episodePick:
                  const AudioPick(language: 'hi', label: 'Hindi Commentary')),
          same(hiCommentary));
    });

    test('a pick with no language is found by its label', () {
      const main = AudioChoice(id: 'a', label: 'Main');
      const commentary = AudioChoice(id: 'b', label: 'Commentary');
      expect(
          pickStartAudio([main, commentary, _hi],
              sessionPick: const AudioPick(label: 'Commentary')),
          same(commentary));
    });

    test('a pick not in this stream falls back to Hindi', () {
      expect(
          pickStartAudio([_ja, _hi],
              sessionPick: const AudioPick(language: 'ta', label: 'Tamil')),
          same(_hi));
    });

    test('a language saved by an earlier session does not beat Hindi', () {
      expect(pickStartAudio([_ja, _hi], savedLanguage: 'ja'), same(_hi));
    });

    test('no Hindi: the saved language, else the stream keeps its own', () {
      expect(pickStartAudio([_ja, _en], savedLanguage: 'en'), same(_en));
      expect(pickStartAudio([_ja, _en], savedLanguage: 'eng'), same(_en));
      expect(pickStartAudio([_ja, _en]), isNull);
      expect(pickStartAudio([_ja, _en], savedLanguage: 'ta'), isNull);
    });

    test('no tracks: nothing', () {
      expect(pickStartAudio(<AudioChoice>[]), isNull);
    });

    test('with Hindi-first off, only picks and the saved language count', () {
      expect(pickStartAudio([_ja, _hi], hindiFirst: false), isNull);
      expect(pickStartAudio([_ja, _hi], hindiFirst: false, savedLanguage: 'hi'),
          same(_hi));
    });
  });

  group('the session pick', () {
    tearDown(resetSessionAudioPick);

    test('is kept in memory until reset', () {
      expect(sessionAudioPick, isNull);
      noteViewerAudioPick(const AudioPick(language: 'ja', label: 'Japanese'));
      expect(sessionAudioPick,
          const AudioPick(language: 'ja', label: 'Japanese'));
      resetSessionAudioPick();
      expect(sessionAudioPick, isNull);
    });
  });
}
