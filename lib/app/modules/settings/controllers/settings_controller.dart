import 'package:package_info_plus/package_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/app_settings.dart';

import '../../../data/auth_service_provider.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

class SettingsController extends GetxController {
  final GlobalSettingsProvider globalSettingsProvider =
      Get.find<GlobalSettingsProvider>();
  late Rx<AppSettings> appSettings;
  final NotificationService notificationService =
      Get.find<NotificationService>();
  final AuthServiceProvider authServiceProvider =
      Get.find<AuthServiceProvider>();

  /// The running build's version, read from the package rather than typed in.
  ///
  /// This was the literal string '5.0.1' in the view while the app shipped
  /// 14.9.1 — a hardcoded version does not get bumped with the release, so the
  /// one screen a user checks before reporting a bug told them the wrong build.
  final appVersion = ''.obs;

  Future<void> _loadAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    appVersion.value = '${info.version} (${info.buildNumber})';
  }

  @override
  void onInit() {
    super.onInit();
    _loadAppVersion();
    appSettings = globalSettingsProvider.kGlobalAppSettings;
  }

  void updateSettings(void Function(AppSettings?) updateFn) {
    appSettings.update(updateFn);
    globalSettingsProvider.kGlobalAppSettings.value = appSettings.value;
    globalSettingsProvider.saveAppSettings();
  }

  void toggleExternalServer(bool value) => updateSettings(
      (settings) => settings?.general.forcedExternalServer = value);

  void toggle18PlusContent(bool value) =>
      updateSettings((settings) => settings?.general.show18PlusContent = value);

  void setPlayer(PlayerPreference value) =>
      updateSettings((settings) => settings?.general.player = value);

  void changeLanguage(String language) =>
      updateSettings((settings) => settings?.general.language = language);

  void toggleEpisodeAlerts(bool value) => updateSettings((settings) {
        settings?.notifications.newEpisodeAlerts = value;
        notificationService.newEpisodeAlerts(value);
      });

  void toggleAnimeRecommendations(bool value) => updateSettings(
      (settings) => settings?.notifications.animeRecommendations = value);

  // Replies and likes are targeted sends, so there is no topic to leave — the
  // flag is all there is, read when the push arrives (and, once the app starts
  // sending appSettings, by the server before it sends at all).
  void toggleCommentReplies(bool value) => updateSettings(
      (settings) => settings?.notifications.commentReplies = value);

  void toggleCommentLikes(bool value) => updateSettings(
      (settings) => settings?.notifications.commentLikes = value);

  /// Unlike the two above, this one has to move subscriptions: the favourites
  /// broadcast is a topic send, so leaving the topic is what actually stops
  /// the traffic — the flag alone would only hide messages the device is still
  /// paying to receive.
  void toggleCommentsOnFavourites(bool value) => updateSettings((settings) {
        settings?.notifications.commentsOnFavourites = value;
        notificationService.commentsOnFavourites(
          value,
          favouriteDetailUrls: Get.find<LocalStorageService>()
              .myAnimeList
              .map((a) => a.detailUrl)
              .toList(),
        );
      });

  void toggleCache(bool value) =>
      updateSettings((settings) => settings?.advanced.cacheEnabled = value);

  void toggleReportIssues(bool value) =>
      updateSettings((settings) => settings?.advanced.reportIssues = value);

  void toggleWatchHistory(bool value) => updateSettings(
      (settings) => settings?.advanced.watchHistoryEnabled = value);

  void clearCache() =>
      updateSettings((settings) => settings?.advanced.cacheEnabled = false);

  /// Deletes the account: the Firebase user first, then our row, then the
  /// device.
  ///
  /// The Firebase delete is the sensitive step and it used to run un-awaited
  /// *after* the backend row was gone -- so `requires-recent-login` (which
  /// Firebase raises once a session is more than a few minutes old) escaped the
  /// try/catch as an unhandled async error, 50 users a week, while the flow
  /// carried on to wipe the device and sign out. Those users saw "Account
  /// Deleted" and still have a Firebase account. Now: re-authenticate with
  /// Google when Firebase asks (the native picker, no typing), retry once, and
  /// only touch the backend and the device once Firebase has actually let go.
  Future<void> deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      AppNotice.show(title: 'Not signed in', message: 'Sign in first.');
      return;
    }
    try {
      try {
        await user.delete();
      } on FirebaseAuthException catch (e) {
        if (e.code != 'requires-recent-login') rethrow;
        if (!await _reauthenticate(user)) {
          AppNotice.show(
            title: 'Re-authentication Required',
            message:
                'For your security, please log out and log back in before deleting your account.',
            duration: const Duration(seconds: 5),
          );
          return;
        }
        await user.delete();
      }
      LocalStorageService storageService = Get.find<LocalStorageService>();
      var response = await storageService.deleteUser();
      AppNotice.show(
        title: 'Account Deleted',
        message:
            '${response?.data?['message'] ?? 'Your account has been removed.'}',
      );
      storageService.eraseAll();
      authServiceProvider.signOut();
      Get.back(); // Close the dialog
    } on FirebaseAuthException catch (e) {
      AppNotice.show(
        title: 'Error',
        message: 'Failed to delete account: ${e.message}',
      );
    } catch (e) {
      AppNotice.show(
        title: 'An Error Occurred',
        message: 'Could not delete account. Please try again.',
      );
    }
  }

  /// Fresh credentials for a sensitive operation. Google accounts get the
  /// native picker; password accounts have nothing we can replay, so the
  /// caller falls back to asking for a sign-out/sign-in.
  Future<bool> _reauthenticate(User user) async {
    final providers = user.providerData.map((p) => p.providerId).toSet();
    if (!providers.contains('google.com')) return false;
    try {
      await user.reauthenticateWithProvider(GoogleAuthProvider());
      return true;
    } on FirebaseAuthException {
      return false;
    }
  }
}
