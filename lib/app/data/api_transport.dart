import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/utils/utf16_safety.dart';
import 'package:dio/io.dart';
import 'package:flutter/widgets.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';

/// How long an idle connection to the API is kept open.
///
/// Dart's HttpClient drops an idle socket after 15 seconds; nginx on the box
/// keeps one for 60. The app's users sit ~500 ms of RTT from the server
/// (India/Nepal mobile to a French VPS, measured 2026-09-04 at 521 ms mean
/// across live connections, 64% of them retransmitting), so every reconnect
/// is TCP + TLS — two to three round trips, one to one and a half seconds —
/// before the first byte of a response the server produced in 40 ms. Holding
/// the socket for most of nginx's window means one handshake per browsing
/// session instead of one per tap. Under nginx's 60 so the client, not the
/// server, is the one that closes; a request on a socket the server has just
/// dropped is a retry and another handshake.
const Duration kApiIdleTimeout = Duration(seconds: 50);

/// A Dio for our own API, with the connection kept warm — see
/// [kApiIdleTimeout]. Everything that talks to `hindiAnimeApi` should be
/// built through here so the pool is shared per instance and tuned once, and
/// so the viewer's 18+ choice rides along -- see [AdultModeInterceptor]. The
/// interceptor only touches requests to the `hindiAnimeApi` host, so the
/// clients built here for other hosts (anikoto, MugenStream) are untouched.
Dio apiDio(BaseOptions options) {
  final dio = Dio(options);
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () => HttpClient()..idleTimeout = kApiIdleTimeout,
  );
  dio.interceptors.add(AdultModeInterceptor.live());
  withUtf16Repair(dio);
  return dio;
}

/// Runs [action] once per burst of [call]s, [after] the last one.
///
/// The `/user` sync POSTs the whole account (favourites, history, topics) and
/// used to fire on every mutation — an episode start updates history and the
/// watched list back to back, a favourite toggle writes twice — so a single
/// tap could cost two or three identical round trips on a path where each
/// one is half a second. Trailing-edge: the state that ships is always the
/// state after the last write in the burst, which is the only one that
/// matters because every POST carries everything.
class Coalescer {
  Coalescer(this.after);

  final Duration after;
  Timer? _timer;

  /// Whether a call is waiting to fire (test hook).
  bool get pending => _timer?.isActive ?? false;

  void call(void Function() action) {
    _timer?.cancel();
    _timer = Timer(after, action);
  }

  /// Drops anything pending without running it.
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Keeps refetchable caches off the disk while the app is on screen.
///
/// A GetStorage write is not one key: it encodes the WHOLE box to JSON twice
/// (the file, then its backup) on the UI thread, and a feed cache is written
/// exactly when its screen swaps the skeleton for content. [put] changes the
/// box in memory only, which is all a later read needs, and the box is
/// written once when the app leaves the screen. Any ordinary `write` to the
/// same box carries these values to disk with it, sooner.
///
/// Only for what the network gives back. A process killed in the foreground
/// loses the puts since the last write, and the next launch paints the cache
/// from before them, as it does after a failed refresh. What a person saved
/// (lists, history, settings, sign-in, the server config) keeps using
/// `write`.
///
/// No timer on purpose: a save a moment later would land the two encodes on
/// the first scroll of the fresh content, a worse place than the swap.
class WriteBehind with WidgetsBindingObserver {
  WriteBehind._();
  static final WriteBehind instance = WriteBehind._();

  final Set<GetStorage> _dirty = <GetStorage>{};
  bool _observing = false;

  /// Whether a box is waiting for [flush] (test hook).
  bool get pending => _dirty.isNotEmpty;

  void put(GetStorage box, String key, dynamic value) {
    box.writeInMemory(key, value);
    _dirty.add(box);
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
  }

  /// Writes every box that has puts not yet on disk.
  void flush() {
    final boxes = _dirty.toList();
    _dirty.clear();
    for (final box in boxes) {
      unawaited(box.save());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Not `inactive`: that is also the notification shade and a permission
    // dialog, with the app still on screen.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      flush();
    }
  }
}

/// Whether [a] and [b] are the same JSON, compared deep and in order.
///
/// For asking "would this write change anything?" before a GetStorage write,
/// which costs two encodes of the whole box. False when either side cannot
/// be encoded: the caller then writes, as it would have without asking.
bool sameJson(Object? a, Object? b) {
  try {
    return jsonEncode(a) == jsonEncode(b);
  } catch (_) {
    return false;
  }
}
