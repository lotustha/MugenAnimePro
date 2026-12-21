import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

/// One language the viewer can choose: the code the server stores and the
/// name the chips show.
@immutable
class AppLanguage {
  const AppLanguage(this.code, this.name);

  final String code;
  final String name;

  Map<String, String> toJson() => {'code': code, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is AppLanguage && other.code == code && other.name == name;

  @override
  int get hashCode => Object.hash(code, name);

  @override
  String toString() => 'AppLanguage($code, $name)';
}

/// The code of Hindi, the language the app starts in when nothing is chosen.
const String kHindiLanguageCode = 'hi';

/// The list the server's `/languages` gives, shipped in the app for an old
/// server, no network, or the first launch before any answer.
const List<AppLanguage> kBuiltInLanguages = [
  AppLanguage('hi', 'Hindi'),
  AppLanguage('en', 'English'),
  AppLanguage('ja', 'Japanese (subtitled)'),
  AppLanguage('ta', 'Tamil'),
  AppLanguage('te', 'Telugu'),
  AppLanguage('ml', 'Malayalam'),
  AppLanguage('bn', 'Bengali'),
  AppLanguage('kn', 'Kannada'),
  AppLanguage('mr', 'Marathi'),
];

/// GetStorage key of the chosen language code. Absent means none chosen.
const String kPreferredLanguageKey = 'preferredLanguage';

/// GetStorage key of the Hindi switch. Absent means never set (Hindi on).
const String kShowHindiKey = 'showHindi';

/// GetStorage key set once the viewer has answered the language question,
/// by a pick or by Skip, so it is never asked again. Never cleared.
const String kPreferredLanguageAnsweredKey = 'preferredLanguageAnswered';

/// GetStorage key of the last good `/languages` list.
const String kLanguageListCacheKey = 'languageListCache';

/// Reads a `/languages` body (or the cached `data` list) into languages.
///
/// Accepts the whole answer (`{"success":true,"data":[...]}`) or the bare
/// list. Entries without a code or a name are left out, and a code seen
/// twice keeps its first entry. Null when nothing usable is in it, so the
/// caller keeps what it had.
List<AppLanguage>? parseLanguageList(Object? body) {
  Object? list = body;
  if (body is Map) {
    if (body['success'] == false) return null;
    list = body['data'];
  }
  if (list is! List) return null;
  final seen = <String>{};
  final out = <AppLanguage>[];
  for (final item in list) {
    if (item is! Map) continue;
    final code = item['code'];
    final name = item['name'];
    if (code is! String || name is! String) continue;
    final c = code.trim().toLowerCase();
    final n = name.trim();
    if (c.isEmpty || n.isEmpty || !seen.add(c)) continue;
    out.add(AppLanguage(c, n));
  }
  return out.isEmpty ? null : out;
}

/// A `showHindi` value from the server or storage: true, false or unknown.
/// Accepts bools and the 1 / 0 a PHP backend may send.
bool? readShowHindi(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final s = raw.trim().toLowerCase();
    if (s == '1' || s == 'true') return true;
    if (s == '0' || s == 'false') return false;
  }
  return null;
}

/// A `preferredLanguage` value from the server or storage: a trimmed,
/// lower-case code, or null for none.
String? readLanguageCode(Object? raw) {
  if (raw is! String) return null;
  final c = raw.trim().toLowerCase();
  return c.isEmpty ? null : c;
}

/// The two keys this feature adds to the `/user` POST.
///
/// Each key is sent only once it has a value: the server stores a key only
/// when it is present, so an install that never chose sends neither and
/// leaves the account untouched.
Map<String, Object> languageSyncFields(
    {required String? code, required bool? showHindi}) {
  return {
    if (code != null) 'preferredLanguage': code,
    if (showHindi != null) 'showHindi': showHindi,
  };
}

/// What to do with the account's language fields after a `/user` GET.
@immutable
class LanguageAdoption {
  const LanguageAdoption({
    this.code,
    this.showHindi,
    this.adopt = false,
    this.push = false,
  });

  /// The account's values, to store on the phone when [adopt] is true.
  final String? code;
  final bool? showHindi;

  /// The phone had no answer and the account has one: take it.
  final bool adopt;

  /// The phone's answer is not on the account yet: send it up.
  final bool push;
}

/// Decides how the phone's answer and the account's meet.
///
/// A phone that has answered keeps its answer (it is the newest, made on
/// this phone) and pushes it when the account differs. A phone with no
/// answer adopts the account's, if the account has one, so a new phone is
/// not asked again. Neither side answered: nothing happens.
LanguageAdoption decideLanguageAdoption({
  required bool localAnswered,
  required String? localCode,
  required bool? localShowHindi,
  required Object? serverCode,
  required Object? serverShowHindi,
}) {
  final code = readLanguageCode(serverCode);
  final show = readShowHindi(serverShowHindi);
  if (!localAnswered) {
    if (code == null && show == null) return const LanguageAdoption();
    return LanguageAdoption(code: code, showHindi: show, adopt: true);
  }
  final differs = (localCode != null && localCode != code) ||
      (localShowHindi != null && localShowHindi != show);
  return LanguageAdoption(push: differs);
}

/// The general Hindi push topic, sent for every new Hindi episode.
const String kAllHindiTopic = 'all_hindi';

/// Whether the device should be on [kAllHindiTopic]: only with all-episode
/// alerts on and Hindi shown. Title topics are separate and stay.
bool wantsAllHindiTopic(
        {required bool newEpisodeAlerts, required bool showHindi}) =>
    newEpisodeAlerts && showHindi;

/// The Hindi switch that goes with a chosen language: Hindi turns it on,
/// any other language turns it off.
bool showHindiFor(String code) => code == kHindiLanguageCode;

/// The viewer's preferred language, the Hindi switch, and whether the
/// question was answered, all in the default GetStorage box.
///
/// Storage is injected so the rules can be tested without GetStorage's
/// platform channel; the app uses [PreferredLanguage.instance]. Values are
/// read from storage each time, so a box emptied under it (account
/// deletion, tests) is seen at once; [changes] ticks on every write for the
/// UI to follow.
class PreferredLanguage {
  PreferredLanguage({
    required Object? Function(String key) read,
    required void Function(String key, Object? value) write,
    required void Function(String key) remove,
  })  : _read = read,
        _write = write,
        _remove = remove;

  final Object? Function(String key) _read;
  final void Function(String key, Object? value) _write;
  final void Function(String key) _remove;

  /// Ticks on every change, for `Obx` rows that show the choice.
  final RxInt changes = 0.obs;

  static PreferredLanguage? _instance;

  /// The app-wide copy backed by the default GetStorage box.
  static PreferredLanguage get instance => _instance ??= PreferredLanguage(
        read: (k) => GetStorage().read(k),
        write: (k, v) => GetStorage().write(k, v),
        remove: (k) => GetStorage().remove(k),
      );

  /// Replaces [instance] in tests; null goes back to the GetStorage one.
  @visibleForTesting
  static set debugInstance(PreferredLanguage? value) => _instance = value;

  /// The chosen code, or null when none was chosen (Skip, or never asked).
  String? get code => readLanguageCode(_read(kPreferredLanguageKey));

  /// The stored Hindi switch, or null when it was never set.
  bool? get storedShowHindi => readShowHindi(_read(kShowHindiKey));

  /// Whether Hindi titles are shown: on unless the viewer turned it off.
  bool get showHindi => storedShowHindi ?? true;

  /// Whether the question was answered, by a pick or by Skip.
  bool get answered => _read(kPreferredLanguageAnsweredKey) == true;

  /// The languages to offer: the last good server list, else the built-in.
  List<AppLanguage> get languages =>
      parseLanguageList(_read(kLanguageListCacheKey)) ?? kBuiltInLanguages;

  /// The name of [code] in [languages], or null when it is not listed.
  String? nameOf(String? code) {
    if (code == null) return null;
    for (final l in languages) {
      if (l.code == code) return l.name;
    }
    for (final l in kBuiltInLanguages) {
      if (l.code == code) return l.name;
    }
    return null;
  }

  /// The viewer picked [code]: store it, set the Hindi switch to match and
  /// mark the question answered.
  void choose(String code) {
    final c = readLanguageCode(code);
    if (c == null) return;
    _write(kPreferredLanguageKey, c);
    _write(kShowHindiKey, showHindiFor(c));
    _write(kPreferredLanguageAnsweredKey, true);
    changes.value++;
  }

  /// The viewer skipped: no language is stored and Hindi stays on, as
  /// today. The switch is written as on so the account remembers the
  /// answer too, and a new phone does not ask again.
  void skip() {
    if (storedShowHindi == null) _write(kShowHindiKey, true);
    _write(kPreferredLanguageAnsweredKey, true);
    changes.value++;
  }

  /// The viewer flipped the Hindi switch (Settings, or the Hindi chip's
  /// offer). The language and the question are left as they are.
  void setShowHindi(bool on) {
    if (storedShowHindi == on) return;
    _write(kShowHindiKey, on);
    changes.value++;
  }

  /// The keys for the `/user` POST: empty until the viewer has answered.
  Map<String, Object> syncFields() =>
      languageSyncFields(code: code, showHindi: storedShowHindi);

  final Completer<void> _accountRead = Completer<void>();

  /// Completes once the account's answer has been read (or there was no
  /// account row), so the one-time question can wait for it.
  Future<void> get accountRead => _accountRead.future;

  /// Applies an account row from `/user?uid=`. Returns whether the phone's
  /// answer should be sent up (see [decideLanguageAdoption]).
  bool adoptFromServer(Map data) {
    final decision = decideLanguageAdoption(
      localAnswered: answered,
      localCode: code,
      localShowHindi: storedShowHindi,
      serverCode: data['preferredLanguage'],
      serverShowHindi: data['showHindi'],
    );
    if (decision.adopt) {
      if (decision.code != null) {
        _write(kPreferredLanguageKey, decision.code);
      } else {
        _remove(kPreferredLanguageKey);
      }
      if (decision.showHindi != null) {
        _write(kShowHindiKey, decision.showHindi);
      }
      _write(kPreferredLanguageAnsweredKey, true);
      changes.value++;
    }
    markAccountRead();
    return decision.push;
  }

  /// The account was read and holds nothing for this feature (a new row).
  void markAccountRead() {
    if (!_accountRead.isCompleted) _accountRead.complete();
  }

  bool _listFetched = false;

  /// Fetches `/languages` once per launch through [client] and keeps a good
  /// answer for next time. Any failure keeps the cached or built-in list.
  Future<void> refreshLanguages(Dio? client) async {
    if (client == null || _listFetched) return;
    _listFetched = true;
    try {
      final response = await client.get('/languages');
      final list = parseLanguageList(response.data);
      if (list == null) return;
      _write(kLanguageListCacheKey, [for (final l in list) l.toJson()]);
      changes.value++;
    } catch (e) {
      _listFetched = false;
      debugPrint('[language] list not refreshed: $e');
    }
  }
}
