/// Talks to fireplayer embed hosts (as-cdn*.top / zephyr*-style) the way
/// their own player page does.
///
/// The `securedLink` these hosts hand out is signed for the REQUESTER'S IP
/// (verified 2026-08-28: a link minted through the backend proxy 403s on any
/// other machine), so this call must always be made from the device itself —
/// never through `hindiAnimeApi`'s /downloadLoadLinks proxy.
library;

import 'dart:convert';

import 'package:dio/dio.dart';

/// Same desktop UA the watch webview presents. Duplicated from the view
/// layer on purpose — a data library must not import a widget file.
const fireplayerDesktopUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/133.0.0.0 Safari/537.36';

final _videoPath = RegExp(r'^/video/([0-9a-fA-F]{32})/?$');

/// The 32-hex fireplayer video id, or null when [embedUrl] is not a
/// fireplayer embed (abyss hosts, garbage, anything else).
///
/// Non-null is also the watch page's "this server can be downloaded" test.
String? fireplayerVideoId(String embedUrl) {
  final uri = Uri.tryParse(embedUrl);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  return _videoPath.firstMatch(uri.path)?.group(1);
}

/// `https://{host}/player/index.php` for the embed's host.
Uri getVideoEndpoint(String embedUrl) {
  final uri = Uri.parse(embedUrl);
  return Uri(scheme: 'https', host: uri.host, path: '/player/index.php');
}

/// Headers the fireplayer ajax endpoint expects; without the Origin/ajax
/// marker it answers HTML instead of JSON. Only for that call: the media is
/// fetched with [fireplayerMediaHeaders].
Map<String, String> fireplayerHeaders(String embedUrl) {
  final uri = Uri.parse(embedUrl);
  return {
    'X-Requested-With': 'XMLHttpRequest',
    'Origin': 'https://${uri.host}',
    'Referer': embedUrl,
    'User-Agent': fireplayerDesktopUa,
  };
}

/// Headers for the media itself: the master, the variant and audio playlists
/// and every segment of the `securedLink`. The host answers 403 to the ajax
/// set above (seen from ExoPlayer, 2026-12-03), and serves a desktop UA with
/// its own origin as Referer. Downloads and the native player both use this,
/// so the two cannot drift apart.
Map<String, String> fireplayerMediaHeaders(String embedUrl) => {
      'User-Agent': fireplayerDesktopUa,
      'Referer': 'https://${Uri.parse(embedUrl).host}/',
    };

class GetVideoResult {
  final bool hls;
  final String? securedLink;
  final String? videoImage;

  const GetVideoResult({required this.hls, this.securedLink, this.videoImage});

  factory GetVideoResult.fromJson(Map<String, dynamic> json) {
    return GetVideoResult(
      hls: json['hls'] == true,
      securedLink: json['securedLink'] as String?,
      videoImage: json['videoImage'] as String?,
    );
  }
}

/// POSTs `do=getVideo` to the embed's own player endpoint.
///
/// Throws [DioException] on transport errors; returns a result whose
/// [GetVideoResult.securedLink] may still be null when the host declines.
Future<GetVideoResult> fetchVideo(Dio dio, String embedUrl) async {
  final id = fireplayerVideoId(embedUrl);
  if (id == null) {
    throw ArgumentError.value(embedUrl, 'embedUrl', 'not a fireplayer embed');
  }
  final response = await dio.postUri<dynamic>(
    getVideoEndpoint(embedUrl).replace(
      queryParameters: {'data': id, 'do': 'getVideo'},
    ),
    data: 'data=$id&do=getVideo',
    options: Options(
      headers: fireplayerHeaders(embedUrl),
      contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
      responseType: ResponseType.json,
    ),
  );
  return parseGetVideoBody(response.data);
}

/// Coerces the getVideo response into a [GetVideoResult].
///
/// dio only auto-decodes JSON when the response carries a JSON content-type;
/// fireplayer serves the body as text/*, so it arrives as a raw String that
/// must be decoded by hand. Throws [FormatException] when the body is neither
/// a decoded map nor valid JSON (e.g. an HTML block page).
GetVideoResult parseGetVideoBody(dynamic body) {
  if (body is Map) {
    return GetVideoResult.fromJson(Map<String, dynamic>.from(body));
  }
  if (body is String) {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      return GetVideoResult.fromJson(Map<String, dynamic>.from(decoded));
    }
  }
  throw const FormatException('getVideo response was not a JSON object');
}
