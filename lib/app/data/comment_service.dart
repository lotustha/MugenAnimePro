import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';

import 'comment_ban.dart';
import 'community_rules.dart';
import 'global_settings_provider.dart';
import 'storage_service_provider.dart';

/// One comment as the server returns it.
class AnimeComment {
  final int id;

  /// Opaque Firebase uid of the author. Present so the client can offer
  /// "delete" on your own comments and "block"/"report" on everyone else's —
  /// it is an account identifier, never contact information, and is never shown.
  final String uid;
  final String displayName;
  final String body;
  final String createdAt;

  /// Null for a top-level comment. Replies are one level deep by design.
  final int? parentId;
  final int reactionCount;
  final int replyCount;

  /// Whether the signed-in viewer has reacted. Sent by the server per-viewer
  /// rather than derived here, because the client only ever holds one page.
  final bool myReaction;

  /// Whether the author was VIP when the server built this row (`proUntil >=
  /// CURDATE()`). Server-derived on purpose: the client can only see its own
  /// entitlement, so computing another account's tier here would be a guess.
  final bool isVip;

  /// Seconds into the episode this was written at, or null when it was not
  /// posted while watching — which is every comment on a title page, every
  /// comment made before this field existed, and every comment on an embed that
  /// reports no playhead at all.
  final int? videoPosition;

  /// The author's avatar as it stood when they posted: a real https URL or the
  /// app's own `avatar:N` sentinel. Denormalised for the same reason
  /// [displayName] is — changing your picture must not rewrite your history.
  final String? photoUrl;

  /// [createdAt] as an ISO-8601 instant. Null against a server that predates
  /// the field. Kept as a fallback behind [ageSeconds], not as the first
  /// choice — the server computes it in PHP's timezone, which is not
  /// necessarily the one the row was written in.
  final String? createdAtIso;

  /// How old this comment was when the server answered, in seconds.
  ///
  /// What "4 days ago" is actually computed from. Measured by the database
  /// against its own clock, so no timezone enters the answer — unlike the two
  /// timestamp fields above, either of which can be read in the wrong zone and
  /// be wrong by hours without anything failing loudly.
  final int? ageSeconds;

  const AnimeComment({
    required this.id,
    required this.uid,
    required this.displayName,
    required this.body,
    required this.createdAt,
    this.parentId,
    this.reactionCount = 0,
    this.replyCount = 0,
    this.myReaction = false,
    this.isVip = false,
    this.videoPosition,
    this.photoUrl,
    this.createdAtIso,
    this.ageSeconds,
  });

  AnimeComment copyWith({int? reactionCount, bool? myReaction}) => AnimeComment(
        id: id,
        uid: uid,
        displayName: displayName,
        body: body,
        createdAt: createdAt,
        parentId: parentId,
        reactionCount: reactionCount ?? this.reactionCount,
        replyCount: replyCount,
        myReaction: myReaction ?? this.myReaction,
        // Carried, not defaulted: copyWith is only ever called for reactions,
        // so forgetting it here would strip a VIP's badge — or an avatar, or a
        // timecode — the instant anyone liked their comment.
        isVip: isVip,
        videoPosition: videoPosition,
        photoUrl: photoUrl,
        createdAtIso: createdAtIso,
        ageSeconds: ageSeconds,
      );

  static AnimeComment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = int.tryParse('${raw['id']}');
    if (id == null) return null;
    return AnimeComment(
      id: id,
      uid: '${raw['uid'] ?? ''}',
      displayName: viewerNameOf(raw['displayName']),
      body: '${raw['body'] ?? ''}',
      createdAt: '${raw['createdAt'] ?? ''}',
      parentId: int.tryParse('${raw['parentId']}'),
      reactionCount: int.tryParse('${raw['reactionCount']}') ?? 0,
      replyCount: int.tryParse('${raw['replyCount']}') ?? 0,
      myReaction: raw['myReaction'] == true,
      isVip: raw['isVip'] == true,
      // int.tryParse over a null renders "null", which fails to parse and gives
      // null back — the same shape an older server produces by omitting these.
      videoPosition: int.tryParse('${raw['videoPosition']}'),
      photoUrl: _nonEmpty(raw['photoUrl']),
      createdAtIso: _nonEmpty(raw['createdAtIso']),
      ageSeconds: int.tryParse('${raw['ageSeconds']}'),
    );
  }
}

/// `null` for absent, null, or blank — so a server sending `""` and one sending
/// nothing land on the same value rather than on an empty image URL.
String? _nonEmpty(Object? raw) {
  if (raw == null) return null;
  final value = '$raw'.trim();
  return value.isEmpty || value == 'null' ? null : value;
}

/// The `code` the backend puts in its error body when a thread belongs to an
/// 18+ title and the request did not come with 18+ mode on. The answer is an
/// ordinary HTTP 200 with `status: error`, like every other comment refusal.
const String kCommentAdultLockedCode = 'adult_locked';

/// Whether [body] is the backend refusing a thread because its title is 18+
/// and 18+ mode is off. Nothing else counts: an empty thread, a ban, a rate
/// limit and a failed request are all something other than locked.
bool commentAnswerLocked(Object? body) =>
    body is Map &&
    body['status'] == 'error' &&
    body['code'] == kCommentAdultLockedCode;

/// What the detail-page card shows without opening the thread: how busy the
/// conversation is, and enough of it to be worth tapping.
class CommentSummary {
  final int total;
  final AnimeComment? latest;
  final AnimeComment? latestReply;

  /// The backend refused the thread: its title is 18+ and 18+ mode is off.
  /// Not the same as empty; nothing invites a first comment on it.
  final bool locked;

  const CommentSummary({
    this.total = 0,
    this.latest,
    this.latestReply,
    this.locked = false,
  });

  bool get isEmpty => total == 0 || latest == null;
}

/// How far ahead of the playhead an anchored comment may still be shown.
///
/// The same half minute [EpisodeCommentTimeline.candidatesAt] reaches forward
/// by, so a comment cannot be eligible as "about this moment" and excluded as
/// "from later" at the same second.
const int _kAheadGrace = 30;

/// One episode's conversation, arranged for the player card.
///
/// [anchored] holds the comments someone wrote at a known point in the episode,
/// sorted by that point. [recent] is the fallback the card rotates when nothing
/// is anchored near the playhead — and the only thing it can show at all on a
/// wrapped embed, which reports no position to anchor against.
class EpisodeCommentTimeline {
  /// Every visible comment on the episode, replies included. The headline
  /// number, not the length of either list below.
  final int total;

  /// Comments with a [AnimeComment.videoPosition], ascending by that position.
  final List<AnimeComment> anchored;

  /// The newest comments, whatever their position.
  final List<AnimeComment> recent;

  /// The backend refused the thread: its title is 18+ and 18+ mode is off.
  final bool locked;

  const EpisodeCommentTimeline({
    this.total = 0,
    this.anchored = const [],
    this.recent = const [],
    this.locked = false,
  });

  bool get isEmpty => total == 0 || (anchored.isEmpty && recent.isEmpty);

  /// The comments worth showing at [seconds], nearest first.
  ///
  /// Empty when nothing sits within [window] of the playhead; the caller then
  /// falls back to [recent] rather than showing a comment about a scene that is
  /// four minutes away.
  ///
  /// Fully ordered — distance, then reactions, then id — so two calls at the
  /// same second always agree. An ordering that could differ between rebuilds
  /// would make the card reshuffle itself for no reason the viewer can see.
  List<AnimeComment> candidatesAt(int seconds, {int window = 30}) {
    final near = <AnimeComment>[];
    for (final c in anchored) {
      final at = c.videoPosition;
      if (at == null) continue;
      if ((at - seconds).abs() <= window) near.add(c);
    }
    near.sort((a, b) {
      final da = (a.videoPosition! - seconds).abs();
      final db = (b.videoPosition! - seconds).abs();
      if (da != db) return da.compareTo(db);
      if (a.reactionCount != b.reactionCount) {
        return b.reactionCount.compareTo(a.reactionCount);
      }
      return a.id.compareTo(b.id);
    });
    return near;
  }

  /// The fallback pool at [seconds], with anything anchored ahead of the viewer
  /// removed.
  ///
  /// The card puts a comment in front of someone who did not ask to read one,
  /// which the count it replaced never did. On an anime app that makes an
  /// anchored comment from later in the episode a spoiler delivered unprompted
  /// — and an anchored comment is the one case where we actually know it is
  /// from later. Unanchored comments are left alone: nothing can be inferred
  /// about where they belong, and they are exactly as spoilery as the thread
  /// has always been.
  ///
  /// Unfiltered at second zero, which is both "not started" and "this embed
  /// reports no position at all". With no playhead there is no ahead, and on a
  /// wrapped embed this pool is the only thing the card can ever show.
  List<AnimeComment> fallbackAt(int seconds, {int window = _kAheadGrace}) {
    if (seconds <= 0) return recent;
    return recent
        .where((c) =>
            c.videoPosition == null || c.videoPosition! <= seconds + window)
        .toList();
  }

  static EpisodeCommentTimeline fromJson(Object? raw) {
    if (commentAnswerLocked(raw)) {
      return const EpisodeCommentTimeline(locked: true);
    }
    if (raw is! Map || raw['status'] != 'success') {
      return const EpisodeCommentTimeline();
    }
    List<AnimeComment> parse(Object? list) => list is! List
        ? const []
        : list.map(AnimeComment.fromJson).whereType<AnimeComment>().toList();

    // Sorted here rather than in SQL: the server orders the anchored set by
    // reactions so its 100-row cap keeps the best comments, which leaves this
    // list in an order the playhead cannot be matched against.
    final anchored = parse(raw['anchored'])
        .where((c) => c.videoPosition != null)
        .toList()
      ..sort((a, b) => a.videoPosition!.compareTo(b.videoPosition!));

    return EpisodeCommentTimeline(
      total: int.tryParse('${raw['total']}') ?? 0,
      anchored: anchored,
      recent: parse(raw['recent']),
    );
  }
}

/// How a thread is ordered.
enum CommentSort { latest, top, oldest }

extension CommentSortWire on CommentSort {
  String get wire => switch (this) {
        CommentSort.latest => 'latest',
        CommentSort.top => 'top',
        CommentSort.oldest => 'oldest',
      };

  String get label => switch (this) {
        CommentSort.latest => 'Latest',
        CommentSort.top => 'Top',
        CommentSort.oldest => 'Oldest',
      };
}

/// The outcome of trying to post, so the UI can say something specific.
class CommentPostResult {
  final bool ok;
  final String? message;

  /// Set when the server refused because the account is banned from
  /// commenting. The UI shows the ban sheet instead of [message].
  final CommentBan? ban;

  /// The `code` of the server's refusal, when it sent one.
  final String? code;
  const CommentPostResult(this.ok, [this.message, this.ban, this.code]);

  /// Refused because the thread's title is 18+ and 18+ mode is off.
  bool get locked => code == kCommentAdultLockedCode;
}

/// Maximum characters the server will accept. Mirrored here so the composer can
/// stop someone mid-sentence rather than rejecting a finished paragraph.
const int kCommentMaxLength = 500;

/// What VIP raises that cap to. The server is the one that enforces it; this
/// only decides where the composer stops accepting keystrokes.
const int kCommentMaxLengthVip = 1000;

/// The season and episode a comment's target names.
class EpisodeRef {
  /// As it appears in the path, and as [Season.season] stores it -- a string,
  /// because the source site is not consistent about zero padding.
  final String season;
  final int episode;

  const EpisodeRef({required this.season, required this.episode});
}

/// Pulls the season and episode out of an episode path.
///
/// `/episode/naruto-shippuden-14x296/` is season 14, episode 296. Returns null
/// for anything else -- a series path, a movie path (where the "episode" target
/// is the movie itself and there is no number to show), or a legacy row from
/// when episodes were keyed on their order number alone.
EpisodeRef? episodeRefFromTargetId(String targetId) {
  final match = RegExp(r'^/episode/.+-(\d+)x(\d+)/?$').firstMatch(targetId);
  if (match == null) return null;
  final episode = int.tryParse(match.group(2)!);
  if (episode == null) return null;
  return EpisodeRef(season: match.group(1)!, episode: episode);
}

/// One line of the home feed: who said it and what they said.
///
/// Deliberately not [AnimeComment]: the feed sends no id, uid or reaction
/// state, and constructing a half-empty comment would invite code that tries to
/// react to or delete something the server never identified.
class FeedComment {
  final String displayName;
  final String body;
  final String targetType;
  final String targetId;

  const FeedComment({
    required this.displayName,
    required this.body,
    required this.targetType,
    required this.targetId,
  });

  /// The episode this was said about, when it was said about one.
  EpisodeRef? get episodeRef =>
      targetType == 'episode' ? episodeRefFromTargetId(targetId) : null;

  static FeedComment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final body = '${raw['body'] ?? ''}'.trim();
    if (body.isEmpty) return null;
    return FeedComment(
      displayName: viewerNameOf(raw['displayName']),
      body: body,
      targetType: '${raw['targetType'] ?? 'anime'}',
      targetId: '${raw['targetId'] ?? ''}',
    );
  }
}

/// A title people are talking about, with the newest few things said about it.
class CommentFeedItem {
  final String title;
  final String imageUrl;
  final String detailUrl;
  final int total;
  final List<FeedComment> comments;

  /// Sent whatever the count, because whether a provisional average may be
  /// shown is [shouldShowAverage]'s decision and it lives on the client, shared
  /// with the detail page and the watch strip.
  final double ratingAverage;
  final int ratingCount;

  const CommentFeedItem({
    required this.title,
    required this.imageUrl,
    required this.detailUrl,
    required this.total,
    required this.comments,
    this.ratingAverage = 0,
    this.ratingCount = 0,
  });

  static CommentFeedItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = '${raw['title'] ?? ''}'.trim();
    final detailUrl = '${raw['detailUrl'] ?? ''}'.trim();
    // A card with no title or nowhere to go is not a card.
    if (title.isEmpty || detailUrl.isEmpty) return null;
    final rawComments = raw['comments'];
    final comments = rawComments is List
        ? rawComments
            .map(FeedComment.fromJson)
            .whereType<FeedComment>()
            .toList()
        : <FeedComment>[];
    if (comments.isEmpty) return null;
    return CommentFeedItem(
      title: title,
      imageUrl: '${raw['imageUrl'] ?? ''}',
      detailUrl: detailUrl,
      total: int.tryParse('${raw['total']}') ?? comments.length,
      comments: comments,
      ratingAverage: double.tryParse('${raw['ratingAverage']}') ?? 0,
      ratingCount: int.tryParse('${raw['ratingCount']}') ?? 0,
    );
  }
}

/// Comments on anime and episodes, plus the report/block/delete actions that
/// make user-generated content shippable at all.
///
/// Google Play requires an app carrying UGC to offer in-app reporting, user
/// blocking and a moderation path. The report and block calls here are not
/// optional extras — without them this feature could not ship.
class CommentService extends GetxService {
  /// [dio] and [uid] stand in for the app's backend client and the signed-in
  /// account (tests); the app passes neither.
  CommentService({Dio? Function()? dio, String? Function()? uid})
      : _dioOf = dio ?? _appDio(),
        _uidOf = uid;

  /// The backend client every comment call uses.
  final Dio? Function() _dioOf;
  final String? Function()? _uidOf;

  static Dio? Function() _appDio() {
    final storage = Get.find<LocalStorageService>();
    return () => storage.dio;
  }

  Dio? get _dio => _dioOf();

  /// The signed-in account; none where the uid was handed in.
  User? get _user => _uidOf != null ? null : FirebaseAuth.instance.currentUser;

  String? get _uid {
    final uid = _uidOf;
    return uid != null ? uid() : _user?.uid;
  }

  /// Whether [body] is the backend's 18+ refusal ([commentAnswerLocked]).
  /// When it is and the caller said which title the thread belongs to
  /// ([titlePath], an anime's detail path or Sub/Dub id), the title is
  /// remembered as 18+, so every other page keeps it closed without asking.
  bool _lockedAnswer(Object? body, String? titlePath) {
    if (!commentAnswerLocked(body)) return false;
    if (titlePath != null && titlePath.trim().isNotEmpty) {
      AdultTitles.loaded?.mark(titlePath, adult: true);
    }
    return true;
  }

  bool get isSignedIn => _uid != null;

  /// The signed-in account's comment ban, if one is known to be in force.
  ///
  /// Filled by [refreshBanStatus] and by any post the server refuses with
  /// `code: comment_banned`; cleared when the server says otherwise or the
  /// countdown runs out ([clearEndedBan]). Every comment surface watches this,
  /// so a ban that ends while a sheet is open re-enables it without a restart.
  final Rxn<CommentBan> ban = Rxn<CommentBan>();

  /// [ban] if it is still running.
  CommentBan? get activeBan {
    final b = ban.value;
    return b == null || b.isExpired ? null : b;
  }

  /// Drops a ban whose countdown has reached zero. The server stops blocking
  /// at the same moment on its own, so there is nothing to ask it.
  void clearEndedBan() {
    final b = ban.value;
    if (b != null && b.isExpired) ban.value = null;
  }

  /// Applies a blocked post's error body, if it was a ban. True when it was.
  bool applyBanFrom(Object? errorBody) {
    final b = CommentBan.fromErrorBody(errorBody);
    if (b == null) return false;
    ban.value = b;
    return true;
  }

  /// Asks the server whether this account is banned. Keeps the last known
  /// state on any failure: a dropped request is not a lifted ban.
  Future<CommentBan?> refreshBanStatus() async {
    final client = _dio;
    final uid = _uid;
    if (client == null) return activeBan;
    if (uid == null) {
      ban.value = null;
      return null;
    }
    try {
      final response = await client
          .get('/comments/ban-status', queryParameters: {'uid': uid});
      final data = response.data;
      if (data is Map && data['status'] == 'success') {
        ban.value = CommentBan.fromJson(data);
      }
    } catch (e) {
      debugPrint('[comments] ban status failed: $e');
    }
    return activeBan;
  }

  CommunityRules? _rules;

  /// The community rules, fetched once per launch. The bundled copy stands in
  /// until (or unless) the server's loads.
  CommunityRules get cachedRules => _rules ?? CommunityRules.fallback;

  Future<CommunityRules> loadRules() async {
    if (_rules != null) return _rules!;
    final client = _dio;
    if (client == null) return CommunityRules.fallback;
    try {
      final response = await client.get('/comments/rules');
      _rules = CommunityRules.fromJson(response.data);
    } catch (e) {
      debugPrint('[comments] rules failed: $e');
    }
    return cachedRules;
  }

  /// The signed-in account's uid, so the UI can tell your own comments from
  /// everyone else's and offer delete instead of report/block.
  String? get currentUid => _uid;

  /// Whether the *viewer* is VIP, from the same predicate every other surface
  /// uses ([GlobalSettingsProvider.globalShowAds], which the server sets from
  /// `proUntil`) — not a second source of truth that could disagree with the
  /// badge in the app bar. Registration is guarded because the sheet can be
  /// built by a widget test or a notification tap before InitialBinding runs.
  ///
  /// Never confuse this with [AnimeComment.isVip], which is the *author's*
  /// tier: one decides what you may type, the other what you are shown.
  bool get viewerIsVip =>
      Get.isRegistered<GlobalSettingsProvider>() &&
      !Get.find<GlobalSettingsProvider>().globalShowAds.value;

  /// The composer's cap for this viewer.
  int get composerMaxLength =>
      viewerIsVip ? kCommentMaxLengthVip : kCommentMaxLength;

  /// The display name shown next to a comment.
  ///
  /// Never the email address: the server refuses anything containing '@' and
  /// substitutes a neutral name, but sending one in the first place would be
  /// leaking an address to every other viewer.
  String get _displayName {
    return ownViewerName(_user?.displayName);
  }

  /// The viewer's own avatar, stored on each comment they post.
  ///
  /// This is Firebase's `photoURL`, which in this app holds either a real https
  /// URL or the `avatar:N` sentinel; the server accepts nothing else.
  String? get currentPhotoUrl {
    final value = _user?.photoURL?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  /// Reads a page of comments. Returns an empty list rather than throwing —
  /// a failed load is an empty thread, not a broken screen.
  ///
  /// A thread the backend keeps closed (an 18+ title, 18+ mode off) is empty
  /// too, and [onLocked] is called so the caller can say that it is closed
  /// and not that nobody has written. [titlePath] is the title the thread
  /// belongs to; see [_lockedAnswer].
  Future<List<AnimeComment>> list({
    required String targetType,
    required String targetId,
    int page = 1,
    CommentSort sort = CommentSort.latest,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    final client = _dio;
    if (client == null) return const [];
    try {
      final response = await client.get('/comments', queryParameters: {
        'targetType': targetType,
        'targetId': targetId,
        'page': page,
        'sort': sort.wire,
        // Sent so the server can filter blocked authors in SQL. A blocked
        // person's words should never reach this device at all.
        if (_uid != null) 'uid': _uid,
      });
      final data = response.data;
      if (_lockedAnswer(data, titlePath)) {
        onLocked?.call();
        return const [];
      }
      if (data is! Map || data['status'] != 'success') return const [];
      final raw = data['comments'];
      if (raw is! List) return const [];
      return raw.map(AnimeComment.fromJson).whereType<AnimeComment>().toList();
    } catch (e) {
      debugPrint('[comments] list failed: $e');
      return const [];
    }
  }

  Future<CommentPostResult> post({
    required String targetType,
    required String targetId,
    required String body,
    int? parentId,
    int? videoPosition,
    String? titlePath,
  }) async {
    final client = _dio;
    final uid = _uid;
    if (client == null)
      return const CommentPostResult(false, 'Try again later.');
    if (uid == null) {
      return const CommentPostResult(false, 'Sign in to comment.');
    }
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      return const CommentPostResult(false, 'Write something first.');
    }
    try {
      final response = await client.post('/comments', data: {
        'uid': uid,
        'displayName': _displayName,
        'targetType': targetType,
        'targetId': targetId,
        'body': trimmed,
        if (parentId != null) 'parentId': parentId,
        // Only sent when it is real. The server drops a position on anything
        // that is not an episode, but a zero sent from a player that never
        // reported a time would anchor the comment to the opening frame.
        if (videoPosition != null && videoPosition > 0)
          'videoPosition': videoPosition,
        if (currentPhotoUrl != null) 'photoUrl': currentPhotoUrl,
      });
      final data = response.data;
      if (data is Map && data['status'] == 'success') {
        return const CommentPostResult(true);
      }
      if (applyBanFrom(data)) {
        return CommentPostResult(false, '${(data as Map)['message']}', ban.value);
      }
      _lockedAnswer(data, titlePath);
      // The server's message is the useful one here — it distinguishes the rate
      // limit from a length problem from a suspended account. Its code goes
      // along, so a thread closed for being 18+ can be shown as that.
      final code = data is Map ? data['code'] : null;
      return CommentPostResult(
          false,
          '${(data is Map ? data['message'] : null) ?? 'Could not post.'}',
          null,
          code is String && code.isNotEmpty ? code : null);
    } catch (e) {
      debugPrint('[comments] post failed: $e');
      return const CommentPostResult(
          false, 'Could not post. Check your connection.');
    }
  }

  /// One request for everything the detail-page card needs. Three separate
  /// calls would mean the card renders in three visible steps.
  Future<CommentSummary> summary({
    required String targetType,
    required String targetId,
    String? titlePath,
  }) async {
    final client = _dio;
    if (client == null) return const CommentSummary();
    try {
      final response = await client.get('/comments/summary', queryParameters: {
        'targetType': targetType,
        'targetId': targetId,
        if (_uid != null) 'uid': _uid,
      });
      final data = response.data;
      if (_lockedAnswer(data, titlePath)) {
        return const CommentSummary(locked: true);
      }
      if (data is! Map || data['status'] != 'success')
        return const CommentSummary();
      return CommentSummary(
        total: int.tryParse('${data['total']}') ?? 0,
        latest: AnimeComment.fromJson(data['latest']),
        latestReply: AnimeComment.fromJson(data['latestReply']),
      );
    } catch (e) {
      debugPrint('[comments] summary failed: $e');
      return const CommentSummary();
    }
  }

  /// Everything the player's comment card needs, in one request.
  ///
  /// Separate from [summary] because the card needs the whole anchored set to
  /// match against a moving playhead, not just the newest comment — and
  /// refetching per second is not an option.
  Future<EpisodeCommentTimeline> timeline({
    required String targetId,
    String? titlePath,
  }) async {
    final client = _dio;
    if (client == null) return const EpisodeCommentTimeline();
    try {
      final response = await client.get('/comments/timeline', queryParameters: {
        'targetType': 'episode',
        'targetId': targetId,
        if (_uid != null) 'uid': _uid,
      });
      _lockedAnswer(response.data, titlePath);
      return EpisodeCommentTimeline.fromJson(response.data);
    } catch (e) {
      debugPrint('[comments] timeline failed: $e');
      return const EpisodeCommentTimeline();
    }
  }

  /// The newest conversations across the catalogue, for the home shelf.
  ///
  /// Empty on any failure: a home screen that renders an error where a shelf
  /// should be is worse than one that simply does not show the shelf.
  Future<List<CommentFeedItem>> recent({int limit = 12}) async {
    final client = _dio;
    if (client == null) return const [];
    try {
      final response = await client
          .get('/comments/recent', queryParameters: {'limit': limit});
      final data = response.data;
      if (data is! Map || data['status'] != 'success') return const [];
      final raw = data['items'];
      if (raw is! List) return const [];
      return raw
          .map(CommentFeedItem.fromJson)
          .whereType<CommentFeedItem>()
          .toList();
    } catch (e) {
      debugPrint('[comments] recent failed: $e');
      return const [];
    }
  }

  /// Replies to one comment, oldest first — a thread reads top to bottom.
  /// [titlePath] and [onLocked] as in [list].
  Future<List<AnimeComment>> replies({
    required int commentId,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    final client = _dio;
    if (client == null) return const [];
    try {
      final response = await client.get('/comments/replies', queryParameters: {
        'commentId': commentId,
        if (_uid != null) 'uid': _uid,
      });
      final data = response.data;
      if (_lockedAnswer(data, titlePath)) {
        onLocked?.call();
        return const [];
      }
      if (data is! Map || data['status'] != 'success') return const [];
      final raw = data['comments'];
      if (raw is! List) return const [];
      return raw.map(AnimeComment.fromJson).whereType<AnimeComment>().toList();
    } catch (e) {
      debugPrint('[comments] replies failed: $e');
      return const [];
    }
  }

  /// Toggles this viewer's reaction. Returns the resulting count and state, so
  /// the UI never has to guess which way a double tap left things.
  /// [titlePath] and [onLocked] as in [list]: a reaction the backend refuses
  /// for the 18+ lock comes back null like any other that did not land.
  Future<({bool reacted, int count})?> react({
    required int commentId,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    final client = _dio;
    final uid = _uid;
    if (client == null || uid == null) return null;
    try {
      final response = await client
          .post('/comments/react', data: {'uid': uid, 'commentId': commentId});
      final data = response.data;
      if (_lockedAnswer(data, titlePath)) {
        onLocked?.call();
        return null;
      }
      if (data is! Map || data['status'] != 'success') return null;
      return (
        reacted: data['reacted'] == true,
        count: int.tryParse('${data['reactionCount']}') ?? 0,
      );
    } catch (e) {
      debugPrint('[comments] react failed: $e');
      return null;
    }
  }

  /// Flags a comment for moderation. Three distinct reporters hide it
  /// automatically, so this has real effect long before anyone reviews it.
  ///
  /// False (and [ban] set) when the account is banned: a ban covers reports.
  Future<bool> report({required int commentId, required String reason}) =>
      _simplePost(
          '/comments/report', {'commentId': commentId, 'reason': reason});

  /// Deletes the signed-in user's own comment.
  ///
  /// The path is /comments/remove, NOT /comments/delete: the API routes on
  /// suffix matches and an earlier '/delete$' case would swallow it and delete
  /// the user's entire account instead.
  Future<bool> removeOwn({required int commentId}) =>
      _simplePost('/comments/remove', {'commentId': commentId});

  /// Hides everything by this author from this user, permanently.
  Future<bool> block({required String blockedUid}) =>
      _simplePost('/comments/block', {'blockedUid': blockedUid});

  Future<bool> _simplePost(String path, Map<String, Object?> body) async {
    final client = _dio;
    final uid = _uid;
    if (client == null || uid == null) return false;
    try {
      final response = await client.post(path, data: {'uid': uid, ...body});
      final data = response.data;
      if (data is Map && data['status'] == 'success') return true;
      applyBanFrom(data);
      return false;
    } catch (e) {
      debugPrint('[comments] $path failed: $e');
      return false;
    }
  }
}
