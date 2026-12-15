import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/login/bindings/login_binding.dart';
import 'package:suraj_anime/app/modules/login/controllers/login_controller.dart';
import 'package:suraj_anime/app/modules/login/views/auth_form_parts.dart';
import 'package:suraj_anime/app/modules/login/views/create_account_view.dart';
import 'package:suraj_anime/app/modules/login/views/login_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_text_field.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';

import 'login_controller_test.dart' show FakeAuthService, FakeUser;

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// Create account: a full page in place of the old bottom sheet, the form of
/// docs/design/kiro-stitch/create_account.
void main() {
  late FakeAuthService auth;

  setUp(Get.reset);

  /// Opens the page on its own, or ([fromSignIn]) the way a person reaches
  /// it: from the link at the foot of sign-in.
  Future<void> pumpCreateAccount(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    double keyboard = 0,
    bool fromSignIn = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    auth = FakeAuthService();
    Get.put<LoginController>(LoginController(authServiceProvider: auth));
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      initialRoute: fromSignIn ? Routes.LOGIN : Routes.CREATE_ACCOUNT,
      getPages: [
        GetPage(name: Routes.LOGIN, page: () => const LoginView()),
        GetPage(
            name: Routes.CREATE_ACCOUNT, page: () => const CreateAccountView()),
      ],
    ));
    await tester.pumpAndSettle();
    if (fromSignIn) {
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
    }
  }

  Finder field(String label) => find.descendant(
      of: find.widgetWithText(AppTextField, label),
      matching: find.byType(TextField));

  Finder createButton() =>
      find.widgetWithText(KiroPrimaryButton, 'Create account');

  test('the page has its own route, under the login binding', () {
    expect(Routes.CREATE_ACCOUNT, '/create-account');
    final page =
        AppPages.routes.singleWhere((p) => p.name == Routes.CREATE_ACCOUNT);
    expect(page.page(), isA<CreateAccountView>());
    expect(page.binding, isA<LoginBinding>());
  });

  testWidgets('shows the form of the design, top to bottom', (tester) async {
    await pumpCreateAccount(tester);

    expect(find.text('Create account'), findsNWidgets(2),
        reason: 'the title and the button');
    final steps = <Finder>[
      find.text('Mugen Pro'),
      find.text('Create account').first,
      find.text('Continue with Google'),
      find.text('or'),
      find.text('Name'),
      find.text('Email'),
      find.text('Password'),
      find.descendant(
          of: createButton(), matching: find.text('Create account')),
      find.text('Already have an account?'),
      find.text('Sign in'),
    ];
    Offset? last;
    for (final step in steps) {
      expect(step, findsOneWidget, reason: '$step');
      final at = tester.getCenter(step);
      if (last != null) {
        final sameRow = (at.dy - last.dy).abs() < 1;
        expect(sameRow ? at.dx > last.dx : at.dy > last.dy, isTrue,
            reason: '$step comes after the line before it');
      }
      last = at;
    }
  });

  testWidgets('is the plain charcoal page: mark, title, 16 px margins',
      (tester) async {
    await pumpCreateAccount(tester);

    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        KiroTokens.background);
    expect(tester.getSize(find.byType(KiroMark)).width, 36);
    expect(tester.widget<Text>(find.text('Create account').first).style,
        KiroText.headlineMd);
    for (final finder in [
      find.byType(GoogleSignInButton),
      field('Name'),
      field('Email'),
      field('Password'),
      createButton(),
    ]) {
      final box = tester.getRect(finder);
      expect(box.left, 16);
      expect(box.right, 390 - 16);
      expect(box.height, 48);
    }
    expect(tester.getCenter(find.text('Already have an account?')).dy,
        greaterThan(844 - 90));
  });

  testWidgets('nothing decorative: no gradient, shader, blur or old logo',
      (tester) async {
    await pumpCreateAccount(tester);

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
    final logo = tester.widget<Image>(find.byType(Image));
    expect((logo.image as AssetImage).assetName, 'assets/logo/google.png');
    expect(tester.getSize(find.byType(Image)), const Size(20, 20));
  });

  testWidgets('Continue with Google starts one Google sign-in', (tester) async {
    await pumpCreateAccount(tester);

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(auth.calls, ['google']);
  });

  testWidgets('Create account signs up once and names the new account',
      (tester) async {
    await pumpCreateAccount(tester);
    final user = FakeUser();
    auth.created = user;

    await tester.enterText(field('Name'), 'Aarav Sharma');
    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.enterText(field('Password'), 'hunter22');
    await tester.tap(createButton());
    await tester.pumpAndSettle();

    expect(auth.calls, ['signUp:aarav@example.com|hunter22']);
    expect(user.names, ['Aarav Sharma']);
  });

  testWidgets('the keyboard action of the password field creates the account',
      (tester) async {
    await pumpCreateAccount(tester);

    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.enterText(field('Password'), 'hunter22');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(auth.calls, ['signUp:aarav@example.com|hunter22']);
  });

  testWidgets('with no email or password nothing is sent', (tester) async {
    await pumpCreateAccount(tester);

    await tester.enterText(field('Name'), 'Aarav Sharma');
    await tester.tap(createButton());
    await tester.pumpAndSettle();

    expect(auth.calls, isEmpty);
    expect(tester.widget<KiroPrimaryButton>(createButton()).loading, isFalse);
  });

  testWidgets('while a request is out the button loads and the form is locked',
      (tester) async {
    await pumpCreateAccount(tester);
    auth.gate = Completer<void>();

    await tester.enterText(field('Email'), 'aarav@example.com');
    await tester.enterText(field('Password'), 'hunter22');
    await tester.tap(createButton());
    await tester.pump();

    expect(tester.widget<KiroPrimaryButton>(createButton()).loading, isTrue);
    for (final label in ['Name', 'Email', 'Password']) {
      expect(tester.widget<TextField>(field(label)).enabled, isFalse,
          reason: label);
    }
    expect(
        tester
            .widget<GoogleSignInButton>(find.byType(GoogleSignInButton))
            .onPressed,
        isNull);

    await tester.tap(createButton(), warnIfMissed: false);
    await tester.tap(find.text('Continue with Google'), warnIfMissed: false);
    await tester.pump();
    expect(auth.calls, hasLength(1));

    auth.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.widget<KiroPrimaryButton>(createButton()).loading, isFalse);
    expect(tester.widget<TextField>(field('Email')).enabled, isTrue);
  });

  testWidgets('the eye shows and hides the password', (tester) async {
    await pumpCreateAccount(tester);

    expect(tester.widget<TextField>(field('Password')).obscureText, isTrue);
    expect(tester.widget<TextField>(field('Name')).obscureText, isFalse);

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(tester.widget<TextField>(field('Password')).obscureText, isFalse);
    expect(find.byTooltip('Hide password'), findsOneWidget);
  });

  testWidgets('Sign in goes back to the sign-in page it came from',
      (tester) async {
    await pumpCreateAccount(tester, fromSignIn: true);
    expect(find.byType(CreateAccountView), findsOneWidget);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.byType(CreateAccountView), findsNothing);
    expect(find.byType(LoginView), findsOneWidget);
    expect(Get.currentRoute, Routes.LOGIN);

    // The form still works after the trip: the controller is the same one.
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['google']);
  });

  testWidgets('Sign in leads to sign-in even with no page beneath',
      (tester) async {
    await pumpCreateAccount(tester);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.byType(CreateAccountView), findsNothing);
    expect(find.byType(LoginView), findsOneWidget);
  });

  group('small screen, large text, keyboard up', () {
    testWidgets('scrolls instead of overflowing', (tester) async {
      await pumpCreateAccount(tester,
          size: const Size(360, 640), textScale: 1.3, keyboard: 300);
      expect(tester.takeException(), isNull);

      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.ensureVisible(field('Password'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Password'), 'hunter22');

      await tester.ensureVisible(createButton());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getRect(createButton());
      expect(button.top, greaterThanOrEqualTo(0));
      expect(button.bottom, lessThanOrEqualTo(640 - 300));

      await tester.tap(createButton());
      await tester.pumpAndSettle();
      expect(auth.calls, ['signUp:aarav@example.com|hunter22']);

      await tester.ensureVisible(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Sign in')).bottom,
          lessThanOrEqualTo(640 - 300));
    });

    testWidgets('fits a small screen at large text with the keyboard down',
        (tester) async {
      await pumpCreateAccount(tester,
          size: const Size(360, 640), textScale: 1.3);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a narrow screen at the largest text', (tester) async {
      await pumpCreateAccount(tester, size: const Size(320, 568), textScale: 2);
      expect(tester.takeException(), isNull);
    });
  });

  // On a tablet the form is a card in the middle of the page, with the way
  // back to sign-in inside it.
  group('on a tablet', () {
    const upright = Size(776, 1242);
    const sideways = Size(1164, 776);

    Finder card() => find.byKey(AuthFormPage.cardKey);

    for (final size in const [upright, sideways]) {
      testWidgets('the form sits in a card in the middle of $size',
          (tester) async {
        await pumpCreateAccount(tester, size: size);
        expect(tester.takeException(), isNull);

        final decoration =
            tester.widget<DecoratedBox>(card()).decoration as BoxDecoration;
        expect(decoration.color, KiroTokens.surfaceContainer);
        expect(decoration.border, Border.all(color: KiroTokens.outlineVariant));
        expect(decoration.borderRadius, BorderRadius.circular(16));

        final rect = tester.getRect(card());
        expect(rect.width, 560);
        expect(rect.center.dx, size.width / 2);
        expect((rect.center.dy - size.height / 2).abs(), lessThanOrEqualTo(40));
        for (final finder in [
          find.byType(GoogleSignInButton),
          field('Name'),
          field('Email'),
          field('Password'),
          createButton(),
        ]) {
          final at = tester.getRect(finder);
          expect(at.left, rect.left + 40);
          expect(at.width, 480);
        }

        // The way back is inside the card, under the action.
        for (final text in ['Already have an account?', 'Sign in']) {
          expect(find.descendant(of: card(), matching: find.text(text)),
              findsOneWidget,
              reason: text);
        }
        final link = tester.getRect(find.text('Sign in'));
        expect(link.top, greaterThan(tester.getRect(createButton()).bottom));
        expect(rect.bottom - link.bottom, closeTo(40, 1));
      });
    }

    testWidgets('the form still creates the account, and Sign in goes back',
        (tester) async {
      await pumpCreateAccount(tester, size: upright, fromSignIn: true);

      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.enterText(field('Password'), 'hunter22');
      await tester.tap(createButton());
      await tester.pumpAndSettle();
      expect(auth.calls, ['signUp:aarav@example.com|hunter22']);

      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateAccountView), findsNothing);
      expect(find.byType(LoginView), findsOneWidget);
    });

    testWidgets('turning the tablet keeps what was typed', (tester) async {
      await pumpCreateAccount(tester, size: upright);
      await tester.enterText(field('Name'), 'Aarav Sharma');
      await tester.pump();
      final typing = tester.state<EditableTextState>(find.descendant(
          of: field('Name'), matching: find.byType(EditableText)));

      tester.view.physicalSize = sideways;
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final after = tester.state<EditableTextState>(find.descendant(
          of: field('Name'), matching: find.byType(EditableText)));
      expect(identical(after, typing), isTrue);
      expect(after.widget.controller.text, 'Aarav Sharma');
      expect(after.widget.focusNode.hasFocus, isTrue);
    });

    testWidgets('with the keyboard up the card scrolls, nothing overflows',
        (tester) async {
      await pumpCreateAccount(tester, size: sideways, keyboard: 300);
      expect(tester.takeException(), isNull);
      const visible = 776 - 300;

      await tester.enterText(field('Email'), 'aarav@example.com');
      await tester.ensureVisible(field('Password'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Password'), 'hunter22');
      await tester.ensureVisible(createButton());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getRect(createButton());
      expect(button.top, greaterThanOrEqualTo(0));
      expect(button.bottom, lessThanOrEqualTo(visible));

      await tester.tap(createButton());
      await tester.pumpAndSettle();
      expect(auth.calls, ['signUp:aarav@example.com|hunter22']);

      await tester.ensureVisible(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('Sign in')).bottom,
          lessThanOrEqualTo(visible));
    });

    testWidgets('large text fits the card', (tester) async {
      for (final size in const [upright, sideways]) {
        await pumpCreateAccount(tester, size: size, textScale: 2);
        expect(tester.takeException(), isNull, reason: '$size');
        await tester.ensureVisible(find.text('Sign in'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');

        await tester.pumpWidget(const SizedBox());
        Get.reset();
      }
    });

    testWidgets('a phone, on its side too, has no card', (tester) async {
      for (final size in const [Size(390, 844), Size(832, 384)]) {
        await pumpCreateAccount(tester, size: size);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(card(), findsNothing, reason: '$size');

        await tester.pumpWidget(const SizedBox());
        Get.reset();
      }
    });
  });
}
