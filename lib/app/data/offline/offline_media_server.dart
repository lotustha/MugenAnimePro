/// Loopback HTTP server that serves downloaded episodes to the native
/// player.
///
/// ExoPlayer (via video_player) is happiest playing HLS over HTTP, so
/// instead of teaching it about file:// playlists we bind a server to
/// 127.0.0.1 on an ephemeral port and hand it
/// `http://127.0.0.1:<port>/<key>/master.m3u8`. Only .m3u8/.ts/.jpg under
/// exactly one download key deep are served; everything else — including the
/// json metadata files that live in the same directories — is a 404.
library;

import 'dart:io';

/// URL path → path relative to the downloads root, or null when the request
/// is anything but `<key>/<file>` (traversal, absolute paths, wrong depth).
///
/// Pure so the security-relevant part is unit-testable.
String? resolveRequestPath(String urlPath) {
  final String decoded;
  try {
    decoded = Uri.decodeComponent(urlPath);
  } on ArgumentError {
    return null;
  }
  if (decoded.contains('..') ||
      decoded.contains('\\') ||
      decoded.contains(':')) {
    return null;
  }
  // '//host/…' is a protocol-relative URL shape, not a downloads path.
  if (decoded.startsWith('//')) return null;
  final parts = decoded.split('/').where((p) => p.isNotEmpty).toList();
  if (parts.length != 2) return null;
  return '${parts[0]}/${parts[1]}';
}

/// Mime for the file kinds the player may request; null = do not serve.
String? mimeForPath(String relativePath) {
  if (relativePath.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
  if (relativePath.endsWith('.ts')) return 'video/mp2t';
  if (relativePath.endsWith('.jpg')) return 'image/jpeg';
  return null;
}

class OfflineMediaServer {
  final Directory downloadsRoot;
  HttpServer? _server;

  OfflineMediaServer(this.downloadsRoot);

  bool get isRunning => _server != null;
  int get port => _server?.port ?? 0;

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen(_handle, onError: (_) {}, cancelOnError: false);
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  Uri playbackUrl(String key) =>
      Uri.parse('http://127.0.0.1:$port/$key/master.m3u8');

  Future<void> _handle(HttpRequest request) async {
    try {
      final rel = resolveRequestPath(request.uri.path);
      final mime = rel == null ? null : mimeForPath(rel);
      if (rel == null || mime == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final file = File('${downloadsRoot.path}${Platform.pathSeparator}'
          '${rel.replaceAll('/', Platform.pathSeparator)}');
      if (!await file.exists()) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      request.response.headers.contentType = ContentType.parse(mime);
      request.response.headers
          .set(HttpHeaders.contentLengthHeader, await file.length());
      await request.response.addStream(file.openRead());
      await request.response.close();
    } catch (_) {
      // A torn-down connection mid-seek is normal; never let it crash the app.
      try {
        await request.response.close();
      } catch (_) {}
    }
  }
}
