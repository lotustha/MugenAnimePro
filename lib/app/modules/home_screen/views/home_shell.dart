import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';

import 'home_screen_view.dart';
import 'offline_home_view.dart';

/// The `HOME_SCREEN` route: the online home or the offline one, as
/// [OfflineModeService] says.
///
/// The online home ([HomeScreenView]) is not built until it is first shown.
/// Opened with no internet it never starts at all -- no requests, no error
/// states, no notification or message replays (those run in its
/// `initState`). Once built it is kept, hidden, while offline: the way back
/// is instant and the viewer finds it as they left it.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final OfflineModeService? _mode = OfflineModeService.maybe;

  bool _onlineBuilt = false;

  /// Built once and reused, so switching between the homes does not rebuild
  /// the online one (its tabs keep their scroll and loaded content).
  static const Widget _online = HomeScreenView();

  @override
  Widget build(BuildContext context) {
    final mode = _mode;
    if (mode == null) return _online;
    return Obx(() {
      final offline = mode.state.value.offline;
      if (!offline) _onlineBuilt = true;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (_onlineBuilt)
            Offstage(
              key: const ValueKey('online-home'),
              offstage: offline,
              // Its animations stop while it is hidden.
              child: TickerMode(enabled: !offline, child: _online),
            ),
          if (offline)
            OfflineHome(key: const ValueKey('offline-home'), mode: mode),
        ],
      );
    });
  }
}
