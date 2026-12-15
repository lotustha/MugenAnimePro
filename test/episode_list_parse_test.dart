import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';

/// Parsing the season response must never throw.
///
/// Found on a real device against the shipped build: opening Tomb Raider King
/// season 1 logged
///   Unhandled Exception: type 'Null' is not a subtype of type 'List<dynamic>'
/// because the backend answered {"success":false,"message":"Failed to fetch
/// season episodes."} and the parser cast a missing 'data' straight to List.
///
/// The visible result was worse than an error: "Episodes 0", a dead player, no
/// message and no retry — a screen that looks broken with no way forward. A
/// backend that fails to scrape one season is ordinary; a client that becomes
/// unusable because of it is not.
void main() {
  test('a normal payload parses', () {
    final list = parseEpisodeListPayload({
      'success': true,
      'data': [
        {'title': 'Ep 1', 'id': 1, 'order': 1},
        {'title': 'Ep 2', 'id': 2, 'order': 2},
      ],
    });
    expect(list.length, 2);
    expect(list.first.order, 1);
  });

  test('the exact failure seen in production returns empty, not an exception', () {
    expect(
      parseEpisodeListPayload(
          {'success': false, 'message': 'Failed to fetch season episodes.'}),
      isEmpty,
    );
  });

  test('an explicit null data returns empty', () {
    expect(parseEpisodeListPayload({'success': true, 'data': null}), isEmpty);
  });

  test('a null payload returns empty', () {
    expect(parseEpisodeListPayload(null), isEmpty);
  });

  test('a non-map payload returns empty', () {
    expect(parseEpisodeListPayload('<html>gateway timeout</html>'), isEmpty,
        reason: 'an HTML error page from a proxy must not crash the player');
  });

  test('data of the wrong type returns empty', () {
    expect(parseEpisodeListPayload({'data': 'nope'}), isEmpty);
  });

  test('malformed entries are skipped, good ones survive', () {
    final list = parseEpisodeListPayload({
      'data': [
        {'title': 'Ep 1', 'id': 1, 'order': 1},
        'not an object',
        {'title': 'Ep 3', 'id': 3, 'order': 3},
      ],
    });
    expect(list.length, 2,
        reason: 'one bad row should cost that row, not the whole season');
  });

  test('an empty list stays empty', () {
    expect(parseEpisodeListPayload({'success': true, 'data': []}), isEmpty);
  });
}
