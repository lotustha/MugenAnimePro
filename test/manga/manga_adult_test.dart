import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';

import '../support/storage_probe.dart';

AdultMode _mode(bool on) {
  final box = <String, Object?>{kAdultModeKey: on};
  return AdultMode(read: (k) => box[k], write: (k, v) => box[k] = v);
}

void main() {
  group('mangaLooksAdult', () {
    test('an adult genre in the list', () {
      for (final g in ['Adult', 'mature', 'Smut', 'Ecchi', 'Hentai', 'R-18']) {
        expect(mangaLooksAdult(genres: ['Romance', g]), isTrue, reason: g);
      }
    });

    test('the "covering in ... genres" line of the description', () {
      expect(
          mangaLooksAdult(
              description: 'You are reading X manga, one of the most popular '
                  'manga covering in Romance, Smut, Drama genres, written by Y'),
          isTrue);
      expect(
          mangaLooksAdult(
              description: 'You are reading X manga, one of the most popular '
                  'manga covering in Action, Webtoons, Fantasy genres'),
          isFalse);
    });

    test('adult hashtags in the description', () {
      expect(
          mangaLooksAdult(description: '#HandsomeXBara #Adult #AdultsOnlyBL+'),
          isTrue);
      expect(mangaLooksAdult(description: 'nice art #Smut'), isTrue);
    });

    test('explicit words in the title or description', () {
      expect(mangaLooksAdult(title: 'Hentai'), isTrue);
      expect(mangaLooksAdult(title: 'Dokyuu Hentai HxEros'), isTrue);
      expect(mangaLooksAdult(title: 'Futari Ecchi For Ladies'), isTrue);
      expect(mangaLooksAdult(title: 'Billed for Sex, Built for Sex'), isTrue);
      expect(mangaLooksAdult(description: 'A smut story.'), isTrue);
    });

    test('ordinary uses of "adult" and "mature" stay safe', () {
      expect(
          mangaLooksAdult(
              title: 'Illusions of Adulting',
              description: 'colliding with the harsh reality of adult life',
              genres: ['Comedy', 'Slice of life']),
          isFalse);
      expect(
          mangaLooksAdult(
              title: 'The Peerless Mature Hitman Wants to Live Quietly',
              genres: ['Fantasy', 'Action']),
          isFalse);
      expect(mangaLooksAdult(title: 'Sussex Detective'), isFalse);
    });
  });

  test('MangaDetail.fromJson marks an adult title from its text', () {
    final d = MangaDetail.fromJson({
      'title': 'Hentai',
      'genres': ['Fantasy'],
      'chapters': [],
    });
    expect(d.isAdult, isTrue);
    final safe = MangaDetail.fromJson({
      'title': 'Frieren',
      'genres': ['Fantasy'],
      'chapters': [],
    });
    expect(safe.isAdult, isFalse);
    final flagged = MangaDetail.fromJson({
      'title': 'Frieren',
      'genres': ['Fantasy'],
      'chapters': [],
      'isAdult': true,
    });
    expect(flagged.isAdult, isTrue);
  });

  group('MangaAdultGate', () {
    late MangaAdultGate gate;
    var asked = 0;
    var answer = false;
    var prompts = 0;

    // Turning the mode on drops the lists cached under the old mode.
    setUpAll(() async {
      useTempStorageDir('gs_manga_adult');
      await GetStorage.init();
    });

    setUp(() {
      asked = 0;
      answer = false;
      prompts = 0;
      gate = MangaAdultGate.memory(ask: () async {
        asked++;
        return answer;
      })
        // The phone's lock, confirming whoever asks.
        ..unlock = () async {
          prompts++;
          return DeviceLockResult.success;
        };
    });

    test('a title not marked adult is never asked about', () async {
      gate.mode = _mode(false);
      expect(gate.blocks('frieren'), isFalse);
      expect(await gate.allow('frieren'), isTrue);
      expect(asked, 0);
    });

    test('an adult title with 18+ mode off asks; No blocks', () async {
      gate.mode = _mode(false);
      gate.mark('h', adult: true);
      expect(gate.blocks('h'), isTrue);
      expect(await gate.allow('h'), isFalse);
      expect(asked, 1);
      expect(prompts, 0);
    });

    test('Yes turns 18+ mode on and lets it through', () async {
      final mode = _mode(false);
      gate.mode = mode;
      gate.mark('h', adult: true);
      answer = true;
      expect(await gate.allow('h'), isTrue);
      expect(prompts, 1, reason: 'Yes is confirmed by the phone');
      expect(mode.isOn, isTrue);
      expect(gate.blocks('h'), isFalse);
    });

    test('with 18+ mode on an adult title opens without asking', () async {
      gate.mode = _mode(true);
      gate.mark('h', adult: true);
      expect(await gate.allow('h'), isTrue);
      expect(asked, 0);
      expect(prompts, 0);
    });

    test('a later load that finds it safe clears the mark', () {
      gate.mode = _mode(false);
      gate.mark('h', adult: true);
      gate.mark('h', adult: false);
      expect(gate.blocks('h'), isFalse);
    });
  });
}
