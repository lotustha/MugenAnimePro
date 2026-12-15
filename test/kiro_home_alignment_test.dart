import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_top10_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';

/// Pins two misalignments seen on a 393 dp phone: search sitting mid-header
/// (a Flexible name and a Spacer split the free width) and "Top 10 this week"
/// starting ~46 dp past the gutter (the rank stood outside its poster).

class _Settings extends GetxService implements GlobalSettingsProvider {
  _Settings({required bool vip}) : globalShowAds = (!vip).obs;

  @override
  RxBool globalShowAds;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title) => SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: '/hindi/${title.toLowerCase().replaceAll(' ', '-')}',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: 'hindi',
    );

const _phones = [Size(393, 852), Size(360, 800)];

void main() {
  setUp(Get.reset);

  void window(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Rect searchFace(WidgetTester tester) => tester.getRect(find
      .descendant(
          of: find.byType(KiroIconButton), matching: find.byType(Material))
      .first);

  for (final size in _phones) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';

    for (final vip in [false, true]) {
      testWidgets('$name, ${vip ? 'VIP' : 'free'}: search is flush right at '
          'the 16 dp margin, the badge beside the name', (tester) async {
        window(tester, size);
        Get.put<GlobalSettingsProvider>(_Settings(vip: vip));
        await tester.pumpWidget(const GetMaterialApp(
          home: KiroScope(
            child: Scaffold(appBar: KiroHomeHeader(), body: SizedBox()),
          ),
        ));
        expect(tester.takeException(), isNull);

        final face = searchFace(tester);
        expect(face.width, 36);
        expect(face.right, size.width - 16);

        expect(find.text('VIP'), vip ? findsOneWidget : findsNothing);
        if (vip) {
          final name = tester.getRect(find.text('Mugen Pro'));
          final badge = tester.getRect(find.byType(VipBadge));
          // The badge's own 8 dp left margin, then the pill.
          expect(badge.left, name.right);
          expect(badge.right, lessThan(face.left));
        }
      });
    }

    testWidgets('$name: Top 10 starts at the 16 dp margin like the other rows',
        (tester) async {
      window(tester, size);
      await tester.pumpWidget(GetMaterialApp(
        home: KiroScope(
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: [
                HomeTop10Row(
                  items: [for (var i = 1; i <= 10; i++) _item('Show $i')],
                  showBadges: true,
                ),
              ]),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull);

      expect(tester.getRect(find.text('Top 10 this week')).left, 16);
      final cards = find.byType(HomePosterCard);
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      expect(first.left, 16);
      // Same pitch as every other shelf.
      expect(second.left - first.right, kHomePosterGap);

      // The rank sits inside its poster's bottom-left corner.
      final rank = tester.getRect(find.text('1'));
      expect(rank.left, greaterThanOrEqualTo(first.left));
      expect(rank.right, lessThanOrEqualTo(first.right));
      expect(rank.bottom, lessThanOrEqualTo(first.top + homePosterSize(
          tester.element(cards.at(0))).height));
    });
  }
}
