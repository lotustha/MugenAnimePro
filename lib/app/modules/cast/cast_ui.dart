/// Google Cast screens: the cast button, the device picker, the casting card
/// that stands in for the player, the full remote (from the Stitch "Cast
/// Remote" design, in this app's tokens) and the mini controller.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart'
    show kPlaybackSpeeds;
import 'package:suraj_anime/app/modules/watch-anime/playback/player_servers.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

WatchAnimeController? _watchOf(CastService cast) {
  final h = cast.host;
  return h is WatchAnimeController && !h.isClosed ? h : null;
}

// ── Cast button ─────────────────────────────────────────────────────────────

/// The cast icon: hidden until a cast device is on the network, lit while
/// casting. Building it is what starts the Cast SDK.
class CastButton extends StatefulWidget {
  const CastButton({super.key, this.size = 22, this.color = Colors.white});

  final double size;
  final Color color;

  @override
  State<CastButton> createState() => _CastButtonState();
}

class _CastButtonState extends State<CastButton> {
  final _cast = CastService.to;

  @override
  void initState() {
    super.initState();
    unawaited(_cast.start());
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!_cast.available) return const SizedBox.shrink();
      final on = _cast.connected;
      final starting = _cast.starting;
      return SizedBox(
        width: 48,
        height: 48,
        child: IconButton(
          key: const ValueKey('castButton'),
          padding: EdgeInsets.zero,
          tooltip: on
              ? 'Casting to ${_cast.deviceName.value ?? 'TV'}'
              : starting
                  ? 'Connecting to ${_cast.connectingTo.value ?? 'TV'}'
                  : 'Cast',
          icon: starting
              ? CastWaveIcon(size: widget.size, color: KiroTokens.primary)
              : Icon(
                  on ? Icons.cast_connected_rounded : Icons.cast_rounded,
                  color: on ? KiroTokens.primary : widget.color,
                  size: widget.size,
                  shadows: const [
                    Shadow(color: Color(0xCC000000), blurRadius: 4)
                  ],
                ),
          onPressed: () =>
              on ? openCastRemote(context) : showCastDevicePicker(context),
        ),
      );
    });
  }
}

// ── Device picker ───────────────────────────────────────────────────────────

Future<void> showCastDevicePicker(BuildContext context) async {
  final cast = CastService.to;
  unawaited(cast.scan(true));
  final sideways = MediaQuery.of(context).orientation == Orientation.landscape;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: false,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: sideways ? const BoxConstraints(maxWidth: 460) : null,
    builder: (_) => const _DevicePicker(),
  );
  unawaited(cast.scan(false));
}

class _DevicePicker extends StatelessWidget {
  const _DevicePicker();

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return _GlassSheet(
      child: Obx(() {
        final devices = cast.devices.toList();
        final connecting = cast.session.value == CastSessionState.connecting;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.cast_rounded,
                    color: KiroTokens.primary, size: 22),
                const SizedBox(width: KiroTokens.gutterMd),
                Expanded(
                  child: Text(
                    cast.connected ? 'Switch device' : 'Cast to a device',
                    style:
                        KiroText.titleLg.copyWith(color: KiroTokens.onSurface),
                  ),
                ),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: KiroTokens.primary),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Phone and TV must be on the same Wi-Fi. The phone streams '
              'to the TV, so keep it on Wi-Fi while you watch.',
              style:
                  KiroText.bodySm.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            if (devices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text('Looking for TVs and Chromecasts…',
                      style: KiroText.bodyMd
                          .copyWith(color: KiroTokens.onSurfaceVariant)),
                ),
              ),
            for (final d in devices)
              _DeviceRow(
                device: d,
                busy: connecting && cast.deviceName.value == d.name,
                active: cast.connected && cast.deviceName.value == d.name,
                onTap: () async {
                  if (cast.connected && cast.deviceName.value == d.name) {
                    Navigator.of(context).pop();
                    return;
                  }
                  // The sheet closes first: the episode's cast ad (if any)
                  // comes before connecting, never during the session.
                  Navigator.of(context).pop();
                  await cast.connectWhenReady(d);
                },
              ),
            if (cast.connected) ...[
              const SizedBox(height: KiroTokens.gutterSm),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  key: const ValueKey('castStop'),
                  onPressed: () {
                    cast.disconnect();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Stop casting'),
                  style: TextButton.styleFrom(
                    foregroundColor: KiroTokens.error,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ],
        );
      }),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.onTap,
    this.busy = false,
    this.active = false,
  });

  final CastDevice device;
  final VoidCallback onTap;
  final bool busy;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tv = device.description.toLowerCase().contains('tv') ||
        device.name.toLowerCase().contains('tv') ||
        device.name.toLowerCase().contains('bravia');
    return Padding(
      padding: const EdgeInsets.only(bottom: KiroTokens.gutterSm),
      child: Material(
        color: active
            ? KiroTokens.primary.withValues(alpha: 0.14)
            : KiroTokens.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(KiroTokens.radiusLg),
        child: InkWell(
          key: ValueKey('castDevice-${device.name}'),
          borderRadius: BorderRadius.circular(KiroTokens.radiusLg),
          onTap: busy ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Icon(tv ? Icons.tv_rounded : Icons.cast_rounded,
                    color: active
                        ? KiroTokens.primary
                        : KiroTokens.onSurfaceVariant),
                const SizedBox(width: KiroTokens.gutterMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(device.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KiroText.titleMd
                              .copyWith(color: KiroTokens.onSurface)),
                      if (device.description.isNotEmpty)
                        Text(device.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KiroText.bodySm
                                .copyWith(color: KiroTokens.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (busy)
                  const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: KiroTokens.primary))
                else if (active)
                  const Icon(Icons.check_circle_rounded,
                      color: KiroTokens.primary, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Casting card (in the player's place) ───────────────────────────────────

/// What the watch page shows where the video was, while it plays on the TV.
/// What the TV is doing, in a word, for the casting card.
String castStateWord(CastStatus s, {required bool loading}) {
  if (loading || s.player == CastPlayerState.loading) return 'Loading on TV…';
  return switch (s.player) {
    CastPlayerState.buffering => 'Buffering…',
    CastPlayerState.playing => 'Playing',
    CastPlayerState.paused => 'Paused',
    CastPlayerState.idle when s.finished => 'Finished',
    CastPlayerState.idle when s.failed => "Couldn't play",
    _ => 'Ready',
  };
}

/// The cast glyph with its waves lighting up one after another: "looking
/// for the TV". Drawn, not an icon font frame, so it scales and tints.
class CastWaveIcon extends StatefulWidget {
  const CastWaveIcon({super.key, this.size = 24, this.color = Colors.white});

  final double size;
  final Color color;

  @override
  State<CastWaveIcon> createState() => _CastWaveIconState();
}

class _CastWaveIconState extends State<CastWaveIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Connecting',
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) =>
              CustomPaint(painter: _CastWavePainter(_c.value, widget.color)),
        ),
      ),
    );
  }
}

class _CastWavePainter extends CustomPainter {
  _CastWavePainter(this.t, this.color);

  /// 0..1 through one sweep: the dot, then each wave, then a rest.
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 24; // the glyph is laid out on 24 units
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // The screen: a rounded frame open at its bottom-left corner, where the
    // waves come from.
    final frame = Path()
      ..moveTo(2 * u, 8 * u)
      ..lineTo(2 * u, 6 * u)
      ..quadraticBezierTo(2 * u, 4 * u, 4 * u, 4 * u)
      ..lineTo(20 * u, 4 * u)
      ..quadraticBezierTo(22 * u, 4 * u, 22 * u, 6 * u)
      ..lineTo(22 * u, 18 * u)
      ..quadraticBezierTo(22 * u, 20 * u, 20 * u, 20 * u)
      ..lineTo(15 * u, 20 * u);
    canvas.drawPath(frame, stroke..color = color.withValues(alpha: 0.9));

    // Three steps, each lit while the sweep passes it and dim otherwise.
    double lit(int step) {
      final at = t * 4 - step; // 0..1 while this step is the newest
      if (at < 0) return 0.22;
      return (1 - (at - 0.2).clamp(0.0, 1.0) * 0.55).clamp(0.22, 1.0);
    }

    final origin = Offset(2 * u, 20 * u);
    canvas.drawCircle(origin.translate(1 * u, -1 * u), 1.3 * u,
        Paint()..color = color.withValues(alpha: lit(0)));
    for (final (i, r) in [5.0, 9.0].indexed) {
      canvas.drawArc(
          Rect.fromCircle(center: origin, radius: r * u),
          -math.pi / 2,
          math.pi / 2,
          false,
          stroke..color = color.withValues(alpha: lit(i + 1)));
    }
  }

  @override
  bool shouldRepaint(_CastWavePainter old) => old.t != t || old.color != color;
}

/// Stands over the player from the moment a TV is picked until it answers:
/// the phone's video is already paused, and this says what is happening
/// (getting ready, then connecting), with a way out.
class CastConnectingCard extends StatelessWidget {
  const CastConnectingCard({super.key, this.poster = ''});

  /// The anime's poster, blurred behind the status; none when empty.
  final String poster;

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return Obx(() {
      final name = cast.connectingTo.value ?? cast.deviceName.value ?? 'TV';
      final connecting = cast.session.value == CastSessionState.connecting;
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          if (poster.isNotEmpty)
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: CachedNetworkImage(
                  imageUrl: poster,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const SizedBox.shrink()),
            ),
          const ColoredBox(color: Color(0xCC000000)),
          // Taps stop here: the player underneath is not to be driven while
          // it is being handed to the TV.
          const AbsorbPointer(child: SizedBox.expand()),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CastWaveIcon(size: 44, color: KiroTokens.primary),
                  const SizedBox(height: 12),
                  _Swap(
                    child: Text(
                      connecting
                          ? 'Connecting to $name…'
                          : 'Getting ready to cast to $name…',
                      key: ValueKey(connecting),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.titleMd.copyWith(color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'The video is paused here and carries on on the TV.',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.bodySm.copyWith(color: Colors.white70),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    key: const ValueKey('castConnectCancel'),
                    onPressed: cast.cancelConnect,
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}

class CastingCard extends StatelessWidget {
  const CastingCard({super.key, required this.controller});

  final WatchAnimeController controller;

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return Obx(() {
      final m = cast.media.value;
      final s = cast.status.value;
      final poster = m?.poster ?? controller.shortAnimeDetail.imageUrl;
      final busy = cast.loading.value ||
          s.player == CastPlayerState.buffering ||
          s.player == CastPlayerState.loading;
      final dur = s.duration.inMilliseconds;
      final progress =
          dur > 0 ? (s.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
      return GestureDetector(
        onTap: () => openCastRemote(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (poster.isNotEmpty)
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: CachedNetworkImage(
                    imageUrl: poster,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const SizedBox.shrink()),
              ),
            const ColoredBox(color: Color(0xB3000000)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 40,
                        height: 40,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: 'Back',
                          onPressed: () => Navigator.maybePop(context),
                          icon: const Icon(Icons.arrow_back,
                              color: Colors.white, size: 22),
                        ),
                      ),
                      const Spacer(),
                      const CastButton(),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      const Icon(Icons.cast_connected_rounded,
                          color: KiroTokens.primary, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Casting to ${cast.deviceName.value ?? 'TV'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KiroText.labelLg
                              .copyWith(color: KiroTokens.primary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    m?.episodeLabel.isNotEmpty == true
                        ? m!.episodeLabel
                        : controller.mainAnime.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.titleLg.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _RoundIcon(
                        icon: busy
                            ? null
                            : s.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                        onTap: busy ? null : cast.togglePlay,
                        label: s.playing ? 'Pause' : 'Play',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 3,
                                backgroundColor: const Color(0x33FFFFFF),
                                color: KiroTokens.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${castStateWord(s, loading: cast.loading.value)}'
                              ' · ${castClock(s.position)} / '
                              '${castClock(s.duration)}',
                              key: const ValueKey('castCardStatus'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KiroText.labelSm
                                  .copyWith(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('castOpenRemote'),
                        onPressed: () => openCastRemote(context),
                        child: const Text('Remote'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon(
      {super.key,
      required this.icon,
      required this.onTap,
      required this.label,
      this.size = 44});

  final IconData? icon;
  final VoidCallback? onTap;
  final String label;
  final double size;
  static const filled = true;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: filled ? KiroTokens.primaryContainer : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, a) => ScaleTransition(
                  scale: Tween(begin: 0.6, end: 1.0).animate(
                      CurvedAnimation(parent: a, curve: Curves.easeOutBack)),
                  child: FadeTransition(opacity: a, child: child),
                ),
                child: icon == null
                    ? SizedBox(
                        key: const ValueKey('busy'),
                        width: size * 0.42,
                        height: size * 0.42,
                        child: const CircularProgressIndicator(
                            strokeWidth: 2.2, color: Colors.white))
                    : Icon(icon,
                        key: ValueKey(icon),
                        color: filled
                            ? KiroTokens.onPrimaryContainer
                            : KiroTokens.onSurface,
                        size: size * 0.55),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Remote ──────────────────────────────────────────────────────────────────

Future<void> openCastRemote(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: '/cast-remote'),
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, __, ___) => const CastRemoteView(),
      transitionsBuilder: (_, a, __, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 0.06), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: FadeTransition(opacity: a, child: child),
      ),
    ),
  );
}

class CastRemoteView extends StatefulWidget {
  const CastRemoteView({super.key});

  @override
  State<CastRemoteView> createState() => _CastRemoteViewState();
}

class _CastRemoteViewState extends State<CastRemoteView> {
  final cast = CastService.to;
  double? _dragValue;
  double? _volumeDrag;
  late final Worker _ended;

  @override
  void initState() {
    super.initState();
    // The session ended (from here, the TV's own remote or the
    // notification): nothing left to control.
    _ended = ever<CastSessionState>(cast.session, (s) {
      if (s == CastSessionState.none && mounted) _leave();
    });
  }

  /// Takes this page, and only this page, off the stack (with any sheet it
  /// opened). `maybePop` is not it: that pops whatever is on top, and it
  /// does nothing at all when another route is pushed in the same turn, so
  /// "Open episode" left the remote under the episode, and Back from there
  /// landed on a remote with nothing to control.
  void _leave() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final nav = Navigator.of(context);
    if (!route.isCurrent) {
      nav.popUntil((r) => r == route || r is PageRoute);
    }
    if (route.isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(route);
    }
  }

  @override
  void dispose() {
    _ended.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KiroTokens.surface,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              KiroTokens.surfaceVariant.withValues(alpha: 0.30),
              KiroTokens.surface,
              KiroTokens.surfaceContainerLowest,
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        child: SafeArea(
          // Fills the screen: the room left over is shared out evenly between
          // the sections (no empty band at the bottom); a short screen
          // scrolls instead. The LayoutBuilder sits outside the Obx: inside,
          // its builder would read the state after Obx's build, and GetX
          // throws when an Obx reads nothing while it builds.
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(KiroTokens.pageMargin, 0,
                  KiroTokens.pageMargin, KiroTokens.gutterLg),
              // As tall as the screen (never shorter than the content needs
              // on a small one); no intrinsic sizing, which the scrolling
              // server row cannot answer.
              child: SizedBox(
                height: math.max(
                    box.maxHeight - KiroTokens.gutterLg, _kRemoteMinHeight),
                child: Obx(() {
                  final watch = _watchOf(cast);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Enter(index: 0, child: _header(context)),
                      const _Gap(),
                      _Enter(index: 1, child: _nowPlaying(watch)),
                      const _Gap(),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        child: _upNext(watch),
                      ),
                      _Enter(index: 2, child: _transport(watch)),
                      const _Gap(),
                      if (watch != null) ...[
                        _Enter(index: 3, child: _servers(watch)),
                        const _Gap(),
                      ],
                      if (watch == null && cast.media.value != null) ...[
                        _Enter(index: 3, child: _openEpisode(context)),
                        const _Gap(),
                      ],
                      _Enter(index: 4, child: _dock(context, watch)),
                      const _Gap(),
                      _Enter(index: 5, child: _tuning(watch)),
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final live = cast.connected;
    return Row(
      children: [
        IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.keyboard_arrow_down_rounded,
              color: KiroTokens.onSurface, size: 30),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
            onTap: () => showCastDevicePicker(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _LiveDot(live: live),
                      const SizedBox(width: 6),
                      Text(live ? 'CASTING TO' : 'CONNECTING',
                          style: KiroText.labelSm.copyWith(
                              color: KiroTokens.onSurfaceVariant,
                              letterSpacing: 1.2)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(cast.deviceName.value ?? 'TV',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: KiroText.titleMd
                                .copyWith(color: KiroTokens.onSurface)),
                      ),
                      const Icon(Icons.expand_more_rounded,
                          color: KiroTokens.onSurfaceVariant, size: 18),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('castRemoteStop'),
          tooltip: 'Stop casting',
          onPressed: cast.disconnect,
          icon: const Icon(Icons.cast_connected_rounded,
              color: KiroTokens.primary),
        ),
      ],
    );
  }

  /// Opened from Home: servers and episodes live on the episode page, one
  /// tap away; it takes the cast over without reloading it.
  Widget _openEpisode(BuildContext context) {
    final key = cast.media.value?.episodeKey ?? '';
    return _Glass(
      child: Row(
        children: [
          const _SectionLabel(
              icon: Icons.video_library_rounded, text: 'Servers & episodes'),
          const Spacer(),
          FilledButton.icon(
            key: const ValueKey('castOpenEpisode'),
            onPressed: () {
              _leave();
              openCastEpisode(path: key.toSiteRelativePath());
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: const Text('Open episode'),
            style: FilledButton.styleFrom(
              backgroundColor: KiroTokens.primaryContainer,
              foregroundColor: KiroTokens.onPrimaryContainer,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }

  Widget _nowPlaying(WatchAnimeController? watch) {
    final m = cast.media.value;
    final s = cast.status.value;
    final dur = s.duration.inMilliseconds.toDouble();
    final pos = _dragValue ?? s.position.inMilliseconds.toDouble();
    final poster = m?.poster ?? watch?.shortAnimeDetail.imageUrl ?? '';
    final skip = m == null ? null : skipAt(s.position, m.intro, m.outro);
    return _Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(KiroTokens.radiusMd),
                child: SizedBox(
                  width: 56,
                  height: 80,
                  child: poster.isEmpty
                      ? const ColoredBox(color: KiroTokens.surfaceContainerHigh)
                      : CachedNetworkImage(
                          imageUrl: poster,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => const ColoredBox(
                              color: KiroTokens.surfaceContainerHigh)),
                ),
              ),
              const SizedBox(width: KiroTokens.gutterMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m?.series ?? watch?.mainAnime.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.labelMd
                            .copyWith(color: KiroTokens.primary)),
                    const SizedBox(height: 2),
                    _Swap(
                      child: Text(
                          m == null
                              ? 'Nothing playing yet'
                              : (m.episodeLabel.isEmpty
                                  ? m.title
                                  : m.episodeLabel),
                          key: ValueKey(m?.episodeKey ?? ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KiroText.titleMd
                              .copyWith(color: KiroTokens.onSurface)),
                    ),
                    const SizedBox(height: 2),
                    _stateLine(s),
                  ],
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              activeTrackColor: KiroTokens.primary,
              inactiveTrackColor: KiroTokens.surfaceContainerHighest,
              thumbColor: KiroTokens.primary,
            ),
            child: Slider(
              key: const ValueKey('castSeek'),
              min: 0,
              max: dur > 0 ? dur : 1,
              value: dur > 0 ? pos.clamp(0, dur) : 0,
              onChanged: dur > 0 ? (v) => setState(() => _dragValue = v) : null,
              onChangeEnd: (v) {
                setState(() => _dragValue = null);
                cast.seekTo(Duration(milliseconds: v.round()));
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Text(castClock(Duration(milliseconds: pos.round())),
                    style: KiroText.labelSm
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
                const Spacer(),
                _Swap(
                  child: skip == null
                      ? const SizedBox.shrink(key: ValueKey('noSkip'))
                      : _Pill(
                          key: const ValueKey('castSkip'),
                          icon: Icons.fast_forward_rounded,
                          label: skip.kind == SkipKind.intro
                              ? 'Skip intro'
                              : 'Skip outro',
                          onTap: () => cast.seekTo(Duration(seconds: skip.to)),
                        ),
                ),
                if (skip != null) const Spacer(),
                Text(castClock(s.duration),
                    style: KiroText.labelSm
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stateLine(CastStatus s) {
    const v = KiroTokens.onSurfaceVariant;
    final (text, color, icon) =
        cast.loading.value || s.player == CastPlayerState.loading
            ? ('Loading on TV…', v, Icons.downloading_rounded)
            : switch (s.player) {
                CastPlayerState.buffering => (
                    'Buffering…',
                    v,
                    Icons.hourglass_top_rounded
                  ),
                CastPlayerState.playing => (
                    'Playing',
                    KiroTokens.primary,
                    Icons.graphic_eq_rounded
                  ),
                CastPlayerState.paused => ('Paused', v, Icons.pause_rounded),
                CastPlayerState.idle when s.finished => (
                    'Finished',
                    v,
                    Icons.check_circle_outline_rounded
                  ),
                CastPlayerState.idle when s.failed => (
                    "Couldn't play",
                    KiroTokens.error,
                    Icons.error_outline_rounded
                  ),
                _ => ('Ready', v, Icons.tv_rounded),
              };
    return _Swap(
      child: Row(
        key: ValueKey(text),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 5),
          Text(text, style: KiroText.labelMd.copyWith(color: color)),
        ],
      ),
    );
  }

  Widget _upNext(WatchAnimeController? watch) {
    final next = watch?.upNextPrompt.value;
    if (watch == null || next == null) return const SizedBox.shrink();
    final secs = watch.upNextSecondsLeft.value;
    final label = next.episode != null
        ? 'Next: Episode ${next.episode!.order ?? ''}'
        : 'Next: ${next.season?.title ?? 'next season'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: KiroTokens.gutterSm),
      child: _Glass(
        child: Row(
          children: [
            const Icon(Icons.queue_play_next_rounded,
                color: KiroTokens.primary),
            const SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Text(secs == null ? label : '$label in $secs s',
                  style:
                      KiroText.titleMd.copyWith(color: KiroTokens.onSurface)),
            ),
            TextButton.icon(
                onPressed: watch.dismissUpNext,
                icon: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Cancel')),
            FilledButton.icon(
              onPressed: () => watch.playUpNext(next),
              style: FilledButton.styleFrom(
                  backgroundColor: KiroTokens.primaryContainer),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Play'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _transport(WatchAnimeController? watch) {
    final s = cast.status.value;
    final busy = cast.loading.value ||
        s.player == CastPlayerState.loading ||
        s.player == CastPlayerState.buffering;
    final hasPrev = watch?.previousPlayingEpisode.value != null;
    final hasNext = watch?.nextUp != null;
    final volume = _volumeDrag ?? s.volume;
    return _Glass(
      accent: true,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _iconBtn(Icons.skip_previous_rounded, 'Previous episode',
                  hasPrev ? watch!.playPreviousEpisode : null),
              _iconBtn(Icons.replay_10_rounded, 'Back 10 seconds',
                  () => cast.seekBy(const Duration(seconds: -10))),
              _RoundIcon(
                key: const ValueKey('castPlayPause'),
                icon: busy
                    ? null
                    : s.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                label: s.playing ? 'Pause' : 'Play',
                size: 64,
                onTap: busy ? null : cast.togglePlay,
              ),
              _iconBtn(Icons.forward_10_rounded, 'Forward 10 seconds',
                  () => cast.seekBy(const Duration(seconds: 10))),
              _iconBtn(Icons.skip_next_rounded, 'Next episode',
                  hasNext ? watch!.playNextEpisode : null),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Volume down',
                visualDensity: VisualDensity.compact,
                onPressed: () => cast.setVolume(s.volume - 0.05),
                icon: Icon(
                    volume <= 0.01
                        ? Icons.volume_off_rounded
                        : Icons.volume_down_rounded,
                    color: KiroTokens.onSurfaceVariant),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: KiroTokens.onSurface,
                    inactiveTrackColor: KiroTokens.surfaceContainerHighest,
                    thumbColor: KiroTokens.onSurface,
                  ),
                  child: Slider(
                    key: const ValueKey('castVolume'),
                    value: volume.clamp(0.0, 1.0),
                    onChanged: (v) => setState(() => _volumeDrag = v),
                    onChangeEnd: (v) {
                      setState(() => _volumeDrag = null);
                      cast.setVolume(v);
                    },
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Volume up',
                visualDensity: VisualDensity.compact,
                onPressed: () => cast.setVolume(s.volume + 0.05),
                icon: const Icon(Icons.volume_up_rounded,
                    color: KiroTokens.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _iconBtn(IconData icon, String label, VoidCallback? onTap) =>
      IconButton(
        tooltip: label,
        iconSize: 28,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        color: KiroTokens.onSurface,
        disabledColor: KiroTokens.onSurface.withValues(alpha: 0.25),
        icon: Icon(icon),
      );

  Widget _servers(WatchAnimeController watch) {
    final info = watch.currentPlayEpisodeInfo.value;
    final all = playerServerChoices(info);
    if (all.isEmpty) return const SizedBox.shrink();
    final selected = watch.currentSelectedServer.value.id;
    // The row scrolls and lists Sub before Dub: the audio being played
    // comes first, so the server in use is always in view. By the list a
    // server came in, not by its label's first word: a label that names its
    // own audio ("Server 2 Hindi") carries no Sub/Dub prefix.
    final choices = playingGroupFirst(all, selected);
    return _Glass(
      child: Row(
        children: [
          const _SectionLabel(icon: Icons.dns_rounded, text: 'Server'),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final c in choices)
                    Padding(
                      padding:
                          const EdgeInsets.only(right: KiroTokens.gutterSm),
                      child: _ServerChip(
                        label: c.label,
                        selected: c.server.id == selected,
                        castable: serverCastable(c.server),
                        onTap: () => serverCastable(c.server)
                            ? watch.onServerSelected(c.server)
                            : _notice("This server can't be cast",
                                'Pick a highlighted server.'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dock(BuildContext context, WatchAnimeController? watch) {
    final s = cast.status.value;
    final m = cast.media.value;
    final subs = m?.plan.subtitles ?? const [];
    final sub = cast.subtitle.value;
    final hasAudio = (watch != null &&
            offersSubAndDub(watch.currentPlayEpisodeInfo.value)) ||
        cast.audios.isNotEmpty ||
        s.audioTracks.length > 1;
    final q = cast.quality.value;
    return Row(
      children: [
        Expanded(
          child: _DockButton(
            icon: Icons.graphic_eq_rounded,
            label: 'Audio',
            // The track the TV is on when the stream has several (a
            // multi-audio Hindi stream); else the server's Sub/Dub group.
            value: cast.audio.value != null
                ? cast.audio.value!
                : s.audioTracks.length > 1
                    ? (s.audioTracks
                            .firstWhereOrNull((t) => s.active.contains(t.id))
                            ?.label ??
                        'Default')
                    : watch?.currentAudio?.label ?? 'Default',
            enabled: hasAudio,
            onTap: () => _sheet(context, (_) => _AudioSubsPanel(watch: watch)),
          ),
        ),
        const SizedBox(width: KiroTokens.gutterSm),
        Expanded(
          child: _DockButton(
            icon: Icons.closed_caption_rounded,
            label: 'Subtitles',
            value: sub == null || sub >= subs.length
                ? 'Off'
                : (subs[sub].lang.isEmpty ? 'On' : subs[sub].lang),
            enabled: subs.isNotEmpty,
            onTap: () => _sheet(context, (_) => _AudioSubsPanel(watch: watch)),
          ),
        ),
        const SizedBox(width: KiroTokens.gutterSm),
        Expanded(
          child: _DockButton(
            icon: Icons.high_quality_rounded,
            label: 'Quality',
            value: q == null || q >= cast.qualities.length
                ? 'Auto'
                : cast.qualities[q],
            enabled: cast.qualities.isNotEmpty,
            onTap: () => _sheet(context, (_) => const _QualityPanel()),
          ),
        ),
        const SizedBox(width: KiroTokens.gutterSm),
        Expanded(
          child: _DockButton(
            icon: Icons.format_list_numbered_rounded,
            label: 'Episodes',
            value: _episodeValue(watch),
            enabled: watch != null,
            onTap: () => _sheet(context, (_) => _EpisodePanel(watch: watch!)),
          ),
        ),
      ],
    );
  }

  Widget _tuning(WatchAnimeController? watch) {
    final rate = cast.status.value.rate;
    return _Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _SectionLabel(icon: Icons.speed_rounded, text: 'Speed'),
              const SizedBox(width: KiroTokens.gutterMd),
              Expanded(
                child: _SpeedBar(
                  speeds: kPlaybackSpeeds,
                  rate: rate,
                  onPick: cast.setRate,
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: KiroTokens.surfaceContainerHighest),
          _ToggleRow(
            key: const ValueKey('castAutoPlayNext'),
            icon: Icons.playlist_play_rounded,
            title: 'Auto-play next episode',
            subtitle: 'Next one starts on the TV by itself',
            value: cast.autoPlayNext.value,
            onChanged: cast.setAutoPlayNext,
          ),
          if (watch != null) ...[
            _ToggleRow(
              key: const ValueKey('castAutoSkip'),
              icon: Icons.fast_forward_rounded,
              title: 'Auto-skip intro & outro',
              subtitle: 'When the episode has them',
              value: watch.autoSkip.value,
              onChanged: (_) => watch.toggleAutoSkip(),
            ),
          ],
        ],
      ),
    );
  }

  /// `S2 E5` (season only when the show has several and it is a number).
  static String _episodeValue(WatchAnimeController? watch) {
    final order = watch?.currentPlayingEpisode.value?.order;
    if (watch == null || order == null) return '';
    final n = int.tryParse(watch.selectedSeason.value?.season ?? '');
    return watch.seasonList.length > 1 && n != null ? 'S$n E$order' : 'E$order';
  }

  void _notice(String title, String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('$title. $message')),
    );
  }
}

Future<void> _sheet(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // Never under the status bar, however long the list is.
      builder: (c) => ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.76),
        child: _GlassSheet(child: builder(c)),
      ),
    );

/// Audio and subtitles side by side, as streaming apps lay them out: the
/// audio choices in the left column, the subtitle choices in the right,
/// the caption text size beneath both.
class _AudioSubsPanel extends StatelessWidget {
  const _AudioSubsPanel({required this.watch});
  final WatchAnimeController? watch;

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _AudioPanel(watch: watch)),
                  Container(
                    width: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: KiroTokens.onSurface.withValues(alpha: 0.08),
                  ),
                  const Expanded(child: _SubtitlePanel()),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: KiroTokens.gutterMd),
        Obx(() {
          final scale = cast.textScale.value;
          final on = cast.subtitle.value != null;
          return AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: on ? 1 : 0.4,
            child: Row(
              children: [
                const Icon(Icons.format_size_rounded,
                    size: 18, color: KiroTokens.onSurfaceVariant),
                const SizedBox(width: 8),
                Text('Text size',
                    style: KiroText.labelMd
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
                const Spacer(),
                for (final (name, label) in const [
                  ('small', 'Small'),
                  ('medium', 'Medium'),
                  ('large', 'Large'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _Chip(
                      label: label,
                      selected: (scale - castTextScale(name)).abs() < 0.01,
                      onTap: () => cast.setTextScale(castTextScale(name)),
                    ),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _ColumnHead extends StatelessWidget {
  const _ColumnHead(this.text, this.icon);
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 10, bottom: KiroTokens.gutterSm),
        child: Row(
          children: [
            Icon(icon, color: KiroTokens.primary, size: 18),
            const SizedBox(width: 8),
            Text(text,
                style: KiroText.titleMd.copyWith(color: KiroTokens.onSurface)),
          ],
        ),
      );
}

class _AudioPanel extends StatelessWidget {
  const _AudioPanel({required this.watch});
  final WatchAnimeController? watch;

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return Obx(() {
      final w = watch;
      final s = cast.status.value;
      final audio = w?.currentAudio;
      final active = s.active.toSet();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _ColumnHead('Audio', Icons.graphic_eq_rounded),
          if (w != null && offersSubAndDub(w.currentPlayEpisodeInfo.value))
            for (final a in SubDubAudio.values)
              _OptionRow(
                label: '${a.label} (${a.tag})',
                selected: audio == a,
                onTap: () {
                  w.selectAudio(a);
                  Navigator.of(context).pop();
                },
              ),
          if (cast.audios.isNotEmpty) ...[
            const SizedBox(height: KiroTokens.gutterSm),
            Text('Language',
                style: KiroText.labelMd
                    .copyWith(color: KiroTokens.onSurfaceVariant)),
            for (final name in cast.audios)
              _OptionRow(
                label: name,
                selected: cast.audio.value == name,
                onTap: () {
                  unawaited(cast.setAudio(name));
                  Navigator.of(context).pop();
                },
              ),
          ] else if (s.audioTracks.length <= 1 &&
              !(w != null &&
                  offersSubAndDub(w.currentPlayEpisodeInfo.value))) ...[
            _OptionRow(
                label: w?.currentAudio?.label ?? 'Default',
                selected: true,
                onTap: () {}),
          ] else if (s.audioTracks.length > 1) ...[
            const SizedBox(height: KiroTokens.gutterSm),
            Text('Audio track',
                style: KiroText.labelMd
                    .copyWith(color: KiroTokens.onSurfaceVariant)),
            for (final t in s.audioTracks)
              _OptionRow(
                label: t.label,
                selected: active.contains(t.id),
                onTap: () {
                  cast.setAudioTrack(t.id);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ],
      );
    });
  }
}

class _SubtitlePanel extends StatelessWidget {
  const _SubtitlePanel();

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return Obx(() {
      final subs = cast.media.value?.plan.subtitles ?? const [];
      final sel = cast.subtitle.value;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _ColumnHead('Subtitles', Icons.closed_caption_rounded),
          _OptionRow(
              label: 'Off',
              selected: sel == null,
              onTap: () => cast.setSubtitle(null)),
          for (var i = 0; i < subs.length; i++)
            _OptionRow(
              label: subs[i].lang.isEmpty ? 'Subtitles ${i + 1}' : subs[i].lang,
              selected: sel == i,
              onTap: () => cast.setSubtitle(i),
            ),
        ],
      );
    });
  }
}

class _QualityPanel extends StatelessWidget {
  const _QualityPanel();

  @override
  Widget build(BuildContext context) {
    final cast = CastService.to;
    return Obx(() {
      final q = cast.quality.value;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SheetTitle('Quality', icon: Icons.high_quality_rounded),
          _OptionRow(
            label: 'Auto',
            hint: 'Adjusts to your Wi-Fi',
            selected: q == null,
            onTap: () {
              cast.setQuality(null);
              Navigator.of(context).pop();
            },
          ),
          for (var i = 0; i < cast.qualities.length; i++)
            _OptionRow(
              label: cast.qualities[i],
              selected: q == i,
              onTap: () {
                cast.setQuality(i);
                Navigator.of(context).pop();
              },
            ),
        ],
      );
    });
  }
}

class _EpisodePanel extends StatelessWidget {
  const _EpisodePanel({required this.watch});
  final WatchAnimeController watch;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.62),
      child: Obx(() {
        final list = watch.filteredEpisodes.toList();
        final current = watch.currentPlayingEpisode.value;
        final index = list.indexWhere((e) => e.id == current?.id);
        final seasons = watch.seasonList;
        final picked = watch.selectedSeason.value;
        final loading =
            watch.isLoadingEpisodes.value || watch.seasonLoading.value;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetTitle('Episodes',
                icon: Icons.format_list_numbered_rounded),
            // Season selector, as on the watch page: picking one lists its
            // episodes here; tapping an episode casts it.
            if (seasons.length > 1) ...[
              SingleChildScrollView(
                key: const ValueKey('castSeasons'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < seasons.length; i++)
                      Padding(
                        padding:
                            const EdgeInsets.only(right: KiroTokens.gutterSm),
                        child: _Chip(
                          label: seasons[i].title ??
                              seasons[i].season ??
                              'Season ${i + 1}',
                          selected: picked?.season == seasons[i].season,
                          onTap: () => watch.onSeasonSelected(seasons[i]),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: KiroTokens.gutterMd),
            ],
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: KiroTokens.primary)),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  controller: ScrollController(
                      initialScrollOffset: index > 3 ? (index - 2) * 56.0 : 0),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final e = list[i];
                    final title = (e.title ?? '').trim();
                    return _OptionRow(
                      label: 'Episode ${e.order ?? i + 1}',
                      hint:
                          title.isEmpty || title == '${e.order}' ? null : title,
                      selected: e.id == current?.id,
                      watched: e.isWatched,
                      onTap: () {
                        Navigator.of(context).pop();
                        watch.getEpisodeInfo(episode: e);
                      },
                    );
                  },
                ),
              ),
          ],
        );
      }),
    );
  }
}

// ── Mini controller ─────────────────────────────────────────────────────────

class MiniCastBar extends StatefulWidget {
  const MiniCastBar({super.key});

  @override
  State<MiniCastBar> createState() => _MiniCastBarState();
}

class _MiniCastBarState extends State<MiniCastBar> {
  final cast = CastService.to;

  @override
  void initState() {
    super.initState();
    // Continue watching keeps moving while the TV plays with no watch page.
    cast.offPageProgress ??= _saveProgress;
    // After a restart: rejoin the TV, but only if casting was on, and not
    // in the launch frames (the SDK start is not free).
    if (CastService.mayHaveSession) {
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted) unawaited(cast.resumeAfterLaunch());
      });
    }
  }

  static void _saveProgress(String key, Duration at, Duration of) {
    if (of <= Duration.zero || !Get.isRegistered<GlobalSettingsProvider>()) {
      return;
    }
    final g = Get.find<GlobalSettingsProvider>();
    if (g.globalAnimeEpisode.value?.episodeLink != key) return;
    g.globalProgressBar.value =
        (at.inMilliseconds / of.inMilliseconds).clamp(0.0, 1.0);
    g.saveProgressBarSoon();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final Widget bar;
      if (cast.canResume && !cast.connected) {
        bar = _ResumeBar(key: const ValueKey('resume'), cast: cast);
      } else if (!cast.connected) {
        bar = const SizedBox(key: ValueKey('none'), width: double.infinity);
      } else {
        bar = _PlayingBar(key: const ValueKey('playing'), cast: cast);
      }
      return AnimatedSize(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.3), end: Offset.zero)
                  .animate(a),
              child: child,
            ),
          ),
          child: bar,
        ),
      );
    });
  }
}

/// Test seam: where [openCastEpisode] goes once it may.
@visibleForTesting
void Function(List<dynamic> arguments)? openCastEpisodeNavigateOverride;

/// Opens the watch page of the anime last watched (the one on the TV), on
/// [path] if given, else where it was left. There it takes the cast over, or
/// puts the episode back on the TV.
///
/// The title is the stored one, so the 18+ lock is asked here first (see
/// [adultGuard]): a locked title is refused with the way to unlock.
/// [beforeOpen] runs only once the page is going to open (the resume bar
/// arms the reconnect there, so a refusal arms nothing).
Future<void> openCastEpisode({String path = '', VoidCallback? beforeOpen}) async {
  if (!Get.isRegistered<GlobalSettingsProvider>()) return;
  final g = Get.find<GlobalSettingsProvider>();
  final short = g.globalShortAnimeDetail.value;
  final stored = g.globalMainAnime.value;
  if (short == null || stored == null) return;
  final main = await adultGuard(
    path: short.detailUrl,
    anime: stored,
    onUnlocked: () => openCastEpisode(path: path, beforeOpen: beforeOpen),
  );
  if (main == null) return;
  beforeOpen?.call();
  final args = <dynamic>[short, main, if (path.isNotEmpty) path];
  final navigate = openCastEpisodeNavigateOverride;
  if (navigate != null) return navigate(args);
  Get.toNamed(Routes.WATCH_ANIME, arguments: args);
}

class _BarShell extends StatelessWidget {
  const _BarShell({
    required this.poster,
    required this.title,
    required this.subtitle,
    required this.subtitleIcon,
    required this.onTap,
    required this.actions,
    this.progress,
  });

  final String poster;
  final String title;
  final String subtitle;
  final IconData subtitleIcon;
  final VoidCallback onTap;
  final List<Widget> actions;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Material(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(KiroTokens.radiusLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('miniCastBar'),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 4, 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(KiroTokens.radiusSm),
                      child: SizedBox(
                        width: 34,
                        height: 48,
                        child: poster.isEmpty
                            ? const ColoredBox(
                                color: KiroTokens.surfaceContainerHighest,
                                child: Icon(Icons.cast_connected_rounded,
                                    color: KiroTokens.primary, size: 18))
                            : CachedNetworkImage(
                                imageUrl: poster,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    const SizedBox.shrink()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Swap(
                            child: Text(title,
                                key: ValueKey(title),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.titleMd
                                    .copyWith(color: KiroTokens.onSurface)),
                          ),
                          const SizedBox(height: 2),
                          _Swap(
                            child: Row(
                              key: ValueKey(subtitle),
                              children: [
                                Icon(subtitleIcon,
                                    size: 14, color: KiroTokens.primary),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: KiroText.bodySm
                                          .copyWith(color: KiroTokens.primary)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...actions,
                  ],
                ),
              ),
              if (progress != null)
                TweenAnimationBuilder<double>(
                  tween: Tween(end: progress),
                  duration: const Duration(milliseconds: 600),
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: 2,
                    backgroundColor: Colors.transparent,
                    color: KiroTokens.primary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _stopButton(CastService cast) => IconButton(
      tooltip: 'Stop casting',
      onPressed: cast.disconnect,
      icon: const Icon(Icons.close_rounded, color: KiroTokens.onSurfaceVariant),
    );

/// The TV plays (or has finished) what this phone sent it.
class _PlayingBar extends StatelessWidget {
  const _PlayingBar({super.key, required this.cast});
  final CastService cast;

  // Its own Obx: the bar that hosts this one only follows the session, and
  // the episode is not loaded yet when that connects. Without it the bar
  // could keep saying "Connected to ..." with a dead play button while the
  // TV played.
  @override
  Widget build(BuildContext context) => Obx(() => _bar(context));

  Widget _bar(BuildContext context) {
    final m = cast.media.value;
    final s = cast.status.value;
    final last = cast.lastCast.value;
    final dur = s.duration.inMilliseconds;
    final p = dur > 0 ? (s.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
    final device = cast.deviceName.value ?? 'TV';
    final upNext = cast.finishedOffPage.value &&
            !cast.hasHost &&
            last != null &&
            last.nextPath.isNotEmpty
        ? last
        : null;
    return _BarShell(
      poster: m?.poster ?? '',
      title: m == null
          ? 'Connected to $device'
          : (m.episodeLabel.isEmpty
              ? m.title
              : '${m.series} · ${m.episodeLabel}'),
      subtitle: upNext != null
          ? 'Finished · Up next: ${upNext.nextLabel}'
          : 'Casting to $device',
      subtitleIcon: upNext != null
          ? Icons.playlist_play_rounded
          : Icons.cast_connected_rounded,
      progress: m == null ? null : p,
      onTap: () => openCastRemote(context),
      actions: [
        if (upNext != null)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton.icon(
              key: const ValueKey('castUpNextPlay'),
              onPressed: () => openCastEpisode(path: upNext.nextPath),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: Text(upNext.nextLabel),
              style: FilledButton.styleFrom(
                backgroundColor: KiroTokens.primaryContainer,
                foregroundColor: KiroTokens.onPrimaryContainer,
                visualDensity: VisualDensity.compact,
              ),
            ),
          )
        else
          IconButton(
            tooltip: s.playing ? 'Pause' : 'Play',
            onPressed: m == null ? null : cast.togglePlay,
            icon: AnimatedSwitcher(
              duration: _kQuick,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(
                  s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey(s.playing),
                  color: KiroTokens.onSurface),
            ),
          ),
        _stopButton(cast),
      ],
    );
  }
}

/// After a restart while casting: the stream went through this phone and
/// stopped with it. One tap reconnects to that TV and puts it back.
class _ResumeBar extends StatelessWidget {
  const _ResumeBar({super.key, required this.cast});
  final CastService cast;

  @override
  Widget build(BuildContext context) {
    final last = cast.lastCast.value!;
    final dur = last.duration.inMilliseconds;
    return _BarShell(
      poster: last.poster,
      title: last.episodeLabel.isEmpty
          ? last.series
          : '${last.series} · ${last.episodeLabel}',
      subtitle: '${cast.deviceName.value ?? 'TV'} · '
          '${castClock(last.position)}',
      subtitleIcon: Icons.cast_rounded,
      progress:
          dur > 0 ? (last.position.inMilliseconds / dur).clamp(0.0, 1.0) : null,
      onTap: () => _resume(last),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: FilledButton.icon(
            key: const ValueKey('castResume'),
            onPressed: () => _resume(last),
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: const Text('Resume'),
            style: FilledButton.styleFrom(
              backgroundColor: KiroTokens.primaryContainer,
              foregroundColor: KiroTokens.onPrimaryContainer,
              visualDensity: VisualDensity.compact,
              // Narrow: the title and the TV's name need the room.
              padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('castResumeDismiss'),
          tooltip: 'Dismiss',
          onPressed: cast.dismissResume,
          icon: const Icon(Icons.close_rounded,
              color: KiroTokens.onSurfaceVariant),
        ),
      ],
    );
  }

  void _resume(LastCast last) {
    openCastEpisode(path: _pathOf(last), beforeOpen: cast.wantResume);
  }

  static String _pathOf(LastCast c) => c.episodeKey.toSiteRelativePath();
}

// ── Pieces ──────────────────────────────────────────────────────────────────

class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.accent = false});
  final Widget child;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: accent
              ? KiroTokens.primary.withValues(alpha: 0.22)
              : KiroTokens.onSurface.withValues(alpha: 0.06),
        ),
      ),
      child: child,
    );
  }
}

class _GlassSheet extends StatelessWidget {
  const _GlassSheet({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
        decoration: BoxDecoration(
          color: KiroTokens.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
          border:
              Border.all(color: KiroTokens.onSurface.withValues(alpha: 0.06)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: KiroTokens.surfaceVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text, {required this.icon});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: KiroTokens.gutterMd),
        child: Row(
          children: [
            Icon(icon, color: KiroTokens.primary, size: 22),
            const SizedBox(width: 10),
            Text(text,
                style: KiroText.titleLg.copyWith(color: KiroTokens.onSurface)),
          ],
        ),
      );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.hint,
    this.watched = false,
  });

  final String label;
  final String? hint;
  final bool selected;
  final bool watched;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(KiroTokens.radiusMd),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? KiroTokens.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(KiroTokens.radiusMd),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label,
                      style: KiroText.titleMd.copyWith(
                          color: selected
                              ? KiroTokens.primary
                              : watched
                                  ? KiroTokens.onSurfaceVariant
                                  : KiroTokens.onSurface)),
                  if (hint != null)
                    Text(hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.bodySm
                            .copyWith(color: KiroTokens.onSurfaceVariant)),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_rounded,
                  color: KiroTokens.primary, size: 20)
            else if (watched)
              const Icon(Icons.visibility_rounded,
                  color: KiroTokens.onSurfaceVariant, size: 16),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(
      {required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _AnimatedPill(
      color: selected
          ? KiroTokens.primaryContainer
          : KiroTokens.surfaceContainerHigh,
      onTap: onTap,
      child: AnimatedDefaultTextStyle(
        duration: _kQuick,
        style: KiroText.labelLg.copyWith(
            color: selected
                ? KiroTokens.onPrimaryContainer
                : KiroTokens.onSurface),
        child: Text(label),
      ),
    );
  }
}

class _ServerChip extends StatelessWidget {
  const _ServerChip({
    required this.label,
    required this.selected,
    required this.castable,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool castable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? KiroTokens.onPrimaryContainer
        : castable
            ? KiroTokens.onSurface
            : KiroTokens.onSurface.withValues(alpha: 0.35);
    return _AnimatedPill(
      color: selected
          ? KiroTokens.primaryContainer
          : KiroTokens.surfaceContainerHigh
              .withValues(alpha: castable ? 1 : 0.5),
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
              castable
                  ? (selected
                      ? Icons.cast_connected_rounded
                      : Icons.cast_rounded)
                  : Icons.desktop_access_disabled_rounded,
              size: 15,
              color: fg),
          const SizedBox(width: 6),
          Text(label, style: KiroText.labelLg.copyWith(color: fg)),
        ],
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = enabled
        ? KiroTokens.onSurface
        : KiroTokens.onSurface.withValues(alpha: 0.3);
    return Material(
      color: KiroTokens.surfaceContainer.withValues(alpha: 0.78),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: ValueKey('castDock-$label'),
        borderRadius: BorderRadius.circular(18),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Column(
            children: [
              Icon(icon, color: enabled ? KiroTokens.primary : c, size: 24),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.labelMd.copyWith(color: c)),
              _Swap(
                child: Text(value,
                    key: ValueKey(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.labelSm
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(
      {super.key,
      required this.icon,
      required this.label,
      required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KiroTokens.primaryContainer,
      borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
      child: InkWell(
        borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: KiroTokens.onPrimaryContainer),
              const SizedBox(width: 4),
              Text(label,
                  style: KiroText.labelLg
                      .copyWith(color: KiroTokens.onPrimaryContainer)),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Small animated building blocks ──────────────────────────────────────────

const _kQuick = Duration(milliseconds: 200);

/// Cross-fades (with a small rise) whatever it holds when its key changes.
class _Swap extends StatelessWidget {
  const _Swap({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 240),
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.25), end: Offset.zero)
                .animate(CurvedAnimation(parent: a, curve: Curves.easeOut)),
            child: child,
          ),
        ),
        child: child,
      );
}

/// Fades and lifts a remote section in on open, one after another.
class _Enter extends StatelessWidget {
  const _Enter({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 320 + index * 70),
        curve: Interval(index * 0.12 / (1 + index * 0.12), 1,
            curve: Curves.easeOutCubic),
        child: child,
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
              offset: Offset(0, (1 - t) * 18), child: child),
        ),
      );
}

/// The casting dot in the header: breathes while the TV is connected.
class _LiveDot extends StatefulWidget {
  const _LiveDot({required this.live});
  final bool live;

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_LiveDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.live && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.live) {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color:
                widget.live ? KiroTokens.primary : KiroTokens.onSurfaceVariant,
            boxShadow: widget.live
                ? [
                    BoxShadow(
                        color: KiroTokens.primary
                            .withValues(alpha: 0.25 + 0.5 * _c.value),
                        blurRadius: 4 + 8 * _c.value,
                        spreadRadius: 1.5 * _c.value)
                  ]
                : null,
          ),
        ),
      );
}

/// Rounded pill whose colour eases between states.
class _AnimatedPill extends StatelessWidget {
  const _AnimatedPill(
      {required this.color, required this.onTap, required this.child});
  final Color color;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(KiroTokens.radiusFull);
    return AnimatedContainer(
      duration: _kQuick,
      curve: Curves.easeOut,
      decoration: BoxDecoration(color: color, borderRadius: r),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: r,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: KiroTokens.primary),
          const SizedBox(width: 6),
          Text(text,
              style: KiroText.labelMd
                  .copyWith(color: KiroTokens.onSurfaceVariant)),
        ],
      );
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(KiroTokens.radiusMd),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            AnimatedContainer(
              duration: _kQuick,
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: value
                    ? KiroTokens.primary.withValues(alpha: 0.16)
                    : KiroTokens.surfaceContainerHigh,
              ),
              child: Icon(icon,
                  size: 20,
                  color:
                      value ? KiroTokens.primary : KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.labelLg
                          .copyWith(color: KiroTokens.onSurface)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.labelSm
                          .copyWith(color: KiroTokens.onSurfaceVariant)),
                ],
              ),
            ),
            Transform.scale(
              scale: 0.8,
              child: Switch(
                value: value,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                activeTrackColor: KiroTokens.primaryContainer,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One-line speed picker: a track with a highlight that slides to the
/// chosen speed.
class _SpeedBar extends StatelessWidget {
  const _SpeedBar(
      {required this.speeds, required this.rate, required this.onPick});
  final List<double> speeds;
  final double rate;
  final ValueChanged<double> onPick;

  static String _label(double r) => r == r.roundToDouble()
      ? '${r.toStringAsFixed(0)}x'
      : '$r'.replaceFirst('0.', '.');

  @override
  Widget build(BuildContext context) {
    // The nearest listed speed: receivers round the rate they report.
    var picked = -1;
    for (var i = 0; i < speeds.length; i++) {
      if ((speeds[i] - rate).abs() < 0.06 &&
          (picked < 0 ||
              (speeds[i] - rate).abs() < (speeds[picked] - rate).abs())) {
        picked = i;
      }
    }
    final known = picked >= 0;
    if (!known) picked = speeds.indexOf(1.0);
    final n = speeds.length;
    return Container(
      key: const ValueKey('castSpeed'),
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment(n == 1 ? 0 : -1 + 2 * picked / (n - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              heightFactor: 1,
              child: AnimatedOpacity(
                duration: _kQuick,
                opacity: known ? 1 : 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: KiroTokens.primaryContainer,
                    borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: known && i == picked,
                    label: '${speeds[i]} times speed',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onPick(speeds[i]),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: _kQuick,
                          style: KiroText.labelMd.copyWith(
                            color: known && i == picked
                                ? KiroTokens.onPrimaryContainer
                                : KiroTokens.onSurfaceVariant,
                            fontWeight: known && i == picked
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                          child: Text(_label(speeds[i])),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The height the remote's sections need at their tightest; a screen shorter
/// than this scrolls.
const double _kRemoteMinHeight = 800;

/// Space between remote sections: an even share of the height the screen
/// has left over, so the sections spread over the whole screen.
class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) => const Expanded(child: SizedBox());
}
