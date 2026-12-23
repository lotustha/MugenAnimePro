import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart'
    show audioLanguageCode, audioLanguageWord;
import 'package:suraj_anime/app/utils/embed_rules.dart';

/// Which server an episode should play on.
///
/// Pure, because the rule is small and the cases that matter are miserable to
/// reach by hand: a stored choice for a server the provider has since dropped,
/// and a choice stored by a build whose ids were shaped differently.
///
/// The rule:
///   * nobody has chosen -> the server in the viewer's preferred language
///     ([serverForLanguage]), else the first **sub** server;
///   * the viewer has chosen -> their server, for as long as it is offered.
///     On the Hindi catalogue "their server" is the language they picked, not
///     the position it sat at ([chooseServer]);
///   * their server is gone -> back to the default;
///   * a server tapped on a Hindi title's episode that has no Hindi is kept
///     apart, and used only on another such episode ([isStopgapPick]).

/// The server to play when the viewer has expressed no preference.
///
/// Sub first, deliberately. Anikoto never returns raw servers so this was
/// already the effective answer there, but the Hindi catalogue does populate
/// them and used to take raw ahead of sub. Dub and raw remain as fallbacks so
/// an episode that has no sub still plays rather than showing a dead player.
Server? defaultServer(EpisodeInfo info) {
  for (final group in [info.subServers, info.dubServers, info.rawServers]) {
    if (group.isNotEmpty) return group.first;
  }
  return null;
}

/// Whether [info] offers anything a player can be pointed at.
///
/// Asked of the servers, not of [EpisodeInfo.status]: this is what decides
/// whether a free viewer is shown an ad to unlock the episode, and a status
/// flag with an empty list behind it is still nothing to play.
bool hasPlayableServer(EpisodeInfo info) {
  for (final group in [info.subServers, info.dubServers, info.rawServers]) {
    for (final server in group) {
      if (server.serverId.isNotEmpty) return true;
    }
  }
  return false;
}

/// The server to play given the viewer's [saved] choice, if any.
///
/// Matched in this order:
///   1. the id, for a Sub/Dub id ("sub-HD-1"). Never for a Hindi-catalogue
///      id: that is a bare position ("Server 5"), and the next episode's
///      "Server 5" is whatever language landed there;
///   2. the type and the exact label;
///   3. the exact label alone;
///   4. the same language on the same kind of host;
///   5. the same language on any host;
///   6. for a saved bare "Server N", another bare one, and nothing else.
/// Steps 3 to 6 are for labels that say something (a language, or a bare
/// "Server N"); see [_sameAudioServer].
///
/// A saved choice that is no longer offered falls back to [defaultServer] --
/// not to another server in the same group. If the provider dropped the exact
/// server someone picked, the next one along in that group is no more likely
/// to be what they wanted than the default is, and the default is at least
/// the one the app is confident in.
///
/// [saved] is whatever was stored, by this build or an older one. Only its
/// label is needed; its id, type and embed URL sharpen the choice when they
/// are there.
///
/// On the Hindi catalogue ([hindiCatalogue]) two picks are remembered.
/// [saved] is the last tap on an episode that had Hindi on offer. [stopgap]
/// is the last tap on an episode with none ([isStopgapPick]) and is used only
/// on another such episode, ahead of [saved], when its language is there.
///
/// They are apart because, found again by its language, a stopgap opened
/// every later episode in it: "Server 2 English (Dub)" tapped under "No Hindi
/// audio for this episode right now" put a Hindi viewer in English on the
/// Hindi episodes that followed, without a word.
///
/// [savedIsFiled] is false for a [saved] written by a build that kept one
/// pick for everything and wrote no marker beside it. A megaplay one is then
/// read as a stopgap: on a Hindi title that is what gets tapped where there
/// is nothing else.
///
/// None of this is for the Sub/Dub catalogue, where every server is megaplay
/// and a pick is a pick: with [hindiCatalogue] false, [stopgap] and
/// [savedIsFiled] are not looked at.
///
/// [preferredLanguage] is the language the viewer chose to watch in (a code,
/// `ta`). Where no pick of theirs applies, it picks the server
/// ([serverForLanguage]) before [defaultServer] does. Null (never asked, or
/// Skip) is today's rule.
///
/// [preferDirect] is for a viewer on the built-in player, or casting: see
/// [serverForLanguage].
Server? chooseServer(
  EpisodeInfo info,
  Server? saved, {
  Server? stopgap,
  bool savedIsFiled = true,
  bool hindiCatalogue = false,
  String? preferredLanguage,
  bool preferDirect = false,
}) {
  Server? fallback() =>
      serverForLanguage(info, preferredLanguage,
          hindiCatalogue: hindiCatalogue, preferDirect: preferDirect) ??
      defaultServer(info);

  var pick = saved;
  if (hindiCatalogue) {
    var gap = stopgap;
    if (pick != null &&
        !savedIsFiled &&
        _hostKindOf(pick) == _HostKind.megaplay) {
      gap ??= pick;
      pick = null;
    }
    if (gap != null && isStopgapPick(info, hindiCatalogue: true)) {
      final again = _offeredFor(info, gap);
      if (again != null) return again;
    }
  }
  if (pick == null) return fallback();
  return _offeredFor(info, pick) ?? fallback();
}

/// The languages the multi-audio server (the bare "Server 1" on a Hindi
/// title) usually carries, as track codes. On such a server the player then
/// picks the track ([pickStartAudio]).
const kMultiAudioServerLanguages = <String>{'hi', 'en', 'ja', 'ta', 'te'};

/// The languages for which the multi-audio server may stand in for a
/// web-only server named in them ([serverForLanguage], `preferDirect`).
///
/// Measured on 158 live episodes (2026-12-23): where the list names one of
/// these, the multi-audio stream carries it too (253 of 254 times). Japanese
/// is carried as well but left out: its viewers read subtitles, and the
/// multi-audio stream's are drawn by the host's own page only, not by the
/// built-in player.
const _directStandInLanguages = <String>{'en', 'ta', 'te'};

/// Whether the app can play [server] itself: an HLS source, or a fireplayer
/// embed whose stream it looks up. Anything else plays only in the host's
/// own page.
bool _hasDirectStream(Server server) =>
    server.sources.any((s) => s.type == 'hls' && s.file.isNotEmpty) ||
    fireplayerVideoId(server.serverId) != null;

/// The server of [info] for a viewer who watches in [language] (a code), or
/// null when the language picks none and the default should.
///
/// Sub/Dub ([hindiCatalogue] false), where the language is the group:
/// Japanese opens the first sub server, any other language the first dub
/// server (English is the dub, and the nearest thing to every other
/// language). The other group when that one is empty.
///
/// Hindi catalogue, where a server names its language ("Server 3 Tamil"):
/// the first server whose label names [language]; failing that, the
/// multi-audio server (a label with no language) when [language] is among
/// [kMultiAudioServerLanguages], since whether it really carries Tamil or
/// Telugu is only a guess. Hindi alone takes whichever of the two comes
/// first, as the catalogue is Hindi and the multi-audio server always has
/// it. Null when none is. A language the app was not built with is matched
/// by the name in the server's list ([audioLanguageWord]).
///
/// [preferDirect]: the server is for the built-in player (or a TV), which
/// needs a direct stream. When the server named in the language plays only in
/// its host's page and the multi-audio one has a direct stream, the
/// multi-audio one is taken instead ([_directStandInLanguages]) and the
/// player starts it on that language's track. Without it, choosing English
/// put every Hindi title in the host's web player.
Server? serverForLanguage(
  EpisodeInfo info,
  String? language, {
  required bool hindiCatalogue,
  bool preferDirect = false,
}) {
  final code = audioLanguageCode(language);
  if (code == null) return null;
  if (!hindiCatalogue) {
    final first = code == 'ja' ? info.subServers : info.dubServers;
    final other = code == 'ja' ? info.dubServers : info.subServers;
    if (first.isNotEmpty) return first.first;
    if (other.isNotEmpty) return other.first;
    return null;
  }
  final word = audioLanguageWord(code);
  final multi = kMultiAudioServerLanguages.contains(code);
  final offered = [...info.subServers, ...info.dubServers, ...info.rawServers];
  bool named(Server s) => word != null && serverLanguage(s) == word;
  bool bare(Server s) => multi && _barePosition.hasMatch(s.label);
  if (code == 'hi') {
    for (final s in offered) {
      if (named(s) || bare(s)) return s;
    }
    return null;
  }
  if (preferDirect && _directStandInLanguages.contains(code)) {
    for (final s in offered) {
      if (named(s) && _hasDirectStream(s)) return s;
    }
    for (final s in offered) {
      if (bare(s) && _hasDirectStream(s)) return s;
    }
  }
  for (final s in offered) {
    if (named(s)) return s;
  }
  for (final s in offered) {
    if (bare(s)) return s;
  }
  return null;
}

/// The server of [info] that [saved] means, by the steps [chooseServer]
/// lists; null when it is not offered.
Server? _offeredFor(EpisodeInfo info, Server saved) {
  final offered = [...info.subServers, ...info.dubServers, ...info.rawServers];

  if (!_barePosition.hasMatch(saved.id)) {
    for (final s in offered) {
      if (s.id == saved.id) return s;
    }
  }
  // Sub/Dub ids used to be the bare label, shared between the sub and dub
  // groups. Type plus label is what those older rows really identify, so
  // honour them rather than silently resetting every install that had a
  // preference. On the Hindi catalogue, where every server has one type,
  // this is the exact label.
  for (final s in offered) {
    if (s.type == saved.type && s.label == saved.label) return s;
  }

  return _sameAudioServer(saved, offered);
}

// ── The Hindi catalogue: a language, not a position ─────────────────────────
//
// The Hindi backend sends a server as an embed URL and a label of the form
// `Server <position> <Language>`: "Server 2 Hindi", "Server 5 English",
// "Server 1 Japanese (Sub)" on megaplay, and a bare "Server 1" for the stream
// that carries every language in one master. Its `id` is the bare position
// ("Server 5"). The position is not an identity: it is rewritten, id and
// label together, whenever a host is dropped or re-ranked, and the source
// lists a different set of languages per episode. So nothing below compares
// positions; the language and the host are read instead.
//
// Sub/Dub (anikoto) labels are "HD-1", "Vidstream-2": they name no language,
// and everything here leaves them as they were.

/// Languages a server label can name.
const _labelLanguages = <String>{
  'hindi',
  'english',
  'japanese',
  'tamil',
  'telugu',
  'bengali',
  'malayalam',
  'kannada',
  'marathi',
  'gujarati',
  'punjabi',
  'urdu',
  'korean',
  'chinese',
};

final _positionPrefix = RegExp(r'^\s*server\s*\d+\b', caseSensitive: false);

/// `Server 5` and nothing else: a Hindi-catalogue id, or the label of the
/// server that names no language.
final _barePosition = RegExp(r'^\s*server\s*\d+\s*$', caseSensitive: false);

/// The audio a server's label names. [known] is false for a word the app has
/// no language for ("Server 4 Backup"): good enough to find the same server
/// again, not good enough to say what it plays.
({String word, bool known}) _audioOf(Server server) {
  final label = server.label.toLowerCase();
  for (final word in label.split(RegExp(r'[^a-z]+'))) {
    if (_labelLanguages.contains(word)) return (word: word, known: true);
  }
  final prefix = _positionPrefix.firstMatch(label);
  if (prefix == null) return (word: '', known: false);
  final rest = label
      .substring(prefix.end)
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'[^a-z]+'), ' ')
      .trim();
  return (word: rest, known: false);
}

/// The language a server is listed under, in lower case: `hindi` for
/// "Server 2 Hindi", `english` for both "Server 5 English" and megaplay's
/// "Server 2 English (Dub)". Empty when the label names none ("Server 1",
/// and every Sub/Dub label).
String serverLanguage(Server server) => _audioOf(server).word;

/// The families of embed host a Hindi-catalogue server sits on.
enum _HostKind { fireplayer, abyss, megaplay, other }

_HostKind _hostKindOf(Server server) {
  final url = server.serverId;
  if (isAbyssEmbed(url)) return _HostKind.abyss;
  if (fireplayerVideoId(url) != null) return _HostKind.fireplayer;
  // megaplay.buzz today; the family is matched by name, not by one domain.
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  if (host.split('.').any((part) => part.startsWith('megaplay'))) {
    return _HostKind.megaplay;
  }
  return _HostKind.other;
}

/// The server among [offered] that plays what [saved] played, for a saved
/// choice whose id and exact label are not offered any more.
///
/// The same language, on the same kind of host when several servers have it:
/// "Server 5 English" saved on one episode is "Server 3 English" on the next.
/// A saved bare "Server 1" (the multi-audio stream) matches only another bare
/// one. Null when the label says nothing to go on ("HD-9"), or the episode
/// has nothing in that language.
Server? _sameAudioServer(Server saved, List<Server> offered) {
  final language = serverLanguage(saved);
  final bare = _barePosition.hasMatch(saved.label);
  if (language.isEmpty && !bare) return null;

  // The label whatever the type says: a row stored by a build that wrote the
  // type differently is still that server.
  for (final s in offered) {
    if (s.label == saved.label) return s;
  }
  final same = [
    for (final s in offered)
      if (bare
          ? _barePosition.hasMatch(s.label)
          : serverLanguage(s) == language)
        s
  ];
  if (same.isEmpty) return null;
  final kind = _hostKindOf(saved);
  for (final s in same) {
    if (_hostKindOf(s) == kind) return s;
  }
  return same.first;
}

/// The text on a server's chip: on the page, in the native player's server
/// sheet and on the cast remote.
///
/// [group] is the list it came in ("Sub", "Dub", "Raw"). It goes in front of
/// a label that names no language ("Sub HD-1", "Dub HD-1"), where it is the
/// only cue to the audio. A label that names its language stands alone:
/// everything from the Hindi backend arrives in the dub list, and
/// "Dub Server 1 Japanese (Sub)" was a chip that contradicted itself.
String serverChipLabel(Server server, String group) {
  final label = server.label.trim();
  return _audioOf(server).known ? label : '$group $label';
}

/// The line under the server chips of an episode [noHindiAudioLineFor] finds
/// no Hindi on.
///
/// "Right now", not "not dubbed": the same list is what is left for a few
/// minutes when the Hindi host failed the backend's check and was hidden,
/// and the app cannot tell that from an episode the source has no Hindi for.
const noHindiAudioLine = 'No Hindi audio for this episode right now';

/// [noHindiAudioLine] when [info] has servers and none of them can play
/// Hindi; null otherwise.
///
/// Only for the Hindi catalogue ([hindiCatalogue]): a viewer there expects
/// Hindi, and an episode that started in Japanese without a word was filed as
/// broken. Only when EVERY server names a language the app knows and none is
/// Hindi (megaplay's Japanese (Sub) / English (Dub) pair). One server whose
/// language is not known -- above all the bare "Server 1", the multi-audio
/// stream -- and there is no line: it may well be Hindi.
///
/// Read from the labels, never from the host. Every Sub/Dub episode is
/// megaplay too.
String? noHindiAudioLineFor(EpisodeInfo info, {required bool hindiCatalogue}) {
  if (!hindiCatalogue) return null;
  final servers = [...info.subServers, ...info.dubServers, ...info.rawServers];
  if (servers.isEmpty) return null;
  for (final server in servers) {
    final audio = _audioOf(server);
    if (!audio.known || audio.word == 'hindi') return null;
  }
  return noHindiAudioLine;
}

/// Whether a tap on one of [info]'s server chips is a stopgap: a Hindi
/// title's episode with no Hindi to offer ([noHindiAudioLineFor]), so the tap
/// says what the viewer wants where there is none, not what they want
/// instead of it. Kept apart from the ordinary pick ([chooseServer]).
///
/// Never on the Sub/Dub catalogue.
bool isStopgapPick(EpisodeInfo info, {required bool hindiCatalogue}) =>
    noHindiAudioLineFor(info, hindiCatalogue: hindiCatalogue) != null;

// ── Audio: Sub or Dub ───────────────────────────────────────────────────────
//
// A Sub/Dub episode's audio is chosen by its server group, not by a track in
// the stream: each stream carries one language. Picking "Dub" therefore means
// moving to a dub server. These keep that a clear, named choice instead of a
// server label the viewer has to know to look for.

/// The two audio languages a Sub/Dub episode can offer.
enum SubDubAudio {
  sub('Japanese', 'SUB'),
  dub('English', 'DUB');

  const SubDubAudio(this.label, this.tag);

  /// The language, for the switch (`Japanese`).
  final String label;

  /// The short tag beside it (`SUB`).
  final String tag;
}

/// Whether the episode has both a sub and a dub server. Not asked of
/// `serverId`: a Sub/Dub server's stream is looked up when it is picked, so
/// the id is often still empty here, as it is for the server chips.
bool offersSubAndDub(EpisodeInfo info) =>
    info.subServers.isNotEmpty && info.dubServers.isNotEmpty;

/// Which audio [server] plays; null for a raw server or one not offered.
SubDubAudio? audioOf(EpisodeInfo info, Server server) {
  if (info.subServers.any((s) => s.id == server.id)) return SubDubAudio.sub;
  if (info.dubServers.any((s) => s.id == server.id)) return SubDubAudio.dub;
  return null;
}

/// The server to play for [want]: the one with [current]'s name when that
/// side has it (HD-2 sub -> HD-2 dub), else the first; never one in [dead]
/// (`serverId`s already failed for this episode). Null when none is left.
Server? serverForAudio(
  EpisodeInfo info,
  SubDubAudio want, {
  Server? current,
  Set<String> dead = const {},
}) {
  final group = want == SubDubAudio.sub ? info.subServers : info.dubServers;
  bool usable(Server s) =>
      s.serverId.isEmpty || !dead.contains(s.serverId);
  if (current != null) {
    for (final s in group) {
      if (s.label == current.label && usable(s)) return s;
    }
  }
  for (final s in group) {
    if (usable(s)) return s;
  }
  return null;
}
