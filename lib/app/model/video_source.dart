class VideoSource {
  final String? type;
  final String? link;
  final String? server;
  final List<dynamic>? sources;
  final List<dynamic>? tracks;
  final String? htmlGuide;

  VideoSource({
    this.type,
    this.link,
    this.server,
    this.sources,
    this.tracks,
    this.htmlGuide,
  });

  factory VideoSource.fromJson(Map<String, dynamic> json) {
    return VideoSource(
      type: json['type'] as String?,
      link: json['link'] as String?,
      server: json['server'].toString(),
      sources: json['sources'] as List<dynamic>?,
      tracks: json['tracks'] as List<dynamic>?,
      htmlGuide: json['htmlGuide'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'link': link,
      'server': server,
      'sources': sources,
      'tracks': tracks,
      'htmlGuide': htmlGuide,
    };
  }
}
