class Season {
  final String? title;
  final String? linkTitle;
  final String? image;
  final String? link;
  final String? season;

  Season({
    this.title,
    this.linkTitle,
    this.image,
    this.link,
    this.season,
  });

  factory Season.fromJson(Map<String, dynamic> json) {
    return Season(
      title: json['title'] as String?,
      linkTitle: json['linkTitle'] as String?,
      image: json['image'] as String?,
      link: json['link'] as String?,
      season: json['season'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'linkTitle': linkTitle,
      'image': image,
      'link': link,
      'season': season,
    };
  }
}
