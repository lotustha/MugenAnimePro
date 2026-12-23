import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/episode_comment_visibility.dart';

void main() {
  test('comments are visible by default (absent or malformed value)', () {
    expect(episodeCommentsHidden(null), isFalse);
    expect(episodeCommentsHidden('yes'), isFalse);
    expect(episodeCommentsHidden(1), isFalse);
  });

  test('only a stored true hides comments', () {
    expect(episodeCommentsHidden(true), isTrue);
    expect(episodeCommentsHidden(false), isFalse);
  });
}
