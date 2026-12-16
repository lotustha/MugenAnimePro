/// The ad-free window earned by watching one rewarded video.
///
/// One video buys 45 minutes with no gates and no ads -- every episode
/// and chapter unlocked (a download still costs its own video; only VIP
/// skips that) -- instead of unlocking a single episode
/// forever. When it expires everything locks again; the window is the
/// entitlement, and nothing is granted permanently by watching an ad.
///
/// Pure so the boundary cases are testable without a clock, a service or a
/// platform: expiry to the millisecond, and a device whose clock has moved.
library;

/// How long one rewarded video buys.
const Duration kAdFreeWindow = Duration(minutes: 45);

/// Whether [until] is still in the future at [now].
///
/// Exactly `until` is expired, not active: a window that ends at 12:45:00 does
/// not include 12:45:00.
bool adFreeWindowActive(DateTime? until, DateTime now) =>
    until != null && now.isBefore(until);

/// When a window granted at [now] should end.
DateTime grantedWindowEnd(DateTime now) => now.add(kAdFreeWindow);

/// What is left of [until] at [now]; `Duration.zero` once it has passed.
Duration adFreeRemaining(DateTime? until, DateTime now) {
  if (until == null) return Duration.zero;
  final left = until.difference(now);
  return left.isNegative ? Duration.zero : left;
}

/// A stored expiry, clamped to something this app could actually have granted.
///
/// The value is written by us, but it is read back from device storage, and a
/// device clock that jumps -- or a file edited by hand -- must not mint a
/// window that never ends. Anything further out than one window from [now] is
/// not a window we granted, so it is treated as absent rather than trusted.
DateTime? sanitizedWindowEnd(DateTime? until, DateTime now) {
  if (until == null) return null;
  if (until.isAfter(now.add(kAdFreeWindow))) return null;
  return until;
}

/// `42:10` -- what a countdown chip shows.
///
/// Minutes and seconds only: the window is always under an hour, and an hours
/// field that reads `00:` for its whole life is noise.
String formatAdFreeRemaining(Duration left) {
  final total = left.isNegative ? Duration.zero : left;
  final minutes = total.inMinutes;
  final seconds = total.inSeconds - minutes * 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}
