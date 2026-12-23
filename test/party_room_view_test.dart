import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_mode_chip_row.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_room_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

/// The party page's mode chip row, tested through its controller-free body
/// ([PartyModeChipRowBody]) plus the pure [partyModeLabel]: a real
/// [WatchPartyController] eagerly `Get.find`s WatchPartyService and
/// NotificationService in its field initializers (Firebase + Dio), so the
/// controller-taking wrapper is exercised on device instead — the codebase's
/// standing pattern of extracting the testable logic (watch_party_rules.dart).
void main() {
  group('partyModeLabel', () {
    test('following the host', () {
      expect(partyModeLabel(following: true, episodeOnly: false),
          'Following host');
    });

    test('free watch, regardless of a stale episodeOnly', () {
      expect(
          partyModeLabel(following: false, episodeOnly: false), 'Free watch');
      // setFollowing(false) clears episodeOnly, but the label must not
      // invent a mixed state if that invariant ever slips.
      expect(partyModeLabel(following: false, episodeOnly: true), 'Free watch');
    });

    test('episode only', () {
      expect(partyModeLabel(following: true, episodeOnly: true),
          'Following host · episode only');
    });
  });

  group('PartyModeChipRowBody', () {
    Future<({List<int> modeTaps, List<bool> creditsTaps})> pumpBody(
      WidgetTester tester, {
      required bool following,
      bool episodeOnly = false,
      bool creditsOn = true,
    }) async {
      final modeTaps = <int>[];
      final creditsTaps = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PartyModeChipRowBody(
              following: following,
              episodeOnly: episodeOnly,
              creditsOn: creditsOn,
              onModeTap: () => modeTaps.add(1),
              onCredits: creditsTaps.add,
            ),
          ),
        ),
      );
      return (modeTaps: modeTaps, creditsTaps: creditsTaps);
    }

    testWidgets('following: the selected off-white pill, tap toggles',
        (tester) async {
      final taps = await pumpBody(tester, following: true);
      expect(find.text('Following host'), findsOneWidget);
      // Selected is the action fill with dark text, never an accent.
      expect(tester.widget<ActionChip>(find.byType(ActionChip)).backgroundColor,
          KiroTokens.primaryContainer);
      expect(tester.widget<Text>(find.text('Following host')).style!.color,
          KiroTokens.onPrimaryContainer);
      await tester.tap(find.byType(ActionChip));
      expect(taps.modeTaps, hasLength(1));
    });

    testWidgets('free watch: neutral chip, tap toggles', (tester) async {
      final taps = await pumpBody(tester, following: false);
      expect(find.text('Free watch'), findsOneWidget);
      expect(tester.widget<ActionChip>(find.byType(ActionChip)).backgroundColor,
          KiroTokens.surfaceContainer);
      await tester.tap(find.byType(ActionChip));
      expect(taps.modeTaps, hasLength(1));
    });

    testWidgets('episode only: tap explains instead of toggling',
        (tester) async {
      final taps = await pumpBody(tester, following: true, episodeOnly: true);
      expect(find.text('Following host · episode only'), findsOneWidget);
      await tester.tap(find.byType(ActionChip));
      // The notice is an overlay no-op without GetMaterialApp; the point is
      // that the mode must NOT flip on a chip that cannot time-follow.
      expect(taps.modeTaps, isEmpty);
    });

    testWidgets('credits icon toggles off -> on', (tester) async {
      final taps = await pumpBody(tester, following: true, creditsOn: false);
      await tester.tap(find.byIcon(Icons.subtitles_rounded));
      expect(taps.creditsTaps, [true]);
    });

    testWidgets('credits icon toggles on -> off', (tester) async {
      final taps = await pumpBody(tester, following: true, creditsOn: true);
      await tester.tap(find.byIcon(Icons.subtitles_rounded));
      expect(taps.creditsTaps, [false]);
    });
  });

  test('PARTY_ROOM resolves to PartyRoomView', () {
    final page =
        AppPages.routes.singleWhere((p) => p.name == Routes.PARTY_ROOM);
    expect(page.page(), isA<PartyRoomView>());
  });
}
