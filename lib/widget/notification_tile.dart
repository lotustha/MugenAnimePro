import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:suraj_anime/app/model/notification_model.dart';
import 'package:suraj_anime/app/modules/notification/controllers/notification_controller.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// One notification: a Kiro surface card, a filled container when unread
/// with a primary dot, a hairline when read.
class NotificationTile extends StatelessWidget {
  final NotificationModel notification;
  final NotificationController controller = Get.find();

  NotificationTile({super.key, required this.notification});

  @override
  Widget build(BuildContext context) {
    final unread = !notification.isRead;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: KiroTokens.pageMargin, vertical: KiroTokens.gutterXs),
      child: Material(
        color: unread
            ? KiroTokens.surfaceContainerHigh
            : KiroTokens.surfaceContainer,
        shape: const RoundedRectangleBorder(
          borderRadius: KiroTokens.borderMd,
          side: BorderSide(color: KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (notification.actionUrl != null) {
              // TODO: Implement navigation based on action type
              print("Opening: ${notification.actionUrl}");
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KiroTokens.gutterMd,
                KiroTokens.gutterMd, KiroTokens.gutterXs, KiroTokens.gutterMd),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: KiroTokens.borderSm,
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: notification.imageUrl != null
                        ? CachedNetworkImage(
                            imageUrl: notification.imageUrl!,
                            memCacheWidth: (48 * dpr).round(),
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => const _Glyph(),
                          )
                        : const _Glyph(),
                  ),
                ),
                const SizedBox(width: KiroTokens.gutterMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (unread)
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: const BoxDecoration(
                                  color: KiroTokens.primary,
                                  shape: BoxShape.circle),
                            ),
                          Expanded(
                            child: Text(notification.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.titleMd),
                          ),
                        ],
                      ),
                      if (notification.subTitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(notification.subTitle,
                              style: kKiroRowSubtitle),
                        ),
                      const SizedBox(height: KiroTokens.gutterXs),
                      Text(notification.message, style: KiroText.bodyMd),
                      const SizedBox(height: KiroTokens.gutterXs),
                      Text(
                        DateFormat('d MMM yyyy, HH:mm')
                            .format(notification.timestamp),
                        style: KiroText.labelSm.copyWith(
                            color: KiroTokens.outline,
                            fontFeatures: KiroText.tabular),
                      ),
                    ],
                  ),
                ),
                if (unread)
                  KiroPageIconButton(
                    icon: Icons.done_rounded,
                    tooltip: 'Mark as read',
                    onPressed: () {
                      controller.markAsRead(notification.id);
                    },
                  ),
                KiroPageIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Delete',
                  onPressed: () {
                    controller.deleteNotification(notification.id);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Glyph extends StatelessWidget {
  const _Glyph();

  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: KiroTokens.surfaceContainerHighest,
        child: Icon(Icons.notifications_outlined,
            size: 24, color: KiroTokens.onSurfaceVariant),
      );
}
