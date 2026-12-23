import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../../data/comment_service.dart';
import '../../utils/adult_lock.dart';
import '../../utils/adult_mode.dart';
import '../../utils/episode_comment_visibility.dart';
import '../../utils/relative_time.dart';
import '../../../theme/app_color.dart';
import 'adult_mode_widgets.dart';
import 'comments_sheet.dart';
import 'profile_avatar.dart';

/// How far either side of the playhead a comment still counts as "about this".
///
/// Half a minute: wide enough that someone typing a reaction to a moment lands
/// on it rather than thirty seconds past it, narrow enough that the card is
/// still plausibly about what is on screen.
const int _kAnchorWindowSeconds = 30;

/// How long one comment holds the card before the next slides up.
const Duration _kRotation = Duration(seconds: 6);

// Type metrics for the comment line, stated rather than left to the font.
const double _kNameSize = 11.5;
const double _kNameHeight = 1.25;
const double _kBodySize = 12.5;
const double _kBodyHeight = 1.3;
const double _kLineGap = 3;
const double _kAvatarSize = 30;

/// The height the one-comment slot wants, at this viewer's text scale.
///
/// Applied as a MINIMUM, never as a fixed height. Both lines are `maxLines: 1`
/// so the real height is the same for every comment, and reserving it keeps the
/// card from changing size when one lands -- but reserving it *exactly* is how
/// this overflowed twice. A hard 38 clipped anyone whose font scale was above
/// 1.0; computing the sum instead still left the content and the box the same
/// size to the pixel, and text lays out in fractions, so rounding alone put it
/// one pixel over. A floor cannot be wrong in the direction that clips: if the
/// estimate is short the box simply grows.
double _slotMinHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final lines = scaler.scale(_kNameSize * _kNameHeight) +
      scaler.scale(_kBodySize * _kBodyHeight) +
      _kLineGap;
  // Never shorter than the avatar beside it.
  return lines < _kAvatarSize + 2 ? _kAvatarSize + 2 : lines;
}

/// The conversation about this episode, on the player page, moving with it.
///
/// A count told you a thread existed and nothing more, which is no reason to
/// tap it while an episode is playing. This shows the total and then one real
/// comment, picked by where the playhead is — so the card is worth reading even
/// if it is never opened.
///
/// Anchoring degrades rather than fails. When nothing was written near this
/// moment, or when the embed reports no position at all (a wrapped abyss player
/// keeps its `<video>` cross-origin and sends nothing), it rotates the episode's
/// newest comments instead. That fallback is the normal case on a fresh
/// episode, not an error path.
///
/// For an 18+ title with 18+ mode off there is no conversation to show: the
/// card is one line saying the comments are locked, nothing is fetched, and
/// a tap offers the unlock.
class EpisodeCommentTicker extends StatefulWidget {
  final String targetId;
  final String sheetTitle;

  /// The title this episode belongs to (its detail path or Sub/Dub id):
  /// what the 18+ lock goes by.
  final String titlePath;

  /// The player's position, in whole seconds. Read through a worker rather than
  /// an [Obx] — see [_EpisodeCommentTickerState._onPlayhead].
  final RxInt playhead;

  /// Where the video ends, in screen coordinates, so the thread opens against
  /// the player instead of over it.
  ///
  /// A callback rather than a value because the answer is a measurement of the
  /// live layout, and it is only correct at the moment the sheet opens.
  /// Returning null — or leaving this unset — keeps the sheet's default height,
  /// which is right anywhere there is no player above it.
  final double? Function()? resolveSheetTop;

  const EpisodeCommentTicker({
    super.key,
    required this.targetId,
    required this.sheetTitle,
    required this.titlePath,
    required this.playhead,
    this.resolveSheetTop,
  });

  /// The line shown in place of the conversation while it is locked, for
  /// tests.
  static const Key lockedKey = ValueKey('episode-comments-locked');

  @override
  State<EpisodeCommentTicker> createState() => _EpisodeCommentTickerState();
}

class _EpisodeCommentTickerState extends State<EpisodeCommentTicker> {
  EpisodeCommentTimeline _timeline = const EpisodeCommentTimeline();
  bool _loading = true;

  /// The comment on screen. Held rather than recomputed in build, so a rebuild
  /// for any other reason cannot restart the animation.
  AnimeComment? _showing;

  /// Position within the current pool, so rotation walks it instead of flipping
  /// between the same two entries.
  int _cursor = 0;

  Timer? _rotation;
  Worker? _playheadWorker;

  /// Viewer preference: hide the conversation entirely (spoilers, clutter).
  /// Persisted globally — see episode_comment_visibility.dart. While hidden
  /// the card neither fetches nor rotates; the row costs one line.
  bool _hidden = false;

  /// Whether a timeline fetch has happened for the current target, so Show
  /// after a hidden start knows to load rather than resume.
  bool _everLoaded = false;

  /// The conversation is closed to this viewer: the title is known to be
  /// 18+ with 18+ mode off, or the backend refused the thread for it.
  bool _locked = false;

  Worker? _adultModeWorker;

  bool get _titleLocked => adultTitleLocked(path: widget.titlePath);

  @override
  void initState() {
    super.initState();
    _hidden = episodeCommentsHidden(GetStorage().read(kHideEpisodeCommentsKey));
    _locked = _titleLocked;
    if (!_hidden) _start();
    // The mode changing under an open card: on, the conversation loads;
    // off, an 18+ title's goes away at once.
    final mode = AdultMode.loaded;
    if (mode != null) {
      _adultModeWorker = ever<bool>(mode.enabled, _onAdultMode);
    }
  }

  void _onAdultMode(bool on) {
    if (!mounted) return;
    if (on) {
      if (!_locked) return;
      setState(() {
        _locked = false;
        _loading = true;
      });
      if (!_hidden) _start();
    } else if (_titleLocked) {
      _lock();
    }
  }

  /// Takes the conversation off the card and stops following the episode.
  void _lock() {
    _rotation?.cancel();
    _playheadWorker?.dispose();
    _playheadWorker = null;
    setState(() {
      _locked = true;
      _loading = false;
      _timeline = const EpisodeCommentTimeline();
      _showing = null;
      _cursor = 0;
    });
  }

  /// Begins the live behavior: fetch, then follow the playhead. A locked
  /// conversation is neither fetched nor followed.
  void _start() {
    if (_locked) return;
    _everLoaded = true;
    _load();
    // A worker, not an Obx: the playhead ticks once a second and almost every
    // tick chooses the same comment. Rebuilding this subtree sixty times a
    // minute to redraw the same row is exactly the cost a budget phone cannot
    // absorb while it is decoding video.
    _playheadWorker?.dispose();
    _playheadWorker = ever<int>(widget.playhead, _onPlayhead);
  }

  void _setHidden(bool hidden) {
    GetStorage().write(kHideEpisodeCommentsKey, hidden);
    setState(() => _hidden = hidden);
    if (hidden) {
      _rotation?.cancel();
      _playheadWorker?.dispose();
      _playheadWorker = null;
    } else if (!_everLoaded) {
      _start();
    } else {
      _playheadWorker = ever<int>(widget.playhead, _onPlayhead);
      _restartRotation();
    }
  }

  @override
  void didUpdateWidget(EpisodeCommentTicker old) {
    super.didUpdateWidget(old);
    // The card is keyed on the target, so this is belt and braces — but a card
    // still previewing the previous episode's conversation is a specific and
    // confusing kind of wrong.
    if (old.targetId != widget.targetId) {
      _showing = null;
      _cursor = 0;
      if (!_locked) _load();
    }
    if (old.playhead != widget.playhead) {
      _playheadWorker?.dispose();
      _playheadWorker = ever<int>(widget.playhead, _onPlayhead);
    }
  }

  @override
  void dispose() {
    _rotation?.cancel();
    _playheadWorker?.dispose();
    _adultModeWorker?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.targetId.isEmpty || !Get.isRegistered<CommentService>()) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final timeline = await Get.find<CommentService>()
        .timeline(targetId: widget.targetId, titlePath: widget.titlePath);
    if (!mounted) return;
    // Refused by the backend (a title nobody here knew to be 18+ yet), or
    // locked while the answer was on its way: nothing of it is shown.
    if (timeline.locked || _locked) {
      if (!_locked) _lock();
      return;
    }
    setState(() {
      _timeline = timeline;
      _loading = false;
      _cursor = 0;
      _showing = null;
    });
    _select(reset: true);
    _restartRotation();
  }

  /// The comments eligible right now: those anchored near the playhead when
  /// there are any, otherwise the recent pool minus anything anchored ahead of
  /// where the viewer has got to.
  List<AnimeComment> get _pool {
    final at = widget.playhead.value;
    final anchored = _timeline.candidatesAt(at, window: _kAnchorWindowSeconds);
    return anchored.isNotEmpty ? anchored : _timeline.fallbackAt(at);
  }

  void _onPlayhead(int _) => _select();

  /// Picks what to show, and redraws only when that is something new.
  void _select({bool reset = false}) {
    if (!mounted) return;
    final pool = _pool;
    if (pool.isEmpty) {
      if (_showing != null) setState(() => _showing = null);
      return;
    }
    if (reset || _cursor >= pool.length) _cursor = 0;
    final next = pool[_cursor % pool.length];
    if (_showing?.id == next.id) return;
    setState(() => _showing = next);
  }

  void _restartRotation() {
    _rotation?.cancel();
    _rotation = Timer.periodic(_kRotation, (_) {
      final pool = _pool;
      // Nothing to rotate through: leave the one comment up rather than waking
      // every six seconds to redraw it.
      if (pool.length < 2) return;
      _cursor = (_cursor + 1) % pool.length;
      _select();
    });
  }

  Future<void> _open() async {
    await CommentsSheet.show(
      context,
      targetType: 'episode',
      targetId: widget.targetId,
      title: widget.sheetTitle,
      titlePath: widget.titlePath,
      topInset: widget.resolveSheetTop?.call(),
      capturePosition: () => widget.playhead.value,
    );
    // They almost certainly posted. A card still showing the previous newest
    // comment reads as a failed post.
    if (mounted && !_locked) _load();
  }

  /// The locked line was tapped: the sheet that says why, with the unlock.
  /// A thread the backend refused for a title not yet on the known list has
  /// been recorded by then, so the sheet is the locked one either way.
  Future<void> _openLocked() async {
    await CommentsSheet.show(
      context,
      targetType: 'episode',
      targetId: widget.targetId,
      title: widget.sheetTitle,
      titlePath: widget.titlePath,
      topInset: widget.resolveSheetTop?.call(),
      capturePosition: () => widget.playhead.value,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      // One quiet line, the height of the row above it: no count, no
      // comment, no invitation to write one.
      return Semantics(
        button: true,
        label: '$kCommentsLockedTitle. $kCommentsLockedBody',
        onTap: _openLocked,
        excludeSemantics: true,
        child: InkWell(
          key: EpisodeCommentTicker.lockedKey,
          onTap: _openLocked,
          borderRadius:
              const BorderRadius.vertical(bottom: Radius.circular(12)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(12, 10, 10, 11),
              child: Row(
                children: [
                  Icon(Icons.lock_outline_rounded,
                      color: AppColors.textMuted, size: 16),
                  SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      kCommentsLockedTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                    ),
                  ),
                  SizedBox(width: 8),
                  Text(
                    kAdultUnlockLabel,
                    style: TextStyle(
                      color: AppColors.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (_hidden) {
      // One quiet line. Tapping anywhere on it brings the conversation back —
      // no InkWell-to-sheet here, the only affordance is Show.
      return InkWell(
        onTap: () => _setHidden(false),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 11),
          child: Row(
            children: [
              const Icon(Icons.visibility_off_outlined,
                  color: AppColors.textMuted, size: 16),
              const SizedBox(width: 7),
              const Text(
                'Comments hidden',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
              ),
              const Spacer(),
              const Text(
                'Show',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return InkWell(
      onTap: _open,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(),
            const SizedBox(height: 7),
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: _slotMinHeight(context)),
              child: _slot(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        const Icon(Icons.forum_outlined, color: AppColors.textMuted, size: 16),
        const SizedBox(width: 7),
        Text(
          // An em dash while the count is unknown, not a spinner and not a
          // zero: a spinner here is noise, and "0" is a claim we cannot make
          // yet.
          _loading
              ? 'Comments: —'
              : 'Comments: ${_formatCount(_timeline.total)}',
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 13.5,
            fontWeight: FontWeight.bold,
          ),
        ),
        const Spacer(),
        // Hide is a real button (not part of the card's open-the-sheet tap):
        // 30px hit target inside a 44px row, tooltip for screen readers.
        SizedBox(
          width: 30,
          height: 30,
          child: IconButton(
            padding: EdgeInsets.zero,
            iconSize: 16,
            tooltip: 'Hide comments',
            icon: const Icon(Icons.visibility_off_outlined,
                color: AppColors.textMuted),
            onPressed: () => _setHidden(true),
          ),
        ),
        const Icon(Icons.chevron_right, color: AppColors.textMuted, size: 18),
      ],
    );
  }

  Widget _slot() {
    final showing = _showing;
    if (showing == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Text(
          _loading
              ? 'Loading the conversation…'
              : 'No comments yet — start the conversation.',
          style: const TextStyle(color: AppColors.textFaint, fontSize: 12.5),
        ),
      );
    }

    // RepaintBoundary so the slide does not repaint the rating row above it or
    // the episode list below, and ClipRect so the outgoing comment does not
    // paint outside the card on its way down.
    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previous, if (current != null) current],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.6),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          // Keyed on the comment: without it the switcher sees one widget whose
          // fields changed, and cross-fades nothing.
          child: _CommentLine(key: ValueKey(showing.id), comment: showing),
        ),
      ),
    );
  }
}

/// One comment: picture on the left, who said it and what they said on the
/// right.
class _CommentLine extends StatelessWidget {
  final AnimeComment comment;

  const _CommentLine({super.key, required this.comment});

  @override
  Widget build(BuildContext context) {
    final at = comment.videoPosition;
    // The timecode when there is one, the age when there is not — never both.
    // Two grey numbers beside a name in a 38pt row is a row nobody reads.
    final meta = at != null
        ? formatPlaybackPosition(at)
        : (relativeTimeLabel(
              ageSeconds: comment.ageSeconds,
              iso: comment.createdAtIso,
              mysql: comment.createdAt,
            ) ??
            '');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProfileAvatar(
          photoUrl: comment.photoUrl,
          displayName: comment.displayName,
          uid: comment.uid,
          size: _kAvatarSize,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      comment.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: comment.isVip
                            ? AppColors.gold
                            : AppColors.textMuted,
                        fontSize: _kNameSize,
                        height: _kNameHeight,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      '· $meta',
                      // The same line box as the name beside it: a taller one
                      // would set the row height and break the slot's maths.
                      style: const TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 11,
                        height: _kNameSize * _kNameHeight / 11,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: _kLineGap),
              Text(
                comment.body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: _kBodySize,
                  height: _kBodyHeight,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 1200 -> "1.2k". A four-digit count pushes the chevron off a narrow card.
String _formatCount(int n) {
  if (n < 1000) return '$n';
  final k = n / 1000;
  return '${k.toStringAsFixed(k < 10 ? 1 : 0)}k';
}
