import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/offline_media_server.dart';

void main() {
  group('resolveRequestPath', () {
    test('accepts key/file paths', () {
      expect(resolveRequestPath('/one-piece-1x5/master.m3u8'),
          'one-piece-1x5/master.m3u8');
      expect(resolveRequestPath('/one-piece-1x5/v_00042.ts'),
          'one-piece-1x5/v_00042.ts');
    });

    test('rejects traversal, plain and encoded', () {
      expect(resolveRequestPath('/../GetStorage.gs'), isNull);
      expect(resolveRequestPath('/key/../../secret'), isNull);
      expect(resolveRequestPath('/%2e%2e/GetStorage.gs'), isNull);
      expect(resolveRequestPath('/key/..%2fsecret'), isNull);
    });

    test('rejects absolute and schemeful paths', () {
      expect(resolveRequestPath('//host/share'), isNull);
      expect(resolveRequestPath('/C:/windows'), isNull);
    });

    test('rejects unknown depth and empty', () {
      expect(resolveRequestPath('/'), isNull);
      expect(resolveRequestPath('/justakey'), isNull);
      expect(resolveRequestPath('/a/b/c'), isNull);
    });
  });

  group('mimeForPath', () {
    test('knows the two media types it serves', () {
      expect(mimeForPath('x/master.m3u8'), 'application/vnd.apple.mpegurl');
      expect(mimeForPath('x/v_00001.ts'), 'video/mp2t');
      expect(mimeForPath('x/poster.jpg'), 'image/jpeg');
      expect(mimeForPath('x/item.json'), isNull);
    });
  });
}
