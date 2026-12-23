/// Which home the app shows -- the online one or the offline one built from
/// downloads -- and when it may change its mind.
///
/// Pure Dart: plain values in, the next state out. `OfflineModeService` feeds
/// it the network and the viewer's taps and carries out the answer; the rules
/// themselves are tested in test/offline_mode_policy_test.dart.
///
/// The rules, in one place:
///
/// * Launch: offline home when the viewer switched offline mode on, or when
///   the network is known to be down. An unknown network is NOT down -- a
///   phone whose plugin never answers gets today's online home, not a
///   stranded offline one.
/// * Losing the network switches to the offline home at once. Nothing is
///   interrupted by that: the online home underneath had nothing left to
///   show, and a pushed page (the player, a detail page) stays where it is.
/// * Getting it back never switches by itself. It raises "Back online"
///   ([OfflineModeState.backOnline]); the switch happens on the viewer's tap,
///   or once the offline home itself has been in view for
///   [kBackOnlineAutoSwitchTicks] seconds. A playing episode is a pushed
///   route, so the home is not in view and the episode is never interrupted.
/// * The manual switch outranks the network: while it is on, the offline
///   home stays, whatever the network does.
library;

/// What the app knows about reaching the internet.
enum NetReach {
  /// Nothing reported yet, or the check itself failed. Treated as up.
  unknown,
  up,
  down,
}

class OfflineModeState {
  /// The home shows the offline screen.
  final bool offline;

  /// The viewer switched offline mode on (Settings or Downloads).
  final bool manual;

  final NetReach net;

  /// The offline home is showing, the network is back, and the switch to the
  /// online home is waiting for a tap or for the home to be in view.
  final bool backOnline;

  const OfflineModeState({
    required this.offline,
    required this.manual,
    required this.net,
    required this.backOnline,
  });

  OfflineModeState copyWith({
    bool? offline,
    bool? manual,
    NetReach? net,
    bool? backOnline,
  }) =>
      OfflineModeState(
        offline: offline ?? this.offline,
        manual: manual ?? this.manual,
        net: net ?? this.net,
        backOnline: backOnline ?? this.backOnline,
      );

  @override
  bool operator ==(Object other) =>
      other is OfflineModeState &&
      other.offline == offline &&
      other.manual == manual &&
      other.net == net &&
      other.backOnline == backOnline;

  @override
  int get hashCode => Object.hash(offline, manual, net, backOnline);

  @override
  String toString() => 'OfflineModeState(offline: $offline, manual: $manual, '
      'net: $net, backOnline: $backOnline)';
}

/// The state the app opens in, decided before the home is built so the
/// online home never starts loading (and failing) only to be replaced.
OfflineModeState launchState({required NetReach net, required bool manual}) =>
    OfflineModeState(
      offline: manual || net == NetReach.down,
      manual: manual,
      net: net,
      backOnline: false,
    );

/// A new report about the network.
OfflineModeState onNetwork(OfflineModeState s, NetReach net) {
  switch (net) {
    case NetReach.unknown:
      // Says nothing either way: keep the home that is showing.
      return s.copyWith(net: net);
    case NetReach.down:
      return s.copyWith(net: net, offline: true, backOnline: false);
    case NetReach.up:
      if (!s.offline) return s.copyWith(net: net);
      // The viewer chose offline; the network coming back does not undo it.
      if (s.manual) return s.copyWith(net: net, backOnline: false);
      return s.copyWith(net: net, backOnline: true);
  }
}

/// The manual "Offline mode" switch.
OfflineModeState onManualSwitch(OfflineModeState s, {required bool on}) {
  if (on) return s.copyWith(manual: true, offline: true, backOnline: false);
  // Switched off with no network: the home stays offline, now automatically.
  if (s.net == NetReach.down) {
    return s.copyWith(manual: false, offline: true, backOnline: false);
  }
  return s.copyWith(manual: false, offline: false, backOnline: false);
}

/// "Go to home" tapped, or the auto switch came due. Refused while the
/// network is down or while the manual switch is on: neither is a moment to
/// open the online home.
OfflineModeState onGoOnline(OfflineModeState s) {
  if (!s.offline || s.manual || s.net == NetReach.down) return s;
  return s.copyWith(offline: false, backOnline: false);
}

/// How many one-second ticks the offline home has to be in view, with the
/// network back, before it gives way to the online home by itself.
const int kBackOnlineAutoSwitchTicks = 4;

/// One tick of the "Back online" countdown. [visibleTicks] counts seconds in
/// a row the offline home has been in view; leaving it (opening an episode,
/// the Downloads tab, backgrounding the app) starts the count again, so the
/// viewer always gets the full few seconds of "Back online · Go to home"
/// before anything moves.
({int visibleTicks, bool switchNow}) backOnlineTick(
  OfflineModeState s, {
  required int visibleTicks,
  required bool homeInView,
}) {
  if (!s.backOnline || s.manual || !s.offline) {
    return (visibleTicks: 0, switchNow: false);
  }
  if (!homeInView) return (visibleTicks: 0, switchNow: false);
  final next = visibleTicks + 1;
  return (
    visibleTicks: next,
    switchNow: next >= kBackOnlineAutoSwitchTicks,
  );
}

/// What a reachability probe's outcome means for the decision. Only a
/// definite failure is "down": a probe that ran out of time on a slow
/// connection says the network is slow, not absent, and calling that offline
/// would hide a working home from exactly the viewers on bad data.
///
/// [ProbeOutcome.skipped] (no server address known yet, so nothing to probe)
/// trusts the transport.
enum ProbeOutcome { reachable, unreachable, timedOut, skipped }

NetReach reachOf({required bool transportUp, required ProbeOutcome probe}) {
  if (!transportUp) return NetReach.down;
  switch (probe) {
    case ProbeOutcome.reachable:
    case ProbeOutcome.skipped:
      return NetReach.up;
    case ProbeOutcome.unreachable:
      return NetReach.down;
    case ProbeOutcome.timedOut:
      return NetReach.unknown;
  }
}

/// The thin bar across the top of the offline home.
enum OfflineBar { offline, manual, backOnline }

OfflineBar? barFor(OfflineModeState s) {
  if (!s.offline) return null;
  if (s.manual) return OfflineBar.manual;
  if (s.backOnline) return OfflineBar.backOnline;
  return OfflineBar.offline;
}
