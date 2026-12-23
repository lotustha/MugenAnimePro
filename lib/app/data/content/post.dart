import 'package:suraj_anime/app/utils/relative_time.dart';

/// A news post from MugenStream (`GET /api/posts`, `/api/posts/<slug>`).
///
/// The list sends `id, title, slug, summary, featuredImage, createdAt`; the
/// detail adds `content` (HTML). Neither sends a category or a tag today
/// (checked 2026-12-15); [categories] reads them if the API starts to.
///
/// Nothing here is trusted to be present: every field has an empty value, and
/// [isValid] says whether the post can be shown and opened at all.
class Post {
  final String id, title, slug, summary, imageUrl, createdAt;

  /// The article body (HTML). Only the detail endpoint sends it.
  final String? content;

  /// The post's categories, as the API names them: trimmed,
  /// without blanks or repeats (case ignored). Empty when it sends none,
  /// which is every post today. Never guessed from the headline.
  final List<String> categories;

  const Post({
    required this.id,
    required this.title,
    required this.slug,
    this.summary = '',
    this.imageUrl = '',
    this.createdAt = '',
    this.content,
    this.categories = const [],
  });

  factory Post.fromJson(Map json) {
    final image = json['featuredImage'];
    final created = json['createdAt'];
    final content = json['content'];
    return Post(
      id: '${json['id'] ?? ''}',
      title: _trimmed(json['title']),
      slug: _trimmed(json['slug']),
      summary: _firstFilled(json['summary'], json['excerpt']),
      // The source's own file, or nothing: a relative path has no host here.
      imageUrl: image is String && image.startsWith('http') ? image : '',
      createdAt: created is String ? created : '',
      content: content is String ? content : null,
      // Categories only: the API's tags (up to 5 a post, ~900 in all) would
      // turn the chip row into a tag cloud.
      categories: _labels([json['category'], json['categories']]),
    );
  }

  /// The list item's shape, under the API's own key names, so the cached page
  /// reads back through [Post.fromJson]. The body is not cached.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'slug': slug,
        'summary': summary,
        'featuredImage': imageUrl.isEmpty ? null : imageUrl,
        'createdAt': createdAt,
        if (categories.isNotEmpty) 'categories': categories,
      };

  /// A post needs a slug to be opened and a title to be listed.
  bool get isValid => slug.isNotEmpty && title.isNotEmpty;

  /// "3 hours ago", or null when [createdAt] cannot be read. Never a guess:
  /// an undated post shows no age.
  String? get ageLabel => relativeTimeLabel(iso: createdAt);

  /// When it was posted, in local time, or null when [createdAt] cannot be
  /// read.
  DateTime? get createdTime {
    final raw = createdAt.trim();
    return raw.isEmpty ? null : DateTime.tryParse(raw)?.toLocal();
  }
}

/// The names in [sources], in order: each a string, a list of strings, or a
/// list of objects with a `name`, `title`, `label` or `slug`.
List<String> _labels(List<Object?> sources) {
  final out = <String>[];
  final seen = <String>{};
  void add(Object? v) {
    final String? name = v is String
        ? v
        : v is Map
            ? [v['name'], v['title'], v['label'], v['slug']]
                .whereType<String>()
                .firstWhere((s) => s.trim().isNotEmpty, orElse: () => '')
            : null;
    final text = name?.trim() ?? '';
    if (text.isEmpty || !seen.add(text.toLowerCase())) return;
    out.add(text);
  }

  for (final source in sources) {
    if (source is List) {
      source.forEach(add);
    } else {
      add(source);
    }
  }
  return List.unmodifiable(out);
}

String _trimmed(Object? v) => v is String ? v.trim() : '';

/// [first] trimmed, or [second] trimmed when [first] has no text in it.
String _firstFilled(Object? first, Object? second) {
  final text = _trimmed(first);
  return text.isNotEmpty ? text : _trimmed(second);
}
