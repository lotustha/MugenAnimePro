import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/hi_anime_notification.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart'
    show AnimeDetailArguments, AnimeDetailController, DetailCommentsIntent;
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart'
    show kMangaOpenCommentsArg;
import 'package:suraj_anime/app/modules/manga_detail/views/manga_comments_sheet.dart'
    show openMangaReplyThread;
import 'package:suraj_anime/app/data/mugen_api_service.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/widget/in_app_overlay.dart';

// No `onBackgroundMessage` handler, deliberately.
//
// There used to be one, and registering it is what made FCM deliveries an ANR
// source: flutter_firebase_messaging starts a second Dart isolate and a
// background FlutterEngine for every push, and the handler then ran a full
// `Firebase.initializeApp()` and a `GetStorage.init()` (which reads the whole
// box off disk) before returning having done nothing at all. It displayed no
// notification -- FCM notification payloads are rendered by the system
// regardless of what Dart does -- so its only observable effect was a print.
//
// All of that ran on the broadcast receiver's clock. NooN's Play vitals for
// 2026-09-13..19 counted 150 users across two `c2dm.intent.RECEIVE` ANR
// clusters, with dumps showing an idle main thread and no app frames: a
// process still starting up when the receiver timed out. Suraj ships the same
// code, so it would have inherited the same bill.
//
// If background work is ever genuinely needed here, it must be cheap enough
// for a broadcast receiver -- and `Firebase.initializeApp()` on a cold isolate
// already is not.

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse notificationResponse) {
  print('Local notification tapped: ${notificationResponse.payload}');
  if (notificationResponse.payload == null) return;
  try {
    final Map<String, dynamic> data = jsonDecode(notificationResponse.payload!);
    _routeFromData(data);
  } catch (e) {
    print("❌ Error handling local notification tap: $e");
  }
}

/// Route from a notification that launched the app from cold, deferred until
/// the navigator exists.
///
/// `getInitialMessage()` resolves during `Get.put(NotificationService())`,
/// which runs *before* `runApp()` — so routing straight away had no navigator
/// to push onto. Even when the race landed late, `SplashController`'s
/// `Get.offAllNamed(next, predicate: (_) => false)` cleared the stack again.
/// So the tap is parked here and replayed by [NotificationService.flushLaunchRoute]
/// once the home screen is up.
Map<String, dynamic>? _pendingLaunchRoute;

void _routeFromData(Map<String, dynamic> data) {
  final type = data['type'] ?? '';
  // 'post' and 'wallpaper' pushes are ignored on purpose. The News and
  // Wallpapers tabs came back on 2026-12-03, but without pushes: their topics
  // are still unsubscribed at startup.
  if (type == 'comment_reply' ||
      type == 'comment_activity' ||
      // Tolerated, not required: the like push's own type was left undecided
      // in the design. An unknown type falls through to the detail page with
      // no thread, which is the one outcome worth spending a clause to avoid.
      type == 'comment_like') {
    // Checked again on the tap, not only on delivery: a tray notification
    // outlives the sign-out that should have stopped it, and a broadcast that
    // arrived before the app could drop it is still sitting there.
    if (_isOwnMessage(data)) return;
    final mangaSlug = mangaSlugFromPush(data);
    if (mangaSlug != null) {
      _openMangaTarget(mangaSlug, data, openSheet: type == 'comment_reply');
      return;
    }
    _openCommentTarget(data, openSheet: type == 'comment_reply');
  } else if (mangaSlugFromPush(data) case final slug?) {
    // A new-chapter alert: never an anime, whatever its `title` says.
    _openMangaTarget(slug, data, openSheet: false);
  } else {
    final anime = _animeFromData(data);
    if (anime != null) {
      Get.to(() => AnimeDetailView(),
          binding: AnimeDetailBinding(), arguments: anime);
    }
  }
}

/// Builds the anime to open from a new-episode notification.
///
/// Accepts either the nested shape (`anime` holding a JSON string) or a flat
/// payload with the fields at the top level, so a sender that doesn't wrap the
/// object still opens the detail page instead of doing nothing.
SmallAnimeDetail? _animeFromData(Map<String, dynamic> data) {
  try {
    final raw = data['anime'];
    if (raw != null) {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      final anime = HiAnimeResultNotification.fromJson(
          Map<String, dynamic>.from(decoded));
      return SmallAnimeDetail(
        title: anime.title,
        imageUrl: anime.imageUrl,
        detailUrl: anime.detailUrl,
        subCount: anime.subCount,
      );
    }

    final detailUrl = (data['detailUrl'] ?? data['link'] ?? '').toString();
    final title = (data['title'] ?? '').toString();
    if (detailUrl.isEmpty && title.isEmpty) return null;
    return SmallAnimeDetail(
      title: title,
      imageUrl: (data['imageUrl'] ?? data['image'] ?? '').toString(),
      detailUrl: detailUrl,
      subCount: int.tryParse('${data['subCount'] ?? 0}') ?? 0,
    );
  } catch (e) {
    debugPrint('Could not build anime from notification payload: $e');
    return null;
  }
}

/// Opens what a comment notification is about.
///
/// The detail page for an episode target too, not the player: the player needs
/// the season list, which means a blocking details fetch behind a spinner —
/// landing, on a cold start, in the same frame as the splash clearing the
/// stack. The thread still carries the episode's own `targetId`, so the thread
/// the notification promised is the thread that opens either way.
///
/// The thread is not opened from here. A push says nothing about whether its
/// title is 18+, so the page is handed the thread as its route arguments
/// ([commentPushDetailArguments]) and opens it itself, once its details have
/// said the title is not closed to this viewer. A closed title is its locked
/// page and nothing more; nothing here asks for the phone's lock. A title's
/// page that is already the page on screen is handed the thread directly
/// ([handCommentPushToOpenDetailPage]): no second copy of it can be pushed.
void _openCommentTarget(Map<String, dynamic> data, {required bool openSheet}) {
  final anime = _animeFromData(data);
  if (anime == null) return;
  final arguments =
      commentPushDetailArguments(anime, data, openSheet: openSheet);
  if (handCommentPushToOpenDetailPage(arguments)) return;
  Get.to(() => const AnimeDetailView(),
      binding: AnimeDetailBinding(), arguments: arguments);
}

/// The detail page's route arguments for a comment push about [anime]: the
/// title alone, or (for a reply, [openSheet]) the title with the thread the
/// page is to open when it may. The thread is the push's own target, else
/// the title's.
Object commentPushDetailArguments(
  SmallAnimeDetail anime,
  Map<String, dynamic> data, {
  required bool openSheet,
}) {
  if (!openSheet) return anime;
  final targetId = (data['targetId'] ?? anime.detailUrl).toString();
  if (targetId.isEmpty) return anime;
  return AnimeDetailArguments(
    anime,
    openComments: DetailCommentsIntent(
      targetType: (data['targetType'] ?? 'anime').toString(),
      targetId: targetId,
      title: anime.title,
    ),
  );
}

/// The route name GetX gives a detail page pushed with `Get.to`.
const String kDetailPageRoute = '/AnimeDetailView';

/// A reply's thread, when a title's page is already the page on screen.
///
/// `Get.to` does not push a second copy of the route that is current, so
/// the page that would have opened the thread is never built. The thread is
/// handed to the page that is there instead: its controller checks the
/// thread's own title first and opens it over that page only if the title
/// is not closed to this viewer. True when it was handed over.
///
/// [currentRoute] and [controller] replace the app's own (tests).
bool handCommentPushToOpenDetailPage(
  Object arguments, {
  String? currentRoute,
  AnimeDetailController? Function()? controller,
}) {
  if (arguments is! AnimeDetailArguments) return false;
  final intent = arguments.openComments;
  if (intent == null) return false;
  if ((currentRoute ?? Get.currentRoute) != kDetailPageRoute) return false;
  final open = controller != null ? controller() : _liveDetailController();
  if (open == null) return false;
  open.openCommentsWhenAllowed(intent, of: arguments.anime);
  return true;
}

/// The detail controller that exists right now, or null; this never builds
/// one (a registration left behind by a closed page would).
AnimeDetailController? _liveDetailController() =>
    Get.isRegistered<AnimeDetailController>() &&
            !Get.isPrepared<AnimeDetailController>()
        ? Get.find<AnimeDetailController>()
        : null;

/// The manga title a push is about, or null for anything else.
///
/// Comment reply/like pushes on a manga thread carry `targetType: 'manga'`
/// with the slug as `targetId` (and as `detailUrl`, since a manga has no
/// series link); new-chapter alerts (`type: 'manga_chapter'`, from
/// manga_user.php) carry it as `slug`.
String? mangaSlugFromPush(Map<String, dynamic> data) {
  String? nonEmpty(Object? v) {
    final s = (v ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  if (data['type'] == 'manga_chapter') return nonEmpty(data['slug']);
  if (data['targetType'] != 'manga') return null;
  return nonEmpty(data['targetId']) ?? nonEmpty(data['detailUrl']);
}

/// Opens a manga detail from a push. For a reply its comment thread is asked
/// for in the route arguments ([mangaPushDetailArguments]) and opened by the
/// page itself, once the title has loaded and is not closed to this viewer;
/// see [_openCommentTarget]. With a manga's page already on screen the
/// thread is opened over it instead ([handMangaReplyToOpenDetailPage]).
void _openMangaTarget(String slug, Map<String, dynamic> data,
    {required bool openSheet}) {
  if (openSheet &&
      handMangaReplyToOpenDetailPage(slug,
          title: (data['title'] ?? '').toString())) {
    return;
  }
  Get.toNamed(Routes.MANGA_DETAIL,
      arguments: mangaPushDetailArguments(slug, openSheet: openSheet));
}

/// A reply's manga thread, when a manga's page is already the page on
/// screen.
///
/// `Get.toNamed` does not push a second copy of the route that is current,
/// so the page that would have opened the thread is never built. The thread
/// of [slug] is opened over the page that is there instead, once its title
/// is known not to be closed to this viewer ([openMangaReplyThread]). True
/// when the reply was taken care of here.
///
/// [currentRoute] replaces the app's own (tests).
bool handMangaReplyToOpenDetailPage(
  String slug, {
  required String title,
  String? currentRoute,
}) {
  if ((currentRoute ?? Get.currentRoute) != Routes.MANGA_DETAIL) return false;
  unawaited(openMangaReplyThread(slug: slug, title: title));
  return true;
}

/// The manga detail's route arguments for a push about [slug]: the bare
/// slug, or (for a reply, [openSheet]) a map that also asks for the thread
/// (the page reads it back with `mangaDetailOpensComments`).
Object mangaPushDetailArguments(String slug, {required bool openSheet}) =>
    openSheet ? {'slug': slug, kMangaOpenCommentsArg: true} : slug;

/// The uid whose `user_<uid>` topic this device currently holds.
///
/// Persisted rather than read back from FirebaseAuth, because the unsubscribe
/// has to name the uid that is being signed *out* — and by the time any auth
/// listener sees the change, that uid is already gone. See [NotificationService.unbindAccount].
const String _boundUidKey = 'fcm_user_topic_uid';

/// Drops a push this device caused itself.
///
/// A topic send cannot exclude its own author — FCM fans out to every
/// subscriber — so a comment broadcast comes straight back to the person who
/// just posted. `authorUid` in the payload exists for this one check.
///
/// Note this can only work for messages sent **data-only**: Android renders a
/// message carrying a `notification` block itself, before any Dart runs.
bool _isOwnMessage(Map<String, dynamic> data) {
  try {
    final author = (data['authorUid'] ?? '').toString();
    if (author.isEmpty) return false;
    final bound = GetStorage().read(_boundUidKey);
    return bound is String && bound == author;
  } catch (_) {
    // Storage unavailable (background isolate that failed to init): showing a
    // notification twice is better than swallowing everyone's.
    return false;
  }
}

/// The one topic-name sanitiser.
///
/// `{title}_hindi` episode topics have gone through exactly this expression in
/// `LocalStorageService.sanitizedTopic` since the first release; comment topics
/// reuse it instead of growing a second copy that can drift. A publisher and a
/// subscriber whose names differ by one character deliver to nobody, and
/// nothing anywhere reports it.
String sanitizedTopicName(String topic) =>
    topic.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_');

/// `/series/one-piece/` -> `comments_one_piece_hindi`.
///
/// Keyed on the series slug rather than the title, because the server only
/// reliably holds the path: its cached title can be missing altogether, and a
/// difference in casing or punctuation would address a topic nobody is
/// subscribed to — silently. `index.php`'s topic builder must take the same
/// last path segment, or the two sides never meet.
///
/// Null when there is no segment to key on, so callers skip rather than
/// subscribing every device to one shared `comments__hindi`.
String? commentTopicForSlug(String detailUrl) {
  final segments =
      detailUrl.split('/').where((s) => s.trim().isNotEmpty).toList();
  if (segments.isEmpty) return null;
  final slug = sanitizedTopicName(segments.last);
  if (slug.replaceAll('_', '').isEmpty) return null;
  return 'comments_${slug}_hindi';
}

/// The account's private topic, carrying replies and likes.
String userTopicFor(String uid) => 'user_$uid';

class NotificationService extends GetxController {
  static final FirebaseMessaging _firebaseMessaging =
      FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  // In-app overlay state
  static OverlayState? _overlay;
  static OverlayEntry? _inAppEntry;

  static void setOverlay(OverlayState overlay) => _overlay = overlay;

  RxString fcmToken = ''.obs;
  final GlobalSettingsProvider globalSettingsProvider =
      Get.find<GlobalSettingsProvider>();

  /// Fired for a `party_<id>` FCM nudge — a data-only heads-up that a watch
  /// party has new activity ('chat', 'membership', 'ended'...). Set by
  /// whatever screen is showing a party so it can re-poll immediately
  /// instead of waiting out the poll interval; never drives UI on its own.
  void Function(int partyId, String kind)? onPartyNudge;

  @override
  void onInit() {
    _initializeNotifications();
    super.onInit();
  }

  void _initializeNotifications() async {
    // Every step here talks to Play Services and can fail on a device that has
    // none. None of it may escape: this runs from onInit with nobody awaiting
    // it, so a throw becomes an unhandled async error -- a fatal crash -- and
    // it also skipped every topic subscribe below, silently leaving those users
    // with no notifications at all.
    try {
      await init();
    } catch (e) {
      print("❌ Notification init failed: $e");
    }

    fcmToken.value = await getToken() ?? '';
    if (fcmToken.value.isNotEmpty) {
      _registerTokenWithMugen(fcmToken.value);
    }
    _firebaseMessaging.onTokenRefresh.listen(
      _registerTokenWithMugen,
      onError: (e) => print("❌ FCM token refresh failed: $e"),
    );

    // One-time opt-out migration. Existing installs saved newEpisodeAlerts=false
    // (the old default), which unsubscribed them from `all_hindi` at every launch
    // — so they never received new-episode notifications. Flip them ON once here;
    // users can still turn it off in Settings afterwards.
    final box = GetStorage();
    if (box.read('ne_alerts_migrated_v2') != true) {
      globalSettingsProvider
          .kGlobalAppSettings.value.notifications.newEpisodeAlerts = true;
      globalSettingsProvider.saveAppSettings();
      box.write('ne_alerts_migrated_v2', true);
    }

    newEpisodeAlerts(globalSettingsProvider
        .kGlobalAppSettings.value.notifications.newEpisodeAlerts);
    subscribeToTopic("latest_hindi_release");
    // The News and Wallpapers tabs came back on 2026-12-03 without pushes:
    // the new_posts and new_wallpapers topics stay off on purpose, so drop
    // the installs that were subscribed by the old tabs.
    unsubscribeFromTopic("new_posts");
    unsubscribeFromTopic("new_wallpapers");
    subscribeToTopic("inapp_com_mugenstream_pro");

    // Opportunistic, so an install that was already signed in when this
    // shipped picks its topic up on the next launch instead of waiting for a
    // sign-in that may never come again. Repeat subscribes cost nothing.
    // Deliberately one-way: a currentUser that is momentarily null during
    // startup must not unsubscribe a signed-in account — sign-out is the only
    // thing allowed to do that.
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      bindAccount(uid);
    }
    print("📲 FCM Token: ${fcmToken.value}");
  }

  void _registerTokenWithMugen(String token) async {
    try {
      Get.find<MugenApiService>().registerFcmToken(token);
    } catch (_) {
      // MugenApiService not yet registered — token will register on next refresh
    }
  }

  /// The all-episode alerts setting as last applied.
  bool _episodeAlerts = true;

  /// Whether the device was last put on `all_hindi` (null: not yet this
  /// launch, so the first apply always talks to FCM, as before).
  bool? _allHindiApplied;
  Worker? _languageWorker;

  void newEpisodeAlerts(bool value) {
    _episodeAlerts = value;
    _applyAllHindiTopic();
    // The Hindi switch moves the topic too: Hindi off leaves it, Hindi on
    // takes it back (when alerts are on). Title topics are not touched.
    _languageWorker ??= ever<int>(
        PreferredLanguage.instance.changes, (_) => _applyAllHindiTopic());
  }

  void _applyAllHindiTopic() {
    final want = wantsAllHindiTopic(
        newEpisodeAlerts: _episodeAlerts,
        showHindi: PreferredLanguage.instance.showHindi);
    if (want == _allHindiApplied) return;
    _allHindiApplied = want;
    if (want) {
      subscribeToTopic(kAllHindiTopic);
    } else {
      unsubscribeFromTopic(kAllHindiTopic);
    }
  }

  @override
  void onClose() {
    _languageWorker?.dispose();
    super.onClose();
  }

  /// Takes the account's private topic, which carries replies and likes.
  ///
  /// The uid is written down as well as subscribed, because [unbindAccount]
  /// has to unsubscribe the account that is *leaving* — and an auth listener
  /// only ever sees a null user, with the uid already gone. Persisting it also
  /// survives a sign-out the OS kills halfway through.
  Future<void> bindAccount(String uid) async {
    if (uid.isEmpty) return;
    final box = GetStorage();
    final previous = box.read(_boundUidKey);
    // An account switch with no clean sign-out in between still has to drop
    // the old topic, or the device keeps receiving the previous user's replies.
    if (previous is String && previous.isNotEmpty && previous != uid) {
      await unsubscribeFromTopic(userTopicFor(previous));
    }
    await subscribeToTopic(userTopicFor(uid));
    box.write(_boundUidKey, uid);
  }

  /// Gives up the account's private topic. Call this on sign-out.
  ///
  /// This is the one genuinely dangerous failure in the whole comment
  /// notification design: a device left subscribed to `user_<uid>` after the
  /// account has gone delivers one person's replies — with the reply text in
  /// the body — to whoever picks the phone up next. Shared phones are the norm
  /// for this app, not the exception.
  ///
  /// Reading the uid from storage rather than from FirebaseAuth is what makes
  /// the ordering requirement ("unsubscribe before the uid is cleared") moot:
  /// there is nothing to be too late for.
  Future<void> unbindAccount() async {
    final box = GetStorage();
    final uid = box.read(_boundUidKey);
    if (uid is String && uid.isNotEmpty) {
      await unsubscribeFromTopic(userTopicFor(uid));
    }
    box.remove(_boundUidKey);
  }

  /// Subscribes or unsubscribes one favourited title's comment topic.
  Future<void> favouriteCommentTopic(String detailUrl,
      {required bool subscribe}) async {
    final topic = commentTopicForSlug(detailUrl);
    if (topic == null) return;
    if (subscribe) {
      await subscribeToTopic(topic);
    } else {
      await unsubscribeFromTopic(topic);
    }
  }

  /// Applies the `commentsOnFavourites` setting across the existing list.
  ///
  /// The favourites are passed in rather than read from `LocalStorageService`,
  /// which already depends on this service — reaching back the other way would
  /// have the two needing each other to construct.
  ///
  /// One network call per title, so it runs off the toggle and not off any
  /// screen build; FCM also caps a device at 2000 topics, which a list this
  /// size is nowhere near but is worth remembering before anything else starts
  /// subscribing per-item.
  Future<void> commentsOnFavourites(bool value,
      {required Iterable<String> favouriteDetailUrls}) async {
    for (final detailUrl in favouriteDetailUrls) {
      await favouriteCommentTopic(detailUrl, subscribe: value);
    }
  }

  Future<void> init() async {
    await _requestPermission();
    await _createNotificationChannels();
    _initializeLocalNotifications();
    await _configureFirebaseMessaging();
  }

  Future<void> _requestPermission() async {
    NotificationSettings settings = await _firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      print("✅ Notification permission granted");
    } else {
      print("❌ Notification permission denied");
    }
  }

  Future<void> _createNotificationChannels() async {
    final android = _localNotifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    await android.createNotificationChannel(const AndroidNotificationChannel(
      'high_importance_channel',
      'High Importance Notifications',
      description: 'Anime episode alerts and general notifications',
      importance: Importance.high,
    ));
    // Its own channel so comment chatter can be muted from the system settings
    // without taking the episode alerts — the ones people installed for — down
    // with it.
    await android.createNotificationChannel(const AndroidNotificationChannel(
      'comments',
      'Comment Replies & Activity',
      description: 'Replies, likes and new comments on titles you follow',
      importance: Importance.high,
    ));
  }

  /// The FCM registration token, or null where FCM cannot register.
  ///
  /// `getToken()` throws `[firebase_messaging/unknown] java.io.IOException: FCM
  /// Registration failed!` on devices with no Play Services, a blocked Google
  /// connection, or a clock too far out -- 49 users in the first day of crash
  /// reporting. That is a normal state for a phone, not a crash, and the rest
  /// of notification setup still has to run.
  Future<String?> getToken() async {
    try {
      return await _firebaseMessaging.getToken();
    } catch (e) {
      print("❌ FCM getToken failed: $e");
      return null;
    }
  }

  void _handleNotificationTap(RemoteMessage message) {
    _routeFromData(message.data);
  }

  Future<void> _configureFirebaseMessaging() async {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      _onForegroundMessage(message);
    });
    FirebaseMessaging.onMessageOpenedApp.listen(_handleNotificationTap);
    final RemoteMessage? initialMessage =
        await _firebaseMessaging.getInitialMessage();
    if (initialMessage != null) {
      // Parked, not routed: there is no navigator yet. See [_pendingLaunchRoute].
      _pendingLaunchRoute = initialMessage.data;
    }
  }

  /// Replays a notification tap that launched the app from cold. Call once the
  /// home screen is mounted, after the splash has cleared the route stack.
  static void flushLaunchRoute() {
    final data = _pendingLaunchRoute;
    if (data == null) return;
    _pendingLaunchRoute = null;
    _routeFromData(data);
  }

  void _onForegroundMessage(RemoteMessage message) {
    // Party nudges are silent data messages — routed before any
    // notification-display logic (including the own-message check below,
    // which exists for a different, display-bound reason) and never shown
    // in the system tray.
    final partyId = partyIdFromNudge(message.data);
    if (partyId != null) {
      onPartyNudge?.call(partyId, '${message.data['kind']}');
      return;
    }

    final type = message.data['type'] ?? '';

    // Before anything is drawn: the comment topic fans out to the author too,
    // and being told about your own comment reads as a bug.
    if (_isOwnMessage(message.data)) return;

    if (type == 'inapp') {
      _showInAppOverlay(message.data);
      return; // do not show system tray notification for inapp messages
    }

    final isComment = type == 'comment_reply' ||
        type == 'comment_activity' ||
        type == 'comment_like';
    if (isComment && !_commentPushWanted(message.data)) return;

    final channelId = isComment ? 'comments' : 'high_importance_channel';

    _showLocalNotification(message,
        channelId: channelId, allowDataOnly: isComment);
  }

  /// Whether the viewer still wants this comment push.
  ///
  /// A topic send cannot read anyone's settings, so the favourites broadcast
  /// was always going to be enforced here. The two targeted ones are checked
  /// here as well, because the server's copy of `appSettings` is empty for
  /// every account today — until the app starts sending it, these toggles mean
  /// nothing anywhere else.
  ///
  /// A like push is recognised by `reason == 'like'` (or its own type); with
  /// neither, it is read as favourites activity and dropped by that setting's
  /// default-off.
  bool _commentPushWanted(Map<String, dynamic> data) {
    final n = globalSettingsProvider.kGlobalAppSettings.value.notifications;
    final type = data['type'] ?? '';
    if (type == 'comment_reply') return n.commentReplies;
    if (type == 'comment_like' || (data['reason'] ?? '') == 'like') {
      return n.commentLikes;
    }
    return n.commentsOnFavourites;
  }

  void _initializeLocalNotifications() {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@drawable/ic_stat_kiro');
    const InitializationSettings initializationSettings =
        InitializationSettings(android: androidSettings);

    _localNotifications.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: notificationTapBackground,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
  }

  /// [allowDataOnly] lets a message with no `notification` block still show,
  /// taking its text from `data`. Comment broadcasts have to be sent that way:
  /// a `notification` block is drawn by Android before any Dart runs, and then
  /// there is no moment at which the copy coming back to the comment's own
  /// author can be dropped. It stays off by default so the existing data-only
  /// senders (in-app messages, silent syncs) keep behaving as they do now.
  void _showLocalNotification(RemoteMessage message,
      {String channelId = 'high_importance_channel',
      bool allowDataOnly = false}) {
    final n = message.notification;
    if (n == null && !allowDataOnly) return;

    final title = n?.title ?? message.data['title']?.toString();
    final body = n?.body ?? message.data['body']?.toString();
    if (title == null && body == null) return;

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelId,
      importance: Importance.high,
      priority: Priority.high,
    );
    final notificationDetails = NotificationDetails(android: androidDetails);

    _localNotifications.show(
      message.hashCode,
      title,
      body,
      notificationDetails,
      payload: jsonEncode(message.data),
    );
  }

  // ── In-App Overlay ────────────────────────────────────────────────────────

  static void _showInAppOverlay(Map<String, dynamic> data) {
    if (_overlay == null) return;
    final msg = InAppMessage.fromData(data);

    _inAppEntry = OverlayEntry(
      builder: (_) => InAppOverlay(
        message: msg,
        onDismiss: _dismissInApp,
      ),
    );
    _overlay!.insert(_inAppEntry!);

    // Auto-dismiss banners after 6 s if dismissible
    if (msg.style == 'banner' && msg.dismissible) {
      Future.delayed(const Duration(seconds: 6), _dismissInApp);
    }
  }

  static void _dismissInApp() {
    _inAppEntry?.remove();
    _inAppEntry = null;
  }

  // ── Topic Subscription ─────────────────────────────────────────────────────

  Future<void> subscribeToTopic(String topic) async {
    try {
      await _firebaseMessaging.subscribeToTopic(topic);
      print("✅ Subscribed to: $topic");
    } catch (e) {
      print("❌ Subscribe error ($topic): $e");
    }
  }

  Future<void> unsubscribeFromTopic(String topic) async {
    try {
      await _firebaseMessaging.unsubscribeFromTopic(topic);
      print("✅ Unsubscribed from: $topic");
    } catch (e) {
      print("❌ Unsubscribe error ($topic): $e");
    }
  }
}
