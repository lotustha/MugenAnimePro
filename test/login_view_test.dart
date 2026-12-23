import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/login/controllers/login_controller.dart';
import 'package:suraj_anime/app/modules/login/views/auth_form_parts.dart';
import 'package:suraj_anime/app/modules/login/views/create_account_view.dart';
import 'package:suraj_anime/app/modules/login/views/login_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_text_field.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';

import 'login_controller_test.dart' show FakeAuthService;

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// Sign in: the plain charcoal form of docs/design/kiro-stitch/sign_in, over
/// the same controller and the same four paths (email, Google, forgot
/// password, create an account).
void main() {
  late FakeAuthService auth;

  setUp(Get.reset);

  Future<void> pumpSignIn(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    double keyboard = 0,
    bool reduceMotion = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    if (reduceMotion) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
    }
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    auth = FakeAuthService();
    Get.put<LoginController>(LoginController(authServiceProvider: auth));
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      initialRoute: Routes.LOGIN,
      getPages: [
        GetPage(name: Routes.LOGIN, page: () => const LoginView()),
        GetPage(
            name: Routes.CREATE_ACCOUNT, page: () => const CreateAccountView()),
      ],
    ));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.descendant(
      of: find.widgetWithText(AppTextField, label),
      matching: find.byType(TextField));

  Finder signInButton() => find.widgetWithText(KiroPrimaryButton, 'Sign in');

  testWidgets('shows the form of the design, top to bottom', (tester) async {
    await pumpSignIn(tester);

    const copy = [
      'Mugen Pro',
      'Welcome back',
      'Continue with Google',
      'or',
      'Email',
      'Password',
      'Forgot password?',
      'Sign in',
      'New here?',
      'Create an account',
    ];
    Offset? last;
    for (final text in copy) {
      expect(find.text(text), findsOneWidget, reason: text);
      final at = tester.getCenter(find.text(text));
      if (last != null) {
        final sameRow = (at.dy - last.dy).abs() < 1;
        expect(sameRow ? at.dx > last.dx : at.dy > last.dy, isTrue,
            reason: '"$text" comes after the line before it');
      }
      last = at;
    }
  });

  testWidgets('is the plain charcoal page: mark, title, 16 px margins',
      (tester) async {
    await pumpSignIn(tester);

    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        KiroTokens.background);
    expect(tester.getSize(find.byType(KiroMark)).width, 36);
    final name = tester.widget<Text>(find.text('Mugen Pro')).style!;
    expect(name.fontFamily, KiroTokens.displayFont);
    expect(name.fontSize, KiroText.sectionTitle.fontSize);
    expect(tester.widget<Text>(find.text('Welcome back')).style,
        KiroText.headlineMd);

    for (final finder in [
      find.byType(GoogleSignInButton),
      field('Email'),
      field('Password'),
      signInButton(),
    ]) {
      final box = tester.getRect(finder);
      expect(box.left, 16);
      expect(box.right, 390 - 16);
      expect(box.height, 48);
    }
    expect(tester.getTopRight(find.text('Forgot password?')).dx, 390 - 16);
    final forgot =
        DefaultTextStyle.of(tester.element(find.text('Forgot password?')))
            .style;
    expect(forgot.fontSize, KiroText.labelMd.fontSize);
    expect(forgot.color, KiroTokens.onSurfaceVariant);
  });

  testWidgets('keeps the spacing of the design', (tester) async {
    await pumpSignIn(tester);

    Rect at(Finder finder) => tester.getRect(finder);
    double gap(Finder above, Finder below) => at(below).top - at(above).bottom;
    final title = find.text('Welcome back');
    final google = find.byType(GoogleSignInButton);
    final or = find.text('or');
    final forgot = find.text('Forgot password?');

    expect(at(find.byType(KiroWordmark)).top, 32 + 16);
    expect(at(find.byType(KiroWordmark)).left, 16);
    expect(gap(find.byType(KiroWordmark), title), 16);
    expect(gap(title, google), 24);
    expect(gap(google, or), 24);
    expect(gap(or, find.text('Email')), 24);
    expect(gap(field('Email'), find.text('Password')), 16);
    expect(gap(field('Password'), forgot), 8);
    expect(gap(forgot, signInButton()), 24);
    // 8 under the foot line and 32 of page under that.
    expect(844 - at(find.text('Create an account')).bottom, 40);

    // Every link is a target a thumb can hit.
    for (final target in tester.widgetList(find.byType(AuthTextLink))) {
      expect(tester.getSize(find.byWidget(target)).height,
          greaterThanOrEqualTo(44));
    }
  });

  testWidgets('the foot is one centred line: the question, then its link',
      (tester) async {
    // Wide enough for the test font, whose letters are all a full em.
    await pumpSignIn(tester, size: const Size(480, 900));

    final prompt = tester.getRect(find.text('New here?'));
    final link = tester.getRect(find.text('Create an account'));
    expect(link.left - prompt.right, 4);
    expect((prompt.center.dy - link.center.dy).abs(), lessThan(1));
    expect((480 - link.right) - prompt.left, closeTo(4, 0.01),
        reason: 'centred, but for the tap padding of the link');
    expect(tester.widget<Text>(find.text('New here?')).style!.color,
        KiroTokens.onSurfaceVariant);
    final linkStyle =
        DefaultTextStyle.of(tester.element(find.text('Create an account')))
            .style;
    expect(linkStyle.color, KiroTokens.onSurface);
    expect(linkStyle.fontSize, KiroText.labelMd.fontSize);
  });

  testWidgets(
      'with room to spare the way to create an account sits at the foot',
      (tester) async {
    await pumpSignIn(tester);

    expect(tester.getCenter(find.text('New here?')).dy, greaterThan(844 - 90));
    expect(tester.getTopLeft(find.byType(KiroMark)).dy, lessThan(90));
  });

  testWidgets(
      'the Google button is a bordered surface pill with the 20 px logo',
      (tester) async {
    await pumpSignIn(tester);

    final button = tester.widget<OutlinedButton>(find.descendant(
        of: find.byType(GoogleSignInButton),
        matching: find.byType(OutlinedButton)));
    final style = button.style!;
    expect(style.backgroundColor!.resolve({}), KiroTokens.surfaceContainer);
    expect(style.side!.resolve({}),
        const BorderSide(color: KiroTokens.outlineVariant));
    expect(style.shape!.resolve({}), isA<StadiumBorder>());
    expect(style.foregroundColor!.resolve({}), KiroTokens.onSurface);
    for (final states in <Set<WidgetState>>[
      {},
      {WidgetState.pressed},
      {WidgetState.hovered},
      {WidgetState.focused},
    ]) {
      expect(style.backgroundColor!.resolve(states), isNot(KiroTokens.primary),
          reason: 'the accent is never a button fill');
    }

    final label = tester.widget<Text>(find.text('Continue with Google'));
    final labelStyle =
        DefaultTextStyle.of(tester.element(find.byWidget(label))).style;
    expect(labelStyle.fontSize, KiroText.labelLg.fontSize);
    expect(labelStyle.fontWeight, KiroText.labelLg.fontWeight);

    final logo = tester.widget<Image>(find.descendant(
        of: find.byType(GoogleSignInButton), matching: find.byType(Image)));
    expect((logo.image as AssetImage).assetName, 'assets/logo/google.png');
    expect(tester.getSize(find.byWidget(logo)), const Size(20, 20));
  });

  testWidgets('nothing of the old page is left', (tester) async {
    await pumpSignIn(tester);

    expect(find.byType(ShaderMask), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    for (final box
        in tester.widgetList<DecoratedBox>(find.byType(DecoratedBox))) {
      final decoration = box.decoration;
      if (decoration is BoxDecoration) {
        expect(decoration.gradient, isNull);
        expect(decoration.boxShadow ?? const <BoxShadow>[], isEmpty);
      }
    }
    final images = tester.widgetList<Image>(find.byType(Image));
    expect(images, hasLength(1), reason: 'only the Google logo');
    expect(find.text('Begin your anime journey'), findsNothing);
  });

  testWidgets('Continue with Google starts one Google sign-in', (tester) async {
    await pumpSignIn(tester);

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(auth.calls, ['google']);
  });

  testWidgets('Sign in sends the email and password typed, once',
      (tester) async {
    await pumpSignIn(tester);

    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.enterText(field('Password'), 'hunter22');
    await tester.tap(signInButton());
    await tester.pumpAndSettle();

    expect(auth.calls, ['email:aarav@example.com|hunter22']);
  });

  testWidgets(
      'the keyboard action of the email field moves to Password and sends '
      'nothing, even with a password typed', (tester) async {
    await pumpSignIn(tester);

    await tester.enterText(field('Password'), 'hunter22');
    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();

    expect(auth.calls, isEmpty);
    final password = tester.widget<EditableText>(find.descendant(
        of: field('Password'), matching: find.byType(EditableText)));
    expect(password.focusNode.hasFocus, isTrue);
  });

  testWidgets('the keyboard action of the password field signs in',
      (tester) async {
    await pumpSignIn(tester);

    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.enterText(field('Password'), 'hunter22');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(auth.calls, ['email:aarav@example.com|hunter22']);
  });

  testWidgets('Sign in with an empty field sends nothing', (tester) async {
    await pumpSignIn(tester);

    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.tap(signInButton());
    await tester.pumpAndSettle();

    expect(auth.calls, isEmpty);
    expect(tester.widget<KiroPrimaryButton>(signInButton()).loading, isFalse);
  });

  testWidgets('while a request is out the button loads and the form is locked',
      (tester) async {
    await pumpSignIn(tester);
    auth.gate = Completer<void>();

    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.enterText(field('Password'), 'hunter22');
    await tester.tap(signInButton());
    await tester.pump();

    expect(tester.widget<KiroPrimaryButton>(signInButton()).loading, isTrue);
    expect(tester.widget<TextField>(field('Email')).enabled, isFalse);
    expect(tester.widget<TextField>(field('Password')).enabled, isFalse);
    expect(
        tester
            .widget<GoogleSignInButton>(find.byType(GoogleSignInButton))
            .onPressed,
        isNull);

    // A second tap, and a tap on Google, send nothing more.
    await tester.tap(signInButton(), warnIfMissed: false);
    await tester.tap(find.text('Continue with Google'), warnIfMissed: false);
    await tester.pump();
    expect(auth.calls, hasLength(1));

    auth.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.widget<KiroPrimaryButton>(signInButton()).loading, isFalse);
    expect(tester.widget<TextField>(field('Email')).enabled, isTrue);
    expect(tester.widget<TextField>(field('Password')).enabled, isTrue);
  });

  testWidgets('a failed Google sign-in gives the form back', (tester) async {
    await pumpSignIn(tester);
    auth.gate = Completer<void>();

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(tester.widget<KiroPrimaryButton>(signInButton()).loading, isTrue);

    // The provider's own failure: its notice, and nobody signed in.
    auth.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.widget<KiroPrimaryButton>(signInButton()).loading, isFalse);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['google', 'google']);
  });

  testWidgets('the eye shows and hides the password', (tester) async {
    await pumpSignIn(tester);

    expect(tester.widget<TextField>(field('Password')).obscureText, isTrue);
    expect(tester.widget<TextField>(field('Email')).obscureText, isFalse);

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<TextField>(field('Password')).obscureText, isFalse);
    expect(find.byTooltip('Show password'), findsNothing);

    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(tester.widget<TextField>(field('Password')).obscureText, isTrue);
  });

  testWidgets('Create an account opens the create-account page',
      (tester) async {
    await pumpSignIn(tester);

    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    expect(find.byType(CreateAccountView), findsOneWidget);
    expect(Get.currentRoute, Routes.CREATE_ACCOUNT);
  });

  group('Forgot password', () {
    Finder inSheet(Finder finder) =>
        find.descendant(of: find.byType(ForgotPasswordSheet), matching: finder);

    testWidgets('opens the reset sheet with the email already typed',
        (tester) async {
      await pumpSignIn(tester);
      await tester.enterText(field('Email'), 'aarav@example.com');

      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      expect(find.byType(ForgotPasswordSheet), findsOneWidget);
      expect(find.text('Forgot password'), findsOneWidget);
      expect(
          inSheet(find.widgetWithText(AppTextField, 'Email')), findsOneWidget);
      expect(inSheet(find.text('aarav@example.com')), findsOneWidget);
      expect(inSheet(find.widgetWithText(KiroPrimaryButton, 'Reset password')),
          findsOneWidget);
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, KiroTokens.surfaceContainerLow);
    });

    testWidgets('Reset password asks for the link once', (tester) async {
      await pumpSignIn(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      // The email can be typed in the sheet itself.
      await tester.enterText(inSheet(find.byType(TextField)), 'a@example.com');
      auth.gate = Completer<void>();
      await tester.tap(find.text('Reset password'));
      await tester.pump();

      final button =
          inSheet(find.widgetWithText(KiroPrimaryButton, 'Reset password'));
      expect(tester.widget<KiroPrimaryButton>(button).loading, isTrue);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(auth.calls, ['forgot:a@example.com']);

      auth.gate!.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<KiroPrimaryButton>(button).loading, isFalse);
    });

    testWidgets('with no email it says so and sends nothing', (tester) async {
      await pumpSignIn(tester);
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Reset password'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(auth.calls, isEmpty);
      expect(find.text('Please enter your email'), findsOneWidget);

      // The notice takes itself away.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your email'), findsNothing);
    });

    testWidgets('fits above the keyboard on a small screen', (tester) async {
      await pumpSignIn(tester,
          size: const Size(360, 640), textScale: 1.3, keyboard: 300);
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final button = tester
          .getRect(find.widgetWithText(KiroPrimaryButton, 'Reset password'));
      expect(button.bottom, lessThanOrEqualTo(640 - 300));
    });
  });

  group('small screen, large text, keyboard up', () {
    testWidgets('scrolls instead of overflowing', (tester) async {
      await pumpSignIn(tester,
          size: const Size(360, 640), textScale: 1.3, keyboard: 300);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(signInButton());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getRect(signInButton());
      expect(button.top, greaterThanOrEqualTo(0));
      expect(button.bottom, lessThanOrEqualTo(640 - 300));

      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.enterText(field('Password'), 'hunter22');
      await tester.ensureVisible(signInButton());
      await tester.pumpAndSettle();
      await tester.tap(signInButton());
      await tester.pumpAndSettle();
      expect(auth.calls, ['email:aarav@example.com|hunter22']);

      await tester.ensureVisible(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Create an account')).bottom,
          lessThanOrEqualTo(640 - 300));
    });

    testWidgets('fits a small screen at large text with the keyboard down',
        (tester) async {
      await pumpSignIn(tester, size: const Size(360, 640), textScale: 1.3);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a narrow screen at the largest text', (tester) async {
      await pumpSignIn(tester, size: const Size(320, 568), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  // On a tablet the form is a card in the middle of the page, with the way
  // to create an account inside it.
  group('on a tablet', () {
    const upright = Size(776, 1242);
    const sideways = Size(1164, 776);

    Finder card() => find.byKey(AuthFormPage.cardKey);
    Finder inCard(Finder finder) =>
        find.descendant(of: card(), matching: finder);

    for (final size in const [upright, sideways]) {
      testWidgets('the form sits in a card in the middle of $size',
          (tester) async {
        await pumpSignIn(tester, size: size);
        expect(tester.takeException(), isNull);

        final box = tester.widget<DecoratedBox>(card());
        final decoration = box.decoration as BoxDecoration;
        expect(decoration.color, KiroTokens.surfaceContainer);
        expect(decoration.border, Border.all(color: KiroTokens.outlineVariant));
        expect(decoration.borderRadius, BorderRadius.circular(16));
        expect(decoration.boxShadow, isNull);
        expect(decoration.gradient, isNull);

        final rect = tester.getRect(card());
        expect(rect.width, 560);
        expect(rect.center.dx, size.width / 2);
        expect((rect.center.dy - size.height / 2).abs(), lessThanOrEqualTo(40));

        // 40 of card around a form as wide as a phone's.
        for (final finder in [
          find.byType(GoogleSignInButton),
          field('Email'),
          field('Password'),
          signInButton(),
        ]) {
          final at = tester.getRect(finder);
          expect(at.left, rect.left + 40);
          expect(at.width, 480);
          // The card is centred, so it can start on half a pixel.
          expect(at.height, closeTo(48, 0.001));
        }
        expect(tester.getRect(find.byType(KiroWordmark)).top, rect.top + 40);
        expect(tester.getRect(find.byType(KiroWordmark)).left, rect.left + 40);
      });

      testWidgets('everything, the foot included, is inside the card at $size',
          (tester) async {
        await pumpSignIn(tester, size: size);

        const copy = [
          'Mugen Pro',
          'Welcome back',
          'Continue with Google',
          'or',
          'Email',
          'Password',
          'Forgot password?',
          'Sign in',
          'New here?',
          'Create an account',
        ];
        Offset? last;
        for (final text in copy) {
          expect(inCard(find.text(text)), findsOneWidget, reason: text);
          final at = tester.getCenter(find.text(text));
          if (last != null) {
            final sameRow = (at.dy - last.dy).abs() < 1;
            expect(sameRow ? at.dx > last.dx : at.dy > last.dy, isTrue,
                reason: '"$text" comes after the line before it');
          }
          last = at;
        }
        // The foot follows the action; it does not rest at the foot of the
        // screen as on a phone.
        final rect = tester.getRect(card());
        final link = tester.getRect(find.text('Create an account'));
        expect(link.top - tester.getRect(signInButton()).bottom, lessThan(48));
        // 40 under the line of text, as above the wordmark.
        expect(rect.bottom - link.bottom, closeTo(40, 1));
        expect(tester.getSize(inCard(find.byType(AuthTextLink)).last).height,
            greaterThanOrEqualTo(44));
      });
    }

    testWidgets('the form still signs in, and opens create account',
        (tester) async {
      await pumpSignIn(tester, size: upright);

      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.enterText(field('Password'), 'hunter22');
      await tester.tap(signInButton());
      await tester.pumpAndSettle();
      expect(auth.calls, ['email:aarav@example.com|hunter22']);

      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateAccountView), findsOneWidget);
      // The page it opens is a card too.
      expect(card(), findsOneWidget);
    });

    testWidgets('turning the tablet keeps what was typed and the focus',
        (tester) async {
      await pumpSignIn(tester, size: upright);
      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.enterText(field('Password'), 'hunter22');
      await tester.pump();
      final typing = tester.state<EditableTextState>(find.descendant(
          of: field('Password'), matching: find.byType(EditableText)));
      expect(typing.widget.focusNode.hasFocus, isTrue);

      tester.view.physicalSize = sideways;
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(tester.getRect(card()).center.dx, sideways.width / 2);
      expect(tester.widget<TextField>(field('Email')).controller!.text,
          'aarav@example.com');
      expect(tester.widget<TextField>(field('Password')).controller!.text,
          'hunter22');
      final after = tester.state<EditableTextState>(find.descendant(
          of: field('Password'), matching: find.byType(EditableText)));
      expect(identical(after, typing), isTrue);
      expect(after.widget.focusNode.hasFocus, isTrue);
    });

    // Split screen takes a tablet's window under 600: the page becomes the
    // phone's, around the same fields.
    testWidgets('a window made narrow keeps the fields and what was typed',
        (tester) async {
      await pumpSignIn(tester, size: upright);
      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.pump();
      final typing = tester.state<EditableTextState>(find.descendant(
          of: field('Email'), matching: find.byType(EditableText)));

      tester.view.physicalSize = const Size(500, 1242);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(card(), findsNothing);
      expect(tester.getRect(field('Email')).left, (500 - 480) / 2 + 16);
      final after = tester.state<EditableTextState>(find.descendant(
          of: field('Email'), matching: find.byType(EditableText)));
      expect(identical(after, typing), isTrue);
      expect(after.widget.controller.text, 'aarav@example.com');
      expect(after.widget.focusNode.hasFocus, isTrue);

      tester.view.physicalSize = upright;
      await tester.pumpAndSettle();
      expect(card(), findsOneWidget);
      expect(
          identical(
              tester.state<EditableTextState>(find.descendant(
                  of: field('Email'), matching: find.byType(EditableText))),
              typing),
          isTrue);
    });

    testWidgets('with the keyboard up the card scrolls, nothing overflows',
        (tester) async {
      await pumpSignIn(tester, size: sideways, keyboard: 300);
      expect(tester.takeException(), isNull);
      const visible = 776 - 300;

      await tester.ensureVisible(signInButton());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getRect(signInButton());
      expect(button.top, greaterThanOrEqualTo(0));
      expect(button.bottom, lessThanOrEqualTo(visible));

      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.enterText(field('Password'), 'hunter22');
      await tester.ensureVisible(signInButton());
      await tester.pumpAndSettle();
      await tester.tap(signInButton());
      await tester.pumpAndSettle();
      expect(auth.calls, ['email:aarav@example.com|hunter22']);

      await tester.ensureVisible(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Create an account')).bottom,
          lessThanOrEqualTo(visible));
      // The whole card can be reached: its top comes back too.
      await tester.ensureVisible(find.byType(KiroWordmark));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(KiroWordmark)).top,
          greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('large text fits the card at both sizes', (tester) async {
      for (final size in const [upright, sideways, Size(600, 600)]) {
        for (final scale in const [1.3, 2.0]) {
          await pumpSignIn(tester, size: size, textScale: scale);
          expect(tester.takeException(), isNull, reason: '$size x$scale');
          await tester.ensureVisible(find.text('Create an account'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size x$scale');
          final rect = tester.getRect(card());
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(size.width));

          await tester.pumpWidget(const SizedBox());
          Get.reset();
        }
      }
    });

    testWidgets('a phone on its side is still the phone page', (tester) async {
      await pumpSignIn(tester, size: const Size(832, 384));
      expect(tester.takeException(), isNull);

      expect(card(), findsNothing);
      // The 480 column, centred, with the phone's 16 inside it.
      final button = tester.getRect(find.byType(GoogleSignInButton));
      expect(button.left, (832 - 480) / 2 + 16);
      expect(button.width, 480 - 32);
    });

    testWidgets('a phone has no card', (tester) async {
      await pumpSignIn(tester);

      expect(card(), findsNothing);
    });
  });

  testWidgets('with animations off the buttons change state at once',
      (tester) async {
    await pumpSignIn(tester, reduceMotion: true);

    for (final button in tester.widgetList<ButtonStyleButton>(find.descendant(
        of: find.byType(LoginView),
        matching: find.bySubtype<ButtonStyleButton>()))) {
      if (button is OutlinedButton || button is TextButton) {
        expect(button.style!.animationDuration, Duration.zero);
      }
    }
    expect(find.byType(AuthTextLink), findsNWidgets(2));
  });

  group('AppTextField', () {
    Future<TextEditingController> pumpField(
      WidgetTester tester, {
      String? hint,
      bool obscure = false,
      VoidCallback? onToggleObscure,
      bool enabled = true,
      ValueChanged<String>? onSubmitted,
    }) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AppTextField(
              label: 'Email',
              controller: controller,
              hint: hint,
              obscure: obscure,
              onToggleObscure: onToggleObscure,
              enabled: enabled,
              onSubmitted: onSubmitted,
            ),
          ),
        ),
      ));
      return controller;
    }

    OutlineInputBorder border(InputBorder? border) =>
        border! as OutlineInputBorder;

    testWidgets('puts its label 8 px above a 48 px field', (tester) async {
      await pumpField(tester, hint: 'name@example.com');

      expect(tester.widget<Text>(find.text('Email')).style, KiroText.labelMd);
      final label = tester.getRect(find.text('Email'));
      final box = tester.getRect(find.byType(TextField));
      expect(box.top - label.bottom, 8);
      expect(box.height, 48);
      expect(label.left, box.left);
      expect(find.text('name@example.com'), findsOneWidget);
    });

    testWidgets('is a surface box of radius 6 whose outline lights on focus',
        (tester) async {
      await pumpField(tester);

      final decoration =
          tester.widget<TextField>(find.byType(TextField)).decoration!;
      expect(decoration.filled, isTrue);
      expect(decoration.fillColor, KiroTokens.surfaceContainer);
      final resting = border(decoration.enabledBorder);
      expect(resting.borderRadius, KiroTokens.borderSm);
      expect(resting.borderSide.color, KiroTokens.outlineVariant);
      expect(border(decoration.disabledBorder).borderSide.color,
          KiroTokens.outlineVariant);
      final focused = border(decoration.focusedBorder);
      expect(focused.borderRadius, KiroTokens.borderSm);
      expect(focused.borderSide.color, KiroTokens.primary);
      expect(decoration.hintStyle!.color, KiroTokens.outline);
      // Body text has no tracking in the design; without a value of its own
      // a field takes Material's 0.5.
      final typed =
          tester.widget<EditableText>(find.byType(EditableText)).style;
      expect(typed.fontSize, KiroText.bodyMd.fontSize);
      expect(typed.letterSpacing, 0);
      expect(decoration.hintStyle!.letterSpacing, 0);
      expect(tester.widget<TextField>(find.byType(TextField)).cursorColor,
          KiroTokens.primary);
    });

    testWidgets('has no eye unless it can be toggled', (tester) async {
      await pumpField(tester, obscure: true);

      expect(find.byType(IconButton), findsNothing);
      expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
    });

    testWidgets('the eye says what a tap will do and reports the tap',
        (tester) async {
      var taps = 0;
      await pumpField(tester, obscure: true, onToggleObscure: () => taps++);
      expect(find.byTooltip('Show password'), findsOneWidget);
      await tester.tap(find.byTooltip('Show password'));
      expect(taps, 1);
      expect(tester.getSize(find.byType(TextField)).height, 48);

      await pumpField(tester, obscure: false, onToggleObscure: () => taps++);
      expect(find.byTooltip('Hide password'), findsOneWidget);
      expect(find.byTooltip('Show password'), findsNothing);
    });

    testWidgets('can be disabled, and reports the keyboard action',
        (tester) async {
      await pumpField(tester, enabled: false);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

      String? submitted;
      await pumpField(tester, onSubmitted: (value) => submitted = value);
      await tester.enterText(find.byType(TextField), 'aarav@example.com');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      expect(submitted, 'aarav@example.com');
    });

    testWidgets('a screen reader hears the label on the field, once',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpField(tester);

      expect(find.bySemanticsLabel('Email'), findsOneWidget);
      expect(tester.getSemantics(find.byType(EditableText)),
          isSemantics(label: 'Email', isTextField: true));
      handle.dispose();
    });
  });
}
