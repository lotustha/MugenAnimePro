class NotificationModel {
  final String id;
  final String title;
  final String subTitle;
  final String message;
  final NotificationType type;
  final NotificationPriority priority;
  final DateTime timestamp;
  final DateTime? expiryTime; // Optional expiry date
  final bool isRead;
  final String? actionUrl; // Optional action link
  final NotificationActionType? actionType; // What action to perform
  final String? imageUrl; // Optional image for thumbnail

  NotificationModel({
    required this.id,
    required this.title,
    required this.subTitle,
    required this.message,
    required this.type,
    this.priority = NotificationPriority.normal, // Default is normal
    required this.timestamp,
    this.expiryTime,
    this.isRead = false,
    this.actionUrl,
    this.actionType,
    this.imageUrl,
  });

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    return NotificationModel(
      id: json['id'],
      title: json['title'],
      subTitle: json['subTitle'],
      message: json['message'],
      type: NotificationType.values[json['type']],
      priority: NotificationPriority.values[json['priority'] ?? 1],
      // Default to normal
      timestamp: DateTime.parse(json['timestamp']),
      expiryTime: json['expiryTime'] != null
          ? DateTime.parse(json['expiryTime'])
          : null,
      isRead: json['isRead'] ?? false,
      actionUrl: json['actionUrl'],
      actionType: json['actionType'] != null
          ? NotificationActionType.values[json['actionType']]
          : null,
      imageUrl: json['imageUrl'],
    );
  }

  NotificationModel copyWith({
    String? id,
    String? title,
    String? subTitle,
    String? message,
    NotificationType? type,
    NotificationPriority? priority,
    DateTime? timestamp,
    DateTime? expiryTime,
    bool? isRead,
    String? actionUrl,
    NotificationActionType? actionType,
    String? imageUrl,
  }) {
    return NotificationModel(
      id: id ?? this.id,
      title: title ?? this.title,
      subTitle: subTitle ?? this.subTitle,
      message: message ?? this.message,
      type: type ?? this.type,
      priority: priority ?? this.priority,
      timestamp: timestamp ?? this.timestamp,
      expiryTime: expiryTime ?? this.expiryTime,
      isRead: isRead ?? this.isRead,
      actionUrl: actionUrl ?? this.actionUrl,
      actionType: actionType ?? this.actionType,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'subTitle': subTitle,
      'message': message,
      'type': type.index,
      'priority': priority.index,
      'timestamp': timestamp.toIso8601String(),
      'expiryTime': expiryTime?.toIso8601String(),
      'isRead': isRead,
      'actionUrl': actionUrl,
      'actionType': actionType?.index,
      'imageUrl': imageUrl,
    };
  }
}

enum NotificationType {
  newEpisode,
  recommendation,
  downloadComplete,
  systemUpdate,
  liveEvent,
  subscriptionExpiry,
  userInteraction,
}

enum NotificationPriority {
  low,
  normal,
  high,
}

enum NotificationActionType {
  openAnimeDetail,
  openDownloadPage,
  openSettings,
  openWebPage,
}
