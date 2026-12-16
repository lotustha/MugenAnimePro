import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/account_deletion.dart';

/// Settings -> Delete Account: a fresh ID token first, the backend `/delete`
/// with it, and only after the backend succeeds the Firebase account.

class _RecentLogin implements Exception {}

class _Run {
  _Run({
    this.signedIn = true,
    this.authAge = const Duration(minutes: 1),
    this.reauthOk = true,
    this.backend = const BackendDeleteResult(true, 'Account permanently deleted.'),
    this.firebaseErrors = const [],
    this.tokenThrows = false,
  });

  final bool signedIn;
  final Duration authAge;
  final bool reauthOk;
  final BackendDeleteResult backend;
  final bool tokenThrows;

  /// Thrown by successive `user.delete()` calls, in order.
  final List<Object> firebaseErrors;

  final log = <String>[];
  final now = DateTime.utc(2026, 12, 16, 12);
  var _tokens = 0;
  var _reauthed = false;
  late final _errors = [...firebaseErrors];

  Future<AccountDeletionOutcome> go() => runAccountDeletion(
        signedIn: signedIn,
        now: () => now,
        freshIdToken: () async {
          if (tokenThrows) {
            log.add('token!');
            throw Exception('network');
          }
          _tokens++;
          log.add('token$_tokens');
          return FreshIdToken('t$_tokens',
              authTime: _reauthed ? now : now.subtract(authAge));
        },
        reauthenticate: () async {
          log.add('reauth');
          _reauthed = reauthOk;
          return reauthOk;
        },
        deleteOnBackend: (token) async {
          log.add('backend:$token');
          return backend;
        },
        deleteFirebaseUser: () async {
          log.add('firebase');
          if (_errors.isNotEmpty) throw _errors.removeAt(0);
        },
        isRecentLoginError: (e) => e is _RecentLogin,
      );
}

void main() {
  test('order: fresh token, then the backend with it, then Firebase', () async {
    final r = _Run();
    final out = await r.go();
    expect(out.status, AccountDeletionStatus.deleted);
    expect(out.message, 'Account permanently deleted.');
    expect(r.log, ['token1', 'backend:t1', 'firebase']);
    expect(out.backendDataGone, isTrue);
  });

  test('backend failure: the Firebase account is NOT deleted', () async {
    final r = _Run(backend: const BackendDeleteResult(false, 'Unauthorized'));
    final out = await r.go();
    expect(out.status, AccountDeletionStatus.backendFailed);
    expect(out.message, 'Unauthorized');
    expect(r.log, ['token1', 'backend:t1']);
    expect(out.backendDataGone, isFalse,
        reason: 'the device data and session stay');
  });

  test('no token: nothing is deleted anywhere', () async {
    final r = _Run(tokenThrows: true);
    final out = await r.go();
    expect(out.status, AccountDeletionStatus.tokenFailed);
    expect(r.log, ['token!']);
  });

  test('not signed in: nothing is asked', () async {
    final r = _Run(signedIn: false);
    expect((await r.go()).status, AccountDeletionStatus.notSignedIn);
    expect(r.log, isEmpty);
  });

  group('re-auth', () {
    test('a stale sign-in is renewed BEFORE anything is deleted, and the '
        'backend gets the token from after the re-sign-in', () async {
      final r = _Run(authAge: const Duration(hours: 3));
      final out = await r.go();
      expect(out.status, AccountDeletionStatus.deleted);
      expect(r.log, ['token1', 'reauth', 'token2', 'backend:t2', 'firebase']);
    });

    test('a stale sign-in that cannot be renewed deletes nothing', () async {
      final r = _Run(authAge: const Duration(hours: 3), reauthOk: false);
      final out = await r.go();
      expect(out.status, AccountDeletionStatus.reauthRequired);
      expect(r.log, ['token1', 'reauth']);
    });

    test('requires-recent-login at the end: one Google re-sign-in, one retry',
        () async {
      final r = _Run(firebaseErrors: [_RecentLogin()]);
      final out = await r.go();
      expect(out.status, AccountDeletionStatus.deleted);
      expect(r.log, ['token1', 'backend:t1', 'firebase', 'reauth', 'firebase']);
    });

    test('requires-recent-login and no re-sign-in: data gone, sign-in kept, '
        'said so', () async {
      final r = _Run(firebaseErrors: [_RecentLogin()], reauthOk: false);
      final out = await r.go();
      expect(out.status, AccountDeletionStatus.signInNotDeleted);
      expect(out.backendDataGone, isTrue);
      expect(r.log, ['token1', 'backend:t1', 'firebase', 'reauth']);
    });

    test('any other Firebase error after the backend is reported', () async {
      final r = _Run(firebaseErrors: [StateError('boom')]);
      final out = await r.go();
      expect(out.status, AccountDeletionStatus.signInNotDeleted);
      expect(r.log, ['token1', 'backend:t1', 'firebase']);
    });
  });

  group('backendDeleteResultFrom', () {
    test('success body on 200', () {
      final r = backendDeleteResultFrom(
          200, {'status': 'success', 'message': 'Account permanently deleted.'});
      expect(r.ok, isTrue);
      expect(r.message, 'Account permanently deleted.');
    });

    test('an error body on 200 is a failure with its message', () {
      final r = backendDeleteResultFrom(
          200, {'status': 'error', 'message': 'UID is required'});
      expect(r.ok, isFalse);
      expect(r.message, 'UID is required');
    });

    test('401/403 (token check enforced) is a failure that says why', () {
      expect(backendDeleteResultFrom(401, 'nope').ok, isFalse);
      expect(backendDeleteResultFrom(403, null).message,
          contains('could not confirm'));
      expect(
          backendDeleteResultFrom(403, {'error': 'Token uid mismatch'}).message,
          'Token uid mismatch');
    });

    test('a 5xx or an odd body is a failure', () {
      expect(backendDeleteResultFrom(500, {'status': 'success'}).ok, isFalse);
      expect(backendDeleteResultFrom(200, 'ok').ok, isFalse);
    });
  });
}
