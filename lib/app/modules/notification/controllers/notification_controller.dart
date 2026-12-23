import 'package:get/get.dart';

import '../../../model/notification_model.dart';

class NotificationController extends GetxController {
  final RxList<NotificationModel> notifications = <NotificationModel>[].obs;

  @override
  void onInit() {
    super.onInit();
    fetchNotifications();
  }

  void fetchNotifications() {
    // Simulated data (Replace this with API call)
    notifications.assignAll([
      NotificationModel(
        id: "1",
        title: "New Episode Released!",
        subTitle: "One Piece - Episode 1050",
        message: "Watch now before spoilers!",
        type: NotificationType.newEpisode,
        priority: NotificationPriority.high,
        timestamp: DateTime.now().subtract(Duration(minutes: 10)),
        actionUrl: "https://youranimeapp.com/watch/onepiece-1050",
        actionType: NotificationActionType.openAnimeDetail,
        imageUrl: "https://youranimeapp.com/images/onepiece.jpg",
      ),
      NotificationModel(
        id: "2",
        title: "Anime Recommendation",
        subTitle: "We think you’ll love 'Attack on Titan'",
        message: "Based on your watch history.",
        type: NotificationType.recommendation,
        priority: NotificationPriority.normal,
        timestamp: DateTime.now().subtract(Duration(hours: 2)),
        imageUrl: "https://youranimeapp.com/images/aot.jpg",
      ),
    ]);
  }

  void markAsRead(String id) {
    int index = notifications.indexWhere((n) => n.id == id);
    if (index != -1) {
      notifications[index] = notifications[index].copyWith(isRead: true);
      update();
    }
  }

  void deleteNotification(String id) {
    notifications.removeWhere((n) => n.id == id);
    update();
  }
}
