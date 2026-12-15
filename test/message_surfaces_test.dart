import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/animatedRatingDialogue.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/in_app_overlay.dart';
import 'package:suraj_anime/widget/mugen_message_modal.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';

/// The two server-driven messages: the pushed overlay and the pulled modal.
/// Whatever style the server names, the card is an ordinary elevated surface
/// with a hairline and no glow, and its action is the off-white kit button,
/// never a fill in a colour of the message's own.
void main() {
  Widget app(Widget child) => MaterialApp(
        theme: darkTheme,
        home: Scaffold(body: Stack(children: [child])),
      );

  BoxDecoration card(WidgetTester t, Type host) => t
      .widgetList<Container>(find.descendant(
          of: find.byType(host), matching: find.byType(Container)))
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .first;

  Color? fill(WidgetTester t) => t
      .widget<ButtonStyleButton>(find.descendant(
          of: find.byType(PrimaryButton),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)))
      .style!
      .backgroundColor!
      .resolve(<WidgetState>{});

  group('InAppOverlay', () {
    InAppMessage message() => InAppMessage(
          style: 'modal',
          title: 'New season',
          body: 'Episode 1 is out.',
          ctaLabel: 'Open',
          ctaAction: 'dismiss',
          dismissible: true,
        );

    testWidgets('an elevated card with a hairline and no glow', (t) async {
      await t
          .pumpWidget(app(InAppOverlay(message: message(), onDismiss: () {})));
      await t.pumpAndSettle();
      final d = card(t, InAppOverlay);
      expect(d.color, AppColors.surfaceElevated);
      expect((d.border as Border).top.color, AppColors.border);
      expect(d.boxShadow, isNull);
      expect(
          t.widget<Text>(find.text('New season')).style!.color, AppColors.text);
      expect(t.widget<Text>(find.text('Episode 1 is out.')).style!.color,
          AppColors.textMuted);
    });

    testWidgets('its action is the off-white button and still runs', (t) async {
      var dismissed = 0;
      await t.pumpWidget(
          app(InAppOverlay(message: message(), onDismiss: () => dismissed++)));
      await t.pumpAndSettle();
      expect(find.widgetWithText(PrimaryButton, 'Open'), findsOneWidget);
      expect(fill(t), AppColors.action);
      await t.tap(find.text('Open'));
      await t.pump();
      expect(dismissed, 1);
    });
  });

  group('MugenMessageModal', () {
    MugenStreamMessage message(String style) => MugenStreamMessage.fromJson({
          'id': 'm1',
          'title': 'Update available',
          'body': 'A new version is out.',
          'buttonText': 'Update',
          'style': style,
        });

    for (final style in MugenMessageStyle.values) {
      testWidgets('${style.name}: off-white action, no glow', (t) async {
        var taps = 0;
        await t.pumpWidget(app(MugenMessageModal(
          message: message(style.name),
          onButtonTap: () async => taps++,
          onDismiss: () {},
        )));
        final d = card(t, MugenMessageModal);
        expect(d.color, AppColors.surfaceElevated);
        expect(d.boxShadow, isNull);
        expect(find.widgetWithText(PrimaryButton, 'Update'), findsOneWidget);
        expect(fill(t), AppColors.action);
        expect(t.widget<Text>(find.text('Update available')).style!.color,
            AppColors.text);
        await t.tap(find.text('Update'));
        expect(taps, 1);
      });
    }

    testWidgets('the style badge is neutral unless it is a warning or alert',
        (t) async {
      Future<Color?> badge(String style) async {
        await t.pumpWidget(app(MugenMessageModal(
          message: message(style),
          onButtonTap: () async {},
          onDismiss: () {},
        )));
        return t.widget<Text>(find.text(style.toUpperCase())).style!.color;
      }

      expect(await badge('info'), AppColors.textMuted);
      expect(await badge('promo'), AppColors.textMuted);
      expect(await badge('warning'), AppColors.warning);
      expect(await badge('alert'), AppColors.danger);
    });
  });

  // These surfaces set their own width, so on a tablet each is capped by
  // hand: the overlay at 560, the modal and the rating prompt at 480. A
  // phone, upright or sideways, keeps the width it has today.
  group('width', () {
    const phone = Size(390, 844);
    const phoneSideways = Size(832, 384);
    const tablets = [Size(776, 1242), Size(1164, 776)];

    Future<void> pumpAt(
      WidgetTester t,
      Size size,
      Widget child, {
      double textScale = 1,
      double keyboard = 0,
    }) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        theme: darkTheme,
        builder: (context, page) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(textScale),
              viewInsets: EdgeInsets.only(bottom: keyboard),
            ),
            child: page!,
          );
        },
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(children: [child]),
        ),
      ));
    }

    /// The painted card of [host]: the box with the hairline.
    Finder cardOf(Type host) => find
        .descendant(
          of: find.byType(host),
          matching: find.byWidgetPredicate((w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border != null),
        )
        .first;

    InAppMessage overlay(String style) => InAppMessage(
          style: style,
          title: 'New season',
          body: 'Episode 1 is out.',
          ctaLabel: 'Open',
          ctaAction: 'dismiss',
          dismissible: true,
        );

    MugenStreamMessage modal({String? image, String? body}) =>
        MugenStreamMessage.fromJson({
          'id': 'm1',
          'title': 'Update available',
          'body': body ?? 'A new version is out.',
          'buttonText': 'Update',
          'style': 'promo',
          if (image != null) 'imageUrl': image,
        });

    Widget modalOf(MugenStreamMessage m) => MugenMessageModal(
          message: m,
          onButtonTap: () async {},
          onDismiss: () {},
        );

    group('InAppOverlay', () {
      for (final style in ['modal', 'banner']) {
        testWidgets('$style: 16 from each edge on a phone', (t) async {
          for (final size in [phone, phoneSideways]) {
            await pumpAt(t, size,
                InAppOverlay(message: overlay(style), onDismiss: () {}));
            await t.pumpAndSettle();
            final r = t.getRect(cardOf(InAppOverlay));
            expect(r.left, 16, reason: '$size');
            expect(r.right, size.width - 16, reason: '$size');
          }
        });

        testWidgets('$style: at most 560 wide and centred on a tablet',
            (t) async {
          for (final size in tablets) {
            await pumpAt(t, size,
                InAppOverlay(message: overlay(style), onDismiss: () {}));
            await t.pumpAndSettle();
            final r = t.getRect(cardOf(InAppOverlay));
            expect(r.width, 560, reason: '$size');
            expect(r.center.dx, size.width / 2, reason: '$size');
            expect(t.takeException(), isNull, reason: '$size');
          }
        });
      }

      testWidgets('the action still spans the card on a tablet', (t) async {
        await pumpAt(t, tablets.last,
            InAppOverlay(message: overlay('modal'), onDismiss: () {}));
        await t.pumpAndSettle();
        final card = t.getRect(cardOf(InAppOverlay));
        final button = t.getRect(find.byType(PrimaryButton));
        expect(button.left, greaterThanOrEqualTo(card.left));
        expect(button.right, lessThanOrEqualTo(card.right));
        expect(button.width, greaterThan(500));
      });
    });

    group('MugenMessageModal', () {
      testWidgets('20 from each edge on a phone', (t) async {
        for (final size in [phone, phoneSideways]) {
          await pumpAt(t, size, modalOf(modal()));
          final r = t.getRect(cardOf(MugenMessageModal));
          expect(r.left, 20, reason: '$size');
          expect(r.right, size.width - 20, reason: '$size');
        }
      });

      testWidgets('at most 480 wide and centred on a tablet', (t) async {
        for (final size in tablets) {
          await pumpAt(t, size, modalOf(modal()));
          final r = t.getRect(cardOf(MugenMessageModal));
          expect(r.width, 480, reason: '$size');
          expect(r.center.dx, size.width / 2, reason: '$size');
        }
      });

      testWidgets('the picture on a phone: 160 tall, cropped to fill',
          (t) async {
        for (final size in [phone, phoneSideways]) {
          await pumpAt(
              t, size, modalOf(modal(image: 'https://x.test/promo.png')));
          // Sideways the window is 384 tall and the card with a picture is
          // taller than that: it scrolls rather than overflowing.
          expect(t.takeException(), isNull, reason: '$size');
          final image =
              t.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
          expect(image.height, 160, reason: '$size');
          expect(image.fit, BoxFit.cover, reason: '$size');
          expect(
            find.ancestor(
                of: find.byType(CachedNetworkImage),
                matching: find.descendant(
                    of: find.byType(MugenMessageModal),
                    matching: find.byType(AspectRatio))),
            findsNothing,
            reason: '$size',
          );
        }
      });

      testWidgets('the picture on a tablet: whole, in a 16:9 box', (t) async {
        // A tall store graphic cropped to a 160 strip of a 480 card lost
        // most of itself.
        for (final size in tablets) {
          await pumpAt(
              t, size, modalOf(modal(image: 'https://x.test/promo.png')));
          final image =
              t.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
          expect(image.fit, BoxFit.contain, reason: '$size');
          expect(image.height, isNull, reason: '$size');
          final box = find.ancestor(
              of: find.byType(CachedNetworkImage),
              matching: find.descendant(
                  of: find.byType(MugenMessageModal),
                  matching: find.byType(AspectRatio)));
          expect(box, findsOneWidget, reason: '$size');
          expect(t.widget<AspectRatio>(box).aspectRatio, 16 / 9);
          final r = t.getRect(box);
          expect(r.width / r.height, closeTo(16 / 9, 0.001));
          expect(r.width, lessThanOrEqualTo(480));
          expect(r.width, greaterThan(470));
        }
      });

      testWidgets('a landscape phone scrolls the card to its button',
          (t) async {
        // The picture alone is 160 of the 336 the dialog has sideways.
        for (final size in [phoneSideways, const Size(915, 412)]) {
          await pumpAt(
              t, size, modalOf(modal(image: 'https://x.test/promo.png')));
          expect(t.takeException(), isNull, reason: '$size');
          await t.ensureVisible(find.text('Update'));
          await t.pump();
          final button =
              t.getRect(find.widgetWithText(PrimaryButton, 'Update'));
          expect(button.top, greaterThanOrEqualTo(0), reason: '$size');
          expect(button.bottom, lessThanOrEqualTo(size.height),
              reason: '$size');
        }
      });

      testWidgets(
          'a short tablet window scrolls the card instead of '
          'overflowing', (t) async {
        final long = List.filled(12, 'A new version is out.').join(' ');
        // Sideways with the keyboard up, then large text on top of it.
        for (final scale in [1.0, 1.3, 2.0]) {
          await pumpAt(
            t,
            tablets.last,
            modalOf(modal(image: 'https://x.test/promo.png', body: long)),
            keyboard: 300,
            textScale: scale,
          );
          expect(t.takeException(), isNull, reason: 'scale $scale');
          await t.ensureVisible(find.text('Update'));
          await t.pump();
          final button =
              t.getRect(find.widgetWithText(PrimaryButton, 'Update'));
          expect(button.bottom, lessThanOrEqualTo(776 - 300),
              reason: 'scale $scale');
          expect(button.top, greaterThanOrEqualTo(0), reason: 'scale $scale');
          expect(t.takeException(), isNull, reason: 'scale $scale');
        }
      });
    });

    group('the rating prompt', () {
      tearDown(Get.reset);

      Future<Rect> prompt(WidgetTester t, Size size,
          {double textScale = 1}) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(GetMaterialApp(
          key: UniqueKey(),
          theme: darkTheme,
          builder: (context, page) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: page!,
          ),
          home: const Scaffold(body: SizedBox.shrink()),
        ));
        showFancyReviewDialog();
        // Its stars shimmer forever: pump past the entrances, never settle.
        // (An animation that starts on a frame only moves on the next.)
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        await t.pump(const Duration(seconds: 3));
        final rect = t.getRect(cardOf(Dialog));
        // The test font is twice as wide as the app's: in a phone's 262 dp
        // the two buttons do not fit side by side in it, as before this
        // work. Only the tablet's capped prompt is checked for fit.
        final overflow = t.takeException();
        if (size.shortestSide >= 600) {
          expect(overflow, isNull, reason: '$size x$textScale');
        }
        // Closed, so no animation outlives the test.
        Get.back();
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        return rect;
      }

      testWidgets('40 from each edge on a phone', (t) async {
        for (final size in [phone, phoneSideways]) {
          final r = await prompt(t, size);
          expect(r.left, closeTo(40, 0.01), reason: '$size');
          expect(r.right, closeTo(size.width - 40, 0.01), reason: '$size');
        }
      });

      testWidgets('at most 480 wide and centred on a tablet', (t) async {
        for (final size in tablets) {
          final r = await prompt(t, size);
          expect(r.width, closeTo(480, 0.01), reason: '$size');
          expect(r.center.dx, closeTo(size.width / 2, 0.01), reason: '$size');
        }
      });

      testWidgets('large text fits the capped prompt', (t) async {
        // 1.3 only: at 2.0 the test font's buttons are wider than any
        // dialog, capped or not, so it says nothing about the app's font.
        final r = await prompt(t, tablets.last, textScale: 1.3);
        expect(r.width, closeTo(480, 0.01));
      });
    });
  });
}
