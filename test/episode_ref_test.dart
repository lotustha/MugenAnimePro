import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/comment_service.dart';

void main() {
  group('episodeRefFromTargetId', () {
    test('reads season and episode out of an episode path', () {
      final ref = episodeRefFromTargetId('/episode/naruto-shippuden-14x296/');
      expect(ref, isNotNull);
      expect(ref!.season, '14');
      expect(ref.episode, 296);
    });

    test('a slug containing digits does not confuse the suffix', () {
      // The show's own name ends in a number, so a greedy match would read the
      // wrong pair.
      final ref = episodeRefFromTargetId('/episode/86-eighty-six-2x11/');
      expect(ref!.season, '2');
      expect(ref.episode, 11);
    });

    test('a movie keyed as an episode has no number to show', () {
      // For a movie the episode target IS the movie path, so there is no
      // "Ep N" and the card must not invent one.
      expect(episodeRefFromTargetId('/movies/your-name/'), isNull);
    });

    test('a series path is not an episode', () {
      expect(episodeRefFromTargetId('/series/one-piece/'), isNull);
    });

    test('the legacy order-number key resolves to nothing', () {
      // Comments once keyed episodes on their order number, so '1' named the
      // first episode of every anime at once.
      expect(episodeRefFromTargetId('1'), isNull);
    });
  });
}
