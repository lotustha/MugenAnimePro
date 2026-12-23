import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

/// Whether a title is known to be 18+: its own details said so ([isAdult]),
/// or its [path] (a detail path or a Sub/Dub id) is in the known set.
///
/// The set is read only if it has been loaded, so a place where storage was
/// never opened (a background isolate, a plain unit test) goes by [isAdult]
/// alone.
bool adultTitleKnown({
  bool isAdult = false,
  String path = '',
  AdultTitles? titles,
}) =>
    isAdult || ((titles ?? AdultTitles.loaded)?.isAdult(path) ?? false);

/// The one rule for what stays closed: a title known to be 18+, while 18+
/// mode is off. Every play, download, party and comment entry asks this.
///
/// The mode is looked at only for a title that is 18+, so an ordinary title
/// never touches the flag.
bool adultTitleLocked({
  bool isAdult = false,
  String path = '',
  AdultMode? mode,
  AdultTitles? titles,
}) {
  if (!adultTitleKnown(isAdult: isAdult, path: path, titles: titles)) {
    return false;
  }
  return !(mode ?? AdultMode.instance).isOn;
}

/// [adultTitleLocked] for a download: by the flag saved with it, or by its
/// title's path.
bool downloadLocked(
  DownloadItem item, {
  AdultMode? mode,
  AdultTitles? titles,
}) =>
    adultTitleLocked(
      isAdult: item.isAdult,
      path: item.animeDetailUrl,
      mode: mode,
      titles: titles,
    );

/// Thrown where a page is asked to move to a title that is closed to this
/// viewer (a watch party's host switching to an 18+ title), so the caller
/// can say that, and not "could not open".
class AdultTitleLocked implements Exception {
  const AdultTitleLocked(this.path);

  /// The detail path or id of the title that was refused.
  final String path;

  @override
  String toString() => 'AdultTitleLocked($path)';
}
