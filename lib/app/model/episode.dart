class Episode {
  final String? title;
  final int? id;
  final String? episodeLink;
  final int? order;
  bool isWatched;
  bool isFiller;

  Episode({
    this.title,
    this.id,
    this.episodeLink,
    this.order,
    this.isWatched = false,
    this.isFiller = false,
  });

  Episode copyWith({
    int? id,
    String? title,
    int? order,
    bool? isWatched,
    bool? isFiller,
  }) {
    return Episode(
      id: id ?? this.id,
      title: title ?? this.title,
      order: order ?? this.order,
      isWatched: isWatched ?? this.isWatched,
      isFiller: isFiller ?? this.isFiller,
    );
  }

  // Factory constructor to create an Episode from a map
  factory Episode.fromJson(Map<String, dynamic> json) {
    return Episode(
      title: json['title'] ?? '',
      // Handle null safety with default value
      id: json['id'] ?? 0,
      // Handle null safety with default value
      episodeLink: json['episodeLink'] ?? '',
      // Handle null safety with default value
      order: json['order'] ?? 0,
      isWatched: json['isWatched'] ?? false,
      isFiller: json['isFiller'] ?? false,
    );
  }

  // Method to convert the Episode object to a map
  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'id': id,
      'episodeLink': episodeLink,
      'order': order,
      'isWatched': isWatched,
      'isFiller': isFiller,
    };
  }
}
