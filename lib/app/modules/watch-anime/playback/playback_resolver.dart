import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/pinned_http_client.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

export 'package:suraj_anime/app/model/app_settings.dart' show PlayerPreference;

/// How one episode on one server will be played.
sealed class PlaybackPlan {
  const PlaybackPlan();
}

/// Direct HLS in the native player.
class NativePlan extends PlaybackPlan {
  final String url;
  final Map<String, String> headers;
  final List<SubtitleTrack> subtitles;

  /// True when the player must not fetch [url] itself: the stream is played
  /// through a local proxy (`StreamProxy`) that makes every request with
  /// [headers], and the player is given the proxy's URL and no headers. Set
  /// for fireplayer streams, whose link is signed for the IP family the
  /// lookup was made over.
  final bool viaProxy;

  const NativePlan(this.url, this.headers, this.subtitles,
      {this.viaProxy = false});
}

/// The existing web player, loading [embedUrl] (the server's `serverId`).
class WebPlan extends PlaybackPlan {
  final String embedUrl;

  /// True when the server has a direct stream to ask for and the viewer wants
  /// the native player, but the lookup never reached the host (no network, a
  /// timeout). Asking again can still land on native; false means the host
  /// answered and there is nothing to ask again for.
  final bool nativeRetryable;

  const WebPlan(this.embedUrl, {this.nativeRetryable = false});
}

/// What one fireplayer lookup came to: a [link], or none because the host
/// declined, or none because the host was never reached ([unreachable]).
class FireplayerLookup {
  final String? link;
  final bool unreachable;

  const FireplayerLookup.link(String this.link) : unreachable = false;
  const FireplayerLookup.declined()
      : link = null,
        unreachable = false;
  const FireplayerLookup.unreachable()
      : link = null,
        unreachable = true;
}

/// Marks the overall budget of [lookUpFireplayer] running out, apart from
/// whatever the lookup itself may throw.
class _NoAnswerInTime implements Exception {
  const _NoAnswerInTime();
}

/// Whether [error] from a fireplayer lookup means the host was never reached
/// (worth asking again) rather than that it answered and declined.
bool _neverReachedHost(Object error) {
  if (error is _NoAnswerInTime) return true;
  if (error is! DioException) return false;
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.connectionError:
      return true;
    case DioExceptionType.unknown:
      final cause = error.error;
      return error.response == null &&
          (cause is SocketException || cause is HandshakeException);
    case DioExceptionType.badCertificate:
    case DioExceptionType.badResponse:
    case DioExceptionType.cancel:
      return false;
  }
}

/// Asks [fireplayerLink] for [embedUrl]'s stream, within [timeout] overall.
///
/// A link, or no link for one of two reasons that must not be mixed up: the
/// host answered without one (null or empty, an error status, an HTML block
/// page, anything else), or the host was never reached (a Dio timeout or
/// connection error, a socket or TLS failure, no answer within [timeout]).
Future<FireplayerLookup> lookUpFireplayer(
  String embedUrl, {
  required Future<String?> Function(String embedUrl) fireplayerLink,
  Duration timeout = const Duration(seconds: 8),
}) async {
  try {
    // Bounded overall: the per-request Dio timeouts do not cap a lookup
    // that takes several requests. Re-wrapped first: the fetcher's future
    // may be a Future<String>, whose timeout() rejects a null fallback.
    Future<String?> lookup() async => fireplayerLink(embedUrl);
    final link = await lookup()
        .timeout(timeout, onTimeout: () => throw const _NoAnswerInTime());
    if (link != null && link.isNotEmpty) return FireplayerLookup.link(link);
    return const FireplayerLookup.declined();
  } catch (e) {
    return _neverReachedHost(e)
        ? const FireplayerLookup.unreachable()
        : const FireplayerLookup.declined();
  }
}

/// The native plan for a fireplayer embed's [link]: fetched with
/// [fireplayerMediaHeaders] (what the downloads send; the ajax
/// [fireplayerHeaders] get a 403 on the playlist), and through the proxy.
NativePlan fireplayerNativePlan(
        String link, String embedUrl, List<SubtitleTrack> subtitles) =>
    NativePlan(link, fireplayerMediaHeaders(embedUrl), subtitles,
        viaProxy: true);

/// Decides native vs web for [server]:
///
///  1. [pref] is web -> web.
///  2. the server has an `hls` source -> native with it and the server's headers.
///  3. the server is a fireplayer embed -> ask [fireplayerLink]; a link means
///     native through the proxy ([fireplayerNativePlan]); null, any error
///     or no answer within [fireplayerTimeout] means web, marked
///     [WebPlan.nativeRetryable] when the host was never reached.
///  4. otherwise -> web.
///
/// Call this only with a freshly fetched [Server]. Never feed it a stored
/// selection: stored sources may hold stale signed URLs.
Future<PlaybackPlan> resolvePlayback(
  Server server,
  PlayerPreference pref, {
  required Future<String?> Function(String embedUrl) fireplayerLink,
  Duration fireplayerTimeout = const Duration(seconds: 8),
}) async {
  final embedUrl = server.serverId;
  if (pref == PlayerPreference.web) return WebPlan(embedUrl);

  for (final s in server.sources) {
    if (s.type == 'hls' && s.file.isNotEmpty) {
      return NativePlan(s.file, server.headers, server.subtitles);
    }
  }

  if (fireplayerVideoId(embedUrl) != null) {
    final found = await lookUpFireplayer(embedUrl,
        fireplayerLink: fireplayerLink, timeout: fireplayerTimeout);
    final link = found.link;
    if (link != null) {
      return fireplayerNativePlan(link, embedUrl, server.subtitles);
    }
    return WebPlan(embedUrl, nativeRetryable: found.unreachable);
  }
  return WebPlan(embedUrl);
}

// On the pinned client: the link is signed for the IP family it is asked
// over, and the stream proxy fetches the media over the same one.
final Dio _fireplayerDio = Dio(BaseOptions(
  connectTimeout: const Duration(seconds: 8),
  receiveTimeout: const Duration(seconds: 8),
))
  ..httpClientAdapter =
      IOHttpClientAdapter(createHttpClient: newPinnedHttpClient);

/// Production [resolvePlayback] `fireplayerLink`: asks the embed host from the
/// device itself (the link is IP-signed, so never via the backend proxy), over
/// the same IP family the stream proxy uses for the media.
Future<String?> fetchFireplayerLink(String embedUrl) async =>
    (await fetchVideo(_fireplayerDio, embedUrl)).securedLink;
