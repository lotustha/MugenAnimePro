import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/account_sync.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';

PreferredLanguage memoryLanguage(Map<String, Object?> box) => PreferredLanguage(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
      remove: box.remove,
    );

void main() {
  group('classifyAccountRead: what a /user?uid= reply means', () {
    test('a row is found', () {
      expect(
          classifyAccountRead({
            'success': true,
            'data': {'uid': 'u', 'favoriteAnimeList': '[]'}
          }),
          AccountReadOutcome.found);
    });

    test('only the exact "User not found" answer is a missing row', () {
      expect(
          classifyAccountRead(
              {'success': false, 'message': kUserNotFoundMessage}),
          AccountReadOutcome.missing);
      expect(kUserNotFoundMessage, 'User not found',
          reason: 'getUserDetails() in index.php');
    });

    test('the same answer as a JSON string (wrong content type) still counts',
        () {
      expect(
          classifyAccountRead(
              jsonEncode({'success': false, 'message': 'User not found'})),
          AccountReadOutcome.missing);
      expect(
          classifyAccountRead(jsonEncode({
            'success': true,
            'data': {'uid': 'u'}
          })),
          AccountReadOutcome.found);
    });

    test('any other failure is ambiguous, never a missing row', () {
      for (final body in <Object?>[
        null,
        '',
        '<html><body>502 Bad Gateway</body></html>',
        '{"success":false',
        {'success': false, 'message': 'Database error'},
        {'success': false, 'message': 'user not found.'},
        {'success': false},
        {'status': 'error'},
        {'success': 'false', 'message': 'User not found'},
        {'success': true}, // no data
        {'success': true, 'data': null},
        {'success': true, 'data': 'oops'},
        {'success': true, 'data': []},
        ['User not found'],
        42,
      ]) {
        expect(classifyAccountRead(body), AccountReadOutcome.failed,
            reason: 'body: $body');
      }
    });

    test('accountRowOf hands back the row only for a found answer', () {
      expect(
          accountRowOf({
            'success': true,
            'data': {'uid': 'u'}
          }),
          {'uid': 'u'});
      expect(accountRowOf({'success': false, 'message': 'User not found'}),
          isNull);
      expect(accountRowOf('<html>'), isNull);
    });
  });

  group('parseAccountLists: the row\'s three lists', () {
    test('JSON strings, as the backend stores them', () {
      final lists = parseAccountLists({
        'favoriteAnimeList': jsonEncode([
          {'title': 'Naruto'}
        ]),
        'watchAnimeHistory': jsonEncode([
          {'title': 'Bleach'}
        ]),
        'notificationSubscriptionList': jsonEncode(['Naruto']),
      })!;
      expect(lists.favourites, [
        {'title': 'Naruto'}
      ]);
      expect(lists.history, [
        {'title': 'Bleach'}
      ]);
      expect(lists.subscriptions, ['Naruto']);
    });

    test('absent, null or empty fields are empty lists', () {
      final lists = parseAccountLists({
        'favoriteAnimeList': null,
        'watchAnimeHistory': '',
      })!;
      expect(lists.favourites, isEmpty);
      expect(lists.history, isEmpty);
      expect(lists.subscriptions, isEmpty);
    });

    test('lists already decoded are taken as they are', () {
      final lists = parseAccountLists({
        'favoriteAnimeList': [
          {'title': 'Naruto'}
        ],
        'notificationSubscriptionList': ['Naruto'],
      })!;
      expect(lists.favourites.single, {'title': 'Naruto'});
      expect(lists.subscriptions, ['Naruto']);
    });

    test('a row that cannot be read is null, not a partial or empty answer',
        () {
      for (final row in <Map<String, Object?>>[
        {'favoriteAnimeList': '[{"title":"Naruto"'}, // cut off
        {'watchAnimeHistory': '{"title":"Bleach"}'}, // not a list
        {'favoriteAnimeList': 'null'},
        {'favoriteAnimeList': '[1, 2]'}, // entries are not anime
        {'watchAnimeHistory': '["Naruto"]'},
        {'notificationSubscriptionList': '[{"title":"x"}]'},
        {'notificationSubscriptionList': 7},
      ]) {
        expect(parseAccountLists(row), isNull, reason: 'row: $row');
      }
    });
  });

  group('the account-read gate (PreferredLanguage)', () {
    test('closed until this uid\'s account is read', () {
      final pref = memoryLanguage({})..bindAccount('uid-a');
      expect(pref.accountWasReadFor('uid-a'), isFalse);
      pref.markAccountRead();
      expect(pref.accountWasReadFor('uid-a'), isTrue);
      expect(pref.accountWasReadFor('uid-b'), isFalse);
      expect(pref.accountWasReadFor(null), isFalse);
    });

    test('a read with no account bound opens it for nobody', () {
      final pref = memoryLanguage({})..markAccountRead();
      expect(pref.accountWasRead, isTrue);
      expect(pref.accountWasReadFor('uid-a'), isFalse);
    });

    test('signing in as another uid closes it until that account is read', () {
      final pref = memoryLanguage({})
        ..bindAccount('uid-a')
        ..markAccountRead();
      pref.bindAccount('uid-b');
      expect(pref.accountWasReadFor('uid-a'), isFalse);
      expect(pref.accountWasReadFor('uid-b'), isFalse);
      pref.markAccountRead();
      expect(pref.accountWasReadFor('uid-b'), isTrue);
    });

    test('a sign-out closes it, even for the same uid signing back in', () {
      final pref = memoryLanguage({})
        ..bindAccount('uid-a')
        ..markAccountRead();
      pref.resetAccountRead();
      expect(pref.accountWasRead, isFalse);
      expect(pref.accountWasReadFor('uid-a'), isFalse);
      pref.bindAccount('uid-a');
      expect(pref.accountWasReadFor('uid-a'), isFalse);
      pref.markAccountRead();
      expect(pref.accountWasReadFor('uid-a'), isTrue);
    });

    test('a sign-out before any read changes nothing', () {
      final pref = memoryLanguage({})..bindAccount('uid-a');
      pref.resetAccountRead();
      expect(pref.accountWasRead, isFalse);
    });
  });
}
