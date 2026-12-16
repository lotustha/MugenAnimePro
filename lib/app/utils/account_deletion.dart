/// The order of Settings -> Delete Account, with no Firebase, no Dio and no
/// GetX, so it is tested on its own (test/account_deletion_test.dart).
///
/// The backend's `/delete` verifies a Firebase ID token (the
/// `Authorization: Bearer <token>` header; its uid must be the uid being deleted). A token is only
/// good while its account exists, so the order is:
///
///   1. a fresh ID token (`getIdToken(true)`), and with it the time of the
///      last sign-in. Firebase refuses to delete an account whose sign-in is
///      older than about five minutes (`requires-recent-login`), so a stale
///      sign-in is renewed (Google re-sign-in) HERE, before anything is
///      deleted, and the token is fetched again;
///   2. the backend `/delete` with that token. If it fails, nothing else
///      happens: the Firebase account stays, so the user can simply retry;
///   3. only then the Firebase account. `requires-recent-login` there (the
///      check in step 1 is an estimate) still gets one Google re-sign-in and
///      one retry, as before.
library;

/// A fresh ID token and when its account last signed in (`auth_time`).
class FreshIdToken {
  const FreshIdToken(this.token, {this.authTime});
  final String token;
  final DateTime? authTime;
}

/// The backend's answer to `/delete`.
class BackendDeleteResult {
  const BackendDeleteResult(this.ok, [this.message]);
  final bool ok;

  /// The server's message (shown on success), or why it failed.
  final String? message;
}

enum AccountDeletionStatus {
  /// The backend data and the Firebase account are both gone.
  deleted,

  /// No signed-in user.
  notSignedIn,

  /// The sign-in is too old and could not be renewed (an email account, or a
  /// cancelled Google sign-in). Nothing was deleted.
  reauthRequired,

  /// No fresh ID token (no network, a disabled account). Nothing was deleted.
  tokenFailed,

  /// The backend refused or could not be reached. Nothing was deleted.
  backendFailed,

  /// The backend data is gone but Firebase would not delete the sign-in.
  /// Signing in again and repeating finishes it (the backend delete is safe
  /// to repeat).
  signInNotDeleted,
}

class AccountDeletionOutcome {
  const AccountDeletionOutcome(this.status, [this.message]);
  final AccountDeletionStatus status;
  final String? message;

  bool get deleted => status == AccountDeletionStatus.deleted;

  /// The user's data on the server is gone, so the device's copy should go
  /// too and the session end.
  bool get backendDataGone =>
      status == AccountDeletionStatus.deleted ||
      status == AccountDeletionStatus.signInNotDeleted;
}

/// How old a sign-in Firebase still accepts for a delete. Its own limit is
/// about five minutes; a margin keeps a slow backend call inside it.
const Duration kRecentSignIn = Duration(minutes: 4);

/// Runs the deletion in the order above. Every step is passed in:
/// * [signedIn] whether there is a user at all;
/// * [freshIdToken] `getIdTokenResult(true)`; throws when it cannot;
/// * [reauthenticate] the Google re-sign-in; false when it cannot (email
///   accounts) or the user cancelled;
/// * [deleteOnBackend] `/delete` with `Authorization: Bearer <token>`;
/// * [deleteFirebaseUser] `user.delete()`;
/// * [isRecentLoginError] true for Firebase's `requires-recent-login`;
/// * [errorMessage] a readable message for any other Firebase error.
Future<AccountDeletionOutcome> runAccountDeletion({
  required bool signedIn,
  required Future<FreshIdToken> Function() freshIdToken,
  required Future<bool> Function() reauthenticate,
  required Future<BackendDeleteResult> Function(String idToken)
      deleteOnBackend,
  required Future<void> Function() deleteFirebaseUser,
  required bool Function(Object error) isRecentLoginError,
  String? Function(Object error)? errorMessage,
  DateTime Function()? now,
}) async {
  if (!signedIn) {
    return const AccountDeletionOutcome(AccountDeletionStatus.notSignedIn);
  }

  // 1. A fresh token, after renewing a stale sign-in.
  FreshIdToken token;
  try {
    token = await freshIdToken();
    final authTime = token.authTime;
    final clock = (now ?? DateTime.now)();
    if (authTime != null && clock.difference(authTime) > kRecentSignIn) {
      if (!await reauthenticate()) {
        return const AccountDeletionOutcome(
            AccountDeletionStatus.reauthRequired);
      }
      token = await freshIdToken();
    }
  } catch (e) {
    return AccountDeletionOutcome(
        AccountDeletionStatus.tokenFailed, errorMessage?.call(e));
  }

  // 2. The backend, with the token. A failure stops everything.
  BackendDeleteResult backend;
  try {
    backend = await deleteOnBackend(token.token);
  } catch (e) {
    backend = BackendDeleteResult(false, errorMessage?.call(e));
  }
  if (!backend.ok) {
    return AccountDeletionOutcome(
        AccountDeletionStatus.backendFailed, backend.message);
  }

  // 3. Only now the Firebase account, which ends the token's life.
  try {
    try {
      await deleteFirebaseUser();
    } catch (e) {
      if (!isRecentLoginError(e)) rethrow;
      if (!await reauthenticate()) {
        return const AccountDeletionOutcome(
            AccountDeletionStatus.signInNotDeleted);
      }
      await deleteFirebaseUser();
    }
  } catch (e) {
    return AccountDeletionOutcome(
        AccountDeletionStatus.signInNotDeleted, errorMessage?.call(e));
  }
  return AccountDeletionOutcome(AccountDeletionStatus.deleted, backend.message);
}

/// Reads `/delete`'s answer: `{status: success, message}` is a success; any
/// other body or a non-2xx status (401/403 once the token check is enforced)
/// is a failure, with the server's message when it sent one.
BackendDeleteResult backendDeleteResultFrom(int? statusCode, Object? data) {
  final ok2xx = statusCode != null && statusCode >= 200 && statusCode < 300;
  String? message;
  if (data is Map) {
    final m = data['message'] ?? data['error'];
    if (m is String && m.trim().isNotEmpty) message = m.trim();
    if (ok2xx && data['status'] == 'success') {
      return BackendDeleteResult(true, message);
    }
  }
  if (statusCode == 401 || statusCode == 403) {
    message ??= 'The server could not confirm it is you. '
        'Sign out, sign in again and retry.';
  }
  return BackendDeleteResult(false, message);
}
