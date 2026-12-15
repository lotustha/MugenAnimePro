/// Per-host HTTP headers some image CDNs require.
///
/// mangabats' image CDN (`*.2xstorage.com`) refuses requests without its
/// `Referer`. Suraj's manga endpoints send `imageHeaders` alongside every
/// catalogue payload whose image URLs need them. We remember the headers per
/// host so any widget showing one of those URLs can attach them, without
/// threading headers through every model and constructor.
class ImageHeaders {
  ImageHeaders._();

  static final Map<String, Map<String, String>> _byHost = {};

  /// Headers to send for [url], or null when none are needed.
  ///
  /// mangabats' CDN hosts (`img-rN.2xstorage.com`) always get its Referer,
  /// even before any payload registered them: the reading-data endpoints
  /// (continue, history, readlist) carry thumbnails but no `imageHeaders`.
  static Map<String, String>? forUrl(String url) {
    final host = Uri.tryParse(url)?.host;
    if (host == null || host.isEmpty) return null;
    final registered = _byHost[host];
    if (registered != null) return registered;
    if (host == '2xstorage.com' || host.endsWith('.2xstorage.com')) {
      return mangabatsImageHeaders;
    }
    return null;
  }

  /// What the CDN needs (same value the server sends as `imageHeaders`).
  static const mangabatsImageHeaders = {'Referer': 'https://www.mangabats.com/'};

  /// Scan a decoded API payload: if it carries `imageHeaders`, register them
  /// for the host of every absolute URL found inside it. Returns [payload]
  /// unchanged so it can sit inline in a parse chain.
  static T register<T>(T payload) {
    final headers = payload is Map ? payload['imageHeaders'] : null;
    if (headers is! Map || headers.isEmpty) return payload;
    final h = <String, String>{
      for (final e in headers.entries) e.key.toString(): e.value.toString(),
    };
    final hosts = <String>{};
    _collectHosts(payload, hosts, 0);
    for (final host in hosts) {
      _byHost[host] = h;
    }
    return payload;
  }

  // Every manga payload comes from one upstream, so (unlike mugen_app, which
  // mixed covers from several sources) no host is excluded.
  static void _collectHosts(dynamic v, Set<String> out, int depth) {
    if (depth > 6) return;
    if (v is String) {
      if (v.startsWith('http')) {
        final host = Uri.tryParse(v)?.host;
        if (host != null && host.isNotEmpty) out.add(host);
      }
    } else if (v is Map) {
      for (final e in v.entries) {
        if (e.key == 'imageHeaders') continue;
        _collectHosts(e.value, out, depth + 1);
      }
    } else if (v is List) {
      for (final e in v) {
        _collectHosts(e, out, depth + 1);
      }
    }
  }

  /// Test hook.
  static void clear() => _byHost.clear();
}
