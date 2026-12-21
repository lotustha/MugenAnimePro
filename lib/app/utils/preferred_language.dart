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
/// by a pick or by Skip, so it is never asked again. Cleared only when
/// another account signs in on this phone ([PreferredLanguage.bindAccount]).
const String kPreferredLanguageAnsweredKey = 'preferredLanguageAnswered';

/// GetStorage key of the account (Firebase uid) the phone's answer belongs
/// to. A different account signing in on this phone starts from its own
/// answer, not the last person's ([PreferredLanguage.bindAccount]).
const String kPreferredLanguageOwnerKey = 'preferredLanguageOwner';

/// GetStorage key of a change made on this phone that the account has not
/// confirmed yet (a time stamp). Only such a change is sent over the
/// account's answer; otherwise the account, possibly changed on another
/// phone since, wins.
const String kPreferredLanguageChangedKey = 'preferredLanguageChanged';

/// GetStorage key set when the question was answered (a pick or Skip) on a
/// phone that had no answer, before the account was read in that launch
/// (the sign-in page on a slow read). Such an answer is provisional: when
/// the read lands and the account already holds an answer, the account's is
/// taken instead of being overwritten by it ([decideLanguageAdoption]).
const String kPreferredLanguageProvisionalKey = 'preferredLanguageProvisional';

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

  /// Take the account's answer: the phone had none, or the account holds a
  /// newer one (changed on another phone).
  final bool adopt;

  /// The phone's answer is not on the account yet: send it up.
  final bool push;
}

/// Decides how the phone's answer and the account's meet.
///
/// * The phone has no answer: it adopts the account's, if the account has
///   one, so a new phone is not asked again. A Hindi switch flipped here
///   that the account has not confirmed ([localPending]) is kept, and
///   pushed when the account differs.
/// * The phone changed its answer since the account last confirmed it
///   ([localPending]): the phone's is the newest and is pushed when the
///   account differs.
/// * Otherwise the account's answer is the newer one (another phone may
///   have changed it) and is adopted when it differs. An account with no
///   answer at all is given the phone's.
/// * Neither side answered: nothing happens.
/// * An answer given before the account was read on a phone that had none
///   ([localProvisional]) gives way to an answer the account already holds:
///   another phone's choice is not replaced by a Skip tapped while this
///   one was still reading the account.
LanguageAdoption decideLanguageAdoption({
  required bool localAnswered,
  required String? localCode,
  required bool? localShowHindi,
  required Object? serverCode,
  required Object? serverShowHindi,
  bool localPending = false,
  bool localProvisional = false,
}) {
  final code = readLanguageCode(serverCode);
  final show = readShowHindi(serverShowHindi);
  final accountEmpty = code == null && show == null;
  if (localProvisional && !accountEmpty) {
    final same = localCode == code && (show == null || localShowHindi == show);
    if (same && localAnswered) return const LanguageAdoption();
    return LanguageAdoption(code: code, showHindi: show, adopt: true);
  }
  if (!localAnswered) {
    // Only the Hindi switch changed here (the question is unanswered), and
    // the account has not confirmed it: the account's language is taken,
    // the phone's newer switch is kept and sent when it differs.
    if (localPending && localShowHindi != null) {
      final push = localShowHindi != show;
      if (accountEmpty) return LanguageAdoption(push: push);
      return LanguageAdoption(code: code, adopt: true, push: push);
    }
    if (accountEmpty) return const LanguageAdoption();
    return LanguageAdoption(code: code, showHindi: show, adopt: true);
  }
  if (localPending) {
    final differs = (localCode != null && localCode != code) ||
        (localShowHindi != null && localShowHindi != show);
    return LanguageAdoption(push: differs);
  }
  if (accountEmpty) {
    return LanguageAdoption(push: localCode != null || localShowHindi != null);
  }
  if (localCode == code && (show == null || localShowHindi == show)) {
    return const LanguageAdoption();
  }
  return LanguageAdoption(code: code, showHindi: show, adopt: true);
}

/// The general Hindi push topic, sent for every new Hindi episode.
const String kAllHindiTopic = 'all_hindi';

/// Whether the device should be on [kAllHindiTopic]: only with all-episode
/// alerts on and Hindi shown. Title topics are separate and stay.
bool wantsAllHindiTopic(
        {required bool newEpisodeAlerts, required bool showHindi}) =>
    newEpisodeAlerts && showHindi;

/// Languages whose titles live only on Sub/Dub: choosing one turns the
/// Hindi switch off.
const Set<String> kHindiOffLanguages = {'en', 'ja'};

/// The Hindi switch that goes with a chosen language. Only English and
/// Japanese turn it off: Sub/Dub has nothing else. Tamil, Telugu and the
/// other Indian languages exist only on the Hindi catalogue (its labelled
/// and multi-audio servers), so they, Hindi and any code the app does not
/// know keep Hindi on.
bool showHindiFor(String code) => !kHindiOffLanguages.contains(code);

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

  /// The stamp of a change the account has not confirmed yet, or null.
  Object? get pendingChange => _read(kPreferredLanguageChangedKey);

  void _markChanged() => _write(
      kPreferredLanguageChangedKey, DateTime.now().microsecondsSinceEpoch);

  /// Whether the answer on the phone is provisional
  /// ([kPreferredLanguageProvisionalKey]).
  bool get provisional => _read(kPreferredLanguageProvisionalKey) == true;

  /// Called before an answer is written: [wasAnswered] is whether the
  /// phone had an answer before it. An answer on a phone with no answer (or
  /// only a provisional one), given before the account was read, is
  /// provisional; any other is the viewer's own and is not.
  void _noteProvisional({required bool wasAnswered}) {
    if (!_accountRead.isCompleted && (!wasAnswered || provisional)) {
      if (!provisional) _write(kPreferredLanguageProvisionalKey, true);
    } else if (provisional) {
      _remove(kPreferredLanguageProvisionalKey);
    }
  }

  /// A push carrying the change stamped [stamp] reached the account. A
  /// change made while it was on its way keeps its own stamp and stays
  /// pending.
  void markSynced(Object? stamp) {
    if (stamp == null) return;
    if (_read(kPreferredLanguageChangedKey) == stamp) {
      _remove(kPreferredLanguageChangedKey);
      if (provisional) _remove(kPreferredLanguageProvisionalKey);
    }
  }

  /// The account [uid] is signed in on this phone. When the stored answer
  /// belongs to another account (a shared phone), it is forgotten, so this
  /// account's own answer is adopted (or the question is asked) instead of
  /// the last person's being written over it. An answer with no owner yet
  /// is this account's.
  ///
  /// Nothing is written for a phone that has no answer (old installs stay
  /// as they are); the owner is stored with the first answer instead.
  void bindAccount(String? uid) {
    if (uid == null || uid.isEmpty) return;
    // Another account in the same launch (sign out, sign in as someone
    // else): the last one's read says nothing of this one's account.
    if (_boundUid != null && _boundUid != uid && _accountRead.isCompleted) {
      _accountRead = Completer<void>();
    }
    _boundUid = uid;
    final owner = _read(kPreferredLanguageOwnerKey);
    if (owner == uid) return;
    if (owner != null) forget();
    if (answered) _write(kPreferredLanguageOwnerKey, uid);
  }

  /// The account last passed to [bindAccount] in this launch.
  String? _boundUid;

  void _stampOwner() {
    final uid = _boundUid;
    if (uid != null && _read(kPreferredLanguageOwnerKey) != uid) {
      _write(kPreferredLanguageOwnerKey, uid);
    }
  }

  /// Drops the answer, the switch and the pending change: back to a phone
  /// that was never asked (Hindi first, Hindi shown).
  void forget() {
    for (final k in [
      kPreferredLanguageKey,
      kShowHindiKey,
      kPreferredLanguageAnsweredKey,
      kPreferredLanguageChangedKey,
      kPreferredLanguageOwnerKey,
      kPreferredLanguageProvisionalKey,
    ]) {
      _remove(k);
    }
    changes.value++;
  }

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
    _noteProvisional(wasAnswered: answered);
    _write(kPreferredLanguageKey, c);
    _write(kShowHindiKey, showHindiFor(c));
    _write(kPreferredLanguageAnsweredKey, true);
    _markChanged();
    _stampOwner();
    changes.value++;
  }

  /// The viewer skipped: no language is stored and Hindi stays on, as
  /// today. The switch is written as on so the account remembers the
  /// answer too, and a new phone does not ask again.
  void skip() {
    _noteProvisional(wasAnswered: answered);
    if (storedShowHindi == null) _write(kShowHindiKey, true);
    _write(kPreferredLanguageAnsweredKey, true);
    _markChanged();
    _stampOwner();
    changes.value++;
  }

  /// The viewer flipped the Hindi switch (Settings, or the Hindi chip's
  /// offer). The language and the question are left as they are.
  void setShowHindi(bool on) {
    if (storedShowHindi == on) return;
    // The switch itself is never provisional: a flip the account has not
    // confirmed is kept ([decideLanguageAdoption]). Flipped after a
    // provisional answer, it makes that answer the viewer's own.
    if (provisional) _remove(kPreferredLanguageProvisionalKey);
    _write(kShowHindiKey, on);
    _markChanged();
    _stampOwner();
    changes.value++;
  }

  /// The keys for the `/user` POST: empty until the viewer has answered.
  Map<String, Object> syncFields() =>
      languageSyncFields(code: code, showHindi: storedShowHindi);

  Completer<void> _accountRead = Completer<void>();

  /// Completes once the account's answer has been read (or there was no
  /// account row), so the one-time question can wait for it.
  Future<void> get accountRead => _accountRead.future;

  /// Whether [accountRead] has completed in this launch.
  bool get accountWasRead => _accountRead.isCompleted;

  /// Whether the account of [uid] has been read (or confirmed to have no
  /// row) in this launch: the one gate for every `/user` POST.
  ///
  /// The POST replaces the account's favourites and history with the
  /// phone's, and until the account is read the phone may hold none of them
  /// (a new phone, a sign-in, a first read still retrying). The language
  /// pick (`sendLanguageToAccount`) and LocalStorageService's list sync both
  /// wait on this.
  bool accountWasReadFor(String? uid) =>
      uid != null && _accountRead.isCompleted && _boundUid == uid;

  /// A sign-out: whoever signs in next, the same account included, is read
  /// again before anything is sent to it.
  void resetAccountRead() {
    _boundUid = null;
    if (_accountRead.isCompleted) _accountRead = Completer<void>();
  }

  /// Applies an account row from `/user?uid=`. Returns whether the phone's
  /// answer should be sent up (see [decideLanguageAdoption]).
  bool adoptFromServer(Map data) {
    final decision = decideLanguageAdoption(
      localAnswered: answered,
      localCode: code,
      localShowHindi: storedShowHindi,
      serverCode: data['preferredLanguage'],
      serverShowHindi: data['showHindi'],
      localPending: pendingChange != null,
      localProvisional: provisional,
    );
    // The account has been read: nothing on the phone is provisional now.
    if (provisional) _remove(kPreferredLanguageProvisionalKey);
    if (!decision.push && pendingChange != null) {
      _remove(kPreferredLanguageChangedKey);
    }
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
      _stampOwner();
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
