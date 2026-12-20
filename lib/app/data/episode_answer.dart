/// Did our API reply, or did the request never get an answer?
///
/// Pure (test/episode_answer_test.dart). Both catalogues come through here so
/// "the API said no" and "nothing came back" stop being one state: the player
/// used to tell the viewer to check their connection for both, including when
/// the backend had replied `{"success": false}` in half a second.
library;

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/model/episode_info.dart';

/// Whether [error] is a server replying with an error status, as opposed to
/// the request failing on the way (no signal, DNS, a timeout).
///
/// Dio attaches the response only when one arrived.
bool carriesResponse(Object error) =>
    error is DioException && error.response != null;

/// The Hindi API's `/episodeVideoPlayers` body as an [EpisodeInfo].
///
/// Any JSON object is our API replying, with or without `data` in it: an
/// uncached failure is echoed as `{"success": false, "message": ...}` with a
/// 200. Anything else (a captive portal's HTML, an empty body) is not ours,
/// and keeps the connection wording.
EpisodeInfo episodeInfoFromBody(dynamic body) {
  if (body is! Map) return EpisodeInfo.unavailable();
  return EpisodeInfo.fromJson(body['data'], serverAnswered: true);
}

/// The [EpisodeInfo] for a request that threw. Never has servers; says
/// whether the failure was the API's own reply (a 4xx or 5xx).
EpisodeInfo episodeInfoFromError(Object error) =>
    EpisodeInfo.unavailable(serverAnswered: carriesResponse(error));
