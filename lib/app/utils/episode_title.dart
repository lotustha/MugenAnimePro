import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';

final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _leadingSeparators = RegExp(r'^[\s:\-–—·|]+');

/// The title an episode row shows.
///
/// Some catalogues title every episode "`show name` `n`", which repeats the
/// show on every row and cuts the distinguishing number off (spec bug 4). The
/// show name is stripped only when it is a whole-word prefix — "OnePiece
/// Special" under a show called "One" is left alone — and what remains is the
/// episode's real title, or `Episode n` when only the number was left.
String episodeDisplayTitle(Episode ep, {required String showTitle}) {
  var raw = ep.title?.trim() ?? '';
  final show = showTitle.trim();

  // Strip the show name when it is a whole-word prefix.
  if (show.isNotEmpty &&
      raw.toLowerCase().startsWith(show.toLowerCase()) &&
      !(raw.length > show.length && _wordChar.hasMatch(raw[show.length]))) {
    raw = raw.substring(show.length).replaceFirst(_leadingSeparators, '');
  }

  // A season/episode code ("1x5", "S01E05", "Ep 5", "Episode 5") says only
  // the number: drop it, keeping any real title that follows it.
  int? codeNumber;
  final code = _episodeCode.firstMatch(raw);
  if (code != null) {
    codeNumber =
        int.tryParse(code.group(1) ?? code.group(2) ?? code.group(3) ?? '');
    raw = raw.substring(code.end).replaceFirst(_leadingSeparators, '');
  }

  final order = ep.order ?? codeNumber;
  final fallback = order == null ? 'Episode' : 'Episode $order';
  if (raw.isEmpty || (order != null && raw == '$order')) return fallback;
  return raw;
}

/// `1x5`, `S1E5`, `S01 - E05`, `Ep 5`, `EP05`, `Episode 5`, `episode-5` at the
/// start of a title, followed by the end or a separator (so "2x Speed" and
/// "Episode 5th" are not codes). Groups 1–3 hold the episode number.
final _episodeCode = RegExp(
  r'^(?:s?\d+\s*[x×]\s*(\d+)|s\d+\s*[-–—:]?\s*e(?:p(?:isode)?)?\s*[-.]?\s*(\d+)|'
  r'e(?:p(?:isode)?)?\s*[-.]?\s*(\d+))(?=$|[\s:\-–—·|])',
  caseSensitive: false,
);

/// `S1  ·  E1  ·  Nora Inu` for the now-playing block.
///
/// The season part is shown only when a label is given (the caller passes one
/// only when the show has more than one season); the episode title only when
/// it says more than `Episode n`. Empty when nothing is playing.
String nowPlayingLine({
  String? seasonLabel,
  Episode? episode,
  required String showTitle,
}) {
  if (episode == null) return '';
  final parts = <String>[];
  final season = seasonLabel?.trim() ?? '';
  if (season.isNotEmpty) {
    parts.add(RegExp(r'^\d+$').hasMatch(season) ? 'S$season' : season);
  }
  final order = episode.order;
  if (order != null) parts.add('E$order');
  final title = episodeDisplayTitle(episode, showTitle: showTitle);
  final plain = order == null ? 'Episode' : 'Episode $order';
  if (title != plain) parts.add(title);
  return parts.join(kMetaSeparator);
}
