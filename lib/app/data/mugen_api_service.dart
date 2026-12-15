import 'dart:math';

import 'package:dio/dio.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/catalog_app.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';

class MugenApiService extends GetxService {
  static const String baseUrl = 'https://mugenstream.fun';

  /// Slug for Suraj Anime in the MugenStream catalog (register it there too).
  static const String appSlug = 'suraj-anime';

  final Dio _dio = apiDio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    headers: {'Content-Type': 'application/json'},
  ));

  // Posts and wallpapers live in MugenContentApi
  // (lib/app/data/content/mugen_content_api.dart), not here.

  // ── App Catalog (cross-promotion) ──────────────────────────────────────────

  static const String _selfPackage = 'com.surajanime.watch';

  List<CatalogApp>? _catalogCache;

  /// Our other published apps, excluding this one. Empty list on any failure
  /// — callers just hide the section. Cached for the session.
  Future<List<CatalogApp>> getCatalogApps() async {
    if (_catalogCache != null) return _catalogCache!;
    try {
      final res = await _dio.get('/api/apps');
      final list = res.data is List ? res.data as List : [];
      final apps = <CatalogApp>[];
      for (final item in list) {
        if (item is! Map) continue;
        if (item['published'] == false) continue;
        final slug = (item['slug'] ?? '').toString();
        final pkg = (item['packageName'] ?? '').toString();
        if (slug == appSlug || pkg == _selfPackage) continue;
        final name = (item['name'] ?? '').toString();
        if (name.isEmpty) continue;
        final icon = (item['iconUrl'] ?? '').toString();
        apps.add(CatalogApp(
          slug: slug,
          name: name,
          tagline: (item['tagline'] ?? '').toString(),
          iconUrl: icon.isEmpty
              ? null
              : (icon.startsWith('http') ? icon : '$baseUrl$icon'),
          pageUrl: slug.isEmpty ? baseUrl : '$baseUrl/apps/$slug',
        ));
      }
      _catalogCache = apps;
      return apps;
    } catch (_) {
      return const [];
    }
  }

  // ── In-App Messages (pull) ─────────────────────────────────────────────────

  static const _deviceIdKey = 'mugen_device_id';

  /// Anonymous device id used for impression/click de-duplication server-side.
  String deviceId() {
    final box = GetStorage();
    var id = box.read<String>(_deviceIdKey);
    if (id == null) {
      final rnd = Random();
      id = List.generate(32, (_) => rnd.nextInt(16).toRadixString(16)).join();
      box.write(_deviceIdKey, id);
    }
    return id;
  }

  Future<List<MugenStreamMessage>> getInAppMessages() async {
    try {
      final res = await _dio.get('/api/in-app-messages', queryParameters: {
        'app': appSlug,
        'deviceId': deviceId(),
      });
      final list = res.data is List ? res.data as List : [];
      return list
          .map((e) => MugenStreamMessage.fromJson(e as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));
    } catch (_) {
      return [];
    }
  }

  /// [event] is 'impression' or 'click'.
  Future<void> trackInAppEvent(String messageId, String event) async {
    try {
      await _dio.post('/api/in-app-messages/track', data: {
        'messageId': messageId,
        'event': event,
        'deviceId': deviceId(),
      });
    } catch (_) {}
  }

  // ── Token Registration ─────────────────────────────────────────────────────

  Future<void> registerFcmToken(String token) async {
    try {
      await _dio.post('/api/notifications',
          data: {'token': token, 'platform': 'android'});
    } catch (_) {}
  }

  Future<void> unregisterFcmToken(String token) async {
    try {
      await _dio.delete('/api/notifications', data: {'token': token});
    } catch (_) {}
  }
}
