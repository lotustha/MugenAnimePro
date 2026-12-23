import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';

PreferredLanguage memoryLanguage(Map<String, Object?> box) =>
    PreferredLanguage(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
      remove: box.remove,
    );

/// Answers `/languages` with [body], or fails while [fail].
class _Api implements HttpClientAdapter {
  _Api(this.body);
  Object? body;
  bool fail = false;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls++;
    if (fail) throw DioException(requestOptions: options, message: 'offline');
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

const _serverAnswer = {
  'success': true,
  'default': 'hi',
  'data': [
    {'code': 'hi', 'name': 'Hindi'},
    {'code': 'en', 'name': 'English'},
    {'code': 'ja', 'name': 'Japanese (subtitled)'},
    {'code': 'ta', 'name': 'Tamil'},
    {'code': 'te', 'name': 'Telugu'},
    {'code': 'ml', 'name': 'Malayalam'},
    {'code': 'bn', 'name': 'Bengali'},
    {'code': 'kn', 'name': 'Kannada'},
    {'code': 'mr', 'name': 'Marathi'},
  ],
};

void main() {
  group('the language list', () {
    test('the built-in list is the server list, Hindi first', () {
      expect(parseLanguageList(_serverAnswer), kBuiltInLanguages);
      expect(kBuiltInLanguages.first.code, kHindiLanguageCode);
    });

    test('reads a bare list and skips broken or repeated entries', () {
      final list = parseLanguageList([
        {'code': ' GU ', 'name': ' Gujarati '},
        {'code': 'gu', 'name': 'Again'},
        {'code': '', 'name': 'Empty'},
        {'code': 'xx'},
        'junk',
        {'code': 'or', 'name': 'Odia'},
      ]);
      expect(list, const [AppLanguage('gu', 'Gujarati'), AppLanguage('or', 'Odia')]);
    });

    test('nothing usable is null, so the caller keeps its list', () {
      expect(parseLanguageList(null), isNull);
      expect(parseLanguageList({'success': false, 'data': _serverAnswer['data']}),
          isNull);
      expect(parseLanguageList({'success': true, 'data': []}), isNull);
      expect(parseLanguageList('<html>'), isNull);
    });
  });

  group('server values', () {
    test('showHindi reads bools, 1 / 0 and strings; anything else is unknown',
        () {
      expect(readShowHindi(true), isTrue);
      expect(readShowHindi(false), isFalse);
      expect(readShowHindi(1), isTrue);
      expect(readShowHindi(0), isFalse);
      expect(readShowHindi('0'), isFalse);
      expect(readShowHindi('true'), isTrue);
      expect(readShowHindi(null), isNull);
      expect(readShowHindi('maybe'), isNull);
    });

    test('a language code is trimmed and lower-cased; empty is none', () {
      expect(readLanguageCode(' TA '), 'ta');
      expect(readLanguageCode(''), isNull);
      expect(readLanguageCode(null), isNull);
      expect(readLanguageCode(3), isNull);
    });
  });

  group('the /user payload', () {
    test('sends neither key until the viewer has answered', () {
      expect(languageSyncFields(code: null, showHindi: null), isEmpty);
    });

    test('sends each key once it has a value', () {
      expect(languageSyncFields(code: 'ta', showHindi: false),
          {'preferredLanguage': 'ta', 'showHindi': false});
      expect(languageSyncFields(code: null, showHindi: true),
          {'showHindi': true});
    });
  });

  group('phone and account', () {
    test('a pending phone change wins; a synced one gives way to the account',
        () {
      final pending = decideLanguageAdoption(
        localAnswered: true,
        localCode: 'en',
        localShowHindi: false,
        serverCode: 'ta',
        serverShowHindi: true,
        localPending: true,
      );
      expect(pending.push, isTrue);
      expect(pending.adopt, isFalse);
      final synced = decideLanguageAdoption(
        localAnswered: true,
        localCode: 'en',
        localShowHindi: false,
        serverCode: 'ta',
        serverShowHindi: true,
      );
      expect(synced.push, isFalse);
      expect(synced.adopt, isTrue);
      expect(synced.code, 'ta');
      expect(synced.showHindi, isTrue);
    });

    test('a phone with no answer takes the account\'s', () {
      final d = decideLanguageAdoption(
        localAnswered: false,
        localCode: null,
        localShowHindi: null,
        serverCode: 'ta',
        serverShowHindi: 0,
      );
      expect(d.adopt, isTrue);
      expect(d.code, 'ta');
      expect(d.showHindi, isFalse);
      expect(d.push, isFalse);
    });

    test('an account answered by Skip (switch only) is still an answer', () {
      final d = decideLanguageAdoption(
        localAnswered: false,
        localCode: null,
        localShowHindi: null,
        serverCode: null,
        serverShowHindi: true,
      );
      expect(d.adopt, isTrue);
      expect(d.code, isNull);
    });

    test('a switch flipped before the account was read is sent, not lost',
        () {
      // Hindi turned off in Settings before the question was answered, while
      // the first read was still on its way: the flip is newer than the
      // account, and must reach it.
      final empty = decideLanguageAdoption(
        localAnswered: false,
        localCode: null,
        localShowHindi: false,
        serverCode: null,
        serverShowHindi: null,
        localPending: true,
      );
      expect(empty.push, isTrue);
      expect(empty.adopt, isFalse);
      // An account that answered: its language is taken (the phone is not
      // asked again), the phone's newer switch is kept and sent when it
      // differs.
      final answered = decideLanguageAdoption(
        localAnswered: false,
        localCode: null,
        localShowHindi: false,
        serverCode: 'ta',
        serverShowHindi: true,
        localPending: true,
      );
      expect(answered.adopt, isTrue);
      expect(answered.code, 'ta');
      expect(answered.showHindi, isNull);
      expect(answered.push, isTrue);
      final same = decideLanguageAdoption(
        localAnswered: false,
        localCode: null,
        localShowHindi: false,
        serverCode: 'en',
        serverShowHindi: false,
        localPending: true,
      );
      expect(same.adopt, isTrue);
      expect(same.push, isFalse);
    });

    test('a pending switch keeps the phone\'s value when the account answered',
        () {
      final pref = memoryLanguage({})..setShowHindi(false);
      expect(pref.adoptFromServer({'preferredLanguage': 'ta', 'showHindi': 1}),
          isTrue);
      expect(pref.code, 'ta');
      expect(pref.showHindi, isFalse);
      expect(pref.answered, isTrue);
      expect(pref.pendingChange, isNotNull);
    });

    test('neither side answered: nothing happens (old data stays as today)',
        () {
      final d = decideLanguageAdoption(
        localAnswered: false,
        localCode: null,
        localShowHindi: null,
        serverCode: null,
        serverShowHindi: null,
      );
      expect(d.adopt, isFalse);
      expect(d.push, isFalse);
    });

    test('a phone that answered keeps it and sends it when the account lacks it',
        () {
      expect(
        decideLanguageAdoption(
          localAnswered: true,
          localCode: 'en',
          localShowHindi: false,
          serverCode: null,
          serverShowHindi: null,
        ).push,
        isTrue,
      );
      final same = decideLanguageAdoption(
        localAnswered: true,
        localCode: 'en',
        localShowHindi: false,
        serverCode: 'en',
        serverShowHindi: false,
      );
      expect(same.push, isFalse);
      expect(same.adopt, isFalse);
    });
  });

  group('PreferredLanguage', () {
    test('a fresh install has no answer and shows Hindi, as today', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      expect(pref.answered, isFalse);
      expect(pref.code, isNull);
      expect(pref.storedShowHindi, isNull);
      expect(pref.showHindi, isTrue);
      expect(pref.syncFields(), isEmpty);
      expect(pref.languages, kBuiltInLanguages);
      expect(box, isEmpty);
    });

    test('picking Hindi turns Hindi on', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)..choose('hi');
      expect(pref.code, 'hi');
      expect(pref.showHindi, isTrue);
      expect(pref.answered, isTrue);
      expect(pref.syncFields(), {'preferredLanguage': 'hi', 'showHindi': true});
    });

    test('picking English or Japanese turns Hindi off', () {
      for (final code in ['en', 'ja']) {
        final pref = memoryLanguage({})..choose(code);
        expect(pref.code, code);
        expect(pref.showHindi, isFalse, reason: code);
        expect(pref.syncFields(), {'preferredLanguage': code, 'showHindi': false});
      }
    });

    test('Indian languages and unknown codes keep Hindi on: they are only on '
        'the Hindi catalogue', () {
      for (final code in ['hi', 'ta', 'te', 'ml', 'bn', 'kn', 'mr', 'gu']) {
        expect(showHindiFor(code), isTrue, reason: code);
      }
      final box = <String, Object?>{kShowHindiKey: false};
      final pref = memoryLanguage(box)..choose('ta');
      expect(pref.showHindi, isTrue);
      expect(pref.syncFields(), {'preferredLanguage': 'ta', 'showHindi': true});
    });

    test('Skip stores no language, keeps Hindi on and is remembered', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)..skip();
      expect(pref.answered, isTrue);
      expect(pref.code, isNull);
      expect(pref.showHindi, isTrue);
      expect(box.containsKey(kPreferredLanguageKey), isFalse);
      expect(pref.syncFields(), {'showHindi': true});
    });

    test('every change ticks for the UI', () {
      final pref = memoryLanguage({});
      final before = pref.changes.value;
      pref.choose('en');
      pref.skip();
      expect(pref.changes.value, before + 2);
    });

    test('adopts the account when the phone has nothing, then reads as read',
        () async {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      final push = pref.adoptFromServer(
          {'preferredLanguage': 'ja', 'showHindi': false, 'showAds': 1});
      expect(push, isFalse);
      expect(pref.code, 'ja');
      expect(pref.showHindi, isFalse);
      expect(pref.answered, isTrue);
      await pref.accountRead; // completes, or the test times out
    });

    test('another account signing in waits for its own account read', () {
      final pref = memoryLanguage({})..bindAccount('uid-a');
      pref.adoptFromServer({'showAds': 1});
      expect(pref.accountWasRead, isTrue);
      // Same account again (sign out, sign in): still read.
      pref.bindAccount('uid-a');
      expect(pref.accountWasRead, isTrue);
      // A different account in the same launch: the first one's read says
      // nothing of this one's lists or answer.
      pref.bindAccount('uid-b');
      expect(pref.accountWasRead, isFalse);
      pref.adoptFromServer({'preferredLanguage': 'ta'});
      expect(pref.accountWasRead, isTrue);
      expect(pref.code, 'ta');
    });

    test('an old account row (no keys) leaves the phone untouched', () async {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      expect(pref.adoptFromServer({'showAds': 1}), isFalse);
      expect(box, isEmpty);
      expect(pref.answered, isFalse);
      await pref.accountRead;
    });

    test('a phone that answered asks for a push when the account differs', () {
      final pref = memoryLanguage({})..choose('bn');
      expect(pref.adoptFromServer({'preferredLanguage': null}), isTrue);
      expect(pref.code, 'bn');
    });

    test('a change is pending until a push carrying it lands', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)..choose('en');
      final stamp = pref.pendingChange;
      expect(stamp, isNotNull);
      pref.markSynced(stamp);
      expect(pref.pendingChange, isNull);
    });

    test('a change made while a push was on its way stays pending', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)..choose('en');
      final sent = pref.pendingChange;
      box[kPreferredLanguageChangedKey] = 'later'; // a newer change's stamp
      pref.markSynced(sent);
      expect(pref.pendingChange, 'later');
    });

    test('a synced phone takes a newer answer made on another phone', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)..choose('en');
      pref.markSynced(pref.pendingChange);
      expect(
          pref.adoptFromServer({'preferredLanguage': 'ta', 'showHindi': true}),
          isFalse);
      expect(pref.code, 'ta');
      expect(pref.showHindi, isTrue);
    });

    test('the account confirming a pending change clears it', () {
      final pref = memoryLanguage({})..choose('en');
      expect(
          pref.adoptFromServer({'preferredLanguage': 'en', 'showHindi': false}),
          isFalse);
      expect(pref.pendingChange, isNull);
    });

    test('another account on this phone forgets the last one\'s answer', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)
        ..bindAccount('uid-a')
        ..choose('ta');
      final ticks = pref.changes.value;
      pref.bindAccount('uid-a'); // the same account: kept
      expect(pref.code, 'ta');
      pref.bindAccount('uid-b');
      expect(pref.answered, isFalse);
      expect(pref.code, isNull);
      expect(pref.showHindi, isTrue);
      expect(pref.pendingChange, isNull);
      expect(box.containsKey(kPreferredLanguageOwnerKey), isFalse);
      expect(pref.changes.value, greaterThan(ticks));
      // B's own account answer is then taken, nothing is pushed.
      expect(
          pref.adoptFromServer({'preferredLanguage': 'hi', 'showHindi': true}),
          isFalse);
      expect(pref.code, 'hi');
      expect(box[kPreferredLanguageOwnerKey], 'uid-b');
    });

    test('a phone that never answered gets no write from binding', () {
      final box = <String, Object?>{};
      memoryLanguage(box).bindAccount('uid-a');
      expect(box, isEmpty);
    });

    test('an answer with no owner yet is claimed by the account signed in',
        () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)..choose('en');
      pref.bindAccount('uid-a');
      expect(pref.code, 'en');
      expect(box[kPreferredLanguageOwnerKey], 'uid-a');
    });

    test('names come from the list, with the built-in one behind it', () {
      final box = <String, Object?>{
        kLanguageListCacheKey: [
          {'code': 'gu', 'name': 'Gujarati'},
        ],
      };
      final pref = memoryLanguage(box);
      expect(pref.languages, const [AppLanguage('gu', 'Gujarati')]);
      expect(pref.nameOf('gu'), 'Gujarati');
      expect(pref.nameOf('ta'), 'Tamil');
      expect(pref.nameOf('zz'), isNull);
      expect(pref.nameOf(null), isNull);
    });

    test('a good /languages answer is cached; fetched once per launch',
        () async {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      final api = _Api({
        'success': true,
        'data': [
          ..._serverAnswer['data'] as List,
          {'code': 'gu', 'name': 'Gujarati'},
        ],
      });
      final dio = Dio()..httpClientAdapter = api;
      await pref.refreshLanguages(dio);
      await pref.refreshLanguages(dio);
      expect(api.calls, 1);
      expect(pref.languages.last, const AppLanguage('gu', 'Gujarati'));
      expect(pref.languages.length, 10);
    });

    test('a failed or junk answer keeps the list it had', () async {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box);
      final api = _Api(null)..fail = true;
      final dio = Dio()..httpClientAdapter = api;
      await pref.refreshLanguages(dio);
      expect(pref.languages, kBuiltInLanguages);
      // A failure may be retried later in the launch.
      api
        ..fail = false
        ..body = {'success': false};
      await pref.refreshLanguages(dio);
      expect(api.calls, 2);
      expect(pref.languages, kBuiltInLanguages);
      expect(box.containsKey(kLanguageListCacheKey), isFalse);
      await pref.refreshLanguages(null); // no backend yet: nothing
    });
  });

  group('after sign-in', () {
    test('an unanswered question opens the language step, else Home', () {
      expect(routeAfterSignIn(languageAnswered: false),
          Routes.PREFERRED_LANGUAGE);
      expect(routeAfterSignIn(languageAnswered: true), Routes.HOME_SCREEN);
    });
  });

  group('an answer given before the account was read', () {
    test(
        'a Skip on the sign-in page gives way to the answer the account '
        'already holds', () {
      final box = <String, Object?>{};
      final pref = memoryLanguage(box)
        ..bindAccount('uid-b')
        ..skip(); // the read is still on its way
      expect(pref.provisional, isTrue);
      expect(
          pref.adoptFromServer({'preferredLanguage': 'en', 'showHindi': false}),
          isFalse,
          reason: 'the account\'s answer is not overwritten');
      expect(pref.code, 'en');
      expect(pref.showHindi, isFalse);
      expect(pref.answered, isTrue);
      expect(pref.provisional, isFalse);
      expect(pref.pendingChange, isNull);
    });

    test('a pick with the account empty is sent up as before', () {
      final pref = memoryLanguage({})
        ..bindAccount('uid-b')
        ..choose('ta');
      expect(pref.adoptFromServer({'showAds': 1}), isTrue);
      expect(pref.code, 'ta');
      expect(pref.provisional, isFalse);
    });

    test('the same answer as the account changes nothing', () {
      final pref = memoryLanguage({})..choose('en');
      expect(
          pref.adoptFromServer({'preferredLanguage': 'en', 'showHindi': false}),
          isFalse);
      expect(pref.pendingChange, isNull);
    });

    test('a Hindi switch flipped after a provisional Skip is the viewer\'s',
        () {
      final pref = memoryLanguage({})
        ..skip()
        ..setShowHindi(false);
      expect(pref.provisional, isFalse);
      expect(
          pref.adoptFromServer({'preferredLanguage': 'hi', 'showHindi': true}),
          isTrue);
      expect(pref.showHindi, isFalse);
    });

    test('a change after the read is the viewer\'s own', () {
      final pref = memoryLanguage({})..adoptFromServer({'showAds': 1});
      pref.choose('en');
      expect(pref.provisional, isFalse);
    });

    test(
        'a phone that already had an answer is not provisional: its change '
        'still wins', () {
      final box = <String, Object?>{};
      final first = memoryLanguage(box)..choose('ta');
      first.markSynced(first.pendingChange);
      // The next launch, before the read.
      final pref = memoryLanguage(box)..setShowHindi(false);
      expect(pref.provisional, isFalse);
      expect(
          pref.adoptFromServer({'preferredLanguage': 'ta', 'showHindi': true}),
          isTrue);
      expect(pref.showHindi, isFalse);
    });

    test('a second pick on the sign-in page is still provisional', () {
      final pref = memoryLanguage({})
        ..skip()
        ..choose('ta');
      expect(pref.provisional, isTrue);
      expect(
          pref.adoptFromServer({'preferredLanguage': 'en', 'showHindi': false}),
          isFalse);
      expect(pref.code, 'en');
    });

    test('forget drops the provisional mark', () {
      final box = <String, Object?>{};
      memoryLanguage(box)
        ..skip()
        ..forget();
      expect(box.containsKey(kPreferredLanguageProvisionalKey), isFalse);
    });
  });
}
