import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_policy.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// Whether [results] -- what connectivity_plus reports -- include a
/// connected transport. Wi-Fi, mobile, ethernet, a VPN, Bluetooth, anything
/// but `none`: the question here is "could a request leave the phone", not
/// what it would cost.
bool transportUpOf(Iterable<ConnectivityResult> results) =>
    results.any((r) => r != ConnectivityResult.none);

/// Watches the network and the "Offline mode" switch, and keeps
/// [state] -- which home the app shows -- in line with them. The rules are in
/// offline_mode_policy.dart; this class only gathers the facts and runs the
/// timers.
///
/// Permanent (InitialBinding), so the launch check starts while the splash is
/// still drawing and its answer is in before the home is built: the online
/// home never starts loading only to be swapped out.
class OfflineModeService extends GetxService with WidgetsBindingObserver {
  static const _manualKey = 'offline_mode_manual';

  /// A drop shorter than this is a handover (Wi-Fi to mobile data, a lift),
  /// not an outage: the home is not swapped for it.
  static const lossGrace = Duration(seconds: 2);

  /// While offline with a transport up (Wi-Fi with no internet behind it, or
  /// a probe that timed out), how often to look again.
  static const recheckEvery = Duration(seconds: 10);

  /// One reachability probe, DNS and TCP connect together.
  static const probeBudget = Duration(milliseconds: 2500);

  final state = const OfflineModeState(
    offline: false,
    manual: false,
    net: NetReach.unknown,
    backOnline: false,
  ).obs;

  /// The offline home's tab: [tabDownloads], [tabManga] or [tabStorage].
  /// Kept here, not in the view, because "the offline home is in view" --
  /// which starts the back-online switch -- depends on it.
  final offlineTab = tabDownloads.obs;

  static const int tabDownloads = 0;
  static const int tabManga = 1;
  static const int tabStorage = 2;

  /// Completes once the launch decision is made. Never throws.
  late final Future<void> ready;

  final _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _transportUp = true;
  Timer? _lossTimer;
  Timer? _recheckTimer;
  Timer? _backOnlineTicker;
  int _visibleTicks = 0;
  bool _probing = false;
  AppLifecycleState? _lifecycle = AppLifecycleState.resumed;

  /// Run when the network comes back after being down -- pending syncs.
  final _onReconnect = <void Function()>[];

  static OfflineModeService? get maybe =>
      Get.isRegistered<OfflineModeService>()
          ? Get.find<OfflineModeService>()
          : null;

  /// The home is showing the offline screen. False when the service is not
  /// registered (tests, or a build without it): the app behaves as before.
  static bool get shellOffline => maybe?.state.value.offline ?? false;

  /// The network is known to be down -- not merely the offline mode switch.
  static bool get noNetwork => maybe?.state.value.net == NetReach.down;

  /// The one notice for "that needs the internet". Never an error screen.
  static void needsInternet([String? what]) {
    AppNotice.show(
      title: 'Needs internet',
      message: what ?? 'Connect to the internet to do this.',
      icon: Icons.wifi_off_rounded,
    );
  }

  void addReconnectListener(void Function() f) => _onReconnect.add(f);

  bool get _manualSaved {
    try {
      return GetStorage().read(_manualKey) == true;
    } catch (_) {
      return false;
    }
  }

  @override
  void onInit() {
    super.onInit();
    state.value = state.value.copyWith(manual: _manualSaved);
    WidgetsBinding.instance.addObserver(this);
    ready = _decideAtLaunch();
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _lossTimer?.cancel();
    _recheckTimer?.cancel();
    _backOnlineTicker?.cancel();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    // Coming back to the app is when a missed connectivity report matters:
    // look again rather than trust the last one.
    if (state == AppLifecycleState.resumed && this.state.value.offline) {
      unawaited(_recheck());
    }
  }

  // ------------------------------------------------------------- launch

  Future<void> _decideAtLaunch() async {
    try {
      _sub = _connectivity.onConnectivityChanged.listen(
        _onTransport,
        onError: (Object e, StackTrace s) =>
            recordNonFatal(e, s, what: 'Offline mode: connectivity stream'),
      );
    } catch (e, s) {
      recordNonFatal(e, s, what: 'Offline mode: subscribing to connectivity');
    }
    NetReach net;
    try {
      final transport = await _transportNow();
      net = transport == null
          ? NetReach.unknown
          : reachOf(
              transportUp: transport,
              probe: transport ? await probe() : ProbeOutcome.skipped);
    } catch (_) {
      net = NetReach.unknown;
    }
    _apply(launchState(net: net, manual: state.value.manual));
  }

  /// True/false from the plugin, null when it could not say.
  Future<bool?> _transportNow() async {
    try {
      final results = await _connectivity
          .checkConnectivity()
          .timeout(const Duration(milliseconds: 1500));
      final up = transportUpOf(results);
      _transportUp = up;
      return up;
    } catch (_) {
      return null;
    }
  }

  /// Can the app's own server be reached? DNS, then a TCP connect, inside
  /// [probeBudget]. Only a definite failure is [ProbeOutcome.unreachable].
  Future<ProbeOutcome> probe() async {
    final target = _apiTarget();
    if (target == null) return ProbeOutcome.skipped;
    final clock = Stopwatch()..start();
    try {
      final addresses =
          await InternetAddress.lookup(target.host).timeout(probeBudget);
      if (addresses.isEmpty) return ProbeOutcome.unreachable;
      final left = probeBudget - clock.elapsed;
      if (left <= Duration.zero) return ProbeOutcome.timedOut;
      final socket =
          await Socket.connect(addresses.first, target.port, timeout: left);
      socket.destroy();
      return ProbeOutcome.reachable;
    } on TimeoutException {
      return ProbeOutcome.timedOut;
    } on SocketException catch (e) {
      // Socket.connect reports its own timeout as a SocketException.
      final msg = e.message.toLowerCase();
      if (msg.contains('timed out') || msg.contains('timeout')) {
        return ProbeOutcome.timedOut;
      }
      return ProbeOutcome.unreachable;
    } catch (_) {
      return ProbeOutcome.timedOut;
    }
  }

  ({String host, int port})? _apiTarget() {
    try {
      final config = GetStorage().read('serverConfig');
      if (config is! Map) return null;
      final raw = config['hindiAnimeApi'];
      if (raw is! String || raw.trim().isEmpty) return null;
      final uri = Uri.tryParse(raw.trim());
      if (uri == null || uri.host.isEmpty) return null;
      final port = uri.hasPort ? uri.port : (uri.scheme == 'http' ? 80 : 443);
      return (host: uri.host, port: port);
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------- network

  void _onTransport(List<ConnectivityResult> results) {
    final up = transportUpOf(results);
    _transportUp = up;
    if (!up) {
      // Confirm after the grace period; a handover reports none briefly.
      _lossTimer ??= Timer(lossGrace, () async {
        _lossTimer = null;
        final still = await _transportNow();
        if (still == false) _apply(onNetwork(state.value, NetReach.down));
      });
      _syncTimers();
      return;
    }
    _lossTimer?.cancel();
    _lossTimer = null;
    _syncTimers();
    if (state.value.offline) unawaited(_recheck());
  }

  /// Looks again while offline: transport, then the server.
  Future<void> _recheck() async {
    if (_probing) return;
    _probing = true;
    try {
      final transport = await _transportNow();
      if (transport == null) return;
      final net = reachOf(
          transportUp: transport,
          probe: transport ? await probe() : ProbeOutcome.skipped);
      _apply(onNetwork(state.value, net));
    } finally {
      _probing = false;
    }
  }

  /// "Retry" on the offline status. Returns true when the online home is
  /// back.
  ///
  /// Asked for by the viewer, so a probe that merely timed out on a working
  /// transport counts as online here: they would rather try the online home
  /// than be told they are offline when the phone says otherwise.
  Future<bool> retry() async {
    final transport = await _transportNow();
    if (transport == false) {
      _apply(onNetwork(state.value, NetReach.down));
      return false;
    }
    final outcome = transport == true ? await probe() : ProbeOutcome.skipped;
    if (outcome == ProbeOutcome.unreachable) {
      _apply(onNetwork(state.value, NetReach.down));
      return false;
    }
    _apply(onGoOnline(onNetwork(state.value, NetReach.up)));
    return !state.value.offline;
  }

  /// "Go to home" on the back-online status.
  void goOnline() => _apply(onGoOnline(state.value));

  /// The "Offline mode" switch in Settings, Downloads and the offline
  /// home's Storage tab.
  Future<void> setManual(bool on) async {
    if (on) offlineTab.value = tabDownloads;
    _apply(onManualSwitch(state.value, on: on));
    try {
      await GetStorage().write(_manualKey, on);
    } catch (_) {}
    // Switched off while the network state is stale: look again.
    if (!on && !_transportUp) unawaited(_recheck());
  }

  // ------------------------------------------------------------- apply

  void _apply(OfflineModeState next) {
    final prev = state.value;
    if (next == prev) return;
    if (!prev.offline && next.offline) offlineTab.value = tabDownloads;
    state.value = next;
    if (prev.net == NetReach.down && next.net == NetReach.up) {
      for (final f in [..._onReconnect]) {
        try {
          f();
        } catch (e, s) {
          recordNonFatal(e, s, what: 'Offline mode: reconnect listener');
        }
      }
    }
    _syncTimers();
  }

  void _syncTimers() {
    final s = state.value;
    // Offline on a transport that is up: the server may come back without
    // any connectivity event to say so.
    final wantRecheck = s.offline && !s.manual && !s.backOnline && _transportUp;
    if (wantRecheck) {
      _recheckTimer ??=
          Timer.periodic(recheckEvery, (_) => unawaited(_recheck()));
    } else {
      _recheckTimer?.cancel();
      _recheckTimer = null;
    }
    if (s.backOnline && !s.manual) {
      _backOnlineTicker ??=
          Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } else {
      _backOnlineTicker?.cancel();
      _backOnlineTicker = null;
      _visibleTicks = 0;
    }
  }

  void _tick() {
    final r = backOnlineTick(state.value,
        visibleTicks: _visibleTicks, homeInView: _homeInView());
    _visibleTicks = r.visibleTicks;
    if (r.switchNow) goOnline();
  }

  /// The offline home's downloads list (either of its first two tabs), on
  /// top, with the app in front. A playing episode or an open manga chapter
  /// is a pushed route, so this is false the whole time it is open.
  bool _homeInView() {
    if (_lifecycle != AppLifecycleState.resumed) return false;
    if (offlineTab.value == tabStorage) return false;
    try {
      return Get.currentRoute == Routes.HOME_SCREEN;
    } catch (_) {
      return false;
    }
  }
}
