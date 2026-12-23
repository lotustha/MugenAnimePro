import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart';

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

  group('with a preferred language', () {
    test('the preferred language comes first, ahead of Hindi', () {
      expect(pickStartAudio([_hi, _ja, _ta], preferredLanguage: 'ta'),
          same(_ta));
      expect(pickStartAudio([_hi, _ja], preferredLanguage: 'ja'), same(_ja));
      expect(pickStartAudio([_ja, _hi], preferredLanguage: 'hi'), same(_hi));
    });

    test("this episode's pick still beats the preferred language", () {
      expect(
          pickStartAudio([_hi, _ja, _ta],
              preferredLanguage: 'ta',
              episodePick: const AudioPick(language: 'ja', label: 'Japanese')),
          same(_ja));
    });

    test('the preferred language beats the last hand pick', () {
      expect(
          pickStartAudio([_hi, _ja, _ta],
              preferredLanguage: 'ta',
              sessionPick: const AudioPick(language: 'ja', label: 'Japanese')),
          same(_ta));
    });

    test('not in the stream: the last hand pick, then English', () {
      expect(
          pickStartAudio([_hi, _ja, _en],
              preferredLanguage: 'ml',
              sessionPick: const AudioPick(language: 'ja', label: 'Japanese')),
          same(_ja));
      expect(pickStartAudio([_hi, _ja, _en], preferredLanguage: 'ml'),
          same(_en));
    });

    test('no English either: the stream keeps its own, even with Hindi', () {
      expect(pickStartAudio([_ja, _hi], preferredLanguage: 'ml'), isNull);
    });

    test('found by label when the stream gives no code', () {
      const tamilByLabel = AudioChoice(id: 't', label: 'Tamil Dub');
      const teluguScript = AudioChoice(id: 'u', label: 'తెలుగు');
      const englishByLabel = AudioChoice(id: 'e', label: 'English (US)');
      expect(pickStartAudio([_hi, tamilByLabel], preferredLanguage: 'ta'),
          same(tamilByLabel));
      expect(pickStartAudio([_hi, teluguScript], preferredLanguage: 'te'),
          same(teluguScript));
      expect(pickStartAudio([_hi, englishByLabel], preferredLanguage: 'bn'),
          same(englishByLabel));
    });

    test('three-letter and regional codes count', () {
      const mal = AudioChoice(id: 'm', label: 'Track 3', language: 'ml');
      expect(pickStartAudio([_hi, mal], preferredLanguage: 'mal'), same(mal));
      expect(pickStartAudio([_hi, _ta], preferredLanguage: 'ta-IN'),
          same(_ta));
    });

    test('the saved language is not used once a language is chosen', () {
      expect(
          pickStartAudio([_hi, _ja], preferredLanguage: 'ml',
              savedLanguage: 'ja'),
          isNull);
    });
  });

  group('audioWantOrder', () {
    const ja = AudioPick(language: 'ja', label: 'Japanese');
    const en = AudioPick(language: 'en', label: 'English');

    test('with a preferred language: episode, preferred, hand pick, English',
        () {
      expect(
          audioWantOrder(
              episodePick: en, preferredLanguage: 'ta', handPick: ja),
          const [
            AudioWant.pick(en),
            AudioWant.language('ta'),
            AudioWant.pick(ja),
            AudioWant.language('en'),
          ]);
    });

    test('English preferred is asked once', () {
      expect(audioWantOrder(preferredLanguage: 'en'),
          const [AudioWant.language('en')]);
    });

    test("none chosen: today's order, Hindi first", () {
      expect(audioWantOrder(handPick: ja, savedLanguage: 'eng'), const [
        AudioWant.pick(ja),
        AudioWant.language('hi'),
        AudioWant.language('en'),
      ]);
      expect(audioWantOrder(), const [AudioWant.language('hi')]);
      expect(audioWantOrder(hindiFirst: false), isEmpty);
    });
  });

  group('audioIsLanguage', () {
    test('by code or by name, for all nine languages', () {
      expect(audioIsLanguage('bn', label: 'Bangla'), isTrue);
      expect(audioIsLanguage('kn', language: 'kan'), isTrue);
      expect(audioIsLanguage('mr', label: 'मराठी'), isTrue);
      expect(audioIsLanguage('ja', label: '日本語'), isTrue);
      expect(audioIsLanguage('hi', label: 'हिंदी'), isTrue);
      expect(audioIsLanguage('ta', language: 'te', label: 'Telugu'), isFalse);
      expect(audioIsLanguage('xx', label: 'Anything'), isFalse);
    });

    test('a track with a code is judged by the code, not its name', () {
      expect(
          audioIsLanguage('en',
              language: 'jpn', label: 'Japanese (English subs)'),
          isFalse);
      expect(audioIsLanguage('en', label: 'English'), isTrue);
      expect(audioIsLanguage('en', language: 'und', label: 'English'), isTrue);
      // Hindi keeps its older rule, so installs with no choice are as before.
      expect(audioIsLanguage('hi', language: 'jpn', label: 'Hindi'), isTrue);
    });

    test('the English step skips a Japanese track that mentions English', () {
      const jaEnSubs = AudioChoice(
          id: 'a', label: 'Japanese (English subs)', language: 'jpn');
      const english = AudioChoice(id: 'b', label: 'English', language: 'eng');
      expect(pickStartAudio([jaEnSubs, english], preferredLanguage: 'ta'),
          same(english));
    });

    test('Gujarati, Punjabi and Urdu are known by code and by name', () {
      expect(audioIsLanguage('gu', language: 'guj'), isTrue);
      expect(audioIsLanguage('gu', label: 'Gujarati'), isTrue);
      expect(audioIsLanguage('pa', language: 'pan'), isTrue);
      expect(audioIsLanguage('ur', label: 'Urdu 2.0'), isTrue);
    });

    test('a language only the server list names is found by that name', () {
      addTearDown(() => extraLanguageNameLookup = null);
      expect(audioIsLanguage('or', label: 'Odia'), isFalse);
      extraLanguageNameLookup = (c) => c == 'or' ? 'Odia (India)' : null;
      expect(audioLanguageLabelWords('or'), ['odia']);
      expect(audioIsLanguage('or', label: 'Odia'), isTrue);
      expect(audioIsLanguage('or', language: 'or'), isTrue);
    });
  });

  group('the hand pick across launches', () {
    tearDown(resetSessionAudioPick);

    test('is saved when storage is bound, and read back on the next launch',
        () {
      final box = <String, Object?>{};
      bindAudioPreferences(read: (k) => box[k], write: (k, v) => box[k] = v);
      noteViewerAudioPick(const AudioPick(language: 'ta', label: 'Tamil'));
      expect(box[kAudioHandPickKey], {'language': 'ta', 'label': 'Tamil'});

      // A new launch with a preferred language: memory empty, the same
      // storage.
      resetSessionAudioPick();
      expect(sessionAudioPick, isNull);
      bindAudioPreferences(
          read: (k) => box[k],
          write: (k, v) => box[k] = v,
          preferredLanguage: () => 'en');
      expect(sessionAudioPick, const AudioPick(language: 'ta', label: 'Tamil'));
    });

    test('with no preferred language a new launch is Hindi first again', () {
      final box = <String, Object?>{};
      bindAudioPreferences(read: (k) => box[k], write: (k, v) => box[k] = v);
      noteViewerAudioPick(const AudioPick(language: 'ja', label: 'Japanese'));
      // In this session the pick holds.
      expect(sessionAudioPick,
          const AudioPick(language: 'ja', label: 'Japanese'));

      resetSessionAudioPick(); // the relaunch, never asked or Skip
      String? chosen;
      bindAudioPreferences(
          read: (k) => box[k],
          write: (k, v) => box[k] = v,
          preferredLanguage: () => chosen);
      expect(sessionAudioPick, isNull);
      expect(pickStartAudio([_ja, _hi], sessionPick: sessionAudioPick),
          same(_hi));
      // Choosing a language later brings the saved pick back behind it.
      chosen = 'ta';
      expect(sessionAudioPick,
          const AudioPick(language: 'ja', label: 'Japanese'));
    });

    test('nothing saved, or something unreadable: no pick', () {
      bindAudioPreferences(read: (_) => null, write: (_, __) {});
      expect(sessionAudioPick, isNull);
      resetSessionAudioPick();
      bindAudioPreferences(read: (_) => 'Tamil', write: (_, __) {});
      expect(sessionAudioPick, isNull);
      resetSessionAudioPick();
      bindAudioPreferences(read: (_) => {'language': 'ta'}, write: (_, __) {});
      expect(sessionAudioPick, isNull);
    });

    test('the preferred language is read fresh, and null until bound', () {
      expect(preferredAudioLanguage, isNull);
      String? chosen;
      bindAudioPreferences(
          read: (_) => null, write: (_, __) {}, preferredLanguage: () => chosen);
      expect(preferredAudioLanguage, isNull);
      chosen = 'TA';
      expect(preferredAudioLanguage, 'ta');
      chosen = 'tel';
      expect(preferredAudioLanguage, 'te');
    });
  });
}
