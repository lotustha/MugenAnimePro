import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/playback_report.dart';

/// What a "Report a problem" tap sends to POST /playback/report.
///
/// 2026-11-26: Black Torch 1x2-1x5 pointed at a deleted video for an unknown
/// length of time, and the operator learned of it by being told in person.
/// The backend takes one of a short list of reasons and reduces everything
/// else to what it needs; this is the contract from the app's side.
void main() {
  Map<String, dynamic>? payload({
    String uid = 'u1',
    PlaybackProblem problem = PlaybackProblem.notPlaying,
    String episodeLink = 'https://animesky.app/episode/naruto-1x1/',
    String? note,
    String? serverId = 'https://ravok.buzz/video/abc?p=1',
  }) =>
      playbackReportPayload(
        uid: uid,
        problem: problem,
        episodeLink: episodeLink,
        detailUrl: '/series/naruto/',
        animeTitle: 'Naruto',
        serverId: serverId,
        serverLabel: 'Server 1',
        note: note,
        appVersion: '14.11.0+141100',
      );

  group('PlaybackProblem', () {
    test('wire values are the five the backend accepts', () {
      expect(PlaybackProblem.values.map((p) => p.wire).toList(), [
        'not_playing',
        'wrong_episode',
        'wrong_language',
        'no_audio',
        'other',
      ]);
    });

    /// 2026-12-20: "Wrong episode or wrong language" was one chip, sent as
    /// wrong_episode. 7 of the 10 such reports with a note were about the
    /// language, and the other 60 could have been either.
    test('wrong language is its own reason; wrong episode means only that',
        () {
      expect(PlaybackProblem.wrongLanguage.wire, 'wrong_language');
      expect(PlaybackProblem.wrongLanguage.label, 'Wrong language / audio');
      expect(PlaybackProblem.wrongEpisode.label, 'Wrong episode');
      expect(payload(problem: PlaybackProblem.wrongLanguage)?['reason'],
          'wrong_language');
    });

    /// The backend's `reason` column is VARCHAR(16).
    test('every wire value fits the column it is stored in', () {
      for (final p in PlaybackProblem.values) {
        expect(p.wire.length, lessThanOrEqualTo(16), reason: '$p');
      }
    });

    test('every problem has a label a viewer can read', () {
      for (final p in PlaybackProblem.values) {
        expect(p.label.trim(), isNotEmpty, reason: '$p');
        expect(p.label.contains('_'), isFalse, reason: '$p');
      }
    });
  });

  group('playbackReportPayload', () {
    test('carries the reason, the episode and where it was being played', () {
      expect(payload(), {
        'uid': 'u1',
        'reason': 'not_playing',
        'episodeLink': 'https://animesky.app/episode/naruto-1x1/',
        'detailUrl': '/series/naruto/',
        'animeTitle': 'Naruto',
        'serverId': 'https://ravok.buzz/video/abc?p=1',
        'serverLabel': 'Server 1',
        'appVersion': '14.11.0+141100',
      });
    });

    /// The Sub/Dub catalogue has no page path for an episode: its
    /// episodeLink is the anikoto episode id, and that is what is sent, with
    /// the series id as the detail url and the embed as the server.
    test('a Sub/Dub episode is reported by its anikoto id', () {
      final sent = playbackReportPayload(
        uid: 'u1',
        problem: PlaybackProblem.noAudio,
        episodeLink: r'grand-blue-season-3$ep=1$id=8862',
        detailUrl: 'grand-blue-season-3',
        animeTitle: 'Grand Blue Season 3',
        serverId: 'https://megaplay.buzz/stream/s-2/8862/sub',
        serverLabel: 'HD-1',
      );
      expect(sent, {
        'uid': 'u1',
        'reason': 'no_audio',
        'episodeLink': r'grand-blue-season-3$ep=1$id=8862',
        'detailUrl': 'grand-blue-season-3',
        'animeTitle': 'Grand Blue Season 3',
        'serverId': 'https://megaplay.buzz/stream/s-2/8862/sub',
        'serverLabel': 'HD-1',
      });
    });

    test('a note is trimmed and included', () {
      expect(payload(note: '  black screen after the ad  ')?['note'],
          'black screen after the ad');
    });

    test('an empty note is left out rather than sent blank', () {
      expect(payload(note: '   ')?.containsKey('note'), isFalse);
    });

    test('a long note is cut to what the backend stores', () {
      final sent = payload(note: 'x' * 500)?['note'] as String;
      expect(sent.length, playbackReportNoteMax);
    });

    test('a note is cut on a character, not through one', () {
      // 299 ASCII then a two-unit emoji: cutting at 300 code units would
      // send half a character, which the backend stores as invalid text.
      final sent = payload(note: '${'x' * 299}\u{1F600}tail')?['note'] as String;
      expect(sent, 'x' * 299);
    });

    test('no server yet is a report without one', () {
      // The failure panel reports from a state where no server was picked.
      final sent = payload(serverId: '');
      expect(sent?.containsKey('serverId'), isFalse);
      expect(sent?['reason'], 'not_playing');
    });

    test('nothing is sent without an account or an episode', () {
      expect(payload(uid: ''), isNull);
      expect(payload(episodeLink: '  '), isNull);
    });
  });
}
