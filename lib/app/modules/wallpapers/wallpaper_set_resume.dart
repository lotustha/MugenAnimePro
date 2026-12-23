import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/wallpaper_files.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// What the home shell does once, on its first frame, about wallpapers.
///
/// Android 12 and later may restart the app when the wallpaper changes, so
/// the preview that set one never gets to say that it worked. It left a
/// marker in [box] ([WallpaperSetMarker]); when a fresh one is there, this
/// goes back to the Wallpapers tab ([show]) and says `Wallpaper set`. With
/// that tab switched off [show] answers false, and the notice still shows.
///
/// Then, always, the wallpaper temp folders are emptied ([WallpaperFiles.sweep],
/// not waited for): a process that dies in the middle of a Save or a Share
/// skips the `finally` that deletes its copy. Set makes no copy.
///
/// Never throws.
void resumeAfterWallpaperSet({
  required GetStorage box,
  required bool Function(HomeTab) show,
  WallpaperFiles? files,
  DateTime? now,
}) {
  try {
    final t = WallpaperSetMarker.take(box, now: now);
    if (t != null) {
      try {
        show(HomeTab.wallpapers);
      } catch (_) {
        // No shell to switch: the notice is still true.
      }
      AppNotice.show(
        title: 'Wallpaper set',
        message: wallpaperSetNoticeBody(t),
        icon: Icons.check_circle_outline_rounded,
      );
    }
  } catch (_) {
    // A box that cannot be read, or no overlay yet: nothing to say.
  }
  try {
    unawaited((files ?? WallpaperFiles()).sweep().catchError((Object _) {}));
  } catch (_) {
    // The next start tries again.
  }
}
