class LatestAnime {
  LatestAnime({
    this.title,
    this.alternateTitle,
    this.imageUrl,
    this.animeLink,
    this.episodeLink,
    this.episodeTitle,
    this.type,
    this.dubType,
  });

  LatestAnime.fromJson(dynamic json) {
    title = json['title'];
    alternateTitle = json['alternateTitle'];
    imageUrl = json['image'];
    animeLink = json['animeLink'];
    episodeLink = json['episodeLink'];
    episodeTitle = json['episodeTitle'];
    type = json['type'];
    dubType = json['dubType'];
  }

  String? title;
  String? alternateTitle;
  String? imageUrl;
  String? animeLink;
  String? episodeLink;
  String? episodeTitle;
  String? type;
  String? dubType;

  LatestAnime copyWith({
    String? title,
    String? alternateTitle,
    String? image,
    String? animeLink,
    String? episodeLink,
    String? episodeTitle,
    String? type,
    String? dubType,
  }) =>
      LatestAnime(
        title: title ?? this.title,
        alternateTitle: alternateTitle ?? this.alternateTitle,
        imageUrl: image ?? this.imageUrl,
        animeLink: animeLink ?? this.animeLink,
        episodeLink: episodeLink ?? this.episodeLink,
        episodeTitle: episodeTitle ?? this.episodeTitle,
        type: type ?? this.type,
        dubType: dubType ?? this.dubType,
      );

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    map['title'] = title;
    map['alternateTitle'] = alternateTitle;
    map['image'] = imageUrl;
    map['animeLink'] = animeLink;
    map['episodeLink'] = episodeLink;
    map['episodeTitle'] = episodeTitle;
    map['type'] = type;
    map['dubType'] = dubType;
    return map;
  }
}
