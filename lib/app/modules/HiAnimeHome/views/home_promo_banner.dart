import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'package:suraj_anime/app/data/adblock/adblock_service.dart';
import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/app/data/adblock/unlock_config.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/views/views/promo_actions.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The promotion area at the very top of Home (`/house/next?slot=home_top`):
/// our own wide banners (about 16:5), one at a time, cross-fading every
/// `rotateSeconds`, with page dots when there are several and an × on the
/// dismissible ones (hidden for `dismissDays`).
///
/// It takes no room until its first picture has loaded, then grows in, so
/// nothing under it jumps; with nothing to show it is nothing at all. One
/// request per 30 minutes (the service caches it), pictures decoded at the
/// size drawn, rotation by a timer that skips while the banner is scrolled
/// away or the app is in the background.
class HomePromoBanner extends StatefulWidget {
  const HomePromoBanner({
    super.key,
    this.scroll,
    @visibleForTesting this.debugLoad,
    @visibleForTesting this.debugImageReady,
    @visibleForTesting this.debugImage,
    @visibleForTesting this.debugRules,
  });

  /// Home's scroll: rotation pauses once the banner is scrolled out of view.
  final ScrollController? scroll;

  @visibleForTesting
  final Future<List<HouseCreative>> Function()? debugLoad;
  @visibleForTesting
  final Future<bool> Function(HouseCreative c)? debugImageReady;
  @visibleForTesting
  final Widget Function(HouseCreative c)? debugImage;
  @visibleForTesting
  final HomeTopRules? debugRules;

  /// Creatives counted as seen this session.
  static final Set<int> _impressed = {};

  @visibleForTesting
  static void debugReset() => _impressed.clear();

  @override
  State<HomePromoBanner> createState() => _HomePromoBannerState();
}

class _HomePromoBannerState extends State<HomePromoBanner>
    with WidgetsBindingObserver {
  /// Creatives whose picture has loaded, in the server's order.
  final List<HouseCreative> _ready = [];
  final Set<int> _hidden = {};
  int _index = 0;
  Timer? _rotate;
  bool _foreground = true;

  AdblockService? get _svc =>
      Get.isRegistered<AdblockService>() ? Get.find<AdblockService>() : null;

  HomeTopRules get _rules =>
      widget.debugRules ?? _svc?.config.value.homeTop ?? const HomeTopRules();

  /// VIP = ads off for this account (the server's per-user flag).
  bool get _vip {
    if (!Get.isRegistered<GlobalSettingsProvider>()) return false;
    try {
      return Get.find<GlobalSettingsProvider>().globalShowAds.value == false;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Never on Home's first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotate?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
  }

  Future<void> _load() async {
    List<HouseCreative> all;
    try {
      all = await (widget.debugLoad?.call() ??
          _svc?.homeTop() ??
          Future.value(const <HouseCreative>[]));
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final rules = _rules;
    final list = visiblePromos(
      all,
      vip: _vip,
      dismissed: _svc?.dismissals() ?? const {},
      now: DateTime.now(),
      dismissDays: rules.dismissDays,
      max: rules.max,
    );
    // Pictures load one after another, in order: the first one decides when
    // the banner appears, the rest join the rotation as they land.
    for (final c in list) {
      final ok = await _imageReady(c);
      if (!mounted) return;
      if (!ok) continue;
      setState(() => _ready.add(c));
      if (_ready.length == 1) _seen(c);
      if (_ready.length == 2) _startRotation();
    }
  }

  Future<bool> _imageReady(HouseCreative c) async {
    final seam = widget.debugImageReady;
    if (seam != null) return seam(c);
    final ok = Completer<bool>();
    try {
      await precacheImage(_provider(c), context, onError: (_, __) {
        if (!ok.isCompleted) ok.complete(false);
      });
      if (!ok.isCompleted) ok.complete(true);
    } catch (_) {
      if (!ok.isCompleted) ok.complete(false);
    }
    return ok.future;
  }

  int get _decodeWidth {
    final mq = MediaQuery.maybeOf(context);
    final w = (mq?.size.width ?? 400) * (mq?.devicePixelRatio ?? 2);
    return w.clamp(1, 1440).round();
  }

  ImageProvider _provider(HouseCreative c) => ResizeImage(
        CachedNetworkImageProvider(c.imageUrl),
        width: _decodeWidth,
        policy: ResizeImagePolicy.fit,
      );

  List<HouseCreative> get _visible => [
        for (final c in _ready)
          if (!_hidden.contains(c.id) && !(c.hideForVip && _vip)) c,
      ];

  void _startRotation() {
    _rotate?.cancel();
    _rotate = Timer.periodic(Duration(seconds: _rules.rotateSeconds), (_) {
      if (!mounted || !_foreground || !_onScreen) return;
      final n = _visible.length;
      if (n < 2) return;
      setState(() => _index = nextPromoIndex(_index, n));
      _seen(_visible[_index]);
    });
  }

  /// Whether the banner is (mostly) in view.
  bool get _onScreen {
    final s = widget.scroll;
    if (s == null || !s.hasClients) return true;
    final box = context.findRenderObject();
    final h = box is RenderBox && box.hasSize ? box.size.height : 120;
    return s.offset < h * 0.6;
  }

  void _seen(HouseCreative c) {
    if (!HomePromoBanner._impressed.add(c.id)) return;
    _svc?.houseEvent(c, 'impression');
  }

  void _tap(HouseCreative c) {
    _svc?.houseEvent(c, 'click');
    unawaited(runPromoAction(c));
  }

  void _dismiss(HouseCreative c) {
    _svc?.dismiss(c);
    setState(() {
      _hidden.add(c.id);
      final n = _visible.length;
      if (_index >= n) _index = 0;
    });
    final left = _visible;
    if (left.isNotEmpty) _seen(left[_index]);
  }

  @override
  Widget build(BuildContext context) {
    // VIP can change while Home is open (a purchase); the banner follows.
    RxBool? showAds;
    if (Get.isRegistered<GlobalSettingsProvider>()) {
      try {
        showAds = Get.find<GlobalSettingsProvider>().globalShowAds;
      } catch (_) {}
    }
    final watch = showAds;
    if (watch == null) return _body(context);
    return Obx(() {
      watch.value;
      return _body(context);
    });
  }

  Widget _body(BuildContext context) {
    final items = _visible;
    final index = items.isEmpty ? 0 : _index.clamp(0, items.length - 1);
    return AnimatedSize(
      duration: const Duration(milliseconds: 320),
      curve: KiroTokens.surfaceEnterCurve,
      alignment: Alignment.topCenter,
      child: items.isEmpty
          ? const SizedBox(width: double.infinity, height: 0)
          : _card(context, items, index),
    );
  }

  Widget _card(BuildContext context, List<HouseCreative> items, int index) {
    final pad = pageGutter(context);
    final c = items[index];
    // One shape for the whole rotation: the first banner's, so a rotation
    // never changes the height.
    final ratio = items.first.aspectRatio.clamp(2.0, 5.0);
    return Padding(
      key: const ValueKey('homePromoBanner'),
      padding: EdgeInsets.fromLTRB(pad, KiroTokens.gutterMd, pad, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: ratio,
            child: ClipRRect(
              borderRadius: KiroTokens.borderLg,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 450),
                      switchInCurve: Curves.easeOut,
                      switchOutCurve: Curves.easeIn,
                      layoutBuilder: (current, previous) => Stack(
                        fit: StackFit.expand,
                        children: [...previous, if (current != null) current],
                      ),
                      child: Semantics(
                        key: ValueKey('homePromo${c.id}'),
                        button: true,
                        label: c.title.isNotEmpty ? c.title : 'Promotion',
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: KiroTokens.surfaceContainer,
                              child: widget.debugImage?.call(c) ??
                                  Image(
                                    image: _provider(c),
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                            ),
                            Material(
                              type: MaterialType.transparency,
                              child: InkWell(onTap: () => _tap(c)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (c.dismissible)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: _DismissButton(
                        key: ValueKey('homePromoDismiss${c.id}'),
                        onTap: () => _dismiss(c),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (items.length > 1) ...[
            const SizedBox(height: KiroTokens.gutterSm),
            _Dots(count: items.length, index: index),
          ],
        ],
      ),
    );
  }
}

class _DismissButton extends StatelessWidget {
  const _DismissButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Hide this promotion',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // A 32 dp target around a 22 dp chip.
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close_rounded,
                  size: 14, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});
  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('homePromoDots'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: KiroTokens.stateChange,
            curve: KiroTokens.stateChangeCurve,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index
                  ? KiroTokens.onSurface
                  : KiroTokens.onSurface.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}
