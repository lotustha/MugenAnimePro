import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';

/// Opening an anime must fail politely, never on a type error.
///
/// From Crashlytics on 14.9.7: 188 events across 41 users in a day out of
/// ApiServiceProvider.getHiAnimeDetailsExternalServer, in two flavours --
///   NoSuchMethodError: The method '[]' was called on null
///   type 'String' is not a subtype of type 'int' of 'index'
/// -- both from `response[0]` on a payload whose `data` was null, or was a map
/// rather than the three-element list the parser assumed. Because the caller
/// had no catch either, the throw also skipped the line clearing the spinner,
/// so those 41 users got a detail page that loaded forever.
///
/// Same shape as episode_info_parse_test.dart: a backend that fails on one
/// title is ordinary, a client that dies on it is not.
void main() {
  Map<String, dynamic> payload(dynamic data) => {'data': data};

  final anime = {'title': 'Naruto', 'imageUrl': 'https://x/1.jpg'};

  group('parseHiAnimeDetail', () {
    test('a normal payload parses', () {
      final result = parseHiAnimeDetail(payload([
        anime,
        [
          {'title': 'Season 2', 'link': '/season-2'}
        ],
        [
          {'title': 'Bleach', 'imageUrl': 'https://x/2.jpg', 'detailUrl': '/b'}
        ],
      ]));

      expect(result, hasLength(3));
      expect((result[0] as Anime).title, 'Naruto');
      expect(result[1] as List<Season>, hasLength(1));
      final recommended = result[2] as List<SmallAnimeDetail>;
      expect(recommended, hasLength(1));
      expect(recommended.first.title, 'Bleach');
    });

    test('the payloads that were crashing throw FormatException', () {
      // `{"data": null}` -- what the backend sends when it cannot resolve a
      // title. Was: NoSuchMethodError, '[]' called on null.
      expect(() => parseHiAnimeDetail(payload(null)),
          throwsA(isA<FormatException>()));

      // An error envelope keyed by strings. Was: 'String' is not a subtype of
      // 'int' of 'index'.
      expect(() => parseHiAnimeDetail(payload({'error': 'not found'})),
          throwsA(isA<FormatException>()));

      // Truncated list -- response[1] / response[2] would have been missing.
      expect(() => parseHiAnimeDetail(payload([anime])),
          throwsA(isA<FormatException>()));

      // Not JSON at all, e.g. an HTML error page Dio handed back as a String.
      expect(() => parseHiAnimeDetail('<html>502</html>'),
          throwsA(isA<FormatException>()));
      expect(() => parseHiAnimeDetail(null), throwsA(isA<FormatException>()));
    });

    test('an HTML payload says so, and names the url that fetched it', () {
      // A favourite saved by an older build carried an absolute detailUrl. Dio
      // skips baseUrl for anything starting with http(s), so the source site's
      // homepage came back instead of json. Crashlytics showed a bare
      // FormatException; nobody could tell the body was html, or which url
      // had asked for it. The message has to carry both.
      const source = '/anime/naruto';
      const page = '<!DOCTYPE html><html><head><title>Watch Anime</title>';

      expect(
          () => parseHiAnimeDetail(page, source: source),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('HTML'))
              .having((e) => e.message, 'message', contains(source))
              .having((e) => e.message, 'message', contains('Watch Anime'))));

      // Templated error pages open with a blank line or indentation; the
      // detection is on the trimmed start, not the first byte.
      expect(
          () => parseHiAnimeDetail('\n   \t<html><body>502</body></html>',
              source: source),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('HTML'))
              .having((e) => e.message, 'message', contains(source))));

      // A page with a comment ahead of its first tag still reads as html.
      expect(
          () => parseHiAnimeDetail('garbage <HTML>', source: source),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('HTML'))));

      // Json that Dio left undecoded is not a page, even when a synopsis
      // inside it mentions an html tag: the generic message, not 'HTML'.
      expect(
          () => parseHiAnimeDetail(
              '{"data":[{"synopsis":"see <html> for details"}]}',
              source: source),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', isNot(contains('HTML')))
              .having((e) => e.message, 'message', contains(source))));

      // Plain text that is not a page gets the generic message, which still
      // names the url.
      expect(
          () => parseHiAnimeDetail('Bad Gateway', source: source),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', isNot(contains('HTML')))
              .having((e) => e.message, 'message', contains(source))));
    });

    test('the head of an HTML payload is quoted, on one line and capped', () {
      final page = '<html>\n  <head>\n    <title>x</title>${'a' * 200}';

      expect(
          () => parseHiAnimeDetail(page, source: '/s'),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('<html> <head>'))
              .having((e) => e.message, 'message', isNot(contains('\n')))
              .having((e) => e.message, 'message', isNot(contains('a' * 100)))
              .having((e) => e.message, 'message', endsWith('...'))));
    });

    test('the generic failure names the url too', () {
      expect(
          () => parseHiAnimeDetail(payload(null), source: '/anime/bleach'),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('/anime/bleach'))
              .having((e) => e.source, 'source', '/anime/bleach')));
    });

    test('a title with no seasons or recommendations still opens', () {
      final result = parseHiAnimeDetail(payload([anime, null, null]));

      expect((result[0] as Anime).title, 'Naruto');
      expect(result[1] as List<Season>, isEmpty);
      expect(result[2] as List<SmallAnimeDetail>, isEmpty);
    });

    test('one malformed season does not cost the whole page', () {
      final result = parseHiAnimeDetail(payload([
        anime,
        [
          'garbage',
          {'title': 'Season 2', 'link': '/season-2'},
          null,
        ],
        ['garbage'],
      ]));

      expect(result[1] as List<Season>, hasLength(1));
      expect(result[2] as List<SmallAnimeDetail>, isEmpty);
    });
  });
}
