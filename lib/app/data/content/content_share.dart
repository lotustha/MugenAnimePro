import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';

// What the News and Wallpapers tabs put in a share sheet.

/// The app's Play Store page: the one link of ours that a shared item can
/// carry (the site has no page for an article).
const kPlayStoreUrl =
    'https://play.google.com/store/apps/details?id=com.surajanime.watch';

/// The text shared for a news article: its title, the source's address when
/// the article names one, and where to get the app.
String newsShareText({required String title, String? sourceUrl}) =>
    sourceUrl != null
        ? '$title\n$sourceUrl\n\nShared from $kAppName\n$kPlayStoreUrl'
        : '$title\n\nRead it on $kAppName\n$kPlayStoreUrl';

/// The text shared with a wallpaper's file: the app's name, the page the
/// picture came from when that is known, and where to get the app.
String wallpaperShareText(Wallpaper w) {
  final source = wallpaperSource(w);
  return source != null
      ? 'Wallpaper from $kAppName\nSource: ${source.url}\n$kPlayStoreUrl'
      : 'Wallpaper from $kAppName\n$kPlayStoreUrl';
}
