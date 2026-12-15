import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/webview_calls.dart';

/// A disposed webview answers every method call with MissingPluginException,
/// and an un-caught one is a fatal for a page the viewer already left. See
/// [quietWebViewCall].
void main() {
  test('swallows the disposed-webview channel errors', () async {
    expect(
      await quietWebViewCall<String>(
          () => throw MissingPluginException('no impl for evaluateJavascript')),
      isNull,
    );
    expect(
      await quietWebViewCall<String>(
          () => throw PlatformException(code: 'error')),
      isNull,
    );
  });

  test('passes the value through when the webview is alive', () async {
    expect(await quietWebViewCall(() async => 'ok'), 'ok');
  });

  test('a null call is not an error', () async {
    expect(await quietWebViewCall<String>(() => null), isNull);
  });

  test('a real bug still throws', () async {
    expect(
      quietWebViewCall<void>(() => throw StateError('a real bug')),
      throwsStateError,
    );
  });
}
