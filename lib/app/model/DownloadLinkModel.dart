class DownloadLinkModel {
  final String type;
  final String link;
  final String server;
  final List<String> sources;
  final List<String> tracks;
  final String? htmlGuide;

  DownloadLinkModel({
    required this.type,
    required this.link,
    required this.server,
    required this.sources,
    required this.tracks,
    this.htmlGuide,
  });

  factory DownloadLinkModel.fromJson(Map<String, dynamic> json) {
    return DownloadLinkModel(
      type: json['type'] ?? '',
      link: json['link'] ?? '',
      server: json['server'] ?? '',
      sources:
          (json['sources'] as List?)?.map((e) => e.toString()).toList() ?? [],
      tracks:
          (json['tracks'] as List?)?.map((e) => e.toString()).toList() ?? [],
      htmlGuide: json['htmlGuide'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'link': link,
        'server': server,
        'sources': sources,
        'tracks': tracks,
        'htmlGuide': htmlGuide,
      };
}
