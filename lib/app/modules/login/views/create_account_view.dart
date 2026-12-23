import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/widget/ui/app_text_field.dart';

import '../controllers/login_controller.dart';
import 'auth_form_parts.dart';

import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// Create account, as a page of its own (it was a bottom sheet):
/// docs/design/kiro-stitch/create_account.
///
/// It shares [LoginController] with sign-in, so an email and password typed
/// there are already here, and one request is out at a time across both.
class CreateAccountView extends GetView<LoginController> {
  const CreateAccountView({super.key});

  /// Back to the sign-in page this one was opened from.
  void _toSignIn(BuildContext context) {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      Get.offNamed(Routes.LOGIN);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    return AuthFormPage(
      title: 'Create account',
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
                label: 'Name',
                hint: 'Aarav Sharma',
                controller: controller.nameController,
                enabled: idle,
                keyboardType: TextInputType.name,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
              ),
              const SizedBox(height: 16),
              AppTextField(
                label: 'Email',
                hint: 'aarav.sharma@example.com',
                controller: controller.emailController,
                enabled: idle,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
              ),
              const SizedBox(height: 16),
              AppTextField(
                label: 'Password',
                hint: 'At least 8 characters',
                controller: controller.passwordController,
                enabled: idle,
                obscure: hidden,
                onToggleObscure: () =>
                    controller.obscurePassword.value = !hidden,
                keyboardType: TextInputType.visiblePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => controller.createAccount(),
              ),
              const SizedBox(height: 24),
              KiroPrimaryButton(
                height: 48,
                label: 'Create account',
                loading: !idle,
                onPressed: controller.createAccount,
              ),
            ],
          ),
        );
      }),
      footer: AuthFooter(
        prompt: 'Already have an account?',
        link: 'Sign in',
        onPressed: () => _toSignIn(context),
      ),
    );
  }
}
