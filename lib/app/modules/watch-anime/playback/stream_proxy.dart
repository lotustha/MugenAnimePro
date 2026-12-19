/// Loopback HTTP proxy the native player plays a fireplayer stream through.
///
/// A fireplayer `securedLink` is signed for the requester's IP, and the host
/// counts IPv4 and IPv6 as two requesters. The link is looked up by Dart and
/// the media was fetched by ExoPlayer, two network stacks that pick their
/// address family independently: on a phone with both families ExoPlayer got
/// `403` on the playlist of a link that had just been handed out (phone
/// logcat, 2026-12-03). Downloads never had the problem, because there Dart
/// makes every request.
///
/// So the player is given `http://127.0.0.1:<port>/<token>/s?u=<upstream>`
/// instead, and this server makes the real request with the same pinned
/// [HttpClient] family the lookup used ([newPinnedHttpClient]) and the
/// stream's own headers. Playlists come back with every URI pointing here
/// again; everything else is streamed through as it arrives.
///
/// Cleartext to 127.0.0.1 is already allowed for the offline player (see
/// `network_security_config.xml`). The token in the path is random per proxy:
/// another app on the phone that finds the port still cannot use it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show debugPrint;

import 'package:suraj_anime/app/data/offline/pinned_http_client.dart';

/// Starts a proxy that asks upstream with the given headers.
typedef StreamProxyStarter = Future<StreamProxy> Function(
    Map<String, String> headers);

const _kMimePlaylist = 'application/vnd.apple.mpegurl';

/// The one path under the token, and the query parameter with the upstream.
const _kPath = 's';
const _kUpstream = 'u';

/// How long the upstream may take to connect, to answer with its headers, and
/// to send its next piece of a body. A player that gives up sooner closes its
/// connection, which ends the request here too.
const _kConnectTimeout = Duration(seconds: 8);
const _kAnswerTimeout = Duration(seconds: 15);
const _kIdleTimeout = Duration(seconds: 20);

/// Playlists are text and small; this only stops a body that merely starts
/// like one from being held in memory whole.
const _kMaxPlaylistBytes = 8 * 1024 * 1024;

/// Enough of a body to see `#EXTM3U` behind a byte order mark.
const _kSniffBytes = 10;

final _uriAttribute = RegExp(r'URI="([^"]*)"');

/// [text], an HLS playlist fetched from [base], with every URI replaced by
/// [urlFor] of its absolute form: the bare lines (variants, segments) and
/// every `URI="..."` attribute (`#EXT-X-MEDIA`, `#EXT-X-KEY`, `#EXT-X-MAP`,
/// `#EXT-X-I-FRAME-STREAM-INF`...). Relative and root-relative URIs are
/// resolved against [base] first.
///
/// Everything else stays as written, line endings included. So does a URI
/// that is not fetched over http(s) (`data:`, `skd:`).
String rewritePlaylist(
    String text, Uri base, Uri Function(Uri upstream) urlFor) {
  String? through(String reference) {
    if (reference.isEmpty) return null;
    final Uri resolved;
    try {
      resolved = base.resolve(reference);
    } on FormatException {
      return null;
    }
    if (!resolved.isScheme('http') && !resolved.isScheme('https')) return null;
    return urlFor(resolved).toString();
  }

  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final cr = raw.endsWith('\r');
    final line = cr ? raw.substring(0, raw.length - 1) : raw;
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final String out;
    if (trimmed.startsWith('#')) {
      // A tag; a `#` line that is not one is a comment.
      if (!trimmed.startsWith('#EXT')) continue;
      out = line.replaceAllMapped(_uriAttribute, (m) {
        final local = through(m[1]!);
        return local == null ? m[0]! : 'URI="$local"';
      });
    } else {
      out = through(trimmed) ?? line;
    }
    lines[i] = cr ? '$out\r' : out;
  }
  return lines.join('\n');
}

class StreamProxy {
  StreamProxy._(this._server, this._client, this._headers)
      : port = _server.port,
        _token = _newToken();

  final HttpServer _server;
  final HttpClient _client;
  final Map<String, String> _headers;
  final String _token;
  Future<void>? _closing;

  /// The loopback port this proxy answers on.
  final int port;

  /// Binds a proxy on 127.0.0.1 that fetches every upstream URL with
  /// [headers] (the stream's media headers), through [client] or a new
  /// [newPinnedHttpClient]. The client is closed with the proxy.
  static Future<StreamProxy> start(Map<String, String> headers,
      {HttpClient? client}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final proxy = StreamProxy._(
      server,
      (client ?? newPinnedHttpClient())..connectionTimeout = _kConnectTimeout,
      Map.unmodifiable(headers),
    );
    // Each request runs in a guarded zone. When the player has stopped reading
    // (full buffer), the upstream body sits paused mid-read, and closing the
    // client on the way out raises "Connection closed while receiving data"
    // from inside dart:io with no listener left to take it. Unguarded, that
    // reached the app's error handler on every exit from a playing episode
    // (Crashlytics 2ea9f0e5, 4.6k users). Nothing the proxy does is worth
    // reporting: the player has its own error handling for what it asked.
    server.listen(
        (request) => runZonedGuarded(() => unawaited(proxy._handle(request)),
            (e, _) => debugPrint('StreamProxy: dropped $e')),
        onError: (_) {},
        cancelOnError: false);
    return proxy;
  }

  static String _newToken() {
    final random = Random.secure();
    // 24 bytes: 32 characters, no padding.
    return base64Url.encode(List<int>.generate(24, (_) => random.nextInt(256)));
  }

  /// The local URL that fetches [upstream] through this proxy.
  Uri urlFor(Uri upstream) => Uri(
        scheme: 'http',
        host: InternetAddress.loopbackIPv4.address,
        port: port,
        pathSegments: [_token, _kPath],
        queryParameters: {
          _kUpstream:
              base64Url.encode(utf8.encode('$upstream')).replaceAll('=', ''),
        },
      );

  /// The upstream URL [requested] stands for; null for anything that is not
  /// exactly a URL [urlFor] made.
  Uri? _upstreamOf(Uri requested) {
    try {
      final segments = requested.pathSegments;
      if (segments.length != 2 ||
          segments[0] != _token ||
          segments[1] != _kPath) {
        return null;
      }
      final encoded = requested.queryParameters[_kUpstream];
      if (encoded == null || encoded.isEmpty) return null;
      final upstream = Uri.parse(
          utf8.decode(base64Url.decode(base64Url.normalize(encoded))));
      final http = upstream.isScheme('http') || upstream.isScheme('https');
      return http && upstream.host.isNotEmpty ? upstream : null;
    } catch (_) {
      return null;
    }
  }

  /// Shuts the server and the upstream client, cutting whatever is in
  /// flight. Safe to call more than once.
  Future<void> close() => _closing ??= _close();

  /// Run in a guarded zone of its own: dart:io hands the "Connection closed
  /// while receiving data" of an upstream read that was paused (the player's
  /// buffer full) to the zone that force-closes the client, which is the
  /// caller's -- the player's dispose -- not the request's. The request zones
  /// in [start] catch it only when the timing puts it there; this catches the
  /// rest (Crashlytics 2ea9f0e5: its stack is exactly close -> dispose).
  Future<void> _close() {
    final done = Completer<void>();
    runZonedGuarded(() async {
      _client.close(force: true);
      await _server.close(force: true);
      if (!done.isCompleted) done.complete();
    }, (e, _) {
      debugPrint('StreamProxy: dropped on close $e');
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final upstream = _upstreamOf(request.uri);
      if (upstream == null) {
        await _refuse(response, HttpStatus.notFound);
        return;
      }
      final method = request.method.toUpperCase();
      if (method != 'GET' && method != 'HEAD') {
        await _refuse(response, HttpStatus.methodNotAllowed);
        return;
      }

      final asking = _ask(
          method, upstream, request.headers.value(HttpHeaders.rangeHeader));
      final HttpClientResponse answer;
      try {
        answer = await asking.timeout(_kAnswerTimeout);
      } catch (e) {
        if (e is TimeoutException) {
          // An answer that still comes must not hold its connection open.
          unawaited(asking.then<void>((tardy) => tardy.listen(null).cancel(),
              onError: (_) {}));
        }
        // Never reached the host: the player's own error handling takes it.
        await _refuse(response, HttpStatus.badGateway);
        return;
      }
      await _relay(method, upstream, answer, response);
    } catch (_) {
      // A torn-down connection mid-seek is normal; never let it crash the app.
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _refuse(HttpResponse response, int status) async {
    response
      ..statusCode = status
      ..contentLength = 0;
    await response.close();
  }

  Future<HttpClientResponse> _ask(
      String method, Uri upstream, String? range) async {
    final ask = await _client.openUrl(method, upstream);
    // Only the stream's own headers, plus the player's Range: nothing else
    // the player sends is meant for the host.
    _headers.forEach(ask.headers.set);
    if (range != null) ask.headers.set(HttpHeaders.rangeHeader, range);
    return ask.close();
  }

  Future<void> _relay(String method, Uri upstream, HttpClientResponse answer,
      HttpResponse response) async {
    final body = StreamIterator<List<int>>(answer.timeout(_kIdleTimeout));
    try {
      // The start of the body, read to tell a playlist from media.
      final head = <List<int>>[];
      var playlist = false;
      if (method == 'GET' && answer.statusCode == HttpStatus.ok) {
        playlist = _isPlaylistType(answer.headers.contentType);
        if (!playlist) {
          var have = 0;
          while (have < _kSniffBytes && await body.moveNext()) {
            head.add(body.current);
            have += body.current.length;
          }
          playlist = _startsLikePlaylist(head);
        }
      }

      if (playlist) {
        final List<int> rewritten;
        try {
          final bytes = BytesBuilder(copy: false);
          head.forEach(bytes.add);
          while (await body.moveNext()) {
            bytes.add(body.current);
            if (bytes.length > _kMaxPlaylistBytes) {
              throw const FormatException('Playlist too large');
            }
          }
          final text = utf8.decode(bytes.takeBytes(), allowMalformed: true);
          rewritten = utf8.encode(
              rewritePlaylist(text, _answeredFrom(upstream, answer), urlFor));
        } catch (_) {
          // The playlist broke off on its way here.
          await _refuse(response, HttpStatus.badGateway);
          return;
        }
        response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.parse(_kMimePlaylist)
          ..contentLength = rewritten.length
          ..add(rewritten);
        await response.close();
        return;
      }

      // Media, or an error the host answered with: passed on as it is, and
      // as it arrives.
      response.statusCode = answer.statusCode;
      final type = answer.headers.value(HttpHeaders.contentTypeHeader);
      if (type == null) {
        response.headers.removeAll(HttpHeaders.contentTypeHeader);
      } else {
        response.headers.set(HttpHeaders.contentTypeHeader, type);
      }
      for (final name in const [
        HttpHeaders.contentRangeHeader,
        HttpHeaders.acceptRangesHeader,
      ]) {
        final value = answer.headers.value(name);
        if (value != null) response.headers.set(name, value);
      }
      // A body this client inflated no longer has the length the host named.
      final inflated = answer.compressionState ==
          HttpClientResponseCompressionState.decompressed;
      if (!inflated && answer.contentLength >= 0) {
        response.contentLength = answer.contentLength;
      }
      if (method == 'HEAD') {
        await response.close();
        return;
      }
      // addStream reads only as fast as the player takes it, and stops
      // reading when the player's connection is gone.
      await response.addStream(_rest(head, body));
      await response.close();
    } finally {
      // Whatever ended the request, the upstream read ends with it.
      await body.cancel();
    }
  }

  /// [head], then whatever [body] still has.
  static Stream<List<int>> _rest(
      List<List<int>> head, StreamIterator<List<int>> body) async* {
    for (final chunk in head) {
      yield chunk;
    }
    while (await body.moveNext()) {
      yield body.current;
    }
  }

  static bool _isPlaylistType(ContentType? type) =>
      type != null && type.mimeType.toLowerCase().contains('mpegurl');

  static bool _startsLikePlaylist(List<List<int>> head) {
    // Only its first bytes: a chunk of media can be large.
    var start = <int>[];
    for (final chunk in head) {
      start.addAll(chunk.take(_kSniffBytes - start.length));
      if (start.length >= _kSniffBytes) break;
    }
    if (start.length >= 3 &&
        start[0] == 0xEF &&
        start[1] == 0xBB &&
        start[2] == 0xBF) {
      start = start.sublist(3);
    }
    const tag = '#EXTM3U';
    if (start.length < tag.length) return false;
    for (var i = 0; i < tag.length; i++) {
      if (start[i] != tag.codeUnitAt(i)) return false;
    }
    return true;
  }

  /// The URL [answer] finally came from: [asked], or where its redirects
  /// led. A playlist's relative URIs are relative to that.
  static Uri _answeredFrom(Uri asked, HttpClientResponse answer) {
    var url = asked;
    for (final redirect in answer.redirects) {
      url = url.resolveUri(redirect.location);
    }
    return url;
  }
}
