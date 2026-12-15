// app/data/models/hianime_result_model.dart

class HiAnimeResultNotification {
  final String title;
  final String imageUrl;
  final String duration;
  final String detailUrl;
  final int subCount;
  final int? dubCount; // Nullable, as it might not always be present
  final String type;
  final int? episodeCount; // Nullable, as it might not always be present

  HiAnimeResultNotification({
    required this.title,
    required this.imageUrl,
    required this.duration,
    required this.detailUrl,
    required this.subCount,
    this.dubCount,
    required this.type,
    this.episodeCount,
  });

  /// Factory constructor to create a HiAnimeResult instance from a JSON map.
  /// This is used to parse the data received from your backend.
  factory HiAnimeResultNotification.fromJson(Map<String, dynamic> json) {
    return HiAnimeResultNotification(
      title: json['title'] as String? ?? 'Unknown Title',
      imageUrl: json['imageUrl'] as String? ?? '',
      duration: json['duration'] as String? ?? '',
      detailUrl: json['detailUrl'] as String? ?? '',
      subCount: json['subCount'] as int? ?? 0,
      dubCount: json['dubCount'] as int?,
      // Can be null
      type: json['type'] as String? ?? 'TV',
      episodeCount: json['episodeCount'] as int?, // Can be null
    );
  }

  /// Optional: Method to convert a HiAnimeResult instance back to a JSON map.
  /// This can be useful for debugging or caching.
  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'imageUrl': imageUrl,
      'duration': duration,
      'detailUrl': detailUrl,
      'subCount': subCount,
      'dubCount': dubCount,
      'type': type,
      'episodeCount': episodeCount,
    };
  }
}
