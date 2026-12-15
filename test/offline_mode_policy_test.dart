import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_policy.dart';

/// Which home shows, and when it changes: the offline mode rules as values.
void main() {
  group('launch', () {
    test('no internet at launch opens the offline home', () {
      final s = launchState(net: NetReach.down, manual: false);
      expect(s.offline, isTrue);
      expect(barFor(s), OfflineBar.offline);
    });

    test('internet at launch opens the online home', () {
      final s = launchState(net: NetReach.up, manual: false);
      expect(s.offline, isFalse);
      expect(barFor(s), isNull);
    });

    test('an unknown network is not offline', () {
      // A plugin that never answers must not strand the viewer offline.
      expect(launchState(net: NetReach.unknown, manual: false).offline, isFalse);
    });

    test('the manual switch opens the offline home even online', () {
      final s = launchState(net: NetReach.up, manual: true);
      expect(s.offline, isTrue);
      expect(barFor(s), OfflineBar.manual);
    });
  });

  group('losing the network on the home', () {
    test('switches to the offline home', () {
      final online = launchState(net: NetReach.up, manual: false);
      final s = onNetwork(online, NetReach.down);
      expect(s.offline, isTrue);
      expect(s.backOnline, isFalse);
      expect(barFor(s), OfflineBar.offline);
    });

    test('an unknown report changes nothing', () {
      final online = launchState(net: NetReach.up, manual: false);
      expect(onNetwork(online, NetReach.unknown).offline, isFalse);
      final offline = launchState(net: NetReach.down, manual: false);
      expect(onNetwork(offline, NetReach.unknown).offline, isTrue);
    });

    test('losing it again while "Back online" shows cancels the switch', () {
      var s = launchState(net: NetReach.down, manual: false);
      s = onNetwork(s, NetReach.up);
      expect(s.backOnline, isTrue);
      s = onNetwork(s, NetReach.down);
      expect(s.backOnline, isFalse);
      expect(s.offline, isTrue);
      expect(barFor(s), OfflineBar.offline);
    });
  });

  group('coming back online', () {
    test('never switches by itself: it raises "Back online"', () {
      var s = launchState(net: NetReach.down, manual: false);
      s = onNetwork(s, NetReach.up);
      expect(s.offline, isTrue, reason: 'the offline home stays until asked');
      expect(barFor(s), OfflineBar.backOnline);
    });

    test('"Go to home" opens the online home', () {
      var s = onNetwork(launchState(net: NetReach.down, manual: false),
          NetReach.up);
      s = onGoOnline(s);
      expect(s.offline, isFalse);
      expect(s.backOnline, isFalse);
    });

    test('"Go to home" is refused while the network is down', () {
      final s = launchState(net: NetReach.down, manual: false);
      expect(onGoOnline(s), s);
    });

    test('while an episode plays the home is not in view: no switch, ever',
        () {
      var s = onNetwork(launchState(net: NetReach.down, manual: false),
          NetReach.up);
      var ticks = 0;
      for (var i = 0; i < 600; i++) {
        final r = backOnlineTick(s, visibleTicks: ticks, homeInView: false);
        ticks = r.visibleTicks;
        expect(r.switchNow, isFalse);
      }
      expect(s.offline, isTrue);
    });

    test('back on the offline home, it switches after a few seconds', () {
      var s = onNetwork(launchState(net: NetReach.down, manual: false),
          NetReach.up);
      var ticks = 0;
      var switched = 0;
      for (var i = 1; i <= kBackOnlineAutoSwitchTicks; i++) {
        final r = backOnlineTick(s, visibleTicks: ticks, homeInView: true);
        ticks = r.visibleTicks;
        if (r.switchNow) {
          switched = i;
          s = onGoOnline(s);
          break;
        }
      }
      expect(switched, kBackOnlineAutoSwitchTicks);
      expect(s.offline, isFalse);
    });

    test('leaving the home restarts the countdown', () {
      final s = onNetwork(launchState(net: NetReach.down, manual: false),
          NetReach.up);
      var r = backOnlineTick(s, visibleTicks: 0, homeInView: true);
      r = backOnlineTick(s, visibleTicks: r.visibleTicks, homeInView: true);
      r = backOnlineTick(s, visibleTicks: r.visibleTicks, homeInView: true);
      expect(r.visibleTicks, kBackOnlineAutoSwitchTicks - 1);
      // Opens an episode for one tick.
      r = backOnlineTick(s, visibleTicks: r.visibleTicks, homeInView: false);
      expect(r.visibleTicks, 0);
      r = backOnlineTick(s, visibleTicks: r.visibleTicks, homeInView: true);
      expect(r.switchNow, isFalse);
    });

    test('no countdown without "Back online"', () {
      final s = launchState(net: NetReach.down, manual: false);
      final r = backOnlineTick(s, visibleTicks: 10, homeInView: true);
      expect(r.switchNow, isFalse);
      expect(r.visibleTicks, 0);
    });
  });

  group('manual switch', () {
    test('switching on goes offline at once', () {
      final s = onManualSwitch(launchState(net: NetReach.up, manual: false),
          on: true);
      expect(s.offline, isTrue);
      expect(s.manual, isTrue);
    });

    test('the network coming back does not undo it', () {
      var s = launchState(net: NetReach.down, manual: true);
      s = onNetwork(s, NetReach.up);
      expect(s.offline, isTrue);
      expect(s.backOnline, isFalse);
      expect(barFor(s), OfflineBar.manual);
      final r = backOnlineTick(s, visibleTicks: 99, homeInView: true);
      expect(r.switchNow, isFalse);
      expect(onGoOnline(s), s);
    });

    test('switching off online returns to the online home', () {
      var s = launchState(net: NetReach.up, manual: true);
      s = onManualSwitch(s, on: false);
      expect(s.offline, isFalse);
      expect(s.manual, isFalse);
    });

    test('switching off with no network stays offline, automatically', () {
      var s = launchState(net: NetReach.down, manual: true);
      s = onManualSwitch(s, on: false);
      expect(s.offline, isTrue);
      expect(s.manual, isFalse);
      expect(barFor(s), OfflineBar.offline);
    });
  });

  group('probe outcome', () {
    test('no transport is down whatever the probe', () {
      expect(reachOf(transportUp: false, probe: ProbeOutcome.reachable),
          NetReach.down);
    });

    test('only a definite failure is down', () {
      expect(reachOf(transportUp: true, probe: ProbeOutcome.unreachable),
          NetReach.down);
      expect(reachOf(transportUp: true, probe: ProbeOutcome.timedOut),
          NetReach.unknown,
          reason: 'slow is not offline');
      expect(reachOf(transportUp: true, probe: ProbeOutcome.reachable),
          NetReach.up);
      expect(reachOf(transportUp: true, probe: ProbeOutcome.skipped),
          NetReach.up);
    });
  });
}
