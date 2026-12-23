import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';

/// Makes the `Obx` (or the getter read inside one) that calls it follow the
/// 18+ lock: the mode switch, and the set of titles known to be 18+.
///
/// [adultTitleLocked] reads the mode only for a title that is already known
/// to be 18+, and the known set is plain sets behind a revision counter. So
/// a list that held no 18+ title when it was built would never be built
/// again when one becomes known. Call this first, whatever the list holds.
void followAdultLock({AdultMode? mode, AdultTitles? titles}) {
  (mode ?? AdultMode.loaded)?.enabled.value;
  (titles ?? AdultTitles.loaded)?.revision.value;
}

/// What the viewer is shown of the titles they saved or watched: [all]
/// without the ones that are closed to them now (18+, with 18+ mode off).
///
/// The stored list is never touched: a hidden title is still saved, still
/// synced to the account, and is back the moment 18+ mode is on.
List<SmallAnimeDetail> titlesShown(
  Iterable<SmallAnimeDetail> all, {
  AdultMode? mode,
  AdultTitles? titles,
}) =>
    [
      for (final title in all)
        if (!adultTitleLocked(path: title.detailUrl, mode: mode, titles: titles))
          title,
    ];

/// What the viewer is shown of their downloads: [all] without the episodes
/// of a title that is closed to them now.
List<DownloadItem> downloadsShown(
  Iterable<DownloadItem> all, {
  bool Function(DownloadItem item) locked = downloadLocked,
}) =>
    [
      for (final item in all)
        if (!locked(item)) item,
    ];

/// Moves an entry of [all] the way the viewer dragged it in the list they
/// see, which is [all] without the entries [hidden] says are hidden.
///
/// [from] and [to] are positions in the shown list, [to] being where the
/// entry lands once it has been taken out (what a reorderable grid reports;
/// a ReorderableListView reports one more when `from < to`). The entry is put right before
/// the shown entry that follows it there, or right after the last shown
/// entry when it was dropped at the end, so the hidden entries keep their
/// places among the others. Returns false, and changes nothing, for a
/// position the shown list does not have.
bool reorderShown<T>(
  List<T> all,
  bool Function(T entry) hidden,
  int from,
  int to,
) {
  final shown = [
    for (var i = 0; i < all.length; i++)
      if (!hidden(all[i])) i,
  ];
  if (from < 0 || from >= shown.length) return false;
  if (to < 0 || to >= shown.length) return false;
  if (from == to) return true;

  final moved = all.removeAt(shown[from]);
  // The shown entries' places in [all], now that one has been taken out.
  final rest = [
    for (var i = 0; i < all.length; i++)
      if (!hidden(all[i])) i,
  ];
  final at = to < rest.length ? rest[to] : rest.last + 1;
  all.insert(at, moved);
  return true;
}
