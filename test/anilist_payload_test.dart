import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';

void main() {
  group('aniListPath', () {
    test('walks nested maps', () {
      final payload = {
        'data': {
          'Media': {
            'status': 'RELEASING',
            'nextAiringEpisode': {'episode': 12, 'airingAt': 1788480000},
          }
        }
      };
      expect(aniListPath(payload, ['data', 'Media', 'status']), 'RELEASING');
      expect(
        aniListPath(payload, ['data', 'Media', 'nextAiringEpisode', 'episode']),
        12,
      );
    });

    test('is null for an AniList error envelope', () {
      // What a rate-limited or rejected query actually answers with.
      final payload = {
        'errors': [
          {'message': 'Too Many Requests', 'status': 429}
        ],
        'data': null,
      };
      expect(aniListPath(payload, ['data', 'Media', 'status']), isNull);
    });

    test('is null when the body is not JSON at all', () {
      expect(aniListPath('<html>403 Forbidden</html>', ['data']), isNull);
      expect(aniListPath(null, ['data', 'Page']), isNull);
    });

    test('is null for a missing key rather than throwing', () {
      expect(aniListPath({'data': {}}, ['data', 'Media', 'status']), isNull);
    });
  });

  group('aniListSearchMedia', () {
    test('returns the media list', () {
      final payload = {
        'data': {
          'Page': {
            'media': [
              {'id': 1}
            ]
          }
        }
      };
      expect(aniListSearchMedia(payload), hasLength(1));
    });

    test('is empty for an error envelope, HTML, or a wrong-typed field', () {
      expect(aniListSearchMedia({'data': null}), isEmpty);
      expect(aniListSearchMedia('<html>'), isEmpty);
      expect(
        aniListSearchMedia({
          'data': {
            'Page': {'media': null}
          }
        }),
        isEmpty,
      );
    });
  });
}
