import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// The longest name an account may carry: the limit the profile page's rename
/// has (ProfileController.updateName).
const int kAccountNameMaxLength = 40;

/// Sign in, create account and forgot password, over [AuthServiceProvider].
///
/// The provider reports its own errors in a notice and moves to Home when a
/// request signs someone in; this only decides whether a request goes out.
/// One request is out at a time: while [isNotLoading] is false every action
/// here returns at once, so a second tap sends nothing.
class LoginController extends GetxController {
  /// [authServiceProvider] is the one registered in Get unless a test passes
  /// its own.
  LoginController({
    AuthServiceProvider? authServiceProvider,
    VoidCallback? onProfileChanged,
  })  : authServiceProvider =
            authServiceProvider ?? Get.find<AuthServiceProvider>(),
        _onProfileChanged = onProfileChanged ?? _repaintProfile;

  final AuthServiceProvider authServiceProvider;

  /// Called after this controller changes the signed-in profile. Home is
  /// already on screen by then, and Firebase's current user is not reactive.
  final VoidCallback _onProfileChanged;

  static void _repaintProfile() {
    if (Get.isRegistered<ProfileController>()) {
      Get.find<ProfileController>().profileRevision.value++;
    }
  }

  RxBool obscurePassword = true.obs;
  final TextEditingController nameController = TextEditingController();
  TextEditingController emailController = TextEditingController();
  TextEditingController passwordController = TextEditingController();
  RxBool isNotLoading = true.obs;

  Future<void> signInWithEmail() async {
    final email = emailController.text;
    final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) return;
    await _request(
      () => authServiceProvider.emailSignIn(email: email, password: password),
    );
  }

  Future<void> signInWithGoogle() =>
      _request(() => authServiceProvider.googleSignIn());

  /// Creates the account for the email and password typed, then gives it the
  /// name typed, if there is one.
  Future<void> createAccount() async {
    final email = emailController.text;
    final password = passwordController.text;
    final name = nameController.text.trim();
    if (email.isEmpty || password.isEmpty) return;
    if (!isNotLoading.value) return;
    final refusal = _nameRefusal(name);
    if (refusal != null) {
      AppNotice.show(
        title: "Sign Up Error",
        message: refusal,
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    await _request(() async {
      final before = authServiceProvider.firebaseUser.value;
      await authServiceProvider.signUpWithEmail(
          email: email, password: password);
      // The provider publishes the account it signed in; a sign-up that
      // failed leaves whoever was there before (nobody, on this page).
      final created = authServiceProvider.firebaseUser.value;
      if (name.isEmpty || created == null || identical(created, before)) {
        return;
      }
      try {
        // The two calls the profile page's rename makes.
        await created.updateDisplayName(name);
        await created.reload();
      } catch (e) {
        debugPrint('[login] name not saved: $e');
        AppNotice.show(
          title: 'Name not saved',
          message: 'Your account is ready. You can add your name in Settings.',
          icon: Icons.error_outline_rounded,
        );
        return;
      }
      _onProfileChanged();
    });
  }

  /// Sends the reset link to the email typed.
  Future<void> resetPassword() async {
    final email = emailController.text;
    if (!isNotLoading.value) return;
    if (email.isEmpty) {
      AppNotice.show(
        title: "Error",
        message: "Please enter your email",
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    await _request(() async {
      await authServiceProvider.forgotPassword(email: email);
    });
  }

  /// Why [name] cannot be an account's name, or null when it can. The rules
  /// and words are the profile page's: a name is published beside every
  /// comment its account posts.
  String? _nameRefusal(String name) {
    if (name.length > kAccountNameMaxLength) {
      return 'Names are limited to $kAccountNameMaxLength characters.';
    }
    if (name.contains('@')) return 'A name cannot contain @.';
    return null;
  }

  /// Runs [send] unless a request is already out, and brings the form back
  /// from loading however it ends.
  Future<void> _request(Future<void> Function() send) async {
    if (!isNotLoading.value) return;
    isNotLoading.value = false;
    try {
      await send();
    } finally {
      isNotLoading.value = true;
    }
  }

  @override
  void onClose() {
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    super.onClose();
  }
}
