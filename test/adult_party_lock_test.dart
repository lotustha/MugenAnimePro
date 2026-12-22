import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/join_by_code_sheet.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_navigation.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

import 'support/storage_probe.dart';

// Watch parties on an 18+ title while 18+ mode is off: refused before the
// join ad is ever offered, a member is taken out again where the server
// already counted them in, and such rooms are not listed.

const _adultPath = '/series/overflow/';

WatchParty _party({
  int id = 7,
  String detailUrl = _adultPath,
  bool isPrivate = false,
  int members = 2,
}) =>
    WatchParty(
      id: id,
      hostUid: 'host',
      title: 'Room $id',
      animeTitle: 'Overflow',
      detailUrl: detailUrl,
      episodePath: '/episode/overflow-1x2/',
      posterUrl: '',
      isPrivate: isPrivate,
      memberCount: members,
    );

Anime _anime({bool isAdult = false}) => Anime(
      title: 'Overflow',
      japaneseTitle: '',
      imageUrl: '',
      watchUrl: '/watch/overflow',
      ageRating: '',
      quality: '',
      subbedEpisodes: 0,
      dubbedEpisodes: 0,
      totalEpisodes: 8,
      type: 'TV',
      duration: '24m',
      status: '',
      aired: '',
      premiered: '',
      malScore: 0,
      genres: const [],
      studio: '',
      producers: const [],
      synopsis: '',
      shareCount: 0,
      watch2getherUrl: '',
      isAdult: isAdult,
    );

PartyTitle _title({bool isAdult = false, String detailUrl = _adultPath}) =>
    PartyTitle(
      detailUrl: detailUrl,
      anime: _anime(isAdult: isAdult),
      seasons: [Season(season: '1', link: '/s1')],
    );

/// The outside world of a join, written down in the order it was asked.
class _Port implements PartyJoinPort {
  _Port({
    this.host = false,
    this.title,
    this.gate = true,
    this.joinError,
  });

  final bool host;

  /// What the catalogue answers; null is "did not come".
  final PartyTitle? title;
  final bool gate;
  final Object? joinError;

  final calls = <String>[];
  PartyTitle? openedWith;
  bool? openedAsHost;

  @override
  bool isHost(WatchParty party) => host;

  @override
  Future<PartyTitle?> resolve(WatchParty party) async {
    calls.add('resolve');
    return title;
  }

  // The app's own rule, so these tests follow the mode and the known list.
  @override
  bool locked(String detailUrl, PartyTitle? title) => adultTitleLocked(
      isAdult: title?.anime.isAdult ?? false, path: detailUrl);

  @override
  Future<bool> passGate(WatchParty party) async {
    calls.add('ad');
    return gate;
  }

  @override
  Future<WatchParty> join(WatchParty party) async {
    calls.add('join');
    final error = joinError;
    if (error != null) throw error;
    return party;
  }

  @override
  Future<void> leave(WatchParty party) async => calls.add('leave');

  @override
  Future<void> open(WatchParty joined,
      {required bool asHost, PartyTitle? title}) async {
    calls.add('open');
    openedWith = title;
    openedAsHost = asHost;
  }

  /// What Unlock on the last locked notice would run.
  VoidCallback? unlocked;

  @override
  void sayLocked({VoidCallback? onUnlocked}) {
    calls.add('say:locked');
    unlocked = onUnlocked;
  }

  @override
  void sayCouldNotOpen() => calls.add('say:unavailable');

  @override
  void sayJoinFailed(Object error) => calls.add('say:failed');
}

class _Service extends GetxService implements WatchPartyService {
  final left = <int>[];

  /// The invite codes sent, and what the server makes of them.
  final codes = <String>[];
  Object? joinError;

  @override
  Future<WatchParty> joinByCode(String code) async {
    codes.add(code);
    final error = joinError;
    if (error != null) throw error;
    return _party(isPrivate: true);
  }

  @override
  Future<void> leaveParty(int id) async => left.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;
  late List<(String, VoidCallback?)> notices;

  setUpAll(() async {
    useTempStorageDir('gs_adult_party');
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
    notices = [];
    adultLockedNoticeOverride = (message, then) => notices.add((message, then));
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    adultLockedNoticeOverride = null;
    partyTitleFetchOverride = null;
    partyRoomNavigateOverride = null;
    Get.reset();
  });

  group('tapping a public party (joinAndOpenParty)', () {
    test(
        'a party on a title known to be 18+ is refused before the ad, the '
        'join and even the details', () async {
      titles.mark(_adultPath, adult: true);
      final port = _Port(title: _title());
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['say:locked']);
    });

    test(
        'details that say 18+ refuse it: the ad is never offered and '
        'nobody joins', () async {
      final port = _Port(title: _title(isAdult: true));
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'say:locked']);
      expect(port.calls, isNot(contains('ad')));
      expect(port.calls, isNot(contains('join')));
    });

    test('a title that cannot be fetched is not opened, and costs no ad',
        () async {
      final port = _Port(title: null);
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'say:unavailable']);
    });

    test(
        'an ordinary party: details, then the ad, then the join, and the '
        'room opens with the details already fetched', () async {
      final title = _title();
      final port = _Port(title: title);
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'ad', 'join', 'open']);
      expect(port.openedWith, same(title), reason: 'nothing fetched twice');
      expect(port.openedAsHost, isFalse);
    });

    test('with the mode on an 18+ party is joined like any other', () async {
      mode.setEnabled(true);
      titles.mark(_adultPath, adult: true);
      final port = _Port(title: _title(isAdult: true));
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'ad', 'join', 'open']);
    });

    test('the ad turned down: no join, nothing said', () async {
      final port = _Port(title: _title(), gate: false);
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'ad']);
    });

    test('the party\'s own host skips the ad and lands on the watch page',
        () async {
      final port = _Port(title: _title(), host: true);
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'join', 'open']);
      expect(port.openedAsHost, isTrue);
    });

    test('a host whose own room is on a locked title is refused, never '
        'made to leave', () async {
      final port = _Port(title: _title(isAdult: true), host: true);
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'say:locked']);
    });

    test('a join the server refuses is said as that', () async {
      final port = _Port(
          title: _title(), joinError: WatchPartyException('Party is full'));
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'ad', 'join', 'say:failed']);
    });

    test(
        'Unlock on the refusal carries the tap out: the party is joined '
        'and opened once the mode is on', () async {
      final port = _Port(title: _title(isAdult: true));
      await joinAndOpenParty(_party(), port: port);
      expect(port.calls, ['resolve', 'say:locked']);
      expect(port.unlocked, isNotNull);

      // What the notice runs after the phone has confirmed the viewer.
      mode.setEnabled(true);
      port.calls.clear();
      port.unlocked!();
      await pumpEventQueue();
      expect(port.calls, ['resolve', 'ad', 'join', 'open']);
      expect(port.openedAsHost, isFalse);
    });
  });

  group('the join-by-code sheet', () {
    late _Service service;
    late List<(String, List<dynamic>)> opened;
    late bool titleIsAdult;

    setUp(() {
      service = Get.put<WatchPartyService>(_Service()) as _Service;
      opened = [];
      titleIsAdult = true;
      partyRoomNavigateOverride = (route, args) => opened.add((route, args));
      partyTitleFetchOverride =
          (party) async => _title(isAdult: titleIsAdult);
    });

    tearDown(() => partyViewerUidOverride = null);

    Future<void> submit(WidgetTester tester) async {
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => JoinByCodeSheet.show(context),
                child: const Text('enter a code')),
          ),
        ),
      ));
      await tester.tap(find.text('enter a code'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue,
          reason: 'the field takes the keyboard as the sheet opens');
      await tester.enterText(find.byType(TextField), 'abc234');
      await tester.tap(find.text('Join party'));
      await tester.pumpAndSettle();
    }

    bool spinning(WidgetTester tester) =>
        tester.widget<KiroPrimaryButton>(find.byType(KiroPrimaryButton)).loading;

    testWidgets(
        'a member on an 18+ party: taken out again, told with Unlock, and '
        'the keyboard is out of the notice\'s way', (tester) async {
      partyViewerUidOverride = () => 'someone-else';
      await submit(tester);

      expect(service.codes, ['ABC234']);
      expect(service.left, [7], reason: 'the join is undone');
      expect(notices.single.$1, kPartyLockedMessage);
      expect(notices.single.$2, isNotNull);
      expect(opened, isEmpty);
      expect(find.byType(JoinByCodeSheet), findsOneWidget,
          reason: 'the sheet stays, with the code in it');
      expect(spinning(tester), isFalse, reason: 'ready for another try');
      expect(tester.testTextInput.isVisible, isFalse,
          reason: 'the notice sits where the keyboard was');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Unlock on that notice sends the code again, and the room opens',
        (tester) async {
      // The room's own host re-entering by code: refused the same, never
      // made to leave, and past the join ad once the title is open.
      partyViewerUidOverride = () => 'host';
      await submit(tester);
      expect(service.left, isEmpty);
      expect(notices, hasLength(1));
      expect(spinning(tester), isFalse);

      mode.setEnabled(true);
      notices.single.$2!();
      await tester.pumpAndSettle();
      expect(service.codes, ['ABC234', 'ABC234']);
      expect(find.byType(JoinByCodeSheet), findsNothing);
      expect(opened.single.$1, Routes.WATCH_ANIME);
      expect(service.left, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a code the server turns down keeps the sheet ready',
        (tester) async {
      partyViewerUidOverride = () => 'someone-else';
      service.joinError = WatchPartyException('Party is full');
      await submit(tester);

      expect(service.codes, ['ABC234']);
      expect(find.text('Could not join'), findsOneWidget);
      expect(spinning(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(opened, isEmpty);
      // AppNotice's timer.
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    });

    testWidgets('something that is not a code is said under the field, with '
        'the keyboard left up', (tester) async {
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => JoinByCodeSheet.show(context),
                child: const Text('enter a code')),
          ),
        ),
      ));
      await tester.tap(find.text('enter a code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'abc');
      await tester.tap(find.text('Join party'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the 6-character invite code'), findsOneWidget);
      expect(service.codes, isEmpty);
      expect(tester.testTextInput.isVisible, isTrue);
    });
  });

  group('joining by code (the server has already counted the viewer in)', () {
    Future<(PartyAdmission, PartyTitle?)> admit(_Port port) =>
        admitToParty(_party(isPrivate: true), port, joined: true);

    test(
        'a member on a locked title is taken out again, before any ad',
        () async {
      final port = _Port(title: _title(isAdult: true));
      final (admission, title) = await admit(port);
      expect(admission, PartyAdmission.locked);
      expect(title, isNull);
      expect(port.calls, ['resolve', 'leave', 'say:locked']);
    });

    test('a title already known to be 18+: out again without a fetch',
        () async {
      titles.mark(_adultPath, adult: true);
      final port = _Port(title: _title());
      final (admission, _) = await admit(port);
      expect(admission, PartyAdmission.locked);
      expect(port.calls, ['leave', 'say:locked']);
    });

    test('a host is refused but never leaves: that would end the room',
        () async {
      final port = _Port(title: _title(isAdult: true), host: true);
      final (admission, _) = await admit(port);
      expect(admission, PartyAdmission.locked);
      expect(port.calls, ['resolve', 'say:locked']);
      expect(port.calls, isNot(contains('leave')));
    });

    test('details that did not come: the member is taken out again',
        () async {
      final port = _Port(title: null);
      final (admission, _) = await admit(port);
      expect(admission, PartyAdmission.unavailable);
      expect(port.calls, ['resolve', 'leave', 'say:unavailable']);
    });

    test('the ad turned down: the member is taken out again', () async {
      final port = _Port(title: _title(), gate: false);
      final (admission, _) = await admit(port);
      expect(admission, PartyAdmission.declined);
      expect(port.calls, ['resolve', 'ad', 'leave']);
    });

    test('an ordinary party is admitted with its details in hand', () async {
      final title = _title();
      final port = _Port(title: title);
      final (admission, got) = await admit(port);
      expect(admission, PartyAdmission.admitted);
      expect(got, same(title));
      expect(port.calls, ['resolve', 'ad']);
    });

    test('with the mode on an 18+ party is admitted', () async {
      mode.setEnabled(true);
      final port = _Port(title: _title(isAdult: true));
      final (admission, _) = await admit(port);
      expect(admission, PartyAdmission.admitted);
      expect(port.calls, ['resolve', 'ad']);
    });
  });

  group('opening the room (openWatchParty)', () {
    late _Service service;
    late List<(String, List<dynamic>)> opened;
    late int fetches;

    setUp(() {
      service = Get.put<WatchPartyService>(_Service()) as _Service;
      opened = [];
      fetches = 0;
      partyRoomNavigateOverride = (route, args) => opened.add((route, args));
      partyTitleFetchOverride = (party) async {
        fetches++;
        return _title(detailUrl: party.detailUrl);
      };
    });

    test('details handed in are used: nothing is fetched again', () async {
      final party = _party();
      final title = _title();
      await openWatchParty(party, title: title);
      expect(fetches, 0);
      final (route, args) = opened.single;
      expect(route, Routes.PARTY_ROOM);
      expect((args[0] as SmallAnimeDetail).detailUrl, _adultPath);
      expect(args[1], same(title.anime));
      expect(args[2], party.episodePath);
      expect(args[3], party.id);
      expect(args[4], same(party));
      expect(title.anime.seasonList, hasLength(1));
    });

    test('with none handed in they are fetched once; a host gets the watch '
        'page', () async {
      await openWatchParty(_party(), asHost: true);
      expect(fetches, 1);
      expect(opened.single.$1, Routes.WATCH_ANIME);
    });

    test('details of another title (the host moved) are fetched afresh',
        () async {
      await openWatchParty(_party(detailUrl: '/series/naruto/'),
          title: _title());
      expect(fetches, 1);
      expect((opened.single.$2[0] as SmallAnimeDetail).detailUrl,
          '/series/naruto/');
    });

    test('a locked title does not open: a member is taken out of the room',
        () async {
      await openWatchParty(_party(), title: _title(isAdult: true));
      expect(opened, isEmpty);
      expect(service.left, [7]);
      expect(notices.single.$1, kPartyLockedMessage);
    });

    test('a locked title does not open for its host, who is not made to leave',
        () async {
      await openWatchParty(_party(),
          asHost: true, title: _title(isAdult: true));
      expect(opened, isEmpty);
      expect(service.left, isEmpty);
      expect(notices, hasLength(1));
    });

    test('a title on the known list is locked the same', () async {
      titles.mark(_adultPath, adult: true);
      await openWatchParty(_party(), title: _title());
      expect(opened, isEmpty);
      expect(service.left, [7]);
    });

    test('with the mode on it opens', () async {
      mode.setEnabled(true);
      await openWatchParty(_party(), title: _title(isAdult: true));
      expect(opened, hasLength(1));
      expect(service.left, isEmpty);
      expect(notices, isEmpty);
    });

    testWidgets('details that never came: said, nothing opens',
        (tester) async {
      partyTitleFetchOverride = (party) async => throw StateError('down');
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(body: Text('page')),
      ));
      await tester.runAsync(() => openWatchParty(_party()));
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(find.text('Could not open this party right now.'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 7));
    });
  });

  group('the party shelf and list', () {
    final rooms = [
      _party(id: 1, detailUrl: '/series/naruto/', members: 5),
      _party(id: 2, detailUrl: _adultPath, members: 9),
      _party(id: 3, detailUrl: 'overflow-9ebd7', members: 1, isPrivate: true),
      _party(id: 4, detailUrl: '/series/bleach/', members: 3, isPrivate: true),
    ];

    test('partiesOpenTo drops the rooms on a closed title, in order', () {
      final open = partiesOpenTo(rooms,
          locked: (url) => url == _adultPath || url == 'overflow-9ebd7');
      expect(open.map((p) => p.id), [1, 4]);
      expect(partiesOpenTo(rooms, locked: (_) => false), rooms);
      expect(partiesOpenTo(const [], locked: (_) => true), isEmpty);
    });

    test(
        'rooms on a known 18+ title are hidden from the strip and the list '
        'while the mode is off, and come back with it', () async {
      await GetStorage().write('serverConfig', {'watchPartyEnabled': true});
      final controller =
          WatchPartyListController(fetch: () async => rooms.toList());
      await controller.refreshParties();
      expect(controller.parties, hasLength(4));

      // Nothing known yet: everything is listed.
      expect(controller.visibleParties.map((p) => p.id), [2, 1, 4, 3]);
      expect(controller.stripParties.map((p) => p.id), [2, 1]);

      titles.mark(_adultPath, adult: true);
      titles.mark('overflow-9ebd7', adult: true);
      expect(controller.openParties.map((p) => p.id), [1, 4]);
      expect(controller.visibleParties.map((p) => p.id), [1, 4]);
      expect(controller.stripParties.map((p) => p.id), [1]);
      expect(controller.parties, hasLength(4),
          reason: 'hidden, not dropped: they return without a refetch');

      mode.setEnabled(true);
      expect(controller.visibleParties.map((p) => p.id), [2, 1, 4, 3]);
      expect(controller.stripParties.map((p) => p.id), [2, 1]);

      mode.turnOff();
      expect(controller.stripParties.map((p) => p.id), [1]);
    });

    test('an Obx on the strip follows the mode and the known list', () async {
      await GetStorage().write('serverConfig', {'watchPartyEnabled': true});
      final controller =
          WatchPartyListController(fetch: () async => rooms.toList());
      await controller.refreshParties();
      final seen = <List<int>>[];
      final worker = everAll([mode.enabled, titles.revision],
          (_) => seen.add([for (final p in controller.stripParties) p.id]));
      addTearDown(worker.dispose);

      titles.mark(_adultPath, adult: true);
      mode.setEnabled(true);
      mode.turnOff();
      expect(seen, [
        [1],
        [2, 1],
        [1],
      ]);
    });

    test('the search still narrows what is left', () async {
      await GetStorage().write('serverConfig', {'watchPartyEnabled': true});
      final controller =
          WatchPartyListController(fetch: () async => rooms.toList());
      await controller.refreshParties();
      titles.mark(_adultPath, adult: true);
      controller.query.value = 'Room 2';
      expect(controller.visibleParties, isEmpty);
      controller.query.value = 'Room 4';
      expect(controller.visibleParties.map((p) => p.id), [4]);
    });
  });

  test('the party refusal reads as the locked notice, with its own line', () {
    expect(kPartyLockedMessage, 'Turn on 18+ mode to join this party.');
    expect(kAdultLockedTitle, 'This title is 18+');
  });
}
