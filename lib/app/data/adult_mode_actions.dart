import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';

/// GetStorage keys holding lists fetched from our backend, which were
/// filtered by whichever 18+ mode was on when they were fetched.
List<String> get kAdultFilteredCacheKeys =>
    HiAnimeHomeController.adultFilteredCacheKeys;

/// Records the viewer's 18+ choice and makes it visible without a restart.
///
/// With [answered] the choice also counts as the one-time question's answer.
/// Every later backend request carries the new mode at once (the interceptor
/// reads the in-memory flag). The cached lists are dropped so no later screen
/// paints titles from the old mode, and a live home re-pulls its shelves.
/// Screens opened after this (search, view-all, genre lists) build fresh
/// controllers and so fetch under the new mode anyway.
///
/// Returns whether the mode changed.
Future<bool> applyAdultMode(
  bool on, {
  bool answered = false,
  AdultMode? mode,
  GetStorage? box,
  HiAnimeHomeController? Function() home = builtHomeControllerOrNull,
}) async {
  final flag = mode ?? AdultMode.instance;
  final changed = flag.isOn != on;
  if (answered) {
    flag.answer(on);
  } else {
    flag.setEnabled(on);
  }
  if (!changed) return false;

  final storage = box ?? GetStorage();
  for (final key in kAdultFilteredCacheKeys) {
    await storage.remove(key);
  }
  await home()?.reloadForAdultModeChange(hideAdult: !on);
  return true;
}
