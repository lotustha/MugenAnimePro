import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';

/// These strings are a CONTRACT with index.php's commentTopicForLink().
///
/// The failure mode this guards is silent: FCM accepts a publish to a topic
/// nobody is subscribed to and returns success, so a one-character difference
/// between the two sides delivers nothing and reports nothing. The expected
/// values below were produced by running the PHP function on the server, so a
/// change on either side has to break this test to get through.
void main() {
  group('comment topic names match the PHP publisher', () {
    const cases = {
      '/series/one-piece/': 'comments_one_piece_hindi',
      '/series/naruto-shippuden/': 'comments_naruto_shippuden_hindi',
      '/movies/your-name/': 'comments_your_name_hindi',
      '/series/86-eighty-six/': 'comments_86_eighty_six_hindi',
    };

    cases.forEach((link, expected) {
      test('$link -> $expected', () {
        expect(commentTopicForSlug(link), expected);
      });
    });

    test('a path with no usable segment yields null, never a shared topic', () {
      // Returning 'comments__hindi' here would subscribe every device on earth
      // to one topic and cross-deliver every title's comments.
      expect(commentTopicForSlug('/'), isNull);
      expect(commentTopicForSlug(''), isNull);
    });
  });

  test('the private topic is user_<uid>', () {
    expect(userTopicFor('lAvI8huC6mTZ'), 'user_lAvI8huC6mTZ');
  });
}
