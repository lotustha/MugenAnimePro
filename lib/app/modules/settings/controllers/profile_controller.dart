import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';

import '../../../data/storage_service_provider.dart';

/// Counts that live only in the database.
///
/// The device already knows its favourites and history, but has never been told
/// how much this account has rated or said — those rows exist only server-side.
class ProfileStats {
  final int ratings;
  final int comments;
  const ProfileStats({this.ratings = 0, this.comments = 0});
}

/// Backs the profile page: identity, counts, and the destructive actions.
class ProfileController extends GetxController {
  final LocalStorageService _storage = Get.find<LocalStorageService>();

  final stats = const ProfileStats().obs;
  final loadingStats = true.obs;
  final busy = false.obs;

  /// Bumped to force the header to rebuild after a Firebase profile edit.
  /// FirebaseAuth.currentUser is not reactive, so nothing else would notice.
  final profileRevision = 0.obs;

  User? get user => FirebaseAuth.instance.currentUser;
  // Never the email address: this string is shown next to every comment this
  // account posts.
  String get displayName => ownViewerName(user?.displayName);

  String? get photoUrl => user?.photoURL;
  String? get email => user?.email;
  String? get uid => user?.uid;

  // The numbers of the lists as they are shown: a title the 18+ lock hides
  // from My List and History is not counted here either.
  int get favouriteCount => _storage.shownAnimeList.length;
  int get historyCount => _storage.shownWatchedHistory.length;

  @override
  void onInit() {
    super.onInit();
    loadStats();
  }

  Future<void> loadStats() async {
    final id = uid;
    final client = _storage.dio;
    if (id == null || client == null) {
      loadingStats.value = false;
      return;
    }
    try {
      final response = await client.get('/user/stats?uid=$id');
      final data = response.data;
      if (data is Map && data['status'] == 'success') {
        stats.value = ProfileStats(
          ratings: int.tryParse('${data['ratings']}') ?? 0,
          comments: int.tryParse('${data['comments']}') ?? 0,
        );
      }
    } catch (e) {
      // A profile page that fails to load two numbers should still show the
      // rest of itself.
      debugPrint('[profile] stats failed: $e');
    } finally {
      loadingStats.value = false;
    }
  }

  /// Renames the account. Returns an error message, or null on success.
  Future<String?> updateName(String raw) async {
    final name = raw.trim();
    if (name.isEmpty) return 'Enter a name.';
    if (name.length > 40) return 'Names are limited to 40 characters.';
    if (name.contains('@')) {
      // Blocked outright rather than silently rewritten: an email-shaped name
      // would be published beside every comment, and someone typing one has
      // almost certainly misunderstood the field.
      return 'A name cannot contain @.';
    }
    final u = user;
    if (u == null) return 'Sign in first.';

    busy.value = true;
    try {
      await u.updateDisplayName(name);
      await u.reload();
      profileRevision.value++;
      // Existing comments keep the name they were posted under. Rewriting
      // history would let someone rename their way out of what they said.
      return null;
    } catch (e) {
      debugPrint('[profile] rename failed: $e');
      return 'Could not save that name. Try again.';
    } finally {
      busy.value = false;
    }
  }

  /// Stores the chosen built-in avatar.
  Future<bool> updateAvatar(int paletteIndex) async {
    final u = user;
    if (u == null) return false;
    busy.value = true;
    try {
      await u.updatePhotoURL('avatar:$paletteIndex');
      await u.reload();
      profileRevision.value++;
      return true;
    } catch (e) {
      debugPrint('[profile] avatar failed: $e');
      return false;
    } finally {
      busy.value = false;
    }
  }

  /// Clears watch history, locally and on the server.
  ///
  /// The server copy has to go too, or the next sync pulls it straight back and
  /// the button looks broken.
  Future<void> clearHistory() async {
    _storage.myWatchedHistoryList.clear();
    _storage.setMyWatchedAnimeHistoryList(const []);
    // Continue watching on Home too, or the latest title stays there.
    if (Get.isRegistered<GlobalSettingsProvider>()) {
      Get.find<GlobalSettingsProvider>().clearContinueWatching();
    }
    await _storage.pushSettingsToServer();
  }

  /// Clears the favourites list, locally and on the server.
  Future<void> clearFavourites() async {
    _storage.myAnimeList.clear();
    _storage.setMyAnimeList(const []);
    await _storage.pushSettingsToServer();
  }
}
