import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/utf16_safety.dart';

// Crashlytics 39027fba: "string is not well-formed UTF-16" while building a
// TextSpan, 908 users in a week, mostly on the home screen.
void main() {
  // What a server that cuts an emoji in half sends: valid JSON, half a pair.
  final cut = jsonDecode(
          r'{"title":"Naruto \ud83d","eps":[{"name":"Ep 1 \ude00"}],"n":3}')
      as Map<String, dynamic>;

  testWidgets('the broken text itself is what fails to lay out',
      (tester) async {
    await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr, child: Text(cut['title'] as String)));
    expect(tester.takeException(), isA<ArgumentError>());
  });

  testWidgets('repaired, it lays out', (tester) async {
    await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Text(wellFormedUtf16(cut['title'] as String))));
    expect(tester.takeException(), isNull);
  });

  group('wellFormedUtf16', () {
    test('well-formed text comes back as the same string', () {
      const text = 'Hindi 😀 dub — ok';
      expect(identical(wellFormedUtf16(text), text), isTrue);
      expect(hasLoneSurrogate(text), isFalse);
    });

    test('a lone half, high or low, anywhere, becomes U+FFFD', () {
      expect(wellFormedUtf16('a\uD83D'), 'a�');
      expect(wellFormedUtf16('\uDE00b'), '�b');
      expect(wellFormedUtf16('x\uD83D😀y'), 'x�😀y');
      expect(wellFormedUtf16('😀\uDE00😀'), '😀�😀');
    });
  });

  test('repairJsonStrings fixes nested values in place and keeps the rest', () {
    final data = jsonDecode(jsonEncode({'x': 1})) as Map<String, dynamic>;
    data.addAll(cut);
    final broken = <String>[];
    final out = repairJsonStrings(data, broken.add);
    expect(identical(out, data), isTrue);
    expect(data['title'], 'Naruto �');
    expect((data['eps'] as List).first['name'], 'Ep 1 �');
    expect(data['n'], 3);
    expect(broken, hasLength(2));
  });

  group('Utf16RepairInterceptor', () {
    Future<(Response<dynamic>, List<String>)> run(
        Utf16RepairInterceptor interceptor, String path, Object? body) async {
      final reports = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = _Fixed(body)
        ..interceptors.add(interceptor);
      final response = await dio.get<dynamic>(path);
      return (response, reports);
    }

    test('repairs the body and names the endpoint once per launch', () async {
      final seen = <String>[];
      final interceptor =
          Utf16RepairInterceptor(report: (e, s) => seen.add('$e | $s'));
      final (first, _) =
          await run(interceptor, '/home', r'{"title":"Naruto \ud83d"}');
      await run(interceptor, '/home', r'{"title":"again \ud83d"}');
      await run(interceptor, '/home', '{"title":"fine"}');

      expect((first.data as Map)['title'], 'Naruto �');
      expect(seen, ['api.test/home | Naruto \\ud83d']);
    });

    test('a clean body is not reported', () async {
      final seen = <String>[];
      await run(Utf16RepairInterceptor(report: (e, s) => seen.add(e)), '/home',
          '{"title":"😀"}');
      expect(seen, isEmpty);
    });
  });
}

class _Fixed implements HttpClientAdapter {
  _Fixed(this.body);
  final Object? body;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<List<int>>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(body as String, 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}
