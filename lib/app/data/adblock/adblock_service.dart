import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_storage/get_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api_service_provider.dart';
import '../api_transport.dart';
import 'ad_env.dart';
import 'ad_failure.dart';
import 'promo_rules.dart';
import 'unlock_config.dart';

/// One HTTP answer, reduced to what the ad-blocker calls need. A non-JSON
/// body (nginx's HTML 404) arrives as `data == null`.
class AdblockReply {
  const AdblockReply(this.status, this.data, {this.etag});
  final int status;
  final Map<String, dynamic>? data;
  final String? etag;
}

/// The wire, so tests can stand in for it.
abstract class AdblockTransport {
  Future<AdblockReply> get(String path,
      {Map<String, String> query = const {}, String? ifNoneMatch});
  Future<AdblockReply> post(String path, Map<String, Object?> body);
}

class DioAdblockTransport implements AdblockTransport {
  DioAdblockTransport();

  static const _fallbackBase = 'https://hindianime.mugenstream.fun';

  Dio? _dio;
  String? _base;

  Dio get _client {
    var base = _fallbackBase;
    if (Get.isRegistered<ApiServiceProvider>()) {
      final b = Get.find<ApiServiceProvider>().serverConfig.hindiAnimeApi;
      if (b.trim().isNotEmpty) base = b.trim();
    }
    if (_dio == null || _base != base) {
      _base = base;
      _dio = apiDio(BaseOptions(
        baseUrl: base,
        connectTimeout: const Duration(seconds: 3),
        sendTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 4),
        responseType: ResponseType.plain,
        // 304, 400, 410 and 429 are answers, not exceptions.
        validateStatus: (s) => s != null && s < 500,
        headers: {'Accept': 'application/json'},
      ));
    }
    return _dio!;
  }

  AdblockReply _reply(Response<dynamic> r) {
    Map<String, dynamic>? data;
    final body = r.data;
    if (body is String && body.trimLeft().startsWith('{')) {
      try {
        final d = jsonDecode(body);
        if (d is Map<String, dynamic>) data = d;
      } catch (_) {}
    } else if (body is Map<String, dynamic>) {
      data = body;
    }
    return AdblockReply(r.statusCode ?? 0, data,
        etag: r.headers.value('etag'));
  }

  @override
  Future<AdblockReply> get(String path,
      {Map<String, String> query = const {}, String? ifNoneMatch}) async {
    final r = await _client.get<dynamic>(path,
        queryParameters: query,
        options: Options(headers: {
          if (ifNoneMatch != null) 'If-None-Match': ifNoneMatch,
        }));
    return _reply(r);
  }

  @override
  Future<AdblockReply> post(String path, Map<String, Object?> body) async {
    final r = await _client.post<dynamic>(path,
        data: jsonEncode(body),
        options: Options(contentType: Headers.jsonContentType));
    return _reply(r);
  }
}

/// One AdMob outcome, as `POST /unlock/event` takes it.
class AdEventRecord {
  AdEventRecord({
    required this.format,
    required this.result,
    this.errorCode,
    this.errorDomain,
    this.errorMessage,
  });

  /// `rewarded | interstitial`.
  final String format;

  /// `loaded | failed | shown | earned | show_failed`.
  final String result;
  final int? errorCode;
  final String? errorDomain;
  final String? errorMessage;

  bool get isFailure => result == 'failed' || result == 'show_failed';
}

/// The event body. [env] carries the provider label only: the hostname sent
/// is the provider's public one ([publicDnsHostFor]), never the phone's.
Map<String, Object?> adEventBody({
  required AdEventRecord e,
  required AdEnv env,
  required String app,
  required String appVersion,
  String? uid,
}) {
  final msg = e.errorMessage ?? '';
  return {
    if (uid != null && uid.isNotEmpty) 'uid': uid,
    'app': app,
    'appVersion':
        appVersion.length > 24 ? appVersion.substring(0, 24) : appVersion,
    'format': e.format,
    'result': e.result,
    if (e.isFailure && e.errorCode != null) 'errorCode': e.errorCode,
    if (e.isFailure && (e.errorDomain ?? '').isNotEmpty)
      'errorDomain': e.errorDomain,
    if (e.isFailure && msg.isNotEmpty)
      'errorMessage': msg.length > 120 ? msg.substring(0, 120) : msg,
    'privateDnsMode': env.dnsMode,
    if (env.dnsMode == 'hostname' && publicDnsHostFor(env.dnsProvider) != null)
      'privateDnsHost': publicDnsHostFor(env.dnsProvider),
    if (env.dnsProvider != null) 'privateDnsProvider': env.dnsProvider,
    'networkType': env.networkType,
    'internetOk': env.online,
  };
}

/// The app side of the ad-blocker response (backend-admin/ADBLOCK_API.md):
/// - AdMob outcome telemetry, queued and sent after a short quiet spell,
///   fire-and-forget, never on the UI path;
/// - the "Ads are blocked" screen's config, cached with its ETag;
/// - our own promo creatives (the unlock fallback and the Home banner).
class AdblockService extends GetxService {
  AdblockService({
    required this.app,
    AdblockTransport? transport,
    this.flushDelay = const Duration(seconds: 2),
    @visibleForTesting this.debugUid,
    @visibleForTesting this.debugVersion,
  }) : transport = transport ?? DioAdblockTransport();

  /// This app's Play package: the server's `app` key.
  final String app;
  final AdblockTransport transport;
  final Duration flushDelay;

  @visibleForTesting
  final String? Function()? debugUid;
  @visibleForTesting
  final String? debugVersion;

  static const _configKey = 'adblockConfig';
  static const _configEtagKey = 'adblockConfigEtag';
  static const _configAtKey = 'adblockConfigAt';
  static const _homeKey = 'promoHomeTop';
  static const _homeAtKey = 'promoHomeTopAt';
  static const _dismissKey = 'promoDismissed';

  final _box = GetStorage();

  /// The current config: the cached one, else the built-in defaults.
  final config = UnlockConfig.defaults().obs;

  @override
  void onInit() {
    super.onInit();
    final raw = _box.read(_configKey);
    if (raw is Map) {
      try {
        config.value = UnlockConfig.fromJson(raw);
      } catch (_) {}
    }
  }

  @override
  void onReady() {
    super.onReady();
    // In the background, after the first frame's work.
    Future<void>.delayed(const Duration(seconds: 3), refreshConfig);
  }

  // ── Config ──────────────────────────────────────────────────────────────

  bool _configInFlight = false;

  /// Fetches the config when the cache is older than its ttl. Never awaited
  /// by an ad path, which reads [config].
  Future<void> refreshConfig({bool force = false}) async {
    if (_configInFlight) return;
    final at = DateTime.tryParse('${_box.read(_configAtKey)}');
    if (!force &&
        !unlockConfigStale(
            fetchedAt: at, ttl: config.value.ttl, now: DateTime.now())) {
      return;
    }
    _configInFlight = true;
    try {
      final etag = _box.read(_configEtagKey);
      final r = await transport
          .get('/unlock/config',
              query: {'app': app},
              ifNoneMatch: etag is String && _box.read(_configKey) is Map
                  ? etag
                  : null)
          .timeout(const Duration(seconds: 6));
      if (r.status == 304) {
        _box.write(_configAtKey, DateTime.now().toIso8601String());
      } else if (r.status == 200 && r.data != null) {
        final cfg = UnlockConfig.fromJson(r.data!);
        config.value = cfg;
        _box.write(_configKey, cfg.toJson());
        if (r.etag != null) _box.write(_configEtagKey, r.etag);
        _box.write(_configAtKey, DateTime.now().toIso8601String());
      }
    } catch (_) {
      // Keeps the cache (or the defaults).
    } finally {
      _configInFlight = false;
    }
  }

  // ── Telemetry ───────────────────────────────────────────────────────────

  final List<(AdEventRecord, AdEnv)> _queue = [];
  Timer? _flushTimer;
  String? _version;

  /// The environment of the latest ad failure, for the unlock route.
  AdEnv lastEnv = AdEnv.unknown;

  /// Records one AdMob outcome. Returns at once: the environment is read and
  /// the event is sent later. Never throws.
  void recordAdEvent(AdEventRecord e) {
    unawaited(_enqueue(e));
  }

  Future<void> _enqueue(AdEventRecord e) async {
    try {
      final env = await AdEnvChannel.read();
      if (e.isFailure) lastEnv = env;
      if (_queue.length >= 30) _queue.removeAt(0);
      _queue.add((e, env));
      _flushTimer?.cancel();
      _flushTimer = Timer(flushDelay, () => unawaited(flush()));
    } catch (_) {}
  }

  String? _uid() {
    final seam = debugUid;
    if (seam != null) return seam();
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  Future<String> _appVersion() async {
    final v = debugVersion ?? _version;
    if (v != null) return v;
    try {
      return _version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return _version = '';
    }
  }

  /// Sends the queue, one event per request, each with a short timeout. A
  /// failure or a 429 drops the event: telemetry is never retried.
  @visibleForTesting
  Future<void> flush() async {
    if (_queue.isEmpty) return;
    final batch = List.of(_queue);
    _queue.clear();
    final version = await _appVersion();
    final uid = _uid();
    for (final (e, env) in batch) {
      try {
        final r = await transport
            .post('/unlock/event', adEventBody(
                e: e, env: env, app: app, appVersion: version, uid: uid))
            .timeout(const Duration(seconds: 3));
        if (r.status == 429) break; // Rate limited: drop the rest.
      } catch (_) {}
    }
  }

  @visibleForTesting
  int get queued => _queue.length;

  /// Classifies [failure] with the environment read now (one cheap call).
  Future<AdFailureClass?> classify(AdLoadFailure? failure) async {
    if (failure == null) return null;
    final env = await AdEnvChannel.read();
    lastEnv = env;
    return classifyAdOutcome(
      result: 'failed',
      errorCode: failure.code,
      errorMessage: failure.message,
      dnsProvider: env.dnsProvider,
      networkType: env.networkType,
      internetOk: env.online,
    );
  }

  // ── House creatives ─────────────────────────────────────────────────────

  /// The promo that may stand in for a blocked or unfilled rewarded ad, or
  /// null (fallback off, nothing eligible, the server unreachable).
  Future<HouseCreative?> fallbackCreative({bool vip = false}) async {
    if (!config.value.fallbackEnabled) return null;
    try {
      final r = await transport.get('/house/next', query: {
        'app': app,
        'slot': 'unlock_fallback',
        if (vip) 'vip': '1',
      }).timeout(const Duration(seconds: 5));
      final d = r.data;
      if (r.status != 200 || d == null) return null;
      if (d['enabled'] == false) return null;
      final secs = d['minSeconds'];
      if (secs is int && secs > 0 && secs != config.value.minSeconds) {
        // The live answer wins over a stale cache for this one showing.
        _liveMinSeconds = secs;
      }
      final c = d['creative'];
      if (c is! Map) return null;
      final creative = HouseCreative.fromJson(c);
      if (creative.id <= 0) return null;
      if (creative.imageUrl.isEmpty && !creative.isVideo) return null;
      return creative;
    } catch (_) {
      return null;
    }
  }

  int? _liveMinSeconds;

  /// Seconds the fallback promo must run before it pays.
  int get fallbackSeconds => _liveMinSeconds ?? config.value.minSeconds;

  /// The Home banner's creatives: from the 30-minute cache, else fetched.
  Future<List<HouseCreative>> homeTop({bool vip = false}) async {
    final rules = config.value.homeTop;
    final at = DateTime.tryParse('${_box.read(_homeAtKey)}');
    final cached = _box.read(_homeKey);
    if (cached is List &&
        promoCacheFresh(
            fetchedAt: at,
            cacheMinutes: rules.cacheMinutes,
            now: DateTime.now())) {
      return _parseList(cached);
    }
    try {
      final r = await transport.get('/house/next', query: {
        'app': app,
        'slot': 'home_top',
      }).timeout(const Duration(seconds: 8));
      final d = r.data;
      if (r.status != 200 || d == null) {
        return cached is List ? _parseList(cached) : const [];
      }
      final list = d['enabled'] == false || d['creatives'] is! List
          ? const <Object?>[]
          : d['creatives'] as List;
      final creatives = _parseList(list);
      _box.write(_homeKey, [for (final c in creatives) c.toJson()]);
      _box.write(_homeAtKey, DateTime.now().toIso8601String());
      return creatives;
    } catch (_) {
      return cached is List ? _parseList(cached) : const [];
    }
  }

  List<HouseCreative> _parseList(List<Object?> raw) => [
        for (final c in raw)
          if (c is Map) HouseCreative.fromJson(c),
      ];

  Map<int, DateTime> dismissals() {
    final d = decodeDismissals(_box.read(_dismissKey));
    final pruned = pruneDismissals(d,
        now: DateTime.now(), dismissDays: config.value.homeTop.dismissDays);
    if (pruned.length != d.length) {
      _box.write(_dismissKey, encodeDismissals(pruned));
    }
    return pruned;
  }

  void dismiss(HouseCreative c) {
    final d = decodeDismissals(_box.read(_dismissKey))
      ..[c.id] = DateTime.now();
    _box.write(_dismissKey, encodeDismissals(d));
    houseEvent(c, 'dismiss');
  }

  /// `impression | click | complete | dismiss`, fire-and-forget. A 410 means
  /// the creative was deleted: it leaves the Home cache.
  void houseEvent(HouseCreative c, String type) {
    unawaited(() async {
      try {
        final r = await transport.post('/house/event', {
          'app': app,
          'creativeId': c.id,
          'slot': c.slot.isEmpty ? 'unlock_fallback' : c.slot,
          'type': type,
          if ((_uid() ?? '').isNotEmpty) 'uid': _uid(),
        }).timeout(const Duration(seconds: 3));
        if (r.status == 410) _forget(c.id);
      } catch (_) {}
    }());
  }

  void _forget(int id) {
    final cached = _box.read(_homeKey);
    if (cached is! List) return;
    _box.write(_homeKey, [
      for (final c in cached)
        if (c is Map && '${c['id']}' != '$id') c,
    ]);
  }
}
