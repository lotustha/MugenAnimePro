import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:suraj_anime/app/data/adblock/house_countdown.dart';
import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';

/// Shows [creative] full screen for [seconds] with a visible countdown, and
/// answers true when the countdown ran out (the viewer is then paid exactly
/// as for an earned rewarded ad), false when it was closed first.
///
/// [onEvent] gets `impression`, `click` and `complete`. [onCta] runs the
/// button's action; it neither pays nor stops the countdown.
Future<bool> showHousePromo(
  BuildContext context, {
  required HouseCreative creative,
  required int seconds,
  required void Function(String type) onEvent,
  required Future<void> Function() onCta,
}) async {
  final done = await Navigator.of(context).push<bool>(
    PageRouteBuilder<bool>(
      opaque: true,
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (_, __, ___) => HousePromoView(
        creative: creative,
        seconds: seconds,
        onEvent: onEvent,
        onCta: onCta,
      ),
      transitionsBuilder: (_, a, __, child) =>
          FadeTransition(opacity: a, child: child),
    ),
  );
  return done == true;
}

class HousePromoView extends StatefulWidget {
  const HousePromoView({
    super.key,
    required this.creative,
    required this.seconds,
    required this.onEvent,
    required this.onCta,
  });

  final HouseCreative creative;
  final int seconds;
  final void Function(String type) onEvent;
  final Future<void> Function() onCta;

  /// Test seam: the picture for a URL in place of the network one.
  static ImageProvider Function(String url)? debugImage;

  @override
  State<HousePromoView> createState() => _HousePromoViewState();
}

class _HousePromoViewState extends State<HousePromoView>
    with WidgetsBindingObserver {
  HouseCountdown? _countdown;
  VideoPlayerController? _video;
  bool _ready = false;
  bool _failed = false;
  bool _finished = false;
  bool _ctaOpen = false;
  int _total = 1;

  HouseCreative get c => widget.creative;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (c.isVideo) {
      _startVideo();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!c.isVideo && !_ready && !_failed && _imageStarted == false) {
      _imageStarted = true;
      _startImage();
    }
  }

  bool _imageStarted = false;

  Future<void> _startImage() async {
    if (c.imageUrl.isEmpty) return _fail();
    try {
      await precacheImage(
          HousePromoView.debugImage?.call(c.imageUrl) ??
              CachedNetworkImageProvider(c.imageUrl),
          context,
          onError: (_, __) => _fail());
    } catch (_) {
      return _fail();
    }
    if (!mounted || _failed) return;
    _begin(widget.seconds);
  }

  Future<void> _startVideo() async {
    final v = VideoPlayerController.networkUrl(Uri.parse(c.videoUrl!));
    _video = v;
    try {
      await v.initialize().timeout(const Duration(seconds: 10));
      if (!mounted) return;
      await v.setLooping(false);
      await v.play();
      final secs = v.value.duration.inMilliseconds > 0
          ? (v.value.duration.inMilliseconds / 1000).ceil()
          : null;
      _begin(houseCountdownSeconds(
          minSeconds: widget.seconds, videoSeconds: secs));
    } catch (_) {
      // A video that will not play falls back to its picture, if any.
      _video = null;
      await v.dispose();
      if (!mounted) return;
      if (c.imageUrl.isNotEmpty) {
        _imageStarted = true;
        await _startImage();
      } else {
        _fail();
      }
    }
  }

  void _begin(int seconds) {
    if (!mounted || _countdown != null) return;
    final cd = HouseCountdown(seconds: seconds, onComplete: _complete);
    _total = seconds < 1 ? 1 : seconds;
    setState(() {
      _countdown = cd;
      _ready = true;
    });
    widget.onEvent('impression');
    final state = WidgetsBinding.instance.lifecycleState;
    cd.start();
    if (state != null && state != AppLifecycleState.resumed) cd.pause();
  }

  void _fail() {
    if (_failed || !mounted) return;
    _failed = true;
    // Nothing to show: no reward, straight back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) closeOwnRoute<bool>(context, false);
    });
  }

  void _complete() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onEvent('complete');
    HapticFeedback.lightImpact();
    setState(() {});
    // A beat on the check, then back to what was unlocked.
    Future<void>.delayed(const Duration(milliseconds: 650), () {
      if (mounted) closeOwnRoute<bool>(context, true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cd = _countdown;
    if (cd == null) return;
    if (state == AppLifecycleState.resumed && !_ctaOpen) {
      cd.resume();
      _video?.play();
    } else if (state != AppLifecycleState.resumed) {
      cd.pause();
      _video?.pause();
    }
  }

  Future<void> _tapCta() async {
    widget.onEvent('click');
    // The promo must be on screen to count: a page opened over it (VIP) pauses
    // the countdown until the viewer is back.
    _ctaOpen = true;
    _countdown?.pause();
    _video?.pause();
    try {
      await widget.onCta();
    } finally {
      _ctaOpen = false;
      if (mounted &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) {
        _countdown?.resume();
        _video?.play();
      }
    }
  }

  bool _asking = false;

  /// Close before the countdown is done: say that nothing plays or unlocks
  /// without the whole promo, with the countdown and the video paused while
  /// the viewer decides. Keep watching resumes; Close anyway leaves unpaid.
  Future<void> _requestClose() async {
    if (_finished || _asking) return;
    final cd = _countdown;
    if (cd == null || _failed) {
      closeOwnRoute<bool>(context, false);
      return;
    }
    _asking = true;
    cd.pause();
    _video?.pause();
    final leave = await showDialog<bool>(
          context: context,
          barrierColor: Colors.black.withValues(alpha: 0.6),
          builder: (ctx) => const HousePromoLeaveDialog(),
        ) ??
        false;
    _asking = false;
    if (!mounted || _finished) return;
    if (leave) {
      closeOwnRoute<bool>(context, false);
    } else {
      cd.resume();
      _video?.play();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdown?.dispose();
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return PopScope(
      // Back asks first, like the close button, while the promo still runs.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: Column(
                children: [
                  SizedBox(height: pad.top + 56),
                  Expanded(child: Center(child: _media(context))),
                  _caption(),
                  SizedBox(height: pad.bottom + 16),
                ],
              ),
            ),
            Positioned(
              top: pad.top + 8,
              left: 8,
              right: 12,
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('housePromoClose'),
                    tooltip: 'Close',
                    onPressed: _requestClose,
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text('PROMO',
                        style: TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            letterSpacing: 0.8,
                            fontWeight: FontWeight.w700)),
                  ),
                  const Spacer(),
                  _countdownBadge(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _media(BuildContext context) {
    final v = _video;
    if (v != null && v.value.isInitialized) {
      return AspectRatio(
        aspectRatio: v.value.aspectRatio,
        child: VideoPlayer(v),
      );
    }
    if (c.imageUrl.isEmpty || !_ready) {
      return const SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: c.aspectRatio,
          child: HousePromoView.debugImage != null
              ? Image(
                  image: HousePromoView.debugImage!(c.imageUrl),
                  fit: BoxFit.cover)
              : CachedNetworkImage(
                  imageUrl: c.imageUrl,
                  fit: BoxFit.cover,
                  memCacheWidth: (width * dpr).round(),
                  fadeInDuration: const Duration(milliseconds: 150),
                ),
        ),
      ),
    );
  }

  Widget _caption() {
    final hasText = c.title.isNotEmpty || c.body.isNotEmpty;
    final hasCta = c.cta != PromoCta.none && c.ctaLabel.isNotEmpty;
    if (!hasText && !hasCta) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c.title.isNotEmpty)
            Text(c.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.25)),
          if (c.body.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(c.body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 13.5, height: 1.45)),
          ],
          if (hasCta) ...[
            const SizedBox(height: 18),
            PrimaryButton(
              key: const ValueKey('housePromoCta'),
              label: c.ctaLabel,
              icon: Icons.arrow_forward_rounded,
              iconSize: 20,
              onPressed: _ready ? _tapCta : null,
            ),
          ],
        ],
      ),
    );
  }

  Widget _countdownBadge() {
    final cd = _countdown;
    if (cd == null) return const SizedBox(width: 40, height: 40);
    return ValueListenableBuilder<int>(
      valueListenable: cd.remaining,
      builder: (_, left, __) {
        final total = _total;
        return SizedBox(
          key: const ValueKey('housePromoCountdown'),
          width: 40,
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(end: _finished ? 1 : 1 - left / total),
                duration: const Duration(milliseconds: 900),
                builder: (_, v, __) => CircularProgressIndicator(
                  value: v.clamp(0, 1),
                  strokeWidth: 3,
                  color: AppColors.gold,
                  backgroundColor: Colors.white24,
                ),
              ),
              _finished
                  ? const Icon(Icons.check_rounded,
                      color: AppColors.gold, size: 20)
                  : Text('$left',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          fontFeatures: [FontFeature.tabularFigures()])),
            ],
          ),
        );
      },
    );
  }
}

/// "Leave the promo?": the video does not play, and nothing unlocks, unless
/// the promo runs to the end. Pops true for Close anyway.
class HousePromoLeaveDialog extends StatelessWidget {
  const HousePromoLeaveDialog({super.key});

  static const title = 'Stop the promo?';
  static const message = 'Your video will not play until the promo finishes. '
      'If you close it now, nothing is unlocked.';
  static const keepLabel = 'Keep watching';
  static const leaveLabel = 'Close anyway';

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Dialog(
      backgroundColor: const Color(0xFF1C1F26),
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_clock_rounded,
                  color: Color(0xFFFFC107), size: 30),
              const SizedBox(height: 12),
              const Text(title,
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(message,
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 14.5,
                      height: 1.4)),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('housePromoKeep'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => closeOwnRoute<bool>(context, false),
                  child: const Text(keepLabel,
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  key: const ValueKey('housePromoLeave'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white.withValues(alpha: 0.7),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => closeOwnRoute<bool>(context, true),
                  child: const Text(leaveLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
