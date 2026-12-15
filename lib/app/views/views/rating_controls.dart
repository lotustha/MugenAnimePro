import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/views/views/star_rating.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// Turns a backend link into the id its rating rows are keyed by.
///
/// Strips scheme+host exactly like `SmallAnimeDetail.fromJson` does, because the
/// source domain is not ours: it lives in the Firestore server config and has
/// been swapped more than once. A targetId carrying yesterday's host would
/// silently orphan every vote cast before the swap — the rows stay in the table,
/// the app just never asks for them again — and that is invisible in testing
/// because a fresh install only ever sees the new host.
///
/// Free of BuildContext and of any service, so it is directly testable.
String ratingTargetId(String? url) {
  final raw = url?.trim() ?? '';
  if (raw.isEmpty) return '';
  return raw.replaceFirst(RegExp(r'^https?://[^/]+'), '');
}

/// The summary the server is expected to answer with once [score] lands.
///
/// Used to repaint before the request resolves. WHY compute it rather than just
/// light up the stars: on a barely-rated title the count beside the stars is the
/// one number the user can check against their own tap, so a count that does not
/// move until the network answers reads as a dropped vote and gets re-tapped.
///
/// A re-rate moves the existing vote — the primary key is (uid,targetType,
/// targetId) — so it must not grow the count; only a first vote does.
///
/// Free of plugin state so it is directly testable.
RatingSummary applyOptimisticVote(RatingSummary current, int score) {
  // Refuses rather than clamps, for the reason validateScore documents: a bad
  // score has to render as "nothing happened", never as a vote nobody cast.
  final valid = validateScore(score);
  if (valid == null) return current;

  // A non-null myScore with count 0 can only come from a corrupt payload;
  // treating it as a first vote keeps this from dividing by zero.
  final firstVote = current.myScore == null || current.count <= 0;
  final count = firstVote ? current.count + 1 : current.count;
  final sum = firstVote
      ? current.average * current.count + valid
      : current.average * current.count - current.myScore! + valid;

  // Rounded to 1dp because the server rounds to 1dp: otherwise an optimistic
  // 4.333 visibly snaps to 4.3 the moment the real response arrives.
  final average = double.parse((sum / count).toStringAsFixed(1));
  return RatingSummary(average: average, count: count, myScore: valid);
}

/// Star rating for one target: the aggregate, plus this user's own vote.
///
/// Self-contained on purpose — it finds [RatingService] itself and owns its own
/// state — so a screen adopts ratings by dropping in one widget instead of
/// threading rating state through its GetX controller. Nothing in the app gates
/// on a rating, so nothing else on the page needs to observe it.
class RatingControls extends StatefulWidget {
  /// "anime" or "episode"; the API rejects anything else.
  final String targetType;

  /// Opaque id — build it with [ratingTargetId]. An empty one renders nothing.
  final String targetId;

  /// Single-row layout for space-starved screens (the player page).
  final bool compact;

  final Color color;

  const RatingControls({
    super.key,
    required this.targetType,
    required this.targetId,
    this.compact = false,
    this.color = AppColors.gold,
  });

  @override
  State<RatingControls> createState() => _RatingControlsState();
}

class _RatingControlsState extends State<RatingControls> {
  final RatingService _ratings = Get.find<RatingService>();

  RatingSummary _summary = const RatingSummary.empty();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RatingControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The player page keeps this element alive across episode changes, so the
    // target can change under a live State. Without the reset the next episode
    // inherits the previous one's stars — myScore included, which reads as "I
    // already rated this" on an episode the user has never rated.
    if (oldWidget.targetId != widget.targetId ||
        oldWidget.targetType != widget.targetType) {
      setState(() {
        _summary = const RatingSummary.empty();
        // Cleared with the rest: an in-flight vote for the *previous* episode
        // returns early below, and a stuck true would lock the new episode's
        // stars for the rest of the session.
        _submitting = false;
      });
      _load();
    }
  }

  Future<void> _load() async {
    final requested = widget.targetId;
    if (requested.isEmpty) return;
    final summary = await _ratings.summaryFor(
      targetType: widget.targetType,
      targetId: requested,
    );
    // Two guards, not one: the widget may be gone, or still alive but showing a
    // different episode than the one this response answers for.
    if (!mounted || requested != widget.targetId) return;
    setState(() => _summary = summary);
  }

  Future<void> _onRate(int score) async {
    if (FirebaseAuth.instance.currentUser == null) {
      AppNotice.show(
        title: 'Sign in to rate',
        message:
            'Ratings are saved to your account. Sign in from Settings to rate this ${widget.targetType}.',
        icon: Icons.star_outline_rounded,
      );
      return;
    }
    // A second tap while the first is in flight would race two writes and then
    // repaint with whichever answered last — not necessarily the star the user
    // pressed last.
    if (_submitting) return;

    final previous = _summary;
    final target = widget.targetId;
    setState(() {
      _summary = applyOptimisticVote(previous, score);
      _submitting = true;
    });

    final saved = await _ratings.rate(
      targetType: widget.targetType,
      targetId: target,
      score: score,
    );
    if (!mounted || target != widget.targetId) return;

    setState(() {
      _submitting = false;
      // rate() returns null only when nothing was stored, so the optimistic star
      // has to be taken back: leaving it lit tells the user their vote landed
      // and gives them no reason to retry.
      _summary = saved ?? previous;
    });

    if (saved == null) {
      AppNotice.show(
        title: "Rating didn't save",
        message: 'Check your connection and tap a star again.',
        icon: Icons.wifi_off_rounded,
      );
    }
  }

  /// What the read-only row is allowed to draw.
  ///
  /// Below the threshold the label deliberately withholds the average (see
  /// [shouldShowAverage]); drawing the stars from it anyway would leak the same
  /// number back in graphical form and re-anchor exactly the votes that hiding
  /// it protects.
  double get _visibleAverage =>
      shouldShowAverage(_summary.count) ? _summary.average : 0;

  @override
  Widget build(BuildContext context) {
    // An empty id means the payload carried no usable link. The server rejects a
    // rating keyed on "", so the stars could only ever fail here.
    if (widget.targetId.isEmpty) return const SizedBox.shrink();

    final label = Text(
      ratingLabel(_summary),
      style: TextStyle(
        color: AppColors.textMuted,
        fontSize: widget.compact ? 11.5 : 12.5,
        fontWeight: FontWeight.w600,
      ),
      overflow: TextOverflow.ellipsis,
    );

    final input = StarRating(
      value: (_summary.myScore ?? 0).toDouble(),
      size: widget.compact ? 18 : 22,
      interactive: true,
      onRate: _onRate,
      color: widget.color,
    );

    if (widget.compact) {
      return Row(
        children: [
          input,
          const SizedBox(width: 8),
          Flexible(child: label),
        ],
      );
    }

    // The average row is omitted entirely below the threshold rather than drawn
    // at zero. Five empty stars read as "rated 0 out of 5" — the opposite of
    // "not enough votes yet", and a far worse anchor than the number we are
    // deliberately withholding.
    final showsAverage = shouldShowAverage(_summary.count);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showsAverage) ...[
              StarRating(value: _visibleAverage, size: 16, color: widget.color),
              const SizedBox(width: 8),
            ],
            Flexible(child: label),
          ],
        ),
        const SizedBox(height: 4),
        input,
      ],
    );
  }
}
