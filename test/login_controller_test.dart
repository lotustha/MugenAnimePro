import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/modules/login/controllers/login_controller.dart';

/// An [AuthServiceProvider] that touches neither Firebase nor the network.
///
/// It records every request as one line of [calls], can hold a request open
/// ([gate]) and can make one throw ([failure]). The real provider reports its
/// own errors in a notice and returns normally; a request that "fails" here
/// without [failure] simply signs nobody in. Also used by
/// login_view_test.dart and create_account_view_test.dart.
class FakeAuthService extends GetxService implements AuthServiceProvider {
  @override
  final Rx<User?> firebaseUser = Rx<User?>(null);

  final List<String> calls = <String>[];

  /// While set, every request waits for it.
  Completer<void>? gate;

  /// Thrown by the next requests, after [gate].
  Object? failure;

  /// The account a sign-up creates and signs in; null makes sign-up fail the
  /// way the real one does (a notice, nobody signed in).
  User? created;

  Future<void> _answer(String call) async {
    calls.add(call);
    final gate = this.gate;
    if (gate != null) await gate.future;
    final failure = this.failure;
    if (failure != null) throw failure;
  }

  @override
  Future<User?> googleSignIn() async {
    await _answer('google');
    return null;
  }

  @override
  Future<User?> emailSignIn(
      {required String email, required String password}) async {
    await _answer('email:$email|$password');
    return null;
  }

  @override
  Future<void> signUpWithEmail(
      {required String email, required String password}) async {
    await _answer('signUp:$email|$password');
    if (created != null) firebaseUser.value = created;
  }

  @override
  Future<void> forgotPassword({required String email}) =>
      _answer('forgot:$email');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A signed-in account that remembers the names it was given.
class FakeUser implements User {
  final List<String?> names = <String?>[];
  int reloads = 0;

  /// Thrown by [updateDisplayName].
  Object? failure;

  @override
  Future<void> updateDisplayName(String? displayName) async {
    final failure = this.failure;
    if (failure != null) throw failure;
    names.add(displayName);
  }

  @override
  Future<void> reload() async => reloads++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeAuthService auth;
  late LoginController controller;

  setUp(() {
    Get.reset();
    auth = FakeAuthService();
    controller = LoginController(authServiceProvider: auth);
  });

  void fill({String email = 'aarav@example.com', String password = 'hunter22'}) {
    controller.emailController.text = email;
    controller.passwordController.text = password;
  }

  test('without an argument it finds the provider registered in Get', () {
    Get.put<AuthServiceProvider>(auth);
    expect(LoginController().authServiceProvider, same(auth));
  });

  group('sign in with email', () {
    test('an empty email or password sends nothing', () async {
      fill(email: '');
      await controller.signInWithEmail();
      fill(password: '');
      await controller.signInWithEmail();

      expect(auth.calls, isEmpty);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('sends the two fields once and comes back from loading', () async {
      fill();
      auth.gate = Completer<void>();
      final request = controller.signInWithEmail();
      expect(controller.isNotLoading.value, isFalse);

      auth.gate!.complete();
      await request;

      expect(auth.calls, ['email:aarav@example.com|hunter22']);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('a second tap while the first is out sends nothing more', () async {
      fill();
      auth.gate = Completer<void>();
      final first = controller.signInWithEmail();
      await controller.signInWithEmail();

      expect(auth.calls, hasLength(1));
      expect(controller.isNotLoading.value, isFalse,
          reason: 'the first request is still out');

      auth.gate!.complete();
      await first;
      expect(auth.calls, hasLength(1));
    });

    test('a sign-in that fails leaves the form usable again', () async {
      fill();
      // The real provider's failure: a notice, and nobody signed in.
      await controller.signInWithEmail();
      expect(controller.isNotLoading.value, isTrue);

      // And one that throws, which the real provider never lets out.
      auth.failure = StateError('offline');
      await expectLater(controller.signInWithEmail(), throwsStateError);
      expect(controller.isNotLoading.value, isTrue);

      auth.failure = null;
      await controller.signInWithEmail();
      expect(auth.calls, hasLength(3), reason: 'it can be tried again');
    });
  });

  group('sign in with Google', () {
    test('a second tap while the first is out sends nothing more', () async {
      auth.gate = Completer<void>();
      final first = controller.signInWithGoogle();
      await controller.signInWithGoogle();

      expect(auth.calls, ['google']);
      expect(controller.isNotLoading.value, isFalse);

      auth.gate!.complete();
      await first;
      expect(controller.isNotLoading.value, isTrue);
    });

    test('a failed Google sign-in leaves the form usable again', () async {
      auth.failure = StateError('cancelled');
      await expectLater(controller.signInWithGoogle(), throwsStateError);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('nothing else is sent while Google sign-in is out', () async {
      fill();
      auth.gate = Completer<void>();
      final google = controller.signInWithGoogle();
      await controller.signInWithEmail();
      await controller.createAccount();
      await controller.resetPassword();

      expect(auth.calls, ['google']);
      auth.gate!.complete();
      await google;
    });
  });

  group('create account', () {
    test('an empty email or password sends nothing', () async {
      controller.nameController.text = 'Aarav';
      fill(email: '');
      await controller.createAccount();
      fill(password: '');
      await controller.createAccount();

      expect(auth.calls, isEmpty);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('signs up once with the email and password', () async {
      fill();
      await controller.createAccount();

      expect(auth.calls, ['signUp:aarav@example.com|hunter22']);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('a second tap while the first is out sends nothing more', () async {
      fill();
      auth.gate = Completer<void>();
      final first = controller.createAccount();
      await controller.createAccount();

      expect(auth.calls, hasLength(1));
      auth.gate!.complete();
      await first;
      expect(auth.calls, hasLength(1));
      expect(controller.isNotLoading.value, isTrue);
    });

    test('the new account takes the trimmed name', () async {
      final user = FakeUser();
      auth.created = user;
      fill();
      controller.nameController.text = '  Aarav Sharma ';
      await controller.createAccount();

      expect(user.names, ['Aarav Sharma']);
      expect(user.reloads, 1);
    });

    test('a saved name tells the profile surfaces to repaint, once', () async {
      // Home (and the profile card on My List) is already on screen by the
      // time the name is written; without this it keeps the default name.
      var repaints = 0;
      final c = LoginController(
          authServiceProvider: auth, onProfileChanged: () => repaints++);
      auth.created = FakeUser();
      c.emailController.text = 'aarav@example.com';
      c.passwordController.text = 'hunter22';
      c.nameController.text = 'Aarav';
      await c.createAccount();
      expect(repaints, 1);

      // No name typed: nothing changed, nothing to repaint.
      auth.created = FakeUser();
      c.nameController.text = '';
      await c.createAccount();
      expect(repaints, 1);
    });

    test('no name is saved when none was typed', () async {
      final user = FakeUser();
      auth.created = user;
      fill();
      controller.nameController.text = '   ';
      await controller.createAccount();

      expect(auth.calls, hasLength(1));
      expect(user.names, isEmpty);
    });

    test('a sign-up that fails names nobody', () async {
      // Whoever was signed in before is not the account this form made.
      final earlier = FakeUser();
      auth.firebaseUser.value = earlier;
      fill();
      controller.nameController.text = 'Aarav';
      await controller.createAccount();

      expect(auth.calls, hasLength(1));
      expect(earlier.names, isEmpty);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('a name that cannot be saved still leaves the account made',
        () async {
      final user = FakeUser()..failure = StateError('offline');
      auth.created = user;
      fill();
      controller.nameController.text = 'Aarav';
      await controller.createAccount();

      expect(auth.calls, hasLength(1));
      expect(controller.isNotLoading.value, isTrue);
    });

    test('a name the profile page would refuse is refused before sign-up',
        () async {
      fill();
      controller.nameController.text = 'aarav@example.com';
      await controller.createAccount();
      controller.nameController.text = 'a' * 41;
      await controller.createAccount();

      expect(auth.calls, isEmpty);
      expect(controller.isNotLoading.value, isTrue);

      controller.nameController.text = 'a' * 40;
      await controller.createAccount();
      expect(auth.calls, hasLength(1));
    });
  });

  group('reset password', () {
    test('an empty email sends nothing', () async {
      await controller.resetPassword();
      expect(auth.calls, isEmpty);
      expect(controller.isNotLoading.value, isTrue);
    });

    test('asks for the link once and comes back from loading', () async {
      fill(password: '');
      auth.gate = Completer<void>();
      final first = controller.resetPassword();
      await controller.resetPassword();
      expect(controller.isNotLoading.value, isFalse);

      auth.gate!.complete();
      await first;

      expect(auth.calls, ['forgot:aarav@example.com']);
      expect(controller.isNotLoading.value, isTrue);
    });
  });

  test('closing the controller disposes the three text controllers', () {
    controller.onClose();

    for (final field in [
      controller.nameController,
      controller.emailController,
      controller.passwordController,
    ]) {
      expect(() => field.addListener(() {}), throwsFlutterError);
    }
  });
}
