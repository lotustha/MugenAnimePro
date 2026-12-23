enum WallpaperKind { image, video }

/// A wallpaper from MugenStream (`GET /api/wallpapers`).
///
/// [fileUrl] is the original: a full-size picture on wallhaven or Pinterest,
/// or an mp4. A grid tile never loads it; see [wallpaperTileUrl].
///
/// [thumbUrl] and [previewUrl] are optional. The server does not send them
/// today, and the model only carries them in case it ever does: an image
/// without a thumbnail is valid, and so is a video without a poster.
class Wallpaper {
  final String id, title, fileUrl, thumbUrl, previewUrl, posterUrl, hlsUrl,
      sourceId;
  final WallpaperKind kind;

  /// The server's own HLS transcode is there to play ([hlsUrl]).
  final bool hlsReady;

  const Wallpaper({
    required this.id,
    required this.title,
    required this.fileUrl,
    this.kind = WallpaperKind.image,
    this.thumbUrl = '',
    this.previewUrl = '',
    this.posterUrl = '',
    this.hlsUrl = '',
    this.sourceId = '',
    this.hlsReady = false,
  });

  factory Wallpaper.fromJson(Map json) {
    final title = json['title'];
    final file = json['fileUrl'];
    final hls = _httpUrl(json['hlsUrl']);
    return Wallpaper(
      id: '${json['id'] ?? ''}',
      title: title is String ? title : '',
      fileUrl: file is String ? file.trim() : '',
      // `type` is case-sensitive on the server too; anything else is a picture.
      kind: json['type'] == 'VIDEO' ? WallpaperKind.video : WallpaperKind.image,
      thumbUrl: _httpUrl(json['thumbUrl']),
      previewUrl: _httpUrl(json['previewUrl']),
      posterUrl: _httpUrl(json['posterUrl']),
      hlsUrl: hls,
      sourceId: '${json['sourceId'] ?? ''}',
      hlsReady: json['transcodeStatus'] == 'ready' && hls.isNotEmpty,
    );
  }

  /// The API's own key names, so the cached page reads back through
  /// [Wallpaper.fromJson].
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'fileUrl': fileUrl,
        'type': isVideo ? 'VIDEO' : 'IMAGE',
        'sourceId': sourceId.isEmpty ? null : sourceId,
        'thumbUrl': _orNull(thumbUrl),
        'previewUrl': _orNull(previewUrl),
        'posterUrl': _orNull(posterUrl),
        'hlsUrl': _orNull(hlsUrl),
        'transcodeStatus': hlsReady ? 'ready' : null,
      };

  bool get isVideo => kind == WallpaperKind.video;

  /// An id to key it by and a file to open. Nothing else is required.
  bool get isValid => id.isNotEmpty && fileUrl.startsWith('http');
}

String _httpUrl(Object? v) {
  if (v is! String) return '';
  final s = v.trim();
  return s.startsWith('http') ? s : '';
}

String? _orNull(String s) => s.isEmpty ? null : s;

bool _isWeb(Uri uri) => uri.scheme == 'http' || uri.scheme == 'https';

// /full/<xx>/wallhaven-<id>.<ext>; <xx> must be the id's first two characters.
final RegExp _wallhavenFull =
    RegExp(r'^/full/([a-z0-9]{2})/wallhaven-([a-z0-9]{4,8})\.[a-z0-9]{3,4}$');

/// wallhaven's own 432×243 thumbnail for one of its originals:
/// `https://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.png` →
/// `https://th.wallhaven.cc/lg/8g/8gpwmy.jpg`. Always `https` and always
/// `.jpg`, also for a png original. Null for anything that is not exactly a
/// wallhaven original. Never throws.
String? wallhavenThumbUrl(String fileUrl) {
  try {
    final uri = Uri.tryParse(fileUrl);
    // Uri.host is already lower case.
    if (uri == null || !_isWeb(uri) || uri.host != 'w.wallhaven.cc') {
      return null;
    }
    final m = _wallhavenFull.firstMatch(uri.path);
    if (m == null) return null;
    final folder = m.group(1)!;
    final id = m.group(2)!;
    if (!id.startsWith(folder)) return null;
    return 'https://th.wallhaven.cc/lg/$folder/$id.jpg';
  } catch (_) {
    return null;
  }
}

/// Pinterest's 474-pixel-wide rendition of one of its pictures: the same URL
/// with its first path segment replaced by `474x`. A URL that is already
/// `474x` comes back equal to itself. Null for anything that is not an
/// `i.pinimg.com` picture. Never throws.
String? pinimgThumbUrl(String fileUrl) {
  try {
    final uri = Uri.tryParse(fileUrl);
    if (uri == null || !_isWeb(uri) || uri.host != 'i.pinimg.com') return null;
    final segments = uri.pathSegments;
    if (segments.length < 2) return null;
    return uri
        .replace(pathSegments: ['474x', ...segments.skip(1)]).toString();
  } catch (_) {
    return null;
  }
}

/// The URL a grid tile loads. The first rule that matches wins:
///
/// 1. [Wallpaper.thumbUrl], when the server sent one;
/// 2. a video → its poster, or no picture when it has none (never the mp4);
/// 3. a wallhaven original → wallhaven's thumbnail ([wallhavenThumbUrl]);
/// 4. a Pinterest picture → its `474x` rendition ([pinimgThumbUrl]);
/// 5. any other `http` file → the file itself, decoded at slot size.
///
/// `''` means "no picture": the tile is the plain surface box. Never throws.
String wallpaperTileUrl(Wallpaper w) {
  if (w.thumbUrl.isNotEmpty) return w.thumbUrl;
  if (w.isVideo) return w.posterUrl;
  return wallhavenThumbUrl(w.fileUrl) ??
      pinimgThumbUrl(w.fileUrl) ??
      (w.fileUrl.startsWith('http') ? w.fileUrl : '');
}

/// A tile's width ÷ height: 16/9 when its picture is wallhaven's thumbnail
/// (rule 3 of [wallpaperTileUrl]; that file is a fixed 16:9 crop, so the tile
/// shows all of it), 9/16 for everything else.
double wallpaperTileAspect(Wallpaper w) {
  final wallhaven = w.thumbUrl.isEmpty &&
      !w.isVideo &&
      wallhavenThumbUrl(w.fileUrl) != null;
  return wallhaven ? 16 / 9 : 9 / 16;
}

/// The picture an image preview downloads: [Wallpaper.previewUrl] when the
/// server sent one, else the original. For images only.
String wallpaperPreviewUrl(Wallpaper w) =>
    w.previewUrl.isNotEmpty ? w.previewUrl : w.fileUrl;
