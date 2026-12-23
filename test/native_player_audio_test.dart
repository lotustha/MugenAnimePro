import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

/// The audio of a Hindi (fireplayer) stream as ExoPlayer reports it: one
/// track per rendition, ids `group_track`, Japanese playing by default.
const _japanese = VideoAudioTrack(
    id: '1_0', label: 'Japanese', language: 'ja', isSelected: true);
const _hindi = VideoAudioTrack(
    id: '2_0', label: 'Hindi', language: 'hi', isSelected: false);

void main() {
  late FakeVideoPlatform platform;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() {
    afterNextFrame = (action) => action();
    // These groups pin the saved-language and refusal machinery, which
    // Hindi-first sits on top of: they run with it off (the 'Hindi first'
    // group below runs with it on), and with no pick from an earlier test.
    hindiAudioFirst = false;
    resetSessionAudioPick();
    platform = FakeVideoPlatform()
      ..audioSupported = true
      ..audioTracks = const [_japanese, _hindi];
    VideoPlayerPlatform.instance = platform;
  });

  tearDown(() {
    hindiAudioFirst = true;
    resetSessionAudioPick();
  });

  group('Hindi first', () {
    setUp(() => hindiAudioFirst = true);

    test('a stream playing Japanese by default is put on Hindi before it plays',
        () async {
      final c = await startNativePlayer(platform);

      expect(platform.order, ['audio 0 2_0', 'play 0']);
      expect(c.audioTrack.value, '2_0');
      expect(c.audioLabel, 'Hindi');
    });

    test('found by its label when the stream gives no language', () async {
      platform.audioTracks = const [
        VideoAudioTrack(
            id: 'a', label: 'Japanese', language: null, isSelected: true),
        VideoAudioTrack(
            id: 'b', label: 'हिन्दी', language: null, isSelected: false),
      ];
      final c = await startNativePlayer(platform);

      expect(platform.audioSelections, [(0, 'b')]);
      expect(c.audioTrack.value, 'b');
    });

    test('a language saved by an earlier session does not beat it', () async {
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'ja'));

      expect(platform.audioSelections, [(0, '2_0')]);
      expect(c.audioTrack.value, '2_0');
    });

    test('Hindi playing already: nothing is asked', () async {
      platform.audioTracks = const [
        VideoAudioTrack(
            id: '1_0', label: 'Japanese', language: 'ja', isSelected: false),
        VideoAudioTrack(
            id: '2_0', label: 'Hindi', language: 'hi', isSelected: true),
      ];
      final c = await startNativePlayer(platform);

      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, '2_0');
    });

    test(
        "the viewer's own pick is kept on this player's reloads and on the "
        'next player of the session (server switch, resume, next episode)',
        () async {
      final c = await startNativePlayer(platform);
      await c.selectAudioTrack('1_0');
      expect(c.audioTrack.value, '1_0');
      expect(sessionAudioPick,
          const AudioPick(language: 'ja', label: 'Japanese'));

      // A quality switch: the new player (which plays Japanese by default)
      // is not put back on Hindi.
      await c.selectQuality('720p');
      expect(platform.audioSelections.where((s) => s.$1 == 1), isEmpty);
      expect(c.audioTrack.value, '1_0');

      // A new player (server switch, player switch, resume, next episode).
      final next = await startNativePlayer(platform);
      expect(platform.audioSelections.where((s) => s.$1 == 2), isEmpty,
          reason: 'Japanese plays by default there: nothing to ask');
      expect(next.audioTrack.value, '1_0');
    });

    test('a pick the player refuses does not become the session pick',
        () async {
      final c = await startNativePlayer(platform);
      platform.selectAudioError = PlatformException(code: 'boom');
      await c.selectAudioTrack('1_0');

      expect(sessionAudioPick, isNull);
      expect(c.audioTrack.value, '2_0');
    });

    test('a new app session with nothing saved starts on Hindi again',
        () async {
      noteViewerAudioPick(const AudioPick(language: 'ja', label: 'Japanese'));
      resetSessionAudioPick(); // a relaunch, storage not bound
      final c = await startNativePlayer(platform);

      expect(c.audioTrack.value, '2_0');
    });

    test(
        'a new app session keeps the hand pick the last one saved, once a '
        'language is chosen', () async {
      final box = <String, Object?>{};
      bindAudioPreferences(
          read: (k) => box[k],
          write: (k, v) => box[k] = v,
          preferredLanguage: () => 'ta');
      final c = await startNativePlayer(platform);
      await c.selectAudioTrack('1_0');

      resetSessionAudioPick(); // the relaunch
      bindAudioPreferences(
          read: (k) => box[k],
          write: (k, v) => box[k] = v,
          preferredLanguage: () => 'ta');
      final next = await startNativePlayer(platform);

      expect(next.audioTrack.value, '1_0');
      expect(platform.audioSelections.where((s) => s.$1 == 1), isEmpty);
    });

    test('with no language chosen a new app session starts on Hindi again',
        () async {
      final box = <String, Object?>{};
      bindAudioPreferences(read: (k) => box[k], write: (k, v) => box[k] = v);
      final c = await startNativePlayer(platform);
      await c.selectAudioTrack('1_0');

      resetSessionAudioPick(); // the relaunch, never asked or Skip
      bindAudioPreferences(read: (k) => box[k], write: (k, v) => box[k] = v);
      final next = await startNativePlayer(platform);

      expect(next.audioTrack.value, '2_0');
    });
  });

  group('preferred language', () {
    setUp(() => hindiAudioFirst = true);

    test('the preferred language is played instead of Hindi', () async {
      bindAudioPreferences(
          read: (_) => null,
          write: (_, __) {},
          preferredLanguage: () => 'ja');
      platform.audioTracks = const [
        VideoAudioTrack(
            id: '1_0', label: 'Japanese', language: 'ja', isSelected: false),
        VideoAudioTrack(
            id: '2_0', label: 'Hindi', language: 'hi', isSelected: true),
      ];
      final c = await startNativePlayer(platform);

      expect(platform.audioSelections, [(0, '1_0')]);
      expect(c.audioTrack.value, '1_0');
    });

    test('not in the stream: English, else the stream keeps its own',
        () async {
      bindAudioPreferences(
          read: (_) => null,
          write: (_, __) {},
          preferredLanguage: () => 'ta');
      final c = await startNativePlayer(platform);

      // Japanese and Hindi only: no Tamil, no English, Hindi not forced.
      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, '1_0');
    });
  });

  group('language codes', () {
    test('two-letter codes are kept, lower-cased', () {
      expect(audioLanguageCode('hi'), 'hi');
      expect(audioLanguageCode('JA'), 'ja');
      expect(audioLanguageCode(' en '), 'en');
    });

    test('three-letter codes of the named languages become two-letter', () {
      expect(audioLanguageCode('hin'), 'hi');
      expect(audioLanguageCode('jpn'), 'ja');
      expect(audioLanguageCode('eng'), 'en');
      expect(audioLanguageCode('tam'), 'ta');
      expect(audioLanguageCode('tel'), 'te');
    });

    test('a region or script does not make it another language', () {
      expect(audioLanguageCode('en-US'), 'en');
      expect(audioLanguageCode('hi_IN'), 'hi');
    });

    test('other codes are kept as they are', () {
      expect(audioLanguageCode('fr'), 'fr');
      expect(audioLanguageCode('kor'), 'kor');
    });

    test('undetermined or missing is no language', () {
      expect(audioLanguageCode(null), isNull);
      expect(audioLanguageCode(''), isNull);
      expect(audioLanguageCode('  '), isNull);
      expect(audioLanguageCode('und'), isNull);
      expect(audioLanguageCode('UND'), isNull);
    });
  });

  group('track labels', () {
    test("the track's own label wins", () {
      expect(audioTrackLabel(label: 'Hindi 5.1', language: 'hi', index: 0),
          'Hindi 5.1');
      expect(audioTrackLabel(label: ' Dub ', language: null, index: 3), 'Dub');
    });

    test('no label: the language is named from its code', () {
      String named(String code) =>
          audioTrackLabel(label: null, language: code, index: 0);
      expect(named('hi'), 'Hindi');
      expect(named('ja'), 'Japanese');
      expect(named('en'), 'English');
      expect(named('ta'), 'Tamil');
      expect(named('te'), 'Telugu');
      expect(named('hin'), 'Hindi');
      expect(named('jpn'), 'Japanese');
      expect(named('en-US'), 'English');
    });

    test('an unnamed language shows its code in capitals', () {
      expect(audioTrackLabel(label: '', language: 'fr', index: 0), 'FR');
      expect(audioTrackLabel(label: null, language: 'kor', index: 0), 'KOR');
    });

    test('neither label nor language: Track n, counted from 1', () {
      expect(audioTrackLabel(label: null, language: null, index: 0), 'Track 1');
      expect(audioTrackLabel(label: ' ', language: 'und', index: 2), 'Track 3');
    });
  });

  group('prefs', () {
    late GetStorage box;
    var n = 0;

    setUp(() async {
      final name = 'native_player_audio_${n++}';
      await GetStorage.init(name);
      box = GetStorage(name);
      await box.erase();
    });

    test('no audio language until one is picked', () {
      expect(NativePlayerPrefs().audioLanguage, isNull);
      expect(NativePlayerPrefs.load(box).audioLanguage, isNull);
    });

    test('the audio language is kept across launches', () {
      NativePlayerPrefs(audioLanguage: 'hi').save(box);
      expect(box.read('nativePlayerAudioLanguage'), 'hi');
      expect(NativePlayerPrefs.load(box).audioLanguage, 'hi');
    });

    test('saving without one clears what was stored', () {
      NativePlayerPrefs(audioLanguage: 'hi').save(box);
      NativePlayerPrefs().save(box);
      expect(NativePlayerPrefs.load(box).audioLanguage, isNull);
    });

    test('a stored value that is not a language loads as none', () {
      box.write('nativePlayerAudioLanguage', 42);
      expect(NativePlayerPrefs.load(box).audioLanguage, isNull);
      box.write('nativePlayerAudioLanguage', 'und');
      expect(NativePlayerPrefs.load(box).audioLanguage, isNull);
    });
  });

  group('the tracks on offer', () {
    test('two tracks are listed, the one playing marked', () async {
      final c = await startNativePlayer(platform);

      expect(c.audioTracks.map((t) => (t.id, t.label, t.language)),
          [('1_0', 'Japanese', 'ja'), ('2_0', 'Hindi', 'hi')]);
      expect(c.audioTrack.value, '1_0');
      expect(c.audioLabel, 'Japanese');
      // Left on the stream's default: nothing was picked for the viewer.
      expect(platform.audioSelections, isEmpty);
    });

    test('labels fall back to the language, then to Track n', () async {
      platform.audioTracks = const [
        VideoAudioTrack(
            id: 'a', label: null, language: 'hin', isSelected: true),
        VideoAudioTrack(
            id: 'b', label: null, language: 'fr', isSelected: false),
        VideoAudioTrack(
            id: 'c', label: null, language: null, isSelected: false),
      ];
      final c = await startNativePlayer(platform);

      expect(c.audioTracks.map((t) => t.label), ['Hindi', 'FR', 'Track 3']);
      expect(c.audioTracks.map((t) => t.language), ['hi', 'fr', null]);
    });

    test('one track is no choice', () async {
      platform.audioTracks = const [_hindi];
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));

      expect(c.audioTracks, isEmpty);
      expect(c.audioTrack.value, isNull);
      expect(c.audioLabel, isNull);
      expect(platform.audioSelections, isEmpty);
    });

    test('no tracks is no choice', () async {
      platform.audioTracks = const [];
      final c = await startNativePlayer(platform);

      expect(c.audioTracks, isEmpty);
      expect(c.audioTrack.value, isNull);
    });

    test('a platform that cannot pick tracks is never asked for them',
        () async {
      platform.audioSupported = false;
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));

      expect(c.audioTracks, isEmpty);
      expect(platform.audioTrackRequests, 0);
      expect(platform.audioSelections, isEmpty);
    });

    test('tracks that cannot be listed leave playback alone', () async {
      platform.audioTracksError = PlatformException(code: 'boom');
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));

      expect(c.audioTracks, isEmpty);
      expect(platform.order, ['play 0']);
      expect(c.player.value!.value.isPlaying, isTrue);
    });
  });

  group('the saved language', () {
    test('is picked on a new stream, before it plays', () async {
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));

      expect(platform.audioSelections, [(0, '2_0')]);
      expect(c.audioTrack.value, '2_0');
      expect(c.audioLabel, 'Hindi');
      expect(platform.order, ['audio 0 2_0', 'play 0']);
    });

    test('matches a track tagged with the three-letter code', () async {
      platform.audioTracks = const [
        VideoAudioTrack(
            id: '1_0', label: null, language: 'jpn', isSelected: true),
        VideoAudioTrack(
            id: '2_0', label: null, language: 'hin', isSelected: false),
      ];
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));

      expect(platform.audioSelections, [(0, '2_0')]);
      expect(c.audioTrack.value, '2_0');
    });

    test('already playing: nothing is picked again', () async {
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'ja'));

      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, '1_0');
    });

    test("not in this stream: the stream's default stays, the choice is kept",
        () async {
      final saved = <String?>[];
      final prefs = NativePlayerPrefs(audioLanguage: 'ta');
      final c = await startNativePlayer(platform,
          prefs: prefs, onPrefsChanged: (p) => saved.add(p.audioLanguage));

      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, '1_0');
      expect(prefs.audioLanguage, 'ta');
      expect(saved, isEmpty);
    });

    test('a pick that fails does not stop the episode', () async {
      platform.selectAudioError = PlatformException(code: 'boom');
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));
      await Future<void>.delayed(Duration.zero);

      expect(platform.order, ['audio 0 2_0', 'play 0']);
      expect(c.player.value!.value.isPlaying, isTrue);
    });

    test(
        'refused by the player: what the stream plays stays ticked, and the '
        'language can still be picked', () async {
      platform.selectAudioError = PlatformException(code: 'boom');
      final saved = <String?>[];
      final prefs = NativePlayerPrefs(audioLanguage: 'hi');
      final c = await startNativePlayer(platform,
          prefs: prefs, onPrefsChanged: (p) => saved.add(p.audioLanguage));
      await Future<void>.delayed(Duration.zero);

      expect(c.audioTrack.value, '1_0');
      expect(c.audioLabel, 'Japanese');
      // Still the viewer's language, for the next stream.
      expect(prefs.audioLanguage, 'hi');
      expect(saved, isEmpty);

      platform.selectAudioError = null;
      await c.selectAudioTrack('2_0');

      expect(platform.audioSelections, [(0, '2_0')]);
      expect(c.audioTrack.value, '2_0');
      expect(c.audioLabel, 'Hindi');
    });

    test('a slow answer does not hold the stream back', () async {
      final gate = platform.audioSelectGate = Completer<void>();
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));

      // Started, with the player still to answer.
      expect(platform.order, ['audio 0 2_0', 'play 0']);
      expect(c.player.value!.value.isPlaying, isTrue);
      expect(c.audioTrack.value, '2_0');

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(c.audioTrack.value, '2_0');
    });

    test('a refusal that comes late is shown too', () async {
      final gate = platform.audioSelectGate = Completer<void>();
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));
      expect(c.audioTrack.value, '2_0');

      gate.completeError(PlatformException(code: 'boom'));
      await Future<void>.delayed(Duration.zero);

      expect(c.audioTrack.value, '1_0');
      expect(c.audioLabel, 'Japanese');
    });
  });

  group('picking a track', () {
    test('selects it and saves its language', () async {
      final saved = <String?>[];
      final prefs = NativePlayerPrefs();
      final c = await startNativePlayer(platform,
          prefs: prefs, onPrefsChanged: (p) => saved.add(p.audioLanguage));

      await c.selectAudioTrack('2_0');

      expect(platform.audioSelections, [(0, '2_0')]);
      expect(c.audioTrack.value, '2_0');
      expect(c.audioLabel, 'Hindi');
      expect(prefs.audioLanguage, 'hi');
      expect(saved, ['hi']);
    });

    test('the one already playing, or one not on offer, does nothing',
        () async {
      var saves = 0;
      final c =
          await startNativePlayer(platform, onPrefsChanged: (_) => saves++);

      await c.selectAudioTrack('1_0');
      await c.selectAudioTrack('9_9');

      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, '1_0');
      expect(saves, 0);
    });

    test('a track with no language leaves the saved language alone', () async {
      platform.audioTracks = const [
        VideoAudioTrack(
            id: 'a', label: 'Main', language: null, isSelected: true),
        VideoAudioTrack(
            id: 'b', label: 'Commentary', language: null, isSelected: false),
      ];
      final prefs = NativePlayerPrefs(audioLanguage: 'hi');
      final c = await startNativePlayer(platform, prefs: prefs);

      await c.selectAudioTrack('b');

      expect(platform.audioSelections, [(0, 'b')]);
      expect(c.audioTrack.value, 'b');
      expect(prefs.audioLanguage, 'hi');
    });

    test('a pick the player refuses changes nothing', () async {
      final saved = <String?>[];
      final prefs = NativePlayerPrefs();
      final c = await startNativePlayer(platform,
          prefs: prefs, onPrefsChanged: (p) => saved.add(p.audioLanguage));
      platform.selectAudioError = PlatformException(code: 'boom');

      await c.selectAudioTrack('2_0');

      expect(c.audioTrack.value, '1_0');
      expect(prefs.audioLanguage, isNull);
      expect(saved, isEmpty);
    });
  });

  group('while the player has not answered', () {
    test('the pick shows at once and is saved once it is answered', () async {
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      final gate = platform.audioSelectGate = Completer<void>();

      final pick = c.selectAudioTrack('2_0');
      await Future<void>.delayed(Duration.zero);

      expect(platform.audioSelections, [(0, '2_0')]);
      expect(c.audioTrack.value, '2_0');
      expect(saved, isEmpty);

      gate.complete();
      await pick;
      expect(c.audioTrack.value, '2_0');
      expect(saved, ['hi']);
    });

    test('a second pick is not undone by the first one failing', () async {
      final c = await startNativePlayer(platform);

      platform.selectAudioError = PlatformException(code: 'boom');
      final first = c.selectAudioTrack('2_0');
      platform.selectAudioError = null;
      final second = c.selectAudioTrack('1_0');
      await Future.wait([first, second]);

      expect(platform.audioSelections, [(0, '1_0')]);
      expect(c.audioTrack.value, '1_0');
    });

    test('an earlier pick answered late does not save its language', () async {
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      final gate = platform.audioSelectGate = Completer<void>();

      // Hindi, which the player is slow to answer; then back to Japanese,
      // answered at once.
      final first = c.selectAudioTrack('2_0');
      platform.audioSelectGate = null;
      await c.selectAudioTrack('1_0');
      expect(saved, ['ja']);

      gate.complete();
      await first;

      expect(c.audioTrack.value, '1_0');
      expect(c.prefs.audioLanguage, 'ja');
      expect(saved, ['ja']);
    });

    test('two picks refused in a row leave what is playing ticked', () async {
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      platform.selectAudioError = PlatformException(code: 'boom');

      final first = c.selectAudioTrack('2_0');
      final second = c.selectAudioTrack('1_0');
      await Future.wait([first, second]);

      // Japanese never stopped playing.
      expect(c.audioTrack.value, '1_0');
      expect(saved, isEmpty);
    });

    test('a refused pick leaves the one before it, still on its way', () async {
      platform.audioTracks = const [
        _japanese,
        _hindi,
        VideoAudioTrack(
            id: '3_0', label: 'Tamil', language: 'ta', isSelected: false),
      ];
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      final gate = platform.audioSelectGate = Completer<void>();

      final hindi = c.selectAudioTrack('2_0');
      platform
        ..audioSelectGate = null
        ..selectAudioError = PlatformException(code: 'boom');
      await c.selectAudioTrack('3_0');

      expect(c.audioTrack.value, '2_0');
      expect(saved, isEmpty);

      gate.complete();
      await hindi;
      expect(c.audioTrack.value, '2_0');
      expect(saved, ['hi']);
    });
  });

  group('after the player is gone', () {
    // Each player has its own copy of the settings and saves all of it: one
    // left behind must not write its copy over what the next one saved.
    test('a pick answered late saves nothing', () async {
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      final gate = platform.audioSelectGate = Completer<void>();

      final pick = c.selectAudioTrack('2_0');
      await Future<void>.delayed(Duration.zero);
      expect(platform.audioSelections, [(0, '2_0')]);
      await c.dispose();
      gate.complete();
      await pick;

      expect(saved, isEmpty);
      expect(c.prefs.audioLanguage, isNull);
    });
  });

  group('after a quality switch', () {
    setUp(() {
      // A reload is a new ExoPlayer: the same renditions under other ids.
      platform.audioTracksOf = (player) => [
            VideoAudioTrack(
                id: 'p${player}_ja',
                label: 'Japanese',
                language: 'ja',
                isSelected: true),
            VideoAudioTrack(
                id: 'p${player}_hi',
                label: 'Hindi',
                language: 'hi',
                isSelected: false),
          ];
    });

    test('the picked language is selected again on the new player', () async {
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);
      await c.selectAudioTrack('p0_hi');

      await c.selectQuality('720p');

      expect(platform.created, hasLength(2));
      expect(platform.audioSelections, [(0, 'p0_hi'), (1, 'p1_hi')]);
      expect(c.audioTrack.value, 'p1_hi');
      expect(c.audioLabel, 'Hindi');
      expect(c.audioTracks.map((t) => t.id), ['p1_ja', 'p1_hi']);
      expect(platform.order.sublist(platform.order.length - 2),
          ['audio 1 p1_hi', 'play 1']);
    });

    test('a switch made before the pick was answered still carries it',
        () async {
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      await Future<void>.delayed(Duration.zero);
      final gate = platform.audioSelectGate = Completer<void>();

      final pick = c.selectAudioTrack('p0_hi');
      // Only the old player is held up; the new one answers.
      platform.audioSelectGate = null;
      final reload = c.selectQuality('720p');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // The old player is gone before it answered: that is not a refusal.
      gate.completeError(StateError('disposed'));
      await pick;
      await reload;

      expect(platform.audioSelections, [(0, 'p0_hi'), (1, 'p1_hi')]);
      expect(c.audioTrack.value, 'p1_hi');
      expect(saved.where((l) => l != null).toSet(), {'hi'});
      expect(c.prefs.audioLanguage, 'hi');
    });

    test('a pick made while the new quality is loading is applied to it',
        () async {
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);
      // The next player does not initialise until told to.
      platform.autoInitDuration = null;
      final reload = c.selectQuality('720p');
      await Future<void>.delayed(Duration.zero);
      expect(platform.created, hasLength(2));

      // Still the first player's list on screen.
      await c.selectAudioTrack('p0_hi');
      expect(platform.audioSelections, isEmpty);
      expect(c.prefs.audioLanguage, 'hi');

      platform.emitInitialized(1, const Duration(seconds: 1400));
      await reload;

      expect(platform.audioSelections, [(1, 'p1_hi')]);
      expect(c.audioTrack.value, 'p1_hi');
      expect(platform.order.sublist(platform.order.length - 2),
          ['audio 1 p1_hi', 'play 1']);
    });

    test(
        'a pick made while the new quality is loading shows at once and can '
        'be picked back', () async {
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);
      platform.autoInitDuration = null;
      final reload = c.selectQuality('720p');
      await Future<void>.delayed(Duration.zero);
      expect(platform.created, hasLength(2));

      await c.selectAudioTrack('p0_hi');
      expect(c.audioTrack.value, 'p0_hi');
      expect(c.audioLabel, 'Hindi');

      // Changed their mind before the new quality was up.
      await c.selectAudioTrack('p0_ja');
      expect(c.audioTrack.value, 'p0_ja');
      expect(c.audioLabel, 'Japanese');

      platform.emitInitialized(1, const Duration(seconds: 1400));
      await reload;
      await Future<void>.delayed(Duration.zero);

      // The new player already plays Japanese: nothing to ask it for.
      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, 'p1_ja');
      expect(c.prefs.audioLanguage, 'ja');
    });

    test(
        "a pick made before the new player's tracks are read is left to the "
        'load', () async {
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);
      final gate = platform.audioTracksGate = Completer<void>();
      final reload = c.selectQuality('720p');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // The new player is ready; its tracks have been asked for, not listed.
      expect(c.player.value!.value.isInitialized, isTrue);
      expect(platform.audioTrackRequests, 2);

      // The list on screen is the old player's: its ids are not sent to the
      // new one.
      await c.selectAudioTrack('p0_hi');
      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, 'p0_hi');

      gate.complete();
      await reload;
      await Future<void>.delayed(Duration.zero);

      expect(platform.audioSelections, [(1, 'p1_hi')]);
      expect(c.audioTrack.value, 'p1_hi');
      expect(c.prefs.audioLanguage, 'hi');
    });

    test('an answer from the player a reload replaced saves nothing', () async {
      final saved = <String?>[];
      final c = await startNativePlayer(platform,
          onPrefsChanged: (p) => saved.add(p.audioLanguage));
      await Future<void>.delayed(Duration.zero);
      final gate = platform.audioSelectGate = Completer<void>();

      // Hindi, which the first player has not answered when the quality
      // changes; the second player plays it, then the viewer goes back.
      final pick = c.selectAudioTrack('p0_hi');
      platform.audioSelectGate = null;
      await c.selectQuality('720p');
      await Future<void>.delayed(Duration.zero);
      expect(c.audioTrack.value, 'p1_hi');
      await c.selectAudioTrack('p1_ja');
      expect(c.prefs.audioLanguage, 'ja');

      // The first player answers at last.
      gate.complete();
      await pick;

      expect(c.audioTrack.value, 'p1_ja');
      expect(c.prefs.audioLanguage, 'ja');
      expect(saved.last, 'ja');
    });

    group('a pick unanswered at the switch, which the new player plays anyway',
        () {
      // Hindi is the saved language, so the first player was asked for it.
      // The viewer goes back to Japanese -- the stream's own -- and changes
      // quality before that player has answered.
      late NativePlayerPrefs prefs;
      late List<String?> saved;

      Future<NativePlaybackController> backToJapaneseThenSwitch() async {
        saved = [];
        prefs = NativePlayerPrefs(audioLanguage: 'hi');
        final c = await startNativePlayer(platform,
            prefs: prefs, onPrefsChanged: (p) => saved.add(p.audioLanguage));
        await Future<void>.delayed(Duration.zero);
        expect(c.audioTrack.value, 'p0_hi');
        final gate = platform.audioSelectGate = Completer<void>();
        final pick = c.selectAudioTrack('p0_ja');
        platform.audioSelectGate = null;
        await c.selectQuality('720p');
        await Future<void>.delayed(Duration.zero);
        gate.completeError(StateError('disposed'));
        await pick;
        return c;
      }

      test('is saved, with nothing asked of the new player', () async {
        final c = await backToJapaneseThenSwitch();

        expect(platform.audioSelections, [(0, 'p0_hi'), (0, 'p0_ja')]);
        expect(c.audioTrack.value, 'p1_ja');
        expect(prefs.audioLanguage, 'ja');
        // (The quality switch saved too, with Hindi still the language.)
        expect(saved.last, 'ja');
      });

      test('is what a later pick falls back to when it is refused', () async {
        final c = await backToJapaneseThenSwitch();
        platform.selectAudioError = PlatformException(code: 'boom');
        await c.selectAudioTrack('p1_hi');
        expect(c.audioTrack.value, 'p1_ja');
        platform.selectAudioError = null;

        await c.selectQuality('480p');
        await Future<void>.delayed(Duration.zero);

        // Still Japanese: the third player is not asked for Hindi.
        expect(platform.audioSelections, [(0, 'p0_hi'), (0, 'p0_ja')]);
        expect(c.audioTrack.value, 'p2_ja');
        expect(prefs.audioLanguage, 'ja');
      });
    });

    test('the saved language is selected again too', () async {
      final c = await startNativePlayer(platform,
          prefs: NativePlayerPrefs(audioLanguage: 'hi'));
      await Future<void>.delayed(Duration.zero);

      await c.selectQuality('480p');
      await c.selectQuality('Auto');

      expect(
          platform.audioSelections, [(0, 'p0_hi'), (1, 'p1_hi'), (2, 'p2_hi')]);
      expect(c.audioTrack.value, 'p2_hi');
    });

    test('with nothing picked the new player keeps its default', () async {
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);

      await c.selectQuality('720p');

      expect(platform.audioSelections, isEmpty);
      expect(c.audioTrack.value, 'p1_ja');
    });

    test('a picked track with no language is found again by its label',
        () async {
      platform.audioTracksOf = (player) => [
            VideoAudioTrack(
                id: 'p${player}_a',
                label: 'Main',
                language: null,
                isSelected: true),
            VideoAudioTrack(
                id: 'p${player}_b',
                label: 'Commentary',
                language: null,
                isSelected: false),
          ];
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);
      await c.selectAudioTrack('p0_b');

      await c.selectQuality('720p');

      expect(platform.audioSelections, [(0, 'p0_b'), (1, 'p1_b')]);
      expect(c.audioTrack.value, 'p1_b');
    });

    test('a quality with a single track drops the choice', () async {
      platform.audioTracksOf = (player) => player == 0
          ? const [_japanese, _hindi]
          : const [
              VideoAudioTrack(
                  id: '0_0', label: 'Hindi', language: 'hi', isSelected: true)
            ];
      final c = await startNativePlayer(platform);
      await Future<void>.delayed(Duration.zero);
      expect(c.audioTracks, hasLength(2));

      await c.selectQuality('720p');

      expect(c.audioTracks, isEmpty);
      expect(c.audioTrack.value, isNull);
    });
  });
}
