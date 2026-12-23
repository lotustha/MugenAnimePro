import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';
import 'package:suraj_anime/app/model/notification_model.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/notification/controllers/notification_controller.dart';
import 'package:suraj_anime/app/modules/notification/views/notification_view.dart';
import 'package:suraj_anime/app/modules/vip_page/controllers/vip_page_controller.dart';
import 'package:suraj_anime/app/modules/vip_page/views/vip_page_view.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/watch_party_list_view.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/notification_tile.dart';

// The pages that are a list of rows and had no test of their own: on a
// tablet their rows sit in a centred column (640, or 720 where a row has a
// thumbnail) while the list keeps the width of the page; on a phone, turned
// sideways too, they are as they were.

const _phone = Size(390, 844);
const _phoneSideways = Size(832, 384);
const _upright = Size(776, 1242);
const _sideways = Size(1164, 776);

Future<void> _pumpAt(WidgetTester tester, Size size, Widget page) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(GetMaterialApp(theme: darkTheme, home: page));
  await tester.pump();
}

List<Rect> _rects(WidgetTester tester, Finder finder) => [
      for (final box in tester.renderObjectList<RenderBox>(finder))
        box.localToGlobal(Offset.zero) & box.size,
    ];

/// The page's own list, not a scrollable inside one of its rows.
Finder _list() => find.byWidgetPredicate(
    (w) => w is ListView && w.scrollDirection == Axis.vertical);

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  group('notifications', () {
    Future<void> pump(WidgetTester tester, Size size) async {
      Get.put<NotificationController>(_Notifications());
      await _pumpAt(tester, size, NotificationScreen());
    }

    for (final size in const [_upright, _sideways]) {
      testWidgets('rows are a centred column of 640 at $size', (tester) async {
        await pump(tester, size);
        expect(tester.takeException(), isNull);

        final tiles = _rects(tester, find.byType(NotificationTile));
        expect(tiles, hasLength(2));
        for (final tile in tiles) {
          expect(tile.width, 640);
          expect(tile.center.dx, size.width / 2);
        }
        expect(tester.getSize(_list()).width, size.width);
      });
    }

    for (final size in const [_phone, _phoneSideways]) {
      testWidgets('rows span a phone at $size', (tester) async {
        await pump(tester, size);

        final tiles = _rects(tester, find.byType(NotificationTile));
        expect(tiles, isNotEmpty);
        for (final tile in tiles) {
          expect(tile.left, 0);
          expect(tile.width, size.width);
        }
      });
    }

    for (final size in const [Size(360, 800), Size(800, 360)]) {
      testWidgets('the Mugen Pro page at $size: navy, no overflow, 44 dp actions',
          (tester) async {
        await pump(tester, size);
        expect(tester.takeException(), isNull);
        expect(
            tester
                .widget<Scaffold>(find.byType(Scaffold).first)
                .backgroundColor,
            KiroTokens.background);
        expect(find.byType(KiroPageAppBar), findsOneWidget);
        for (final tip in ['Clear notifications', 'Delete']) {
          final size = tester.getSize(find.byTooltip(tip).first);
          expect(size.width, greaterThanOrEqualTo(44), reason: tip);
          expect(size.height, greaterThanOrEqualTo(44), reason: tip);
        }
      });
    }

    testWidgets('a row can still be deleted on a tablet', (tester) async {
      await pump(tester, _upright);

      await tester.tap(find.byTooltip('Delete').first);
      await tester.pump();

      expect(find.byType(NotificationTile), findsOneWidget);
    });
  });

  group('VIP', () {
    late _Billing billing;

    Future<void> pump(WidgetTester tester, Size size) async {
      billing = _Billing();
      Get.put<VipPageController>(_Vip(billing));
      await _pumpAt(tester, size, const VipPageView());
    }

    Finder restore() => find.ancestor(
        of: find.text('Restore purchases'),
        matching: find.byType(KiroSecondaryButton));

    /// The card of the first plan: near the top, so it is built in a window
    /// as short as a phone's on its side.
    Finder plan() => find.ancestor(
        of: find.text(kVipTiers.first.label), matching: find.byType(InkWell));

    const headline = 'VIP unlocks every episode — no ads, ever.';

    for (final size in const [_upright, _sideways]) {
      testWidgets('is a centred column of 640 at $size', (tester) async {
        await pump(tester, size);
        expect(tester.takeException(), isNull);

        for (final finder in [plan(), restore()]) {
          final box = tester.getRect(finder);
          expect(box.width, 640);
          expect(box.center.dx, size.width / 2);
        }
        // The headline starts with the column.
        expect(tester.getRect(find.text(headline)).left,
            tester.getRect(plan()).left);
        expect(tester.getSize(_list()).width, size.width);
      });
    }

    testWidgets('a phone keeps its 16 gutter, sideways too', (tester) async {
      for (final size in const [_phone, _phoneSideways]) {
        await pump(tester, size);

        final card = tester.getRect(plan());
        expect(card.left, 16, reason: '$size');
        expect(card.right, size.width - 16, reason: '$size');
        expect(tester.getRect(find.text(headline)).left, 16, reason: '$size');
        await tester.pumpWidget(const SizedBox());
        Get.reset();
      }
    });

    for (final size in const [Size(360, 800), Size(800, 360)]) {
      testWidgets('the Mugen Pro page at $size: no overflow, Mugen Pro buttons',
          (tester) async {
        await pump(tester, size);
        expect(tester.takeException(), isNull);
        expect(find.byType(KiroPageAppBar), findsOneWidget);
        await tester.drag(_list(), const Offset(0, -1500));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(restore()).height, 44);
      });
    }

    testWidgets('Restore still restores on a tablet', (tester) async {
      await pump(tester, _upright);

      await tester.tap(restore());
      await tester.pump();

      expect(billing.restored, 1);
    });
  });

  group('watch parties', () {
    Future<void> pump(WidgetTester tester, Size size) async {
      final controller = _Parties();
      Get.put<WatchPartyListController>(controller);
      controller.parties.assignAll(const [_partyA, _partyB]);
      await _pumpAt(tester, size, const WatchPartyListView());
    }

    Finder row(WatchParty party) => find.byKey(ValueKey(party.id));

    for (final size in const [_upright, _sideways]) {
      testWidgets('search and rows are a centred column of 720 at $size',
          (tester) async {
        await pump(tester, size);
        expect(tester.takeException(), isNull);
        final left = (size.width - 720) / 2;

        for (final finder in [
          find.byType(TextField),
          row(_partyA),
          row(_partyB),
        ]) {
          final box = tester.getRect(finder);
          expect(box.left, left);
          expect(box.width, 720);
        }
        expect(tester.getSize(_list()).width, size.width);
      });

      testWidgets('nothing live is still centred at $size', (tester) async {
        final controller = _Parties();
        Get.put<WatchPartyListController>(controller);
        await _pumpAt(tester, size, const WatchPartyListView());

        expect(tester.takeException(), isNull);
        expect(tester.getCenter(find.text('No parties are live right now')).dx,
            size.width / 2);
      });
    }

    testWidgets('a phone keeps its 16 gutter, sideways too', (tester) async {
      for (final size in const [_phone, _phoneSideways]) {
        await pump(tester, size);

        for (final finder in [find.byType(TextField), row(_partyA)]) {
          final box = tester.getRect(finder);
          expect(box.left, 16, reason: '$size');
          expect(box.right, size.width - 16, reason: '$size');
        }
        await tester.pumpWidget(const SizedBox());
        Get.reset();
      }
    });

    testWidgets('search still narrows the list on a tablet', (tester) async {
      await pump(tester, _upright);

      await tester.enterText(find.byType(TextField), 'frieren');
      await tester.pump();

      expect(row(_partyA), findsOneWidget);
      expect(row(_partyB), findsNothing);
    });
  });
}

const _partyA = WatchParty(
    id: 1,
    hostUid: 'h1',
    title: 'Friday night',
    animeTitle: 'Frieren',
    detailUrl: '/d1',
    episodePath: '/e1',
    posterUrl: '',
    memberCount: 4,
    hostName: 'Aarav');

const _partyB = WatchParty(
    id: 2,
    hostUid: 'h2',
    title: 'Rewatch',
    animeTitle: 'One Piece',
    detailUrl: '/d2',
    episodePath: '/e2',
    posterUrl: '',
    isPrivate: true,
    memberCount: 2);

/// Two notifications with no picture: nothing here goes to the network.
class _Notifications extends NotificationController {
  @override
  void fetchNotifications() {
    notifications.assignAll([
      for (final id in ['1', '2'])
        NotificationModel(
          id: id,
          title: 'New episode $id',
          subTitle: 'One Piece',
          message: 'Watch now.',
          type: NotificationType.newEpisode,
          timestamp: DateTime(2026, 1, 1, 9),
        ),
    ]);
  }
}

class _Billing extends GetxService implements BillingService {
  int restored = 0;
  @override
  final busy = false.obs;
  @override
  final storeAvailable = false.obs;
  @override
  final vipUntil = RxnString();
  @override
  bool canBuy(VipTier tier) => false;
  @override
  String priceOf(VipTier tier) => '—';
  @override
  Future<void> restore() async => restored++;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Vip extends GetxController implements VipPageController {
  _Vip(this.billing);
  @override
  final BillingService billing;
  @override
  bool get isVipActive => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The list with the feature flag off: it holds what the test puts in it and
/// never asks the service.
class _Parties extends WatchPartyListController {
  @override
  bool get enabled => false;
}
