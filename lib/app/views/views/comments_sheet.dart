import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../data/comment_service.dart';
import '../../data/manga/manga_adult.dart';
import '../../utils/adult_lock.dart';
import '../../utils/adult_mode.dart';
import '../../utils/adult_titles.dart';
import '../../utils/relative_time.dart';
import '../../../theme/app_color.dart';
import '../../../theme/kiro_tokens.dart';
import '../../../widget/filter_pill.dart';
import '../../../widget/ui/app_sheet.dart';
import '../../../widget/ui/ui_tokens.dart';
import 'adult_lock_guard.dart';
import 'adult_mode_widgets.dart';
import 'app_notice.dart';
import 'comment_ban_sheet.dart';
import 'profile_avatar.dart';

const _brand = AppColors.brand;
const _surface = AppColors.surface;

/// The same gold `VipBadge` uses in the home header. One gold across the app,
/// or the tier reads as two different features.
const _gold = AppColors.gold;

/// The least the sheet may shrink to before it stops respecting [topInset].
///
/// Roughly a header, one comment and the composer. Below this the sheet is not
/// a thread, it is a strip.
const double _kMinSheetHeight = 240;

/// Shared style for Like / Reply / show-replies.
///
/// These were 36 tall against a 44 minimum, sitting directly above a list
/// divider: a tap a few pixels low hit nothing at all, which reads as the
/// button being dead rather than as a miss. `padded` guarantees a 48x48 target
/// regardless of how small the label is.
final ButtonStyle _actionStyle = TextButton.styleFrom(
  minimumSize: const Size(0, 44),
  padding: const EdgeInsets.symmetric(horizontal: 10),
  tapTargetSize: MaterialTapTargetSize.padded,
);

/// Reply and the like count: muted, but Mulish 13 so they stay readable.
const TextStyle _actionText = TextStyle(
    fontFamily: 'Mulish',
    color: AppColors.textMuted,
    fontSize: 13,
    fontWeight: FontWeight.w600);

/// The target type of a manga's thread. A manga is kept closed by the manga
/// gate, by slug; an anime or an episode by its title's path.
const String _kMangaTarget = 'manga';

/// Whether the comments of the title [titlePath] are closed to this viewer:
/// an 18+ title while 18+ mode is off. [titlePath] is an anime's detail path
/// (or Sub/Dub id), or a manga's slug when [targetType] is `manga`.
bool commentsLockedFor({
  required String targetType,
  required String titlePath,
}) =>
    targetType == _kMangaTarget
        ? MangaAdultGate.instance.blocks(titlePath)
        : adultTitleLocked(path: titlePath);

/// Asks the phone's lock to turn 18+ mode on, from a comment surface that is
/// closed. True when the mode is on afterwards.
Future<bool> unlockCommentsFor(
  BuildContext? context, {
  required String targetType,
}) =>
    targetType == _kMangaTarget
        ? MangaAdultGate.instance.requestUnlock(context)
        : requestAdultModeOn(context);

/// Comments for one anime or episode, as a bottom sheet.
///
/// A sheet rather than a section on the page: the watch screen's layout is
/// load-bearing (player Stack, up-next card, fullscreen handling) and a
/// long, growing list inside it would fight for space with the episode list.
/// A sheet also gives the composer the keyboard inset for free.
///
/// Every comment carries the actions Google Play requires of user-generated
/// content — report and block on other people's, delete on your own.
class CommentsSheet extends StatefulWidget {
  final String targetType;
  final String targetId;
  final String title;

  /// The title the thread belongs to: the anime's detail path (an episode's
  /// thread included), or the manga's slug. What the 18+ lock goes by.
  final String titlePath;

  /// Distance from the top of the screen to the bottom of the video, when this
  /// is opened from the player. The sheet stops there instead of covering the
  /// episode being discussed. Null anywhere there is no player above it, which
  /// keeps the original three-quarter height.
  final double? topInset;

  /// Where the player is, read at the moment a comment is sent.
  ///
  /// Read at send time and not at open time on purpose: the episode keeps
  /// playing while someone types, and anchoring their comment to where the video
  /// was when the sheet opened would file it under the wrong scene.
  final int? Function()? capturePosition;

  /// Offered to a signed-out viewer as a "Sign in" button (the sheet closes
  /// first). Null keeps the plain "Sign in to join" text — the anime and
  /// episode sheets, where login's `offAllNamed(HOME)` would throw away the
  /// watch page underneath.
  final VoidCallback? onSignIn;

  const CommentsSheet({
    super.key,
    required this.targetType,
    required this.targetId,
    required this.title,
    required this.titlePath,
    this.topInset,
    this.capturePosition,
    this.onSignIn,
  });

  /// The panel a thread shows in place of its comments once the backend has
  /// refused it, for tests.
  static const Key lockedKey = ValueKey('comments-locked');

  /// Opens the thread, unless its title is closed to this viewer (an 18+
  /// title while 18+ mode is off, [commentsLockedFor]). Then a sheet says
  /// the comments are locked and offers "Unlock 18+"; the thread opens only
  /// once the phone has confirmed the viewer and the mode is on.
  static Future<void> show(
    BuildContext context, {
    required String targetType,
    required String targetId,
    required String title,
    required String titlePath,
    double? topInset,
    int? Function()? capturePosition,
    VoidCallback? onSignIn,
  }) async {
    if (commentsLockedFor(targetType: targetType, titlePath: titlePath)) {
      if (!await showCommentsLockedSheet(context)) return;
      final on = await unlockCommentsFor(
        context.mounted ? context : null,
        targetType: targetType,
      );
      if (!on || !context.mounted) return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => CommentsSheet(
        targetType: targetType,
        targetId: targetId,
        title: title,
        titlePath: titlePath,
        topInset: topInset,
        capturePosition: capturePosition,
        onSignIn: onSignIn,
      ),
    );
  }

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final _service = Get.find<CommentService>();
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();

  List<AnimeComment> _comments = const [];
  bool _loading = true;
  bool _posting = false;

  CommentSort _sort = CommentSort.latest;

  /// Replies already fetched, by parent id. Loaded on demand: most threads are
  /// never expanded, and fetching every reply up front would multiply the cost
  /// of opening the sheet by the number of comments on screen.
  final Map<int, List<AnimeComment>> _replies = {};
  final Set<int> _expanded = {};

  /// The comment being replied to, if any.
  AnimeComment? _replyingTo;

  /// The backend refused this thread: its title is 18+ and 18+ mode is off.
  /// The sheet was opened on a title nobody here knew to be 18+ yet. The
  /// comments, the sort bar and the composer give way to the locked panel.
  bool _locked = false;

  /// The anime the thread belongs to, which the service remembers as 18+
  /// when the backend refuses the thread. Not for a manga: its lock is the
  /// manga gate's.
  String? get _animePath =>
      widget.targetType == _kMangaTarget ? null : widget.titlePath;

  Worker? _adultModeWorker;
  Worker? _adultTitlesWorker;

  /// Whether the thread is closed to this viewer by what the app itself
  /// knows: an 18+ title (or manga) while 18+ mode is off. The backend
  /// refuses only the threads it can tell are 18+, which leaves out Sub/Dub
  /// titles and manga: for those this is the only thing that says no.
  bool get _closedHere => commentsLockedFor(
      targetType: widget.targetType, titlePath: widget.titlePath);

  /// 18+ mode was turned off, or the title became known as 18+, while the
  /// sheet is open (from a page pushed over it): the thread goes at once,
  /// as the page under the sheet does.
  void _followLock() {
    if (mounted && _closedHere) _onLocked();
  }

  /// A tap that would send something (a comment, a like) on a thread that
  /// is closed: nothing is sent, the thread comes down and the viewer is
  /// told, with the way to unlock. True when the tap was refused.
  bool _refusedHere() {
    if (!_closedHere) return false;
    _onLocked();
    showAdultLockedNotice(
        message: kCommentsLockedNoticeMessage, onUnlocked: _reopen);
    return true;
  }

  /// A call came back refused for the 18+ lock, or the app itself knows the
  /// thread is closed: nothing of it stays on screen.
  void _onLocked() {
    if (!mounted || _locked) return;
    // The composer is about to go: the keyboard goes with it.
    _inputFocus.unfocus();
    setState(() {
      _locked = true;
      _comments = const [];
      _replyingTo = null;
      _expanded.clear();
      _replies.clear();
    });
  }

  /// "Unlock 18+" on the locked panel.
  Future<void> _unlock() async {
    if (await unlockCommentsFor(context, targetType: widget.targetType)) {
      _reopen();
    }
  }

  /// 18+ mode is on now: the thread is asked for again.
  void _reopen() {
    if (!mounted || !_locked) return;
    setState(() {
      _locked = false;
      _loading = true;
    });
    _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
    // In parallel with the thread: a banned viewer sees the banner and the
    // locked composer as soon as the answer lands, without delaying comments.
    _service.refreshBanStatus();
    // The sheet follows the lock while it is open: closed the moment 18+
    // mode goes off or its title turns out 18+, and asked for again the
    // moment the mode comes on under a locked panel.
    final mode = AdultMode.loaded;
    if (mode != null) {
      _adultModeWorker = ever<bool>(mode.enabled, (on) {
        if (on) {
          _reopen();
        } else {
          _followLock();
        }
      });
    }
    final titles = AdultTitles.loaded;
    if (titles != null) {
      _adultTitlesWorker = ever<int>(titles.revision, (_) => _followLock());
    }
  }

  /// Opens the ban sheet and returns true when the viewer is banned.
  bool _blockedByBan() {
    final ban = _service.activeBan;
    if (ban == null) return false;
    FocusScope.of(context).unfocus();
    CommentBanSheet.show(context: context, ban: ban);
    return true;
  }

  @override
  void dispose() {
    _adultModeWorker?.dispose();
    _adultTitlesWorker?.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _service.list(
      targetType: widget.targetType,
      targetId: widget.targetId,
      sort: _sort,
      titlePath: _animePath,
      onLocked: _onLocked,
    );
    // Closed while it was on its way: it is not kept.
    if (!mounted || _locked) return;
    setState(() {
      _comments = list;
      _loading = false;
    });
  }

  Future<void> _setSort(CommentSort sort) async {
    if (_sort == sort) return;
    setState(() {
      _sort = sort;
      _loading = true;
      // Expanded threads are dropped with the order: the ids on screen are
      // about to change, and keeping stale replies attached to whatever lands
      // in their place would attribute one person's words to another.
      _expanded.clear();
      _replies.clear();
    });
    await _load();
  }

  Future<void> _toggleReplies(AnimeComment c) async {
    if (_expanded.contains(c.id)) {
      setState(() => _expanded.remove(c.id));
      return;
    }
    if (_closedHere) return _onLocked();
    setState(() => _expanded.add(c.id));
    if (_replies.containsKey(c.id)) return;
    final list = await _service.replies(
        commentId: c.id, titlePath: _animePath, onLocked: _onLocked);
    if (!mounted || _locked) return;
    setState(() => _replies[c.id] = list);
  }

  Future<void> _toggleReaction(AnimeComment c) async {
    if (!_service.isSignedIn) {
      AppNotice.show(
          title: 'Sign in', message: 'Sign in to react to comments.');
      return;
    }
    if (_refusedHere()) return;
    // Optimistic: a like that waits for a round trip feels broken. The server's
    // answer is authoritative and overwrites this either way.
    final optimistic = c.copyWith(
      myReaction: !c.myReaction,
      reactionCount: c.reactionCount + (c.myReaction ? -1 : 1),
    );
    setState(() => _replace(optimistic));

    var refused = false;
    final result = await _service.react(
        commentId: c.id, titlePath: _animePath, onLocked: () => refused = true);
    if (!mounted) return;
    if (refused) {
      // The like did not land because the thread is closed: say that, with
      // the way to open it, and take the thread off the screen.
      _onLocked();
      showAdultLockedNotice(
          message: kCommentsLockedNoticeMessage, onUnlocked: _reopen);
      return;
    }
    if (result == null) {
      setState(() => _replace(c));
      return;
    }
    setState(() => _replace(
        c.copyWith(myReaction: result.reacted, reactionCount: result.count)));
  }

  /// Swaps a comment in place, wherever it lives — top level or inside a
  /// loaded reply list.
  void _replace(AnimeComment updated) {
    final i = _comments.indexWhere((x) => x.id == updated.id);
    if (i >= 0) {
      final copy = [..._comments];
      copy[i] = updated;
      _comments = copy;
      return;
    }
    for (final entry in _replies.entries) {
      final j = entry.value.indexWhere((x) => x.id == updated.id);
      if (j >= 0) {
        final copy = [...entry.value];
        copy[j] = updated;
        _replies[entry.key] = copy;
        return;
      }
    }
  }

  Future<void> _post() async {
    if (_posting || _blockedByBan()) return;
    // What was typed stays in the box, which comes back with the thread.
    if (_refusedHere()) return;
    setState(() => _posting = true);
    final replyingTo = _replyingTo;
    final result = await _service.post(
      targetType: widget.targetType,
      targetId: widget.targetId,
      body: _input.text,
      parentId: replyingTo?.id,
      videoPosition: widget.capturePosition?.call(),
      titlePath: _animePath,
    );
    if (!mounted) return;
    setState(() => _posting = false);
    if (result.ok) {
      _input.clear();
      FocusScope.of(context).unfocus();
      if (replyingTo != null) {
        // Refetch just that thread and keep it open, so the reply lands where
        // the person was looking instead of somewhere up the list.
        _replies.remove(replyingTo.id);
        _expanded.add(replyingTo.id);
        final fresh = await _service.replies(
            commentId: replyingTo.id,
            titlePath: _animePath,
            onLocked: _onLocked);
        if (mounted && !_locked) {
          setState(() => _replies[replyingTo.id] = fresh);
        }
      }
      setState(() => _replyingTo = null);
      await _load();
    } else if (result.ban != null) {
      // Banned since the sheet opened (or never refreshed): the sheet says
      // why, with the rule, the evidence and the time left.
      _blockedByBan();
    } else if (result.locked) {
      // Not posted because the thread is closed. What was typed stays in
      // the box, which comes back with the thread once the mode is on.
      _onLocked();
      showAdultLockedNotice(
          message: kCommentsLockedNoticeMessage, onUnlocked: _reopen);
    } else {
      // AppNotice, never Get.snackbar — the latter throws "No Overlay widget
      // found" in this project and then breaks Get.back() for the session.
      AppNotice.show(
          title: 'Not posted', message: result.message ?? 'Try again.');
    }
  }

  /// The report/block/delete menu. Its presence is the reason comments can ship.
  Future<void> _actionsFor(AnimeComment c) async {
    // Your own comment gets delete; everyone else's gets report and block.
    final isMine = c.uid.isNotEmpty && c.uid == _service.currentUid;
    final action = await AppSheet.show<String>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isMine)
            ListTile(
              leading:
                  const Icon(Icons.delete_outline, color: AppColors.textMuted),
              title: const Text('Delete my comment', style: kRowTitleStyle),
              onTap: () => Navigator.pop(context, 'delete'),
            )
          else ...[
            ListTile(
              leading:
                  const Icon(Icons.flag_outlined, color: AppColors.textMuted),
              title: const Text('Report this comment', style: kRowTitleStyle),
              subtitle:
                  const Text('Sends it for review', style: kRowSubtitleStyle),
              onTap: () => Navigator.pop(context, 'report'),
            ),
            ListTile(
              leading: const Icon(Icons.block, color: AppColors.textMuted),
              title: Text('Block ${c.displayName}', style: kRowTitleStyle),
              subtitle: const Text("You won't see their comments again",
                  style: kRowSubtitleStyle),
              onTap: () => Navigator.pop(context, 'block'),
            ),
          ],
        ],
      ),
    );
    if (action == null || !mounted) return;

    switch (action) {
      case 'delete':
        if (await _service.removeOwn(commentId: c.id)) {
          AppNotice.show(
              title: 'Deleted', message: 'Your comment was removed.');
          await _load();
        }
        break;
      case 'report':
        // A comment ban covers reports too.
        if (_blockedByBan()) break;
        // Answered optimistically: the server always replies success so that a
        // reporter cannot probe the auto-hide threshold, and there is nothing
        // useful they would do differently on a failure.
        await _service.report(commentId: c.id, reason: 'user_report');
        if (!mounted || _blockedByBan()) break;
        AppNotice.show(
            title: 'Reported',
            message: 'Thanks — this comment has been sent for review.');
        break;
      case 'block':
        if (await _service.block(blockedUid: c.uid)) {
          AppNotice.show(
              title: 'Blocked',
              message: "You won't see comments from ${c.displayName}.");
          await _load();
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final full = MediaQuery.of(context).size.height;
    final top = widget.topInset;
    // The sheet is bottom-anchored under a keyboard-sized padding, so its top
    // edge sits at `full - inset - height`. Solving that for a top edge on the
    // player's bottom is what the subtraction below is: getting it wrong by
    // leaving the inset out puts the sheet over the whole screen the moment
    // someone starts typing.
    //
    // The floor is the exception. Past it the sheet stops honouring the player
    // and rides up over the video instead — a composer you can see beats an
    // uncovered player nobody is looking at while they type.
    final double height;
    if (top == null) {
      height = full * 0.75;
    } else {
      final maxHeight = math.max(_kMinSheetHeight, full - inset);
      height = (full - inset - top).clamp(_kMinSheetHeight, maxHeight);
    }
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Container(
        height: height,
        decoration: const BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          children: [
            const AppSheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  const Icon(Icons.forum_outlined,
                      color: AppColors.textMuted, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kSectionTitleStyle,
                    ),
                  ),
                ],
              ),
            ),
            // A closed thread has nothing to sort and nowhere to write: the
            // locked panel is the whole sheet under its title.
            if (!_locked) ...[
              // Comments stay readable while banned; only writing is paused.
              Obx(() {
                final ban = _service.activeBan;
                return ban == null
                    ? const SizedBox.shrink()
                    : CommentBanBanner(
                        ban: ban,
                        onTap: _blockedByBan,
                        onEnded: _service.clearEndedBan,
                      );
              }),
              _sortBar(),
            ],
            const Divider(height: 1, color: AppColors.border),
            Expanded(child: _body()),
            if (!_locked) ...[
              const Divider(height: 1, color: AppColors.border),
              Obx(() {
                final ban = _service.activeBan;
                if (ban == null || !_service.isSignedIn) return _composer();
                return BannedComposerBar(
                  ban: ban,
                  onTap: _blockedByBan,
                  onEnded: _service.clearEndedBan,
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_locked) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(KiroTokens.gutterLg),
          // Straight on the sheet: the page's card is cut for the page's
          // darker background and would sit here as a dark inset.
          child: AdultLockedPanel(
            key: CommentsSheet.lockedKey,
            title: kCommentsLockedTitle,
            body: kCommentsLockedBody,
            framed: false,
            onUnlock: _unlock,
          ),
        ),
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _brand));
    }
    if (_comments.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No comments yet. Say something first.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _comments.length,
      separatorBuilder: (_, __) => const Divider(
          height: 1, color: AppColors.border, indent: 56, endIndent: 16),
      itemBuilder: (_, i) => _row(_comments[i]),
    );
  }

  Widget _sortBar() {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final s in CommentSort.values) ...[
            FilterPill(
              label: s.label,
              selected: _sort == s,
              onTap: () => _setSort(s),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _row(AnimeComment c) {
    final replies = _replies[c.id] ?? const <AnimeComment>[];
    final open = _expanded.contains(c.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _bubble(c, isReply: false),
        // Reply and react sit under the comment rather than in the overflow
        // menu: they are the two things people actually do, and burying them
        // behind a menu is what makes a thread feel dead.
        Padding(
          padding: const EdgeInsets.only(left: 56, bottom: 4),
          child: Row(
            children: [
              _reactionButton(c),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () {
                  if (_blockedByBan()) return;
                  setState(() => _replyingTo = c);
                  FocusScope.of(context).requestFocus(_inputFocus);
                },
                style: _actionStyle,
                child: const Text('Reply', style: _actionText),
              ),
              if (c.replyCount > 0)
                TextButton(
                  onPressed: () => _toggleReplies(c),
                  style: _actionStyle,
                  child: Text(
                    open ? 'Hide replies' : _replyLabel(c.replyCount),
                    style: _actionText,
                  ),
                ),
            ],
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(left: 32),
            child: replies.isEmpty
                ? const Padding(
                    padding: EdgeInsets.only(left: 24, bottom: 8),
                    child: SizedBox(
                        height: 14,
                        width: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: _brand)),
                  )
                : Column(
                    children: [
                      for (final r in replies) _bubble(r, isReply: true)
                    ],
                  ),
          ),
      ],
    );
  }

  String _replyLabel(int n) => n == 1 ? '1 reply' : '$n replies';

  Widget _reactionButton(AnimeComment c) {
    return TextButton.icon(
      onPressed: () => _toggleReaction(c),
      style: _actionStyle,
      icon: Icon(
        c.myReaction ? Icons.favorite : Icons.favorite_border,
        size: 18,
        // A like of your own is the filled heart in the text colour; the
        // accent is not a state colour.
        color: c.myReaction ? AppColors.text : AppColors.textMuted,
      ),
      label: Text(
        c.reactionCount == 0 ? 'Like' : '${c.reactionCount}',
        style: _actionText.copyWith(
            color: c.myReaction ? AppColors.text : AppColors.textMuted),
      ),
    );
  }

  Widget _bubble(AnimeComment c, {required bool isReply}) {
    return ListTile(
      dense: isReply,
      contentPadding: EdgeInsets.only(left: isReply ? 8 : 16, right: 4),
      leading: _avatar(c, isReply: isReply),
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Flexible with an ellipsis, because the badge now competes for the
          // row: an unconstrained long display name would overflow it.
          Flexible(
            child: Text(c.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: 'Mulish',
                    color: AppColors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
          ),
          if (c.isVip) _vipTag(),
          _meta(c),
        ],
      ),
      subtitle: Text(c.body, style: kBodyStyle),
      trailing: IconButton(
        icon: const Icon(Icons.more_vert, color: AppColors.textMuted, size: 18),
        onPressed: () => _actionsFor(c),
      ),
    );
  }

  /// When a comment was written, and where in the episode.
  ///
  /// The timecode is a label, not a button. The app cannot seek the embedded
  /// player in either direction, so a tappable-looking "12:04" would be an
  /// affordance that does nothing.
  Widget _meta(AnimeComment c) {
    final age = relativeTimeLabel(
        ageSeconds: c.ageSeconds, iso: c.createdAtIso, mysql: c.createdAt);
    final at = c.videoPosition;
    final parts = <String>[
      if (at != null) formatPlaybackPosition(at),
      if (age != null) age,
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    // Flexible for the same reason the display name is: a long name and a full
    // "1:02:33 · 11 months ago" both want the row, and an unconstrained Text
    // here would overflow it rather than shorten.
    return Flexible(
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Text(
          '· ${parts.join(' · ')}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              fontFamily: 'Mulish',
              color: AppColors.textFaint,
              fontSize: 12,
              fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  /// A VIP author gets a gold ring, drawn *inside* the free avatar's diameter
  /// rather than around it — a 3px-wider leading widget would push every name
  /// sideways depending on who happened to be talking in that row.
  Widget _avatar(AnimeComment c, {required bool isReply}) {
    final radius = isReply ? 13.0 : 18.0;
    // ProfileAvatar rather than an initial in a circle: it draws the picture
    // the author actually chose, and falls back to a uid-derived gradient tile
    // for everyone who commented before comments carried one.
    final avatar = ProfileAvatar(
      photoUrl: c.photoUrl,
      displayName: c.displayName,
      uid: c.uid,
      size: (c.isVip ? radius - 1.5 : radius) * 2,
    );
    if (!c.isVip) return avatar;
    return Container(
      width: radius * 2,
      height: radius * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: _gold, width: 1.5),
      ),
      child: avatar,
    );
  }

  /// Deliberately not the shared `VipBadge` widget: that one renders the *signed-in viewer's*
  /// status from GlobalSettingsProvider, so reusing it here would gild every
  /// row in the thread the moment a VIP opened the sheet. This one states the
  /// author's tier, which only the server knows.
  Widget _vipTag() => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: _gold.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _gold.withValues(alpha: 0.45)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.workspace_premium, size: 10, color: _gold),
            SizedBox(width: 2),
            Text(
              'VIP',
              style: TextStyle(
                color: _gold,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      );

  Widget _composer() {
    if (!_service.isSignedIn) {
      final onSignIn = widget.onSignIn;
      if (onSignIn == null) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Sign in to join the conversation.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
        );
      }
      return Padding(
        padding: const EdgeInsets.all(8),
        child: TextButton.icon(
          key: const ValueKey('comments-sign-in'),
          onPressed: () {
            Navigator.of(context).pop();
            onSignIn();
          },
          icon: const Icon(Icons.login, size: 16, color: AppColors.textMuted),
          label: const Text('Sign in to join the conversation',
              style: TextStyle(color: AppColors.text, fontSize: 13)),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Replying is a mode, so it has to be visible and escapable. Otherwise
        // a reply silently becomes a new comment — or lands under the wrong
        // person, which is worse.
        if (_replyingTo != null)
          Container(
            width: double.infinity,
            color: _surface,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.subdirectory_arrow_right,
                    color: AppColors.textMuted, size: 14),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Replying to ${_replyingTo!.displayName}',
                      style: const TextStyle(
                          color: AppColors.textMuted, fontSize: 12),
                      overflow: TextOverflow.ellipsis),
                ),
                IconButton(
                  icon: const Icon(Icons.close,
                      color: AppColors.textMuted, size: 16),
                  onPressed: () => setState(() => _replyingTo = null),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      controller: _input,
                      focusNode: _inputFocus,
                      // Enforced here as well as server-side so someone is stopped
                      // mid-sentence rather than losing a finished paragraph.
                      //
                      // The viewer's own cap, never the thread's: reading it off a VIP
                      // author in the list would hand their allowance to everyone
                      // replying. Read once per build rather than inside an Obx — a
                      // purchase completed while the sheet is open raises the cap only
                      // on reopening, which beats rebuilding a focused TextField and
                      // dropping the keyboard.
                      maxLength: _service.composerMaxLength,
                      maxLines: 4,
                      minLines: 1,
                      style: kBodyStyle,
                      cursorColor: AppColors.brand,
                      decoration: const InputDecoration(
                        hintText: 'Add a comment…',
                        hintStyle: TextStyle(color: AppColors.textFaint),
                        counterText: '',
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
              ),
              _posting
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: _brand)),
                    )
                  // Dimmed while the box is empty; still tappable, so an empty
                  // send gets the same "Write something first." answer.
                  : ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _input,
                      builder: (_, v, __) => IconButton(
                        icon: Icon(Icons.send_rounded,
                            color: v.text.trim().isEmpty
                                ? AppColors.textFaint
                                : AppColors.text),
                        onPressed: _post,
                      ),
                    ),
            ],
          ),
        ),
      ],
    );
  }
}
