import 'package:flutter/widgets.dart';

/// Closes the route that [context] belongs to with [result], and only that
/// route. Returns false when there was nothing left to close.
///
/// `Navigator.pop` closes whatever is on top. A dialog that closes itself
/// from a timer or a late tap may no longer be on top: another dialog was
/// pushed over it in the meantime. `pop` then closes that other dialog with
/// the wrong result type and throws, while this route's caller never hears
/// back (Crashlytics 5b04f7dc, 59acd5e9). So:
/// - on top: pop it, with its normal exit animation;
/// - covered: remove it from under the other route, completing its future
///   with [result] so whatever was being unlocked still unlocks;
/// - already closing or gone: do nothing.
bool closeOwnRoute<T>(BuildContext context, [T? result]) {
  if (!context.mounted) return false;
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return false;
  final nav = route.navigator;
  if (nav == null) return false;
  if (route.isCurrent) {
    nav.pop<T>(result);
  } else {
    nav.removeRoute(route, result);
  }
  return true;
}
