import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// `Get.snackbar` never renders on this Flutter/GetX combination — it throws
/// `No Overlay widget found` from `Overlay.of(Get.overlayContext!)`. Every
/// "you didn't earn the reward" message in the app went through it, so the user
/// was told nothing. AppNotice inserts into the navigator's OverlayState
/// directly; these tests pin that it actually appears.
void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  }

  testWidgets('renders the no-reward title and message', (tester) async {
    await pumpApp(tester);

    AppNotice.show(
      title: 'No reward earned',
      message: 'The video was closed early, so this episode is still locked.',
    );
    await tester.pumpAndSettle();

    expect(find.text('No reward earned'), findsOneWidget);
    expect(
      find.text('The video was closed early, so this episode is still locked.'),
      findsOneWidget,
    );

    // Chrome, not accent: the card is the elevated surface with a hairline
    // and its icon is the text colour.
    final card = tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.border != null);
    expect(card.color, AppColors.surfaceElevated);
    expect(card.border, Border.all(color: AppColors.border));
    // Depth is the tonal step and the hairline, never a drop shadow.
    expect(card.boxShadow, isNull);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.lock_outline_rounded)).color,
      AppColors.text,
    );

    // Drain the auto-dismiss timer so the test ends cleanly.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('disappears on its own after the given duration',
      (tester) async {
    await pumpApp(tester);

    AppNotice.show(
      title: 'No reward earned',
      message: 'Watch the full video.',
      duration: const Duration(seconds: 2),
    );
    await tester.pumpAndSettle();
    expect(find.text('No reward earned'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('No reward earned'), findsNothing);
  });

  testWidgets('no-ops instead of throwing when no overlay exists',
      (tester) async {
    // No app pumped: Get.key has no navigator, which is the state that made
    // Get.snackbar blow up and poison GetX's snackbar queue.
    Get.reset();

    expect(
      () => AppNotice.show(title: 'No reward earned', message: 'Locked.'),
      returnsNormally,
    );
  });

  group('with an action', () {
    final undo = find.widgetWithText(TextButton, 'Undo');

    testWidgets('the action is one text button in the text colour, 48 tall',
        (tester) async {
      await pumpApp(tester);

      AppNotice.show(
        title: 'Wallpaper hidden',
        message: 'You won’t see it on this device again.',
        actionLabel: 'Undo',
        onAction: () {},
      );
      await tester.pumpAndSettle();

      expect(find.text('Wallpaper hidden'), findsOneWidget);
      expect(undo, findsOneWidget);
      expect(find.byType(TextButton), findsOneWidget);
      final style = tester.widget<TextButton>(undo).style!;
      expect(style.foregroundColor!.resolve(<WidgetState>{}), AppColors.text);
      expect(tester.getSize(undo).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(undo).width, greaterThanOrEqualTo(48));
      // On the right of the words.
      expect(tester.getTopLeft(undo).dx,
          greaterThan(tester.getTopRight(find.text('Wallpaper hidden')).dx));
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    testWidgets('tapping it calls back once and takes the notice away',
        (tester) async {
      await pumpApp(tester);
      var undone = 0;

      AppNotice.show(
        title: 'Wallpaper hidden',
        message: 'You won’t see it on this device again.',
        actionLabel: 'Undo',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();

      await tester.tap(undo);
      await tester.pumpAndSettle();

      expect(undone, 1);
      expect(find.text('Wallpaper hidden'), findsNothing);
      expect(undo, findsNothing);
      // Nothing is left waiting: the test ends with no pending timer.
    });

    testWidgets('it stays six seconds instead of four', (tester) async {
      await pumpApp(tester);

      AppNotice.show(
        title: 'Wallpaper hidden',
        message: 'You won’t see it on this device again.',
        actionLabel: 'Undo',
        onAction: () {},
      );
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Wallpaper hidden'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Wallpaper hidden'), findsNothing);
    });

    testWidgets('a duration of its own still wins', (tester) async {
      await pumpApp(tester);

      AppNotice.show(
        title: 'Wallpaper hidden',
        message: 'Gone.',
        actionLabel: 'Undo',
        onAction: () {},
        duration: const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(undo, findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Wallpaper hidden'), findsNothing);
    });

    testWidgets('tapping the notice itself dismisses without the action',
        (tester) async {
      await pumpApp(tester);
      var undone = 0;

      AppNotice.show(
        title: 'Wallpaper hidden',
        message: 'Gone.',
        actionLabel: 'Undo',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Wallpaper hidden'));
      await tester.pumpAndSettle();

      expect(undone, 0);
      expect(find.text('Wallpaper hidden'), findsNothing);
    });
  });

  testWidgets('with no action there is no button, and it stays four seconds',
      (tester) async {
    await pumpApp(tester);

    AppNotice.show(title: 'No reward earned', message: 'Locked.');
    await tester.pumpAndSettle();
    expect(find.byType(TextButton), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('No reward earned'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('No reward earned'), findsNothing);
  });

  testWidgets(
      'a label with no callback, or a callback with no label, is no '
      'action', (tester) async {
    await pumpApp(tester);

    AppNotice.show(title: 'One', message: 'm', actionLabel: 'Undo');
    AppNotice.show(title: 'Two', message: 'm', onAction: () {});
    await tester.pumpAndSettle();

    expect(find.text('One'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.text('Undo'), findsNothing);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('One'), findsNothing);
  });

  // The notice sets its own width, so the tablet cap on sheets does not
  // reach it: it is capped by hand, and only on a tablet.
  group('width', () {
    Future<Rect> noticeAt(
      WidgetTester tester,
      Size size, {
      String message = 'Locked.',
      String? actionLabel,
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        // A new app per size, so an earlier notice is not still on screen.
        key: UniqueKey(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: SizedBox.shrink()),
      ));
      AppNotice.show(
        title: 'No reward earned',
        message: message,
        actionLabel: actionLabel,
        onAction: actionLabel == null ? null : () {},
        duration: const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      final card = find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border != null);
      final rect = tester.getRect(card);
      expect(tester.takeException(), isNull, reason: '$size');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      return rect;
    }

    const long = 'The video was closed early, so this episode is still '
        'locked. Watch it to the end and the episode opens straight away, '
        'with nothing more to do.';

    testWidgets('on a phone it is 12 from each edge', (tester) async {
      final r = await noticeAt(tester, const Size(390, 844));
      expect(r.left, 12);
      expect(r.right, 390 - 12);
      expect(r.bottom, 844 - 16);
    });

    testWidgets('a phone turned sideways is still 12 from each edge',
        (tester) async {
      final r = await noticeAt(tester, const Size(832, 384));
      expect(r.left, 12);
      expect(r.right, 832 - 12);
      expect(r.bottom, 384 - 16);
    });

    testWidgets('on a tablet it is at most 560 wide, centred', (tester) async {
      for (final size in const [Size(776, 1242), Size(1164, 776)]) {
        // A short message still fills the bar, as it does on a phone.
        final short = await noticeAt(tester, size);
        expect(short.width, 560, reason: '$size');
        expect(short.center.dx, size.width / 2, reason: '$size');
        expect(short.bottom, size.height - 16, reason: '$size');

        final wrapped = await noticeAt(tester, size, message: long);
        expect(wrapped.width, 560, reason: '$size');
        expect(wrapped.center.dx, size.width / 2, reason: '$size');
        expect(wrapped.bottom, size.height - 16, reason: '$size');
        expect(wrapped.height, greaterThan(short.height),
            reason: 'the words wrap inside the cap');
      }
    });

    testWidgets('large text with an action neither clips nor overflows',
        (tester) async {
      for (final scale in [1.3, 2.0]) {
        final r = await noticeAt(tester, const Size(1164, 776),
            message: long, actionLabel: 'Undo', textScale: scale);
        expect(r.width, 560, reason: 'scale $scale');
        expect(r.top, greaterThan(0), reason: 'scale $scale');
      }
    });

    testWidgets('a notice on screen stays and re-centres when the tablet is '
        'turned', (tester) async {
      tester.view.physicalSize = const Size(776, 1242);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        key: UniqueKey(),
        home: const Scaffold(body: SizedBox.shrink()),
      ));
      AppNotice.show(title: 'No reward earned', message: 'Locked.');
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('No reward earned')).dx,
          lessThan(776 / 2));

      tester.view.physicalSize = const Size(1164, 776);
      await tester.pumpAndSettle();
      expect(find.text('No reward earned'), findsOneWidget);
      final card = tester.getRect(find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border != null));
      expect(card.width, 560);
      expect(card.center.dx, 1164 / 2);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('No reward earned'), findsNothing);
    });
  });
}
