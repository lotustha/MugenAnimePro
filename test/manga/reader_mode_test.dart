import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/manga/reader_mode.dart';

void main() {
  test('defaults to horizontal; per-title beats global; type is ignored', () {
    expect(resolveReaderMode(), ReaderMode.pagedLtr);
    expect(resolveReaderMode(global: ReaderMode.vertical), ReaderMode.vertical);
    expect(
        resolveReaderMode(
            perTitle: ReaderMode.pagedRtl, global: ReaderMode.vertical),
        ReaderMode.pagedRtl);
  });

  test('readerModeFromName parses stored names', () {
    expect(readerModeFromName('pagedRtl'), ReaderMode.pagedRtl);
    expect(readerModeFromName('nope'), isNull);
    expect(readerModeFromName(null), isNull);
  });
}
