import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// Where a fresh sign-in goes: the one-time language step while the
/// question is unanswered on the phone and on the account, else Home.
String routeAfterSignIn({required bool languageAnswered}) =>
    languageAnswered ? Routes.HOME_SCREEN : Routes.PREFERRED_LANGUAGE;

/// How long a sign-in waits for the account row, so an account that already
/// answered the language question (on another phone) is not asked again.
const Duration kSignInLanguageWait = Duration(seconds: 3);

class AuthServiceProvider extends GetxService {
  Rx<User?> firebaseUser = Rx<User?>(null);
  late final GoogleSignIn _googleSignIn;
  final FirebaseAuth firebaseAuth = FirebaseAuth.instance;
  final storage = GetStorage();
  final LocalStorageService localStorageService =
      Get.find<LocalStorageService>();

  @override
  void onInit() {
    if (kIsWeb) {
      _googleSignIn = GoogleSignIn(
          clientId:
              '909325632372-2dobjevomg5l32653dbe9s1io2js1mq8.apps.googleusercontent.com');
    } else {
      _googleSignIn = GoogleSignIn();
    }
    super.onInit();
  }

  /// Handle successful sign-in
  Future<void> _handleSignIn(User user) async {
    firebaseUser.value = user;
    storage.write('isLogin', true);
    final language = PreferredLanguage.instance;
    // A shared phone: the last account's answer is not this one's.
    language.bindAccount(user.uid);
    unawaited(language.refreshLanguages(localStorageService.dio));
    final pull = localStorageService.loadMyDataFromServer();
    // Only a phone with no answer waits, and only briefly: the account may
    // hold one. Past the wait the step is shown, and it leaves by itself
    // if the account's answer lands after all.
    if (!language.answered) {
      try {
        await pull.timeout(kSignInLanguageWait);
      } catch (_) {}
    }
    Get.offAllNamed(routeAfterSignIn(languageAnswered: language.answered));
  }

  /// Handle sign-out
  void _handleSignOut() async {
    firebaseUser.value = null;
    // myScore is a property of the account, not of the device: the rating cache
    // outlives sign-out (the service is permanent), so on a shared phone the
    // next user would find the previous user's own stars already lit on every
    // title cached this session and read them as their own votes.
    if (Get.isRegistered<RatingService>()) {
      Get.find<RatingService>().clearCache();
    }
    await firebaseAuth.signOut();
    await _googleSignIn.signOut();
    storage.write('isLogin', false);
    Get.offAllNamed(Routes.LOGIN);
  }

  /// Google Sign-In
  Future<User?> googleSignIn() async {
    try {
      final GoogleSignInAccount? googleSignInAccount =
          await _googleSignIn.signIn();
      if (googleSignInAccount == null) {
        AppNotice.show(
          title: "Login Cancelled",
          message: "You cancelled the Google sign-in process.",
        );
        return null;
      }

      final GoogleSignInAuthentication googleAuth =
          await googleSignInAccount.authentication;

      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final authResult = await firebaseAuth.signInWithCredential(credential);
      if (authResult.user != null) {
        await _handleSignIn(authResult.user!);
      }
      return authResult.user;
    } on FirebaseAuthException catch (e) {
      String errorMessage = _getFirebaseAuthErrorMessage(e.code);
      AppNotice.show(
        title: "Login Error",
        message: errorMessage,
      );
      return null;
    } catch (e) {
      AppNotice.show(
        title: "Login Error",
        message: "An unexpected error occurred. Please try again later.",
      );
      return null;
    }
  }

  /// Email & Password Sign-In

  Future<User?> emailSignIn(
      {required String email, required String password}) async {
    try {
      final authResult = await firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      if (authResult.user != null) {
        await _handleSignIn(authResult.user!);
      }
      return authResult.user;
    } on FirebaseAuthException catch (e) {
      String errorMessage;

      switch (e.code) {
        case 'invalid-email':
          errorMessage = "Invalid email format. Please enter a valid email.";
          break;
        case 'user-disabled':
          errorMessage = "This account has been disabled. Contact support.";
          break;
        case 'user-not-found':
          errorMessage = "No user found with this email. Please sign up.";
          break;
        case 'wrong-password':
          errorMessage = "Incorrect password. Please try again.";
          break;
        case 'too-many-requests':
          errorMessage = "Too many failed attempts. Try again later.";
          break;
        default:
          errorMessage = "Login failed. Please try again.";
      }

      AppNotice.show(
        title: "Login Error",
        message: errorMessage,
      );
      return null;
    } catch (e) {
      AppNotice.show(
        title: "Login Error",
        message: "An unexpected error occurred: ${e.toString()}",
      );
      return null;
    }
  }

  /// Sign Out
  signOut() {
    _handleSignOut();
  }

  Future<void> signUpWithEmail(
      {required String email, required String password}) async {
    try {
      final UserCredential value =
          await firebaseAuth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      await _handleSignIn(value.user!);
    } on FirebaseAuthException catch (e) {
      String errorMessage = _getFirebaseAuthErrorMessage(e.code);
      AppNotice.show(
        title: "Sign Up Error",
        message: errorMessage,
        icon: Icons.error_outline_rounded,
      );
    } catch (e) {
      AppNotice.show(
        title: "Sign Up Error",
        message: "An unexpected error occurred. Please try again.",
      );
    }
  }

  String _getFirebaseAuthErrorMessage(String errorCode) {
    switch (errorCode) {
      case 'email-already-in-use':
        return 'This email is already in use. Please try another one.';
      case 'invalid-email':
        return 'The email address is not valid.';
      case 'weak-password':
        return 'The password is too weak. Please use a stronger password.';
      case 'operation-not-allowed':
        return 'Email/password accounts are not enabled.';
      default:
        return 'An unknown error occurred. Please try again later.';
    }
  }

  forgotPassword({required String email}) async {
    try {
      await firebaseAuth.sendPasswordResetEmail(email: email);
      AppNotice.show(
        title: "Password Reset",
        message: "Password reset link sent to $email",
      );
    } on FirebaseAuthException catch (e) {
      String errorMessage = _getFirebaseAuthErrorMessageForgotEmail(e.code);
      AppNotice.show(
        title: "Forgot Password Error",
        message: errorMessage,
        icon: Icons.error_outline_rounded,
      );
    } catch (e) {
      AppNotice.show(
        title: "Forgot Password Error",
        message: "An unexpected error occurred. Please try again.",
      );
    }
  }

  String _getFirebaseAuthErrorMessageForgotEmail(String errorCode) {
    switch (errorCode) {
      case 'invalid-email':
        return "The email address is not valid. Please enter a valid email.";
      case 'user-not-found':
        return "No user found with this email. Please check and try again.";
      case 'user-disabled':
        return "This user account has been disabled. Contact support for help.";
      case 'too-many-requests':
        return "Too many attempts. Please try again later.";
      case 'network-request-failed':
        return "Network error. Please check your internet connection.";
      default:
        return "Something went wrong. Please try again.";
    }
  }
}
