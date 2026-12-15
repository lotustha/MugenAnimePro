import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';

void main() {
  group('deleteDirIfPresent', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('dl_delete_test'));
    tearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    test('removes the directory and its contents', () async {
      final dir = Directory('${root.path}${Platform.pathSeparator}attack-4x2')
        ..createSync(recursive: true);
      File('${dir.path}${Platform.pathSeparator}v_0001.ts')
          .writeAsStringSync('segment');

      await deleteDirIfPresent(dir);

      expect(dir.existsSync(), isFalse);
    });

    test('is a no-op on a directory that is already gone', () async {
      final dir = Directory('${root.path}${Platform.pathSeparator}gone');

      await expectLater(deleteDirIfPresent(dir), completes);
    });

    test('deleting twice does not throw', () async {
      final dir = Directory('${root.path}${Platform.pathSeparator}twice')
        ..createSync(recursive: true);

      await deleteDirIfPresent(dir);
      await expectLater(deleteDirIfPresent(dir), completes);
    });
  });
}
