import 'package:dio/dio.dart';

import 'crash_reporting.dart';

/// Text that the engine can lay out.
///
/// Crashlytics 39027fba (908 users in the week to 2026-12-19, every release
/// since 14.11.0): `ParagraphBuilder.addText` rejects a string holding half
/// of a surrogate pair ("string is not well-formed UTF-16"), and the TextSpan
/// that carries it never draws. Mostly on the home screen. Dart never makes
/// such a string while decoding UTF-8 (a bad byte becomes U+FFFD); it arrives
/// as a JSON escape like `\ud83d` from a server that cut an emoji in half, or
/// from code that cut one itself.
///
/// Returns [text] itself when it is already well formed (the usual case,
/// checked without allocating); otherwise a copy with each unpaired surrogate
/// replaced by U+FFFD.
String wellFormedUtf16(String text) {
  final at = _firstLoneSurrogate(text);
  if (at < 0) return text;
  final out = StringBuffer(text.substring(0, at));
  for (var i = at; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (_isHigh(unit) &&
        i + 1 < text.length &&
        _isLow(text.codeUnitAt(i + 1))) {
      out
        ..writeCharCode(unit)
        ..writeCharCode(text.codeUnitAt(i + 1));
      i++;
    } else if (_isHigh(unit) || _isLow(unit)) {
      out.writeCharCode(0xFFFD);
    } else {
      out.writeCharCode(unit);
    }
  }
  return out.toString();
}

/// Whether [text] holds an unpaired surrogate.
bool hasLoneSurrogate(String text) => _firstLoneSurrogate(text) >= 0;

bool _isHigh(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
bool _isLow(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

int _firstLoneSurrogate(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit < 0xD800 || unit > 0xDFFF) continue;
    if (_isHigh(unit) &&
        i + 1 < text.length &&
        _isLow(text.codeUnitAt(i + 1))) {
      i++;
      continue;
    }
    return i;
  }
  return -1;
}

/// Makes every string in decoded JSON [value] well formed, in place where it
/// can (maps and lists keep their identity and their type), and returns the
/// result. [onRepair] runs once per string that had to be changed, with the
/// broken original.
Object? repairJsonStrings(Object? value, [void Function(String)? onRepair]) {
  if (value is String) {
    final fixed = wellFormedUtf16(value);
    if (!identical(fixed, value)) onRepair?.call(value);
    return fixed;
  }
  if (value is Map) {
    for (final key in value.keys.toList()) {
      final item = value[key];
      if (item is String || item is Map || item is List) {
        final fixed = repairJsonStrings(item, onRepair);
        if (!identical(fixed, item)) value[key] = fixed;
      }
    }
    return value;
  }
  if (value is List) {
    for (var i = 0; i < value.length; i++) {
      final item = value[i];
      if (item is String || item is Map || item is List) {
        final fixed = repairJsonStrings(item, onRepair);
        if (!identical(fixed, item)) value[i] = fixed;
      }
    }
    return value;
  }
  return value;
}

/// Repairs every response body a [Dio] decodes, and says where a broken one
/// came from, once per endpoint per launch: a server that cuts emoji in half
/// should be fixed at the source, and this is how it gets named.
class Utf16RepairInterceptor extends Interceptor {
  Utf16RepairInterceptor(
      {void Function(String endpoint, String sample)? report})
      : _report = report ?? _reportToCrashlytics;

  final void Function(String endpoint, String sample) _report;
  final Set<String> _reported = {};

  @override
  void onResponse(
      Response<dynamic> response, ResponseInterceptorHandler handler) {
    try {
      String? broken;
      response.data = repairJsonStrings(response.data, (s) => broken ??= s);
      final sample = broken;
      if (sample != null) {
        final uri = response.requestOptions.uri;
        final endpoint = '${uri.host}${uri.path}';
        if (_reported.add(endpoint)) _report(endpoint, _around(sample));
      }
    } catch (_) {
      // A body this cannot walk is passed on as it came.
    }
    handler.next(response);
  }

  /// The broken spot with a little context, escaped so the report itself is
  /// well formed and the half surrogate is visible.
  static String _around(String text) {
    final at = _firstLoneSurrogate(text);
    final from = at - 40 < 0 ? 0 : at - 40;
    final to = at + 10 > text.length ? text.length : at + 10;
    final buf = StringBuffer();
    for (var i = from; i < to; i++) {
      final unit = text.codeUnitAt(i);
      if (i == at) {
        buf.write('\\u${unit.toRadixString(16)}');
      } else if (unit >= 0xD800 && unit <= 0xDFFF) {
        buf.write('?');
      } else {
        buf.writeCharCode(unit);
      }
    }
    return buf.toString();
  }

  static void _reportToCrashlytics(String endpoint, String sample) =>
      recordNonFatal(StateError('broken UTF-16 from $endpoint: $sample'),
          StackTrace.current,
          what: 'utf16 repair');
}

/// One per launch, so an endpoint is named once however many clients use it.
final Utf16RepairInterceptor sharedUtf16Repair = Utf16RepairInterceptor();

/// [dio], repairing every body it decodes. See [Utf16RepairInterceptor].
Dio withUtf16Repair(Dio dio) {
  if (!dio.interceptors.contains(sharedUtf16Repair)) {
    dio.interceptors.add(sharedUtf16Repair);
  }
  return dio;
}
