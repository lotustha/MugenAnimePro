/// Which audio track a stream starts on.
///
/// One order for every player ([audioWantOrder]): the track picked in this
/// episode, then the viewer's preferred language (the language question,
/// lib/app/utils/preferred_language.dart), then the last language they
/// changed to by hand (kept across restarts once a language is chosen),
/// then English, then the stream's own default.
///
/// An install with no preferred language (never asked, or Skip) keeps the
/// older rule, Hindi first: the episode's pick, the hand pick, the first
/// Hindi track, a language saved by the built-in player, then the stream's
/// own default. Kiro's Hindi catalogue is Hindi-dub, and a multi-audio
/// master often lists Japanese first and marks it the default, so the player
/// asks for the track itself on every start, quality switch, server switch
/// and resume.
///
/// Pure Dart: the built-in player, the offline player, casting, the download
/// sheet and the web player's script ([webAudioPreferenceJs]) all decide
/// the same way, and it is unit-tested on its own
/// (test/audio_track_picker_test.dart).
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

  Map<String, String?> toJson() => {'language': language, 'label': label};

  /// A pick saved by [toJson], or null for anything unreadable.
  static AudioPick? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final label = raw['label'];
    final language = raw['language'];
    if (label is! String) return null;
    return AudioPick(
        language: language is String ? audioLanguageCode(language) : null,
        label: label);
  }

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

/// The language the viewer last changed to by hand, in any player. Every
/// player reads it, so a pick survives a server switch, a switch between the
/// web and built-in player, a resume and the next episode.
///
/// A pick saved by an earlier launch ([bindAudioPreferences]) counts only
/// once a preferred language is chosen. With none (never asked, or Skip)
/// every launch starts on Hindi again, as before the language question:
/// one track change on an out-of-sync episode must not turn a Hindi viewer
/// away from Hindi for good.
AudioPick? get sessionAudioPick =>
    _sessionAudioPick ??
    (preferredAudioLanguage != null ? _savedAudioPick : null);
AudioPick? _sessionAudioPick;
AudioPick? _savedAudioPick;

/// Records [pick] as the viewer's own choice, and keeps it for the next
/// launch when storage is bound.
void noteViewerAudioPick(AudioPick pick) {
  _sessionAudioPick = pick;
  _savedAudioPick = pick;
  _writePick?.call(kAudioHandPickKey, pick.toJson());
}

/// GetStorage key of the last hand-made audio pick (`{language, label}`).
const String kAudioHandPickKey = 'audioHandPick';

void Function(String key, Object? value)? _writePick;
String? Function()? _preferredSource;

/// Connects the audio order to storage: loads the hand pick saved by an
/// earlier launch, saves every new one, and reads the preferred language
/// through [preferredLanguage] each time a stream starts. Until this runs
/// (tests), picks live in memory and no language is preferred.
void bindAudioPreferences({
  required Object? Function(String key) read,
  required void Function(String key, Object? value) write,
  String? Function()? preferredLanguage,
}) {
  _writePick = write;
  _preferredSource = preferredLanguage;
  _savedAudioPick ??= AudioPick.fromJson(read(kAudioHandPickKey));
}

/// The viewer's preferred language as a track code (`hi`, `ta`), or null
/// when none was chosen. Read fresh, so a change in Settings counts at once.
String? get preferredAudioLanguage {
  try {
    return audioLanguageCode(_preferredSource?.call());
  } catch (_) {
    return null;
  }
}

/// Forgets the hand pick and unbinds storage (tests).
@visibleForTesting
void resetSessionAudioPick() {
  _sessionAudioPick = null;
  _savedAudioPick = null;
  _writePick = null;
  _preferredSource = null;
}

/// Whether the player asks for a Hindi track by itself. Always on in the app;
/// tests of the older saved-language behaviour turn it off. Not for app code
/// to change.
bool hindiAudioFirst = true;

/// Whether a track is in [code]: its language code says so or, for a track
/// that gives no code, its label names the language in English or its own
/// script. A track with a code is judged by the code alone, so a `jpn` track
/// called "Japanese (English subs)" is not English.
///
/// Hindi keeps its older, looser rule ([isHindiAudio]: code or label), so
/// installs that never chose a language start on the same track as before.
bool audioIsLanguage(String code, {String? language, String? label}) {
  final want = audioLanguageCode(code);
  if (want == null) return false;
  if (want == 'hi') return isHindiAudio(language: language, label: label);
  final has = audioLanguageCode(language);
  if (has != null) return has == want;
  final l = (label ?? '').toLowerCase();
  if (l.isEmpty) return false;
  return audioLanguageLabelWords(want).any(l.contains);
}

/// One step of the audio order: a pick to find again ([pick]), or any track
/// in a language ([language]).
@immutable
class AudioWant {
  const AudioWant.pick(AudioPick this.pick) : language = null;
  const AudioWant.language(String this.language) : pick = null;

  final AudioPick? pick;
  final String? language;

  /// For the web player's script.
  Map<String, Object?> toJson() => pick != null
      ? {'pick': pick!.toJson()}
      : {'language': language, 'words': audioLanguageLabelWords(language)};

  @override
  bool operator ==(Object other) =>
      other is AudioWant && other.pick == pick && other.language == language;

  @override
  int get hashCode => Object.hash(pick, language);

  @override
  String toString() =>
      pick != null ? 'AudioWant.pick($pick)' : 'AudioWant.language($language)';
}

/// The audio order, the one rule every player follows. In order:
///
/// 1. [episodePick] -- what was picked (or picked for the viewer) in this
///    episode;
/// 2. [preferredLanguage] -- the language the viewer chose to watch in;
/// 3. [handPick] -- the language they last changed to by hand;
/// 4. English;
/// 5. (nothing left: the stream keeps its own default).
///
/// With no [preferredLanguage] (never asked, or Skip) it is today's rule:
/// the episode's pick, the hand pick, Hindi (when [hindiFirst]), then
/// [savedLanguage], a language saved by the built-in player.
List<AudioWant> audioWantOrder({
  AudioPick? episodePick,
  String? preferredLanguage,
  AudioPick? handPick,
  String? savedLanguage,
  bool hindiFirst = true,
}) {
  final out = <AudioWant>[];
  void add(AudioWant w) {
    if (!out.contains(w)) out.add(w);
  }

  if (episodePick != null) add(AudioWant.pick(episodePick));
  final preferred = audioLanguageCode(preferredLanguage);
  if (preferred != null) {
    add(AudioWant.language(preferred));
    if (handPick != null) add(AudioWant.pick(handPick));
    add(const AudioWant.language('en'));
    return out;
  }
  if (handPick != null) add(AudioWant.pick(handPick));
  if (hindiFirst) add(const AudioWant.language('hi'));
  final saved = audioLanguageCode(savedLanguage);
  if (saved != null) add(AudioWant.language(saved));
  return out;
}

/// The first of [tracks] that [want] asks for, or null.
T? _firstFor<T extends AudioChoice>(List<T> tracks, AudioWant want) {
  final pick = want.pick;
  if (pick != null) {
    // The same track (language and label) first, so a stream with two Hindi
    // tracks keeps the one picked; then anything in its language.
    for (final t in tracks) {
      if (t.language == pick.language && t.label == pick.label) return t;
    }
    for (final t in tracks) {
      if (t.matches(pick)) return t;
    }
    return null;
  }
  for (final t in tracks) {
    if (audioIsLanguage(want.language!, language: t.language, label: t.label)) {
      return t;
    }
  }
  return null;
}

/// The track a stream should start on, or null to leave it on its own
/// default: the first track [audioWantOrder] asks for. [sessionPick] is the
/// hand pick ([sessionAudioPick]).
T? pickStartAudio<T extends AudioChoice>(
  List<T> tracks, {
  AudioPick? episodePick,
  AudioPick? sessionPick,
  String? preferredLanguage,
  String? savedLanguage,
  bool hindiFirst = true,
}) {
  if (tracks.isEmpty) return null;
  final order = audioWantOrder(
    episodePick: episodePick,
    preferredLanguage: preferredLanguage,
    handPick: sessionPick,
    savedLanguage: savedLanguage,
    hindiFirst: hindiFirst,
  );
  for (final want in order) {
    final t = _firstFor(tracks, want);
    if (t != null) return t;
  }
  return null;
}
