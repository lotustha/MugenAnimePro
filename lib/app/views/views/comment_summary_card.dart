import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../data/comment_service.dart';
import '../../utils/relative_time.dart';
import '../../../theme/app_color.dart';
import 'comments_sheet.dart';
import 'profile_avatar.dart';

const _accent = AppColors.text;

/// The conversation, previewed on the detail page.
///
/// A bare "Comments" button told you nothing: not whether anyone was talking,
/// not what about. This shows the count, the newest comment and the newest
/// reply to it, so the card is worth reading even if it is never tapped — and
/// gives a reason to tap when it is.
///
/// Deliberately one request ([CommentService.summary]) rather than three, so
/// the card appears in one step instead of assembling itself on screen.
class CommentSummaryCard extends StatefulWidget {
  final String targetType;
  final String targetId;
  final String title;

  /// The title the thread belongs to (its detail path or Sub/Dub id): what
  /// the 18+ lock goes by.
  final String titlePath;

  const CommentSummaryCard({
    super.key,
    required this.targetType,
    required this.targetId,
    required this.title,
    required this.titlePath,
  });

  @override
  State<CommentSummaryCard> createState() => _CommentSummaryCardState();
}

class _CommentSummaryCardState extends State<CommentSummaryCard> {
  final _service = Get.find<CommentService>();
  CommentSummary _summary = const CommentSummary();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CommentSummaryCard old) {
    super.didUpdateWidget(old);
    // The detail page rewrites its target once the backend answers, so the card
    // has to follow rather than keep previewing the previous title's thread.
    if (old.targetId != widget.targetId) _load();
  }

  /// Whether the conversation is closed to this viewer: its title is known
  /// to be 18+ with 18+ mode off, or the backend refused the thread for it.
  bool get _locked =>
      _summary.locked ||
      commentsLockedFor(
          targetType: widget.targetType, titlePath: widget.titlePath);

  Future<void> _load() async {
    // Nothing is asked about a title already known to be closed.
    if (widget.targetId.isEmpty ||
        commentsLockedFor(
            targetType: widget.targetType, titlePath: widget.titlePath)) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final summary = await _service.summary(
      targetType: widget.targetType,
      targetId: widget.targetId,
      titlePath: widget.titlePath,
    );
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _loading = false;
    });
  }

  Future<void> _open() async {
    await CommentsSheet.show(
      context,
      targetType: widget.targetType,
      targetId: widget.targetId,
      title: widget.title,
      titlePath: widget.titlePath,
    );
    // Reload on the way back: they may have added the newest comment themselves,
    // and a card still showing the previous one reads as a failed post.
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    // A locked title's card is not drawn: neither a count nor a comment.
    if (widget.targetId.isEmpty || _locked) return const SizedBox.shrink();

    return InkWell(
      onTap: _open,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.forum_outlined, color: _accent, size: 18),
                const SizedBox(width: 8),
                Text(
                  _loading ? 'Comments' : _headline,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontWeight: FontWeight.bold,
                    fontSize: 14.5,
                  ),
                ),
                const Spacer(),
                const Icon(Icons.chevron_right,
                    color: AppColors.textMuted, size: 20),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: SizedBox(
                    height: 14,
                    width: 14,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: _accent)),
              )
            else if (_summary.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 26),
                child: Text('No comments yet — start the conversation.',
                    style:
                        TextStyle(color: AppColors.textFaint, fontSize: 12.5)),
              )
            else ...[
              const SizedBox(height: 10),
              _preview(_summary.latest!, isReply: false),
              if (_summary.latestReply != null) ...[
                const SizedBox(height: 8),
                // Indented and marked, so the relationship is readable without
                // drawing a thread line the card has no room for.
                Padding(
                  padding: const EdgeInsets.only(left: 26),
                  child: _preview(_summary.latestReply!, isReply: true),
                ),
                // Only the newest reply is previewed, so say when there are
                // others rather than implying the conversation ends here.
                if (_summary.latest!.replyCount > 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 52, top: 4),
                    child: Text(
                      "+${_summary.latest!.replyCount - 1} more "
                      "${_summary.latest!.replyCount - 1 == 1 ? 'reply' : 'replies'}",
                      style: const TextStyle(color: _accent, fontSize: 11.5),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  String get _headline {
    final n = _summary.total;
    if (n == 0) return 'Comments';
    return n == 1 ? '1 comment' : '$n comments';
  }

  Widget _preview(AnimeComment c, {required bool isReply}) {
    final age = relativeTimeLabel(
        ageSeconds: c.ageSeconds, iso: c.createdAtIso, mysql: c.createdAt);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isReply)
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 6),
            child: Icon(Icons.subdirectory_arrow_right,
                color: AppColors.textFaint, size: 14),
          ),
        ProfileAvatar(
          photoUrl: c.photoUrl,
          displayName: c.displayName,
          uid: c.uid,
          size: isReply ? 18 : 22,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      c.displayName,
                      style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: isReply ? 11 : 11.5,
                          fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (age != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      '· $age',
                      style: TextStyle(
                          color: AppColors.textFaint,
                          fontSize: isReply ? 10 : 10.5),
                    ),
                  ],
                ],
              ),
              Text(
                c.body,
                // Two lines: enough to know whether the thread is worth
                // opening, not so much that the card becomes the thread.
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: AppColors.text,
                    fontSize: isReply ? 12.5 : 13,
                    height: 1.35),
              ),
            ],
          ),
        ),
        if (!isReply && c.reactionCount > 0) ...[
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.favorite, color: _accent, size: 12),
              const SizedBox(width: 3),
              Text('${c.reactionCount}',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11.5)),
            ],
          ),
        ],
      ],
    );
  }
}
