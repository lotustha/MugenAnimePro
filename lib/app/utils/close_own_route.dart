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

/// [closeOwnRoute] for code that holds its route and no context (a
/// controller, a helper that pushed the route itself): on top it is popped,
/// covered it is taken out from under what covers it, already gone it is
/// left alone. Returns whether there was something to close.
bool closeRoute(Route<dynamic>? route) {
  if (route == null || !route.isActive) return false;
  final nav = route.navigator;
  if (nav == null) return false;
  if (route.isCurrent) {
    nav.pop();
  } else {
    nav.removeRoute(route);
  }
  return true;
}

/// The route on top of [navigator] right now; nothing is popped. A page's
/// controller calls this while the page is first built, when the top route
/// is the page's own, to keep hold of it for [closeRoute].
Route<dynamic>? topRouteOf(NavigatorState? navigator) {
  Route<dynamic>? top;
  navigator?.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// Hands [onRoute] the route this widget sits in, and again whenever that
/// route's standing changes (something is pushed over it, or closed), with
/// [child] left exactly as it is.
///
/// A page that asks `ModalRoute.of(context)` in its own build becomes a
/// dependent of the route and is rebuilt from the root every time a sheet or
/// a dialog opens over it and closes again. Here only this widget is the
/// dependent: its rebuild returns the same [child] instance, which the
/// framework leaves untouched.
class OwnRoute extends StatefulWidget {
  const OwnRoute({super.key, required this.onRoute, required this.child});

  /// Called while the page is being built, so it must not build or open
  /// anything itself.
  final void Function(ModalRoute<dynamic>? route) onRoute;
  final Widget child;

  @override
  State<OwnRoute> createState() => _OwnRouteState();
}

class _OwnRouteState extends State<OwnRoute> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.onRoute(ModalRoute.of(context));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
