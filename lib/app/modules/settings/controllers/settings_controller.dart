import 'package:package_info_plus/package_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/utils/account_deletion.dart';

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

  /// Deletes the account: a fresh ID token, then our row (the backend checks
  /// that token), then the Firebase user, then the device.
  ///
  /// The order is [runAccountDeletion]'s. The Firebase user used to go first,
  /// which left the backend nothing to verify the request with. A stale
  /// sign-in is renewed (Google re-sign-in) before anything is deleted, and
  /// `requires-recent-login` on the final step still gets one re-sign-in and a
  /// retry. If the backend fails, the Firebase account is kept and the user
  /// is told; nothing on the device is touched. True once the data is gone.
  Future<bool> deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    final storageService = Get.find<LocalStorageService>();
    final outcome = await runAccountDeletion(
      signedIn: user != null,
      freshIdToken: () async {
        final result = await user!.getIdTokenResult(true);
        final token = result.token;
        if (token == null || token.isEmpty) {
          throw StateError('No ID token');
        }
        return FreshIdToken(token, authTime: result.authTime);
      },
      reauthenticate: () => _reauthenticate(user!),
      deleteOnBackend: (token) => storageService.deleteUser(idToken: token),
      deleteFirebaseUser: () => user!.delete(),
      isRecentLoginError: (e) =>
          e is FirebaseAuthException && e.code == 'requires-recent-login',
      errorMessage: (e) => e is FirebaseAuthException ? e.message : null,
    );
    _announce(outcome);
    if (outcome.backendDataGone) {
      storageService.eraseAll();
      authServiceProvider.signOut();
    }
    return outcome.deleted;
  }

  void _announce(AccountDeletionOutcome outcome) {
    switch (outcome.status) {
      case AccountDeletionStatus.deleted:
        AppNotice.show(
          title: 'Account Deleted',
          message: outcome.message ?? 'Your account has been removed.',
          icon: Icons.check_circle_rounded,
        );
      case AccountDeletionStatus.notSignedIn:
        AppNotice.show(title: 'Not signed in', message: 'Sign in first.');
      case AccountDeletionStatus.reauthRequired:
        AppNotice.show(
          title: 'Re-authentication Required',
          message: 'For your security, please log out and log back in '
              'before deleting your account. Nothing was deleted.',
          duration: const Duration(seconds: 5),
        );
      case AccountDeletionStatus.tokenFailed:
        AppNotice.show(
          title: 'Account not deleted',
          message: 'Could not confirm your sign-in. Check your connection '
              'and try again. Nothing was deleted.',
          icon: Icons.cloud_off_rounded,
          duration: const Duration(seconds: 5),
        );
      case AccountDeletionStatus.backendFailed:
        AppNotice.show(
          title: 'Account not deleted',
          message: '${outcome.message ?? 'The server could not delete your '
              'data right now.'} Nothing was deleted; please try again.',
          icon: Icons.error_outline_rounded,
          duration: const Duration(seconds: 6),
        );
      case AccountDeletionStatus.signInNotDeleted:
        AppNotice.show(
          title: 'Almost done',
          message: 'Your data was deleted, but your sign-in could not be '
              'removed. Sign in again and delete your account once more '
              'to finish.',
          duration: const Duration(seconds: 7),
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
