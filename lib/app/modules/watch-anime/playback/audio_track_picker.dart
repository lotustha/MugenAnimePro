/// Which audio track a stream starts on: Hindi first.
///
/// Kiro's Hindi catalogue is Hindi-dub, and a multi-audio master (animesalt's
/// "[Multi-Audio]" streams on Dub Server 1, any HLS with several audio
/// renditions) often lists Japanese first and marks it the default. So the
/// player asks for the Hindi track itself -- on every start, quality switch,
/// server switch and resume -- unless the viewer has picked another language
/// themselves in this episode or this app session. Pure Dart: the native
/// player, the offline player and the web player's script all decide the same
/// way, and it is unit-tested on its own (test/audio_track_picker_test.dart).
///
/// Sub and Dub streams go by the same rule: Hindi when the stream has it,
/// else the stream's own default (Japanese on Sub, English on Dub) -- this
/// returns null and leaves it -- unless the viewer picked or saved another.
library;

import 'package:flutter/foundation.dart';

import 'player_format.dart';

/// Whether a track is Hindi: its language code (`hi`, `hin`, `hi-IN`), or a
/// label that says so in English or Devanagari, case-insensitive.
bool isHindiAudio({String? language, String? label}) {
  if (audioLanguageCode(language) == 'hi') return true;
  final l = (label ?? '').toLowerCase();
  return l.contains('hindi') || l.contains('हिन्दी') || l.contains('हिंदी');
}

/// The viewer's own pick, as much of it as can be found again on another
/// stream: its language code when it has one, its label otherwise.
@immutable
class AudioPick {
  const AudioPick({this.language, required this.label});

  /// See [audioLanguageCode]; null when the track did not say.
  final String? language;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is AudioPick && other.language == language && other.label == label;

  @override
  int get hashCode => Object.hash(language, label);

  @override
  String toString() => 'AudioPick($language, $label)';
}

/// What the picker needs of a track. The native player's `PlayerAudioTrack`
/// and the offline player's tracks are both read through this.
@immutable
class AudioChoice {
  const AudioChoice({required this.id, required this.label, this.language});

  final String id;
  final String label;
  final String? language;

  bool get isHindi => isHindiAudio(language: language, label: label);

  bool matches(AudioPick pick) {
    if (pick.language != null) return language == pick.language;
    return label == pick.label;
  }
}

/// The language the viewer picked by hand in this app session, kept in memory
/// only: a new launch starts on Hindi again. Every player reads it, so a pick
/// survives a server switch, a switch between the web and built-in player, a
/// resume and the next episode -- until the app is closed.
AudioPick? get sessionAudioPick => _sessionAudioPick;
AudioPick? _sessionAudioPick;

/// Records [pick] as the viewer's own choice for the rest of the session.
void noteViewerAudioPick(AudioPick pick) => _sessionAudioPick = pick;

/// Forgets the session's pick (tests; a new launch does this by itself).
@visibleForTesting
void resetSessionAudioPick() => _sessionAudioPick = null;

/// Whether the player asks for a Hindi track by itself. Always on in the app;
/// tests of the older saved-language behaviour turn it off. Not for app code
/// to change.
bool hindiAudioFirst = true;

/// The track a stream should start on, or null to leave it on its own
/// default. In order:
///
/// 1. [episodePick] -- what was picked (or picked for the viewer) in this
///    episode, found again on a reloaded stream by language, else by label;
/// 2. [sessionPick] -- the viewer's own pick earlier in this app session;
/// 3. the first Hindi track ([isHindiAudio]);
/// 4. [savedLanguage] -- a language saved by an earlier session, for streams
///    with no Hindi track at all.
T? pickStartAudio<T extends AudioChoice>(
  List<T> tracks, {
  AudioPick? episodePick,
  AudioPick? sessionPick,
  String? savedLanguage,
  bool hindiFirst = true,
}) {
  if (tracks.isEmpty) return null;
  for (final pick in [episodePick, sessionPick]) {
    if (pick == null) continue;
    // The same track (language and label) first, so a stream with two Hindi
    // tracks keeps the one picked; then anything in its language.
    final exact = tracks
        .where((t) => t.language == pick.language && t.label == pick.label);
    if (exact.isNotEmpty) return exact.first;
    final same = tracks.where((t) => t.matches(pick));
    if (same.isNotEmpty) return same.first;
  }
  if (hindiFirst) {
    final hindi = tracks.where((t) => t.isHindi);
    if (hindi.isNotEmpty) return hindi.first;
  }
  final saved = audioLanguageCode(savedLanguage);
  if (saved == null) return null;
  final inSaved = tracks.where((t) => t.language == saved);
  return inSaved.isEmpty ? null : inSaved.first;
}
