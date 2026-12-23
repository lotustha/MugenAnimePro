import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A long-press that only ever claims a ONE-finger hold.
///
/// The stock [LongPressGestureRecognizer] tracks every pointer that lands
/// while it is still possible and, at the deadline, wins the arena for all of
/// them. A two-finger hold that then spreads would lose its pinch to the
/// long-press even if `onLongPress` bails out afterwards. This one rejects
/// itself the moment a second finger goes down, and checks [canAccept] at the
/// deadline BEFORE resolving the arena, so a vetoed hold leaves the pointers
/// to the zoom/scroll recognizers.
class SingleFingerLongPressRecognizer extends LongPressGestureRecognizer {
  SingleFingerLongPressRecognizer({super.debugOwner, this.canAccept});

  /// Asked at the deadline; false rejects instead of accepting.
  bool Function()? canAccept;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (state != GestureRecognizerState.ready) {
      // Another finger: a pinch, not a long-press. Don't track it, and give
      // up on the first one (no-op if the arena is already decided).
      if (state == GestureRecognizerState.possible) {
        resolve(GestureDisposition.rejected);
      }
      return;
    }
    super.addAllowedPointer(event);
  }

  @override
  void didExceedDeadline() {
    final allow = canAccept;
    if (allow != null && !allow()) {
      resolve(GestureDisposition.rejected);
      return;
    }
    super.didExceedDeadline();
  }
}

/// Wraps [child] with a [SingleFingerLongPressRecognizer].
class PageLongPress extends StatelessWidget {
  const PageLongPress({
    super.key,
    required this.onLongPress,
    required this.child,
    this.canAccept,
  });

  final VoidCallback onLongPress;
  final bool Function()? canAccept;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      gestures: {
        SingleFingerLongPressRecognizer:
            GestureRecognizerFactoryWithHandlers<
              SingleFingerLongPressRecognizer
            >(
              () => SingleFingerLongPressRecognizer(debugOwner: this),
              (r) => r
                ..onLongPress = onLongPress
                ..canAccept = canAccept,
            ),
      },
      child: child,
    );
  }
}
