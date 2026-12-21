import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart';
import 'package:suraj_anime/app/utils/web_player_scripts.dart';

import 'js/node_harness.dart';

/// The page scripts, run in Node against stand-in JW Player / <video> pages
/// (test/js/web_player_harness.js).
void main() {
  Future<Map<String, dynamic>> run(String script, String scenario) =>
      runNodeHarness('web_player_harness.js', script, only: [scenario]);

  group('webHandoverJs', () {
    test('carries the second', () {
      expect(webHandoverJs(754), contains('(754)'));
      expect(webHandoverJs(-3), contains('(0)'));
    });

    // The fullscreen "Switch to web player" bug: a JW player that is set up
    // but never autostarts (not reported viewable) used to sit still --
    // nothing pressed play, and the resume seek waited for a timeupdate.
    test('starts an idle JW player at the second, once', () async {
      final out = await run(webHandoverJs(754), 'jw-idle');
      expect(out['state'], 'playing');
      expect(out['position'], 754);
      final log = (out['log'] as List).map((e) => (e as List).first).toList();
      expect(log.where((e) => e == 'jw.seek'), hasLength(1));
    }, skip: nodeMissing);

    test('waits for JW to be set up rather than poking its <video>',
        () async {
      final out = await run(webHandoverJs(300), 'jw-late');
      expect(out['state'], 'playing');
      expect(out['position'], 300);
      final log = (out['log'] as List).map((e) => (e as List).first).toList();
      expect(log, isNot(contains('video.play')));
    }, skip: nodeMissing);

    test('a bare <video>: seeked once its metadata is in, then played',
        () async {
      final out = await run(webHandoverJs(120), 'video-only');
      expect(out['currentTime'], 120);
      expect(out['paused'], isFalse);
    }, skip: nodeMissing);

    test('from the start: played, not seeked', () async {
      final out = await run(webHandoverJs(0), 'jw-idle');
      expect(out['state'], 'playing');
      final log = (out['log'] as List).map((e) => (e as List).first).toList();
      expect(log, isNot(contains('jw.seek')));
      expect(log, contains('jw.play'));
    }, skip: nodeMissing);
  });

  group('webAudioPreferenceJs', () {
    test('JW: the Hindi track is chosen over the default', () async {
      final out = await run(webAudioPreferenceJs(), 'jw-audio');
      expect(out['audio'], 1);
      expect(out['handlerCalls'], isEmpty);
    }, skip: nodeMissing);

    test("the session's own pick is kept instead", () async {
      final out = await run(
          webAudioPreferenceJs(
              sessionPick: const AudioPick(language: 'ja', label: 'Japanese')),
          'jw-audio');
      expect(out['audio'], 0);
      final log = (out['log'] as List).map((e) => (e as List).first).toList();
      expect(log, isNot(contains('jw.setCurrentAudioTrack')));
    }, skip: nodeMissing);

    test('a preferred language is chosen over Hindi', () async {
      final out = await run(
          webAudioPreferenceJs(preferredLanguage: 'ja'), 'jw-audio');
      expect(out['audio'], 0);
      final log = (out['log'] as List).map((e) => (e as List).first).toList();
      expect(log, isNot(contains('jw.setCurrentAudioTrack')));
    }, skip: nodeMissing);

    test('a preferred language the stream lacks: the hand pick, not Hindi',
        () async {
      final kept = await run(
          webAudioPreferenceJs(
              preferredLanguage: 'ta',
              sessionPick: const AudioPick(language: 'hi', label: 'Hindi')),
          'jw-audio');
      expect(kept['audio'], 1);
      // Nothing of it, and no English: the stream stays on its own default,
      // Hindi is not forced.
      final own = await run(
          webAudioPreferenceJs(preferredLanguage: 'ta'), 'jw-audio');
      expect(own['audio'], 0);
    }, skip: nodeMissing);

    test('Hindi preferred finds it by its three-letter code', () async {
      final out = await run(
          webAudioPreferenceJs(preferredLanguage: 'hi'), 'jw-audio');
      expect(out['audio'], 1);
    }, skip: nodeMissing);

    test('a track with a code is judged by it, not by words in its name',
        () async {
      // Tamil preferred, none in the stream: the English step must land on
      // the real English track, not the Japanese one that mentions it.
      final out = await run(
          webAudioPreferenceJs(preferredLanguage: 'ta'), 'jw-audio-mislabel');
      expect(out['audio'], 1);
    }, skip: nodeMissing);

    test('a language added since the build is found by its three-letter code',
        () async {
      final out = await run(
          webAudioPreferenceJs(preferredLanguage: 'gu'), 'jw-audio-mislabel');
      expect(out['audio'], 2);
    }, skip: nodeMissing);

    test('the script carries only ASCII', () {
      final js = webAudioPreferenceJs();
      expect(js.codeUnits.every((u) => u < 0x80), isTrue);
    });

    test('a track the viewer picks in the page is kept, and reported',
        () async {
      final out = await run(webAudioPreferenceJs(), 'jw-audio-viewer');
      expect(out['audio'], 0);
      expect(out['handlerCalls'], [
        ['onAudioPicked', 'ja', 'Japanese']
      ]);
    }, skip: nodeMissing);

    // On device (Naruto Shippuden E68, 2026-12-15): asked while no track was
    // current, each switch made JW announce the tracks again, a few hundred
    // switches per load -- and a web player started mid-episode was left on
    // a spinner, its audio for the new second never loaded.
    test('JW with no track yet: Hindi once the stream is attached, asked once',
        () async {
      final out = await run(webAudioPreferenceJs(), 'jw-audio-unattached');
      expect(out['audio'], 1);
      final switches = (out['log'] as List)
          .where((e) => (e as List).first == 'jw.setCurrentAudioTrack')
          .toList();
      expect(switches, [
        ['jw.setCurrentAudioTrack', 1]
      ]);
    }, skip: nodeMissing);

    test('HTML5 audioTracks: only the Hindi one is enabled', () async {
      final out = await run(webAudioPreferenceJs(), 'video-audio');
      expect(out['enabled'], [false, true]);
    }, skip: nodeMissing);
  });
}
