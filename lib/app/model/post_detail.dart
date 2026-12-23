class PostDetail {
  PostDetail({
    this.id,
    this.title,
    this.slug,
    this.content,
    this.featuredImage,
    this.author,
    this.publishedAt,
  });

  PostDetail.fromJson(dynamic json) {
    id = json['id'];
    title = json['title'];
    slug = json['slug'];
    content = json['content'];
    featuredImage = json['featured_image'];
    author = json['author'];
    publishedAt = json['published_at'];
  }
  num? id;
  String? title;
  String? slug;
  String? content;
  String? featuredImage;
  String? author;
  String? publishedAt;
  PostDetail copyWith({
    num? id,
    String? title,
    String? slug,
    String? content,
    String? featuredImage,
    String? author,
    String? publishedAt,
  }) =>
      PostDetail(
        id: id ?? this.id,
        title: title ?? this.title,
        slug: slug ?? this.slug,
        content: content ?? this.content,
        featuredImage: featuredImage ?? this.featuredImage,
        author: author ?? this.author,
        publishedAt: publishedAt ?? this.publishedAt,
      );
  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    map['id'] = id;
    map['title'] = title;
    map['slug'] = slug;
    map['content'] = content;
    map['featured_image'] = featuredImage;
    map['author'] = author;
    map['published_at'] = publishedAt;
    return map;
  }
}
