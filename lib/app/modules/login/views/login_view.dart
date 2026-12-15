import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/widget/ui/app_text_field.dart';

import '../controllers/login_controller.dart';
import 'auth_form_parts.dart';

import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// Sign in: docs/design/kiro-stitch/sign_in.
///
/// Google, or email and password; "Forgot password?" opens the reset sheet
/// and "Create an account" the create-account page. While a request is out
/// the form is locked and the primary button shows it.
///
/// GitHub sign-in is gone on purpose. Its flow ran through Firebase's
/// GenericIdpActivity, which hands off to a browser or Custom Tab and throws
/// ActivityNotFoundException inside Google's own Activity when the device
/// has neither: a crash on the Android side that no Dart try/catch can
/// reach, and one Play vitals recorded in production.
class LoginView extends GetView<LoginController> {
  const LoginView({super.key});

  void _openReset(BuildContext context) {
    KiroSheet.show<void>(
      context,
      title: 'Forgot password',
      child: const ForgotPasswordSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    return AuthFormPage(
      title: 'Welcome back',
      form: Obx(() {
        final idle = controller.isNotLoading.value;
        final hidden = controller.obscurePassword.value;
        return AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GoogleSignInButton(
                onPressed: idle ? controller.signInWithGoogle : null,
              ),
              const SizedBox(height: 24),
              const OrDivider(),
              const SizedBox(height: 24),
              AppTextField(
                label: 'Email',
                hint: 'aarav.sharma@example.com',
                controller: controller.emailController,
                enabled: idle,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                // The key says Next and only moves on: signing in from here
                // would send whatever password was left in the field.
              ),
              const SizedBox(height: 16),
              AppTextField(
                label: 'Password',
                hint: 'Enter your password',
                controller: controller.passwordController,
                enabled: idle,
                obscure: hidden,
                onToggleObscure: () =>
                    controller.obscurePassword.value = !hidden,
                keyboardType: TextInputType.visiblePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => controller.signInWithEmail(),
              ),
              // The design: 8 under the field, 24 above the button. The
              // rest of this link's padding is room for a thumb.
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: AuthTextLink(
                  label: 'Forgot password?',
                  // 8 + the label + 20 is the 44 dp target; 4 more makes
                  // the design's 24 to the button.
                  padding: const EdgeInsetsDirectional.only(
                      start: 12, top: 8, bottom: 20),
                  onPressed: idle ? () => _openReset(context) : null,
                ),
              ),
              const SizedBox(height: 4),
              KiroPrimaryButton(
                height: 48,
                label: 'Sign in',
                loading: !idle,
                onPressed: controller.signInWithEmail,
              ),
            ],
          ),
        );
      }),
      footer: AuthFooter(
        prompt: 'New here?',
        link: 'Create an account',
        onPressed: () => Get.toNamed(Routes.CREATE_ACCOUNT),
      ),
    );
  }
}

/// The body of the reset sheet: the email (the one typed on the page is
/// already in it) and the button that asks for the reset link.
///
/// Shown inside [KiroSheet]. The outcome is the provider's own notice.
class ForgotPasswordSheet extends GetView<LoginController> {
  const ForgotPasswordSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + keyboard),
      child: Obx(() {
        final idle = controller.isNotLoading.value;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              label: 'Email',
              hint: 'Enter your email',
              controller: controller.emailController,
              enabled: idle,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.email],
              onSubmitted: (_) => controller.resetPassword(),
            ),
            const SizedBox(height: 24),
            KiroPrimaryButton(
              height: 48,
              label: 'Reset password',
              loading: !idle,
              onPressed: controller.resetPassword,
            ),
          ],
        );
      }),
    );
  }
}
