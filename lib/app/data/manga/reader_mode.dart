import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Reader layout.
enum ReaderMode { vertical, pagedLtr, pagedRtl }

/// Parses a stored mode name (`MangaLocal.readerMode` /
/// `MangaLocal.globalReaderMode`); null for anything unknown.
ReaderMode? readerModeFromName(String? name) {
  for (final m in ReaderMode.values) {
    if (m.name == name) return m;
  }
  return null;
}

/// Which mode a title opens in: the viewer's choice for THIS title wins, then
/// their global preference, then [fallback] (horizontal, left to right). The
/// title's type does not pick a mode.
ReaderMode resolveReaderMode({
  ReaderMode? perTitle,
  ReaderMode? global,
  ReaderMode fallback = ReaderMode.pagedLtr,
}) =>
    perTitle ?? global ?? fallback;

/// Keeps the screen on while any reader is open.
///
/// Reference-counted rather than a plain enable/disable pair: moving to the
/// next chapter REPLACES the reader route, and the old route's dispose() runs
/// after the new one's initState() — a plain pair would switch the wakelock
/// off for chapter 2 onward.
class ReaderWakelock {
  static int _holders = 0;

  static void acquire() {
    if (_holders++ == 0) {
      WakelockPlus.enable().catchError((_) {});
    }
  }

  static void release() {
    if (_holders <= 0) return;
    if (--_holders == 0) {
      WakelockPlus.disable().catchError((_) {});
    }
  }
}

/// Counts open readers, for the screen-wide state a reader changes (immersive
/// system UI and the app's screen brightness).
///
/// Same reason as [ReaderWakelock]: on next chapter the new reader opens
/// before the old one closes, so only the LAST reader to close may restore
/// the system UI and brightness. Otherwise chapter 2 onward would read with
/// the status bar back and the brightness reset.
class ReaderScreen {
  static int _open = 0;

  /// Readers open right now.
  static int get openCount => _open;

  static void opened() => _open++;

  /// A reader closed. True when it was the last one, i.e. the caller should
  /// restore the system UI and brightness now.
  static bool closed() {
    if (_open <= 0) return true;
    return --_open == 0;
  }

  /// Tests whose readers never closed leave the count behind.
  @visibleForTesting
  static void reset() => _open = 0;
}
