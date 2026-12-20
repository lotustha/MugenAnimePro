/// Google Cast screens: the cast button, the device picker, the casting card
/// that stands in for the player, the full remote (from the Stitch "Cast
/// Remote" design, in this app's tokens) and the mini controller.
library;

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart'
    show kPlaybackSpeeds;
import 'package:suraj_anime/app/modules/watch-anime/playback/player_servers.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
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
      final connecting = _cast.session.value == CastSessionState.connecting;
      return SizedBox(
        width: 48,
        height: 48,
        child: IconButton(
          key: const ValueKey('castButton'),
          padding: EdgeInsets.zero,
          tooltip: on ? 'Casting to ${_cast.deviceName.value ?? 'TV'}' : 'Cast',
          icon: Icon(
            on
                ? Icons.cast_connected_rounded
                : connecting
                    ? Icons.cast_rounded
                    : Icons.cast_rounded,
            color: on ? KiroTokens.primary : widget.color,
            size: widget.size,
            shadows: const [Shadow(color: Color(0xCC000000), blurRadius: 4)],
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
                  await cast.connect(d);
                  if (context.mounted) Navigator.of(context).pop();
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
                              '${castClock(s.position)} / ${castClock(s.duration)}',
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
              child: icon == null
                  ? SizedBox(
                      width: size * 0.42,
                      height: size * 0.42,
                      child: const CircularProgressIndicator(
                          strokeWidth: 2.2, color: Colors.white))
                  : Icon(icon,
                      color: filled
                          ? KiroTokens.onPrimaryContainer
                          : KiroTokens.onSurface,
                      size: size * 0.55),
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
      if (s == CastSessionState.none && mounted) {
        Navigator.of(context).maybePop();
      }
    });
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
          child: Obx(() {
            final watch = _watchOf(cast);
            return ListView(
              padding: const EdgeInsets.fromLTRB(KiroTokens.pageMargin, 4,
                  KiroTokens.pageMargin, KiroTokens.section),
              children: [
                _header(context),
                const SizedBox(height: KiroTokens.gutterMd),
                _nowPlaying(watch),
                const SizedBox(height: KiroTokens.gutterMd),
                _upNext(watch),
                _transport(watch),
                const SizedBox(height: KiroTokens.gutterMd),
                if (watch != null) _servers(watch),
                const SizedBox(height: KiroTokens.gutterMd),
                _dock(context, watch),
                const SizedBox(height: KiroTokens.gutterMd),
                _tuning(watch),
              ],
            );
          }),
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
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: live
                              ? KiroTokens.primary
                              : KiroTokens.onSurfaceVariant,
                          boxShadow: live
                              ? [
                                  BoxShadow(
                                      color: KiroTokens.primary
                                          .withValues(alpha: 0.6),
                                      blurRadius: 8)
                                ]
                              : null,
                        ),
                      ),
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
                  width: 64,
                  height: 92,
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
                    const SizedBox(height: 4),
                    Text(
                        m == null
                            ? 'Nothing playing yet'
                            : (m.episodeLabel.isEmpty
                                ? m.title
                                : m.episodeLabel),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: KiroText.titleLg
                            .copyWith(color: KiroTokens.onSurface)),
                    const SizedBox(height: 6),
                    _stateLine(s),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KiroTokens.gutterSm),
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
                if (skip != null)
                  _Pill(
                    key: const ValueKey('castSkip'),
                    icon: Icons.fast_forward_rounded,
                    label: skip.kind == SkipKind.intro
                        ? 'Skip intro'
                        : 'Skip outro',
                    onTap: () => cast.seekTo(Duration(seconds: skip.to)),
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
    final (
      text,
      color
    ) = cast.loading.value || s.player == CastPlayerState.loading
        ? ('Loading on TV…', KiroTokens.onSurfaceVariant)
        : switch (s.player) {
            CastPlayerState.buffering => (
                'Buffering…',
                KiroTokens.onSurfaceVariant
              ),
            CastPlayerState.playing => ('Playing', KiroTokens.primary),
            CastPlayerState.paused => ('Paused', KiroTokens.onSurfaceVariant),
            CastPlayerState.idle when s.finished => (
                'Finished',
                KiroTokens.onSurfaceVariant
              ),
            CastPlayerState.idle when s.failed => (
                "Couldn't play",
                KiroTokens.error
              ),
            _ => ('Ready', KiroTokens.onSurfaceVariant),
          };
    return Text(text, style: KiroText.labelMd.copyWith(color: color));
  }

  Widget _upNext(WatchAnimeController? watch) {
    final next = watch?.upNextPrompt.value;
    if (watch == null || next == null) return const SizedBox.shrink();
    final secs = watch.upNextSecondsLeft.value;
    final label = next.episode != null
        ? 'Next: Episode ${next.episode!.order ?? ''}'
        : 'Next: ${next.season?.title ?? 'next season'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: KiroTokens.gutterMd),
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
            TextButton(
                onPressed: watch.dismissUpNext, child: const Text('Cancel')),
            FilledButton(
              onPressed: () => watch.playUpNext(next),
              style: FilledButton.styleFrom(
                  backgroundColor: KiroTokens.primaryContainer),
              child: const Text('Play'),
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
                size: 68,
                onTap: busy ? null : cast.togglePlay,
              ),
              _iconBtn(Icons.forward_10_rounded, 'Forward 10 seconds',
                  () => cast.seekBy(const Duration(seconds: 10))),
              _iconBtn(Icons.skip_next_rounded, 'Next episode',
                  hasNext ? watch!.playNextEpisode : null),
            ],
          ),
          const SizedBox(height: KiroTokens.gutterSm),
          Row(
            children: [
              IconButton(
                tooltip: 'Volume down',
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
        iconSize: 30,
        onPressed: onTap,
        color: KiroTokens.onSurface,
        disabledColor: KiroTokens.onSurface.withValues(alpha: 0.25),
        icon: Icon(icon),
      );

  Widget _servers(WatchAnimeController watch) {
    final info = watch.currentPlayEpisodeInfo.value;
    final choices = playerServerChoices(info);
    if (choices.isEmpty) return const SizedBox.shrink();
    final selected = watch.currentSelectedServer.value.id;
    return _Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Server',
              style: KiroText.labelMd
                  .copyWith(color: KiroTokens.onSurfaceVariant)),
          const SizedBox(height: KiroTokens.gutterSm),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in choices)
                  Padding(
                    padding: const EdgeInsets.only(right: KiroTokens.gutterSm),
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
        s.audioTracks.length > 1;
    final q = cast.quality.value;
    return Row(
      children: [
        Expanded(
          child: _DockButton(
            icon: Icons.graphic_eq_rounded,
            label: 'Audio',
            value: watch?.currentAudio?.label ??
                (s.audioTracks.isEmpty ? 'Default' : 'Track'),
            enabled: hasAudio,
            onTap: () => _sheet(context, (_) => _AudioPanel(watch: watch)),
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
            onTap: () => _sheet(context, (_) => const _SubtitlePanel()),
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
          Text('Playback speed',
              style: KiroText.labelMd
                  .copyWith(color: KiroTokens.onSurfaceVariant)),
          const SizedBox(height: KiroTokens.gutterSm),
          Wrap(
            spacing: KiroTokens.gutterSm,
            runSpacing: KiroTokens.gutterSm,
            children: [
              for (final r in kPlaybackSpeeds)
                _Chip(
                  label: r == 1.0 ? 'Normal' : '${_trim(r)}x',
                  selected: (rate - r).abs() < 0.01,
                  onTap: () => cast.setRate(r),
                ),
            ],
          ),
          const Divider(height: 24, color: KiroTokens.surfaceContainerHighest),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Auto-play next episode',
                        style: KiroText.titleMd
                            .copyWith(color: KiroTokens.onSurface)),
                    Text('Starts the next episode on the TV when one ends',
                        style: KiroText.bodySm
                            .copyWith(color: KiroTokens.onSurfaceVariant)),
                  ],
                ),
              ),
              Switch(
                key: const ValueKey('castAutoPlayNext'),
                value: cast.autoPlayNext.value,
                activeTrackColor: KiroTokens.primaryContainer,
                onChanged: cast.setAutoPlayNext,
              ),
            ],
          ),
          if (watch != null) ...[
            const SizedBox(height: KiroTokens.gutterMd),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Auto-skip intro & outro',
                          style: KiroText.titleMd
                              .copyWith(color: KiroTokens.onSurface)),
                      Text(
                          'Jumps past them on the TV when the episode has them',
                          style: KiroText.bodySm
                              .copyWith(color: KiroTokens.onSurfaceVariant)),
                    ],
                  ),
                ),
                Switch(
                  key: const ValueKey('castAutoSkip'),
                  value: watch.autoSkip.value,
                  activeTrackColor: KiroTokens.primaryContainer,
                  onChanged: (_) => watch.toggleAutoSkip(),
                ),
              ],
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

  static String _trim(double r) =>
      r == r.roundToDouble() ? r.toStringAsFixed(0) : '$r';

  void _notice(String title, String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('$title. $message')),
    );
  }
}

Future<void> _sheet(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => _GlassSheet(child: builder(c)),
    );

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
          const _SheetTitle('Audio'),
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
          if (s.audioTracks.length > 1) ...[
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
      final scale = cast.textScale.value;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SheetTitle('Subtitles'),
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
          const SizedBox(height: KiroTokens.gutterMd),
          Text('Text size',
              style: KiroText.labelMd
                  .copyWith(color: KiroTokens.onSurfaceVariant)),
          const SizedBox(height: KiroTokens.gutterSm),
          Wrap(
            spacing: KiroTokens.gutterSm,
            children: [
              for (final (name, label) in const [
                ('small', 'Small'),
                ('medium', 'Medium'),
                ('large', 'Large'),
              ])
                _Chip(
                  label: label,
                  selected: (scale - castTextScale(name)).abs() < 0.01,
                  onTap: () => cast.setTextScale(castTextScale(name)),
                ),
            ],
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
          const _SheetTitle('Quality'),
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
            const _SheetTitle('Episodes'),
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

/// Pinned above the bottom navigation while a session is live.
class MiniCastBar extends StatelessWidget {
  const MiniCastBar({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<CastService>()) return const SizedBox.shrink();
    final cast = CastService.to;
    return Obx(() {
      if (!cast.connected) return const SizedBox.shrink();
      final m = cast.media.value;
      final s = cast.status.value;
      final dur = s.duration.inMilliseconds;
      final p =
          dur > 0 ? (s.position.inMilliseconds / dur).clamp(0.0, 1.0) : 0.0;
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
        child: Material(
          color: KiroTokens.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(KiroTokens.radiusLg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('miniCastBar'),
            onTap: () => openCastRemote(context),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 4, 6),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius:
                            BorderRadius.circular(KiroTokens.radiusSm),
                        child: SizedBox(
                          width: 34,
                          height: 48,
                          child: (m?.poster ?? '').isEmpty
                              ? const ColoredBox(
                                  color: KiroTokens.surfaceContainerHighest,
                                  child: Icon(Icons.cast_connected_rounded,
                                      color: KiroTokens.primary, size: 18))
                              : CachedNetworkImage(
                                  imageUrl: m!.poster,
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
                            Text(
                                m == null
                                    ? 'Connected'
                                    : (m.episodeLabel.isEmpty
                                        ? m.title
                                        : '${m.series} · ${m.episodeLabel}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.titleMd
                                    .copyWith(color: KiroTokens.onSurface)),
                            Text('Casting to ${cast.deviceName.value ?? 'TV'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: KiroText.bodySm
                                    .copyWith(color: KiroTokens.primary)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: s.playing ? 'Pause' : 'Play',
                        onPressed: m == null ? null : cast.togglePlay,
                        icon: Icon(
                            s.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: KiroTokens.onSurface),
                      ),
                      IconButton(
                        tooltip: 'Stop casting',
                        onPressed: cast.disconnect,
                        icon: const Icon(Icons.close_rounded,
                            color: KiroTokens.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                LinearProgressIndicator(
                  value: p,
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                  color: KiroTokens.primary,
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

// ── Pieces ──────────────────────────────────────────────────────────────────

class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.accent = false});
  final Widget child;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(KiroTokens.gutterLg),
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
  const _SheetTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: KiroTokens.gutterMd),
        child: Text(text,
            style: KiroText.titleLg.copyWith(color: KiroTokens.onSurface)),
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
    return Material(
      color: selected
          ? KiroTokens.primaryContainer
          : KiroTokens.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
      child: InkWell(
        borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(label,
              style: KiroText.labelLg.copyWith(
                  color: selected
                      ? KiroTokens.onPrimaryContainer
                      : KiroTokens.onSurface)),
        ),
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
    return Material(
      color: selected
          ? KiroTokens.primaryContainer
          : KiroTokens.surfaceContainerHigh
              .withValues(alpha: castable ? 1 : 0.5),
      borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
      child: InkWell(
        borderRadius: BorderRadius.circular(KiroTokens.radiusFull),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!castable) ...[
                Icon(Icons.desktop_access_disabled_rounded,
                    size: 14, color: fg),
                const SizedBox(width: 4),
              ],
              Text(label, style: KiroText.labelLg.copyWith(color: fg)),
            ],
          ),
        ),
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
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, color: enabled ? KiroTokens.primary : c, size: 24),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.labelMd.copyWith(color: c)),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.labelSm
                      .copyWith(color: KiroTokens.onSurfaceVariant)),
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
