import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

import '../../../../widget/notification_tile.dart';
import '../controllers/notification_controller.dart';

class NotificationScreen extends StatelessWidget {
  final NotificationController controller = Get.put(NotificationController());

  NotificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(
          title: 'Notifications',
          actions: [
            KiroPageIconButton(
              icon: Icons.delete_sweep_outlined,
              tooltip: 'Clear notifications',
              onPressed: () {
                controller.notifications.clear();
              },
            ),
          ],
        ),
        body: GetBuilder<NotificationController>(
          builder: (controller) {
            if (controller.notifications.isEmpty) {
              return const KiroEmptyState(
                icon: Icons.notifications_none_rounded,
                title: 'No notifications',
                body: 'New episodes of the anime you follow show up here.',
              );
            }
            return ListView.builder(
              padding:
                  const EdgeInsets.symmetric(vertical: KiroTokens.gutterSm),
              itemCount: controller.notifications.length,
              itemBuilder: (context, index) {
                // Each row, not the list: on a tablet the rows are a centred
                // column and the list still scrolls from the margins.
                return CenteredColumn(
                  child: NotificationTile(
                      notification: controller.notifications[index]),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
