import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_shared.dart';
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/theme/app_color.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

IconData readStatusIcon(String s) => switch (s) {
      'reading' => Icons.auto_stories_outlined,
      'plan_to_read' => Icons.bookmark_add_outlined,
      'completed' => Icons.check_circle_outline,
      'on_hold' => Icons.pause_circle_outline,
      'dropped' => Icons.cancel_outlined,
      _ => Icons.bookmark_add_outlined,
    };

/// The tint of a status icon. Never used as a fill.
Color readStatusColor(String s) => switch (s) {
      'reading' => KiroTokens.primary,
      'completed' => AppColors.success,
      'plan_to_read' => KiroTokens.tertiary,
      'on_hold' => AppColors.gold,
      'dropped' => KiroTokens.error,
      _ => KiroTokens.tertiary,
    };

/// Status picker: the five readlist statuses plus remove. Tapping the
/// current status again leaves it unchanged (Remove is explicit). Signed
/// out, the sheet never opens: the viewer is sent to sign in.
Future<void> showReadlistSheet(
    BuildContext context, MangaDetailController c) async {
  if (!c.requireSignIn()) return;
  final current = c.readlistEntry?.status;
  final title = c.detail.value?.title ?? '';
  final picked = await KiroSheet.show<({String? status})>(
    context,
    title: title.isEmpty ? 'Readlist' : title,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final s in MangaApi.readStatuses)
          KiroListRow(
            key: ValueKey('readstatus-$s'),
            leading: Icon(readStatusIcon(s),
                size: 22,
                color: s == current
                    ? readStatusColor(s)
                    : KiroTokens.onSurfaceVariant),
            title: readStatusLabel(s),
            trailing: s == current
                ? const Icon(Icons.check_rounded,
                    size: 22, color: KiroTokens.onSurface)
                : null,
            onTap: () =>
                Navigator.of(context).pop(s == current ? null : (status: s)),
          ),
        if (current != null)
          KiroListRow(
            key: const ValueKey('readstatus-remove'),
            icon: Icons.delete_outline,
            title: 'Remove from readlist',
            titleColor: KiroTokens.error,
            onTap: () => Navigator.of(context).pop((status: null)),
          ),
      ],
    ),
  );
  if (picked != null) await c.setReadStatus(picked.status);
}

/// Score (1–10) and new-chapter alerts for a title on the viewer's readlist.
/// Renders nothing when the title isn't on the readlist. Both controls are
/// optimistic and roll back with a notice when the server refuses.
class ReadlistExtras extends StatelessWidget {
  final MangaDetailController c;
  const ReadlistExtras({super.key, required this.c});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (c.readlistEntry == null) return const SizedBox.shrink();
      final score = c.score;
      final notify = c.notify;
      return Container(
        key: const ValueKey('manga-readlist-extras'),
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        child: Row(
          children: [
            Text(score == null ? 'Rate' : '$score/10',
                style: TextStyle(
                    color: score == null
                        ? KiroTokens.onSurfaceVariant
                        : AppColors.gold,
                    fontWeight: FontWeight.w800,
                    fontSize: 13)),
            const SizedBox(width: 6),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 1; i <= 10; i++)
                      Semantics(
                        button: true,
                        label: 'Score $i',
                        selected: score == i,
                        child: InkResponse(
                          key: ValueKey('manga-score-$i'),
                          radius: 16,
                          // Tapping the current score again clears it.
                          onTap: () => c.setScore(score == i ? null : i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 1.5, vertical: 6),
                            child: Icon(
                              score != null && i <= score
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 22,
                              color: score != null && i <= score
                                  ? AppColors.gold
                                  : KiroTokens.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('manga-notify-toggle'),
              tooltip: notify
                  ? 'New-chapter alerts on'
                  : 'Notify me about new chapters',
              onPressed: c.toggleNotify,
              icon: Icon(
                notify
                    ? Icons.notifications_active
                    : Icons.notifications_off_outlined,
                color:
                    notify ? KiroTokens.tertiary : KiroTokens.onSurfaceVariant,
                size: 22,
              ),
            ),
          ],
        ),
      );
    });
  }
}
