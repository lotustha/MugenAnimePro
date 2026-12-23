import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpaper_preview_controller.dart';
import 'package:suraj_anime/app/utils/wallpaper_setter.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/overlay_icon_button.dart';
import 'package:video_player/video_player.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// One wallpaper, edge to edge, with Set as wallpaper (a picture, on a
/// device that can set one), Save and Share under it.
///
/// An image opens on the thumbnail the grid already has; the picture itself
/// is downloaded once into the originals cache and drawn over it from that
/// file, and Set, Save and Share use the same file. Leaving the page stops a
/// download that nobody else is waiting for. A live wallpaper is its
/// poster under one muted, looping player.
///
/// The page owns its controller, as `NewsDetailView` does: it starts it in
/// `initState` and deletes it in `dispose`. The controller is not in Get, so
/// a second preview never meets the first one's player.
class WallpaperPreviewView extends StatefulWidget {
  const WallpaperPreviewView({super.key, this.controller});

  /// For tests. By default the page makes its own from the route's
  /// argument.
  final WallpaperPreviewController? controller;

  @override
  State<WallpaperPreviewView> createState() => _WallpaperPreviewViewState();
}

class _WallpaperPreviewViewState extends State<WallpaperPreviewView> {
  late final WallpaperPreviewController c =
      widget.controller ?? WallpaperPreviewController();

  // The poster's decode bound as last built: what dispose evicts.
  int? _posterBound;

  Wallpaper get _wallpaper => c.wallpaper;

  @override
  void initState() {
    super.initState();
    c.onStart();
    if (!c.isUsable) {
      // Opened with no wallpaper (the route is only pushed with one): there
      // is nothing to look at.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.maybePop(context);
      });
    }
  }

  @override
  void dispose() {
    // Flutter's image cache would keep the big decoded picture after the
    // page is gone (up to 23 MB each). The thumbnail is left for the grid.
    if (_wallpaper.isVideo) {
      final bound = _posterBound;
      if (_wallpaper.posterUrl.isNotEmpty && bound != null) {
        unawaited(ContentImage.evict(
            _wallpaper.posterUrl, ContentCache.wallpapers,
            cacheHeight: bound));
      }
    } else {
      final file = c.picture.value;
      if (file != null) {
        unawaited(ContentImage.fileProviderFor(file,
                longSide: kWallpaperPreviewLongSide)
            .evict());
      }
    }
    c.onDelete();
    super.dispose();
  }

  void _openMore() {
    final source = wallpaperSource(_wallpaper);
    KiroSheet.show<void>(
      context,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (source != null)
              KiroListRow(
                icon: Icons.open_in_new_rounded,
                title: 'Open source page',
                subtitle: source.label,
                onTap: () {
                  Navigator.of(sheet).pop();
                  c.openSource();
                },
              ),
            KiroListRow(
              icon: Icons.visibility_off_outlined,
              title: 'Hide this wallpaper',
              onTap: () {
                Navigator.of(sheet).pop();
                c.hide();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Portrait: what it will look like as a wallpaper. Wider than tall (a
    // tablet held sideways): all of it, on black ([_under]).
    final fit = size.width > size.height ? BoxFit.contain : BoxFit.cover;
    return KiroPage(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: c.toggleChrome,
                child: _wallpaper.isVideo ? _live(fit, size) : _image(fit),
              ),
            ),
            // The picture runs under the status bar: the app bar's own
            // scrim keeps the system icons readable. It stays when the
            // buttons are hidden, and so do the system bars.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.paddingOf(context).top + 56,
              child: const IgnorePointer(
                child: DecoratedBox(
                  key: ValueKey('wallpaper-scrim'),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x99000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _Chrome(controller: c, child: _topRow()),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _Chrome(controller: c, child: _Panel(controller: c)),
            ),
          ],
        ),
      ),
    ));
  }

  /// What is under a picture drawn with [fit]. One that is shown whole
  /// leaves bars beside it, and they are black; one that fills the window
  /// keeps the kit's loading box.
  static Color _under(BoxFit fit) =>
      fit == BoxFit.contain ? Colors.black : KiroTokens.surfaceContainer;

  Widget _image(BoxFit fit) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // What the grid already downloaded. It stays underneath, so a
        // picture that fails leaves it showing.
        ContentImage(
          key: const ValueKey('wallpaper-thumb'),
          url: wallpaperTileUrl(_wallpaper),
          cache: ContentCache.wallpapers,
          cacheWidth: kWallpaperTileMaxDecode,
          fit: fit,
          background: _under(fit),
        ),
        Obx(() {
          final file = c.picture.value;
          if (file == null) return const SizedBox.shrink();
          return _Picture(
            file: file,
            fit: fit,
            onFailed: c.onPictureDecodeFailed,
          );
        }),
      ],
    );
  }

  Widget _live(BoxFit fit, Size size) {
    final bound = wallpaperPosterCacheHeight(
      screenHeight: size.height,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    _posterBound = bound;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The plain surface box when there is no poster.
        ContentImage(
          key: const ValueKey('wallpaper-poster'),
          url: _wallpaper.posterUrl,
          cache: ContentCache.wallpapers,
          cacheHeight: bound,
          fit: fit,
          background: _under(fit),
        ),
        Obx(() {
          final player = c.video.value;
          final video = player?.value.size ?? Size.zero;
          if (player == null || video.isEmpty) return const SizedBox.shrink();
          // Laid out at the video's own size, then scaled as the poster is.
          final scaled = FittedBox(
            key: const ValueKey('wallpaper-video'),
            fit: fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: video.width,
              height: video.height,
              child: VideoPlayer(player),
            ),
          );
          // Shown whole, it hides a poster of another shape.
          return fit == BoxFit.contain
              ? ColoredBox(color: Colors.black, child: scaled)
              : scaled;
        }),
      ],
    );
  }

  Widget _topRow() {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          key: const ValueKey('wallpaper-top'),
          children: [
            OverlayIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Back',
              onPressed: () => Navigator.maybePop(context),
            ),
            const Spacer(),
            // Only a video that plays has a sound to turn on.
            Obx(() {
              if (c.video.value == null) return const SizedBox.shrink();
              final muted = c.muted.value;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: OverlayIconButton(
                  icon: muted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  tooltip: muted ? 'Unmute' : 'Mute',
                  onPressed: c.toggleMute,
                ),
              );
            }),
            OverlayIconButton(
              icon: Icons.more_vert_rounded,
              tooltip: 'More',
              onPressed: _openMore,
            ),
          ],
        ),
      ),
    );
  }
}

/// The buttons over the picture and the panel under it: a tap on the picture
/// fades them out and stops their taps, and another brings them back.
class _Chrome extends StatelessWidget {
  const _Chrome({required this.controller, required this.child});

  final WallpaperPreviewController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final visible = controller.chromeVisible.value;
      return IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 150),
          child: child,
        ),
      );
    });
  }
}

/// The downloaded picture, drawn from its cache file and decoded at no more
/// than [kWallpaperPreviewLongSide] on its long side.
class _Picture extends StatefulWidget {
  const _Picture({
    required this.file,
    required this.fit,
    required this.onFailed,
  });

  final File file;
  final BoxFit fit;
  final VoidCallback onFailed;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  // Kept across rebuilds: ResizeImage has no ==, so a provider made in
  // build would look new to Image each time and be resolved again.
  late ImageProvider _provider = _providerFor(widget.file);
  bool _reported = false;

  static ImageProvider _providerFor(File file) =>
      ContentImage.fileProviderFor(file, longSide: kWallpaperPreviewLongSide);

  @override
  void didUpdateWidget(_Picture old) {
    super.didUpdateWidget(old);
    if (old.file.path != widget.file.path) {
      _provider = _providerFor(widget.file);
      _reported = false;
    }
  }

  // Runs inside Image's build: the controller hears of it after the frame,
  // where it is free to change what the page shows.
  Widget _failed(BuildContext context, Object error, StackTrace? stack) {
    if (!_reported) {
      _reported = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFailed();
      });
    }
    return const SizedBox.shrink();
  }

  Widget _fadeIn(BuildContext context, Widget child, int? frame, bool sync) {
    // A picture shown whole does not cover the thumbnail under it, which
    // has a shape of its own (wallhaven's is a 16:9 crop of any picture):
    // it comes with a black box the size of the window, so the thumbnail
    // does not show beside it. The box is inside the fade, and is not there
    // at all when the picture fails, so the thumbnail shows until then.
    final shown = widget.fit == BoxFit.contain
        ? ColoredBox(color: Colors.black, child: child)
        : child;
    if (sync) return shown;
    return AnimatedOpacity(
      opacity: frame == null ? 0 : 1,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      child: shown,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      key: const ValueKey('wallpaper-picture'),
      image: _provider,
      fit: widget.fit,
      gaplessPlayback: true,
      frameBuilder: _fadeIn,
      errorBuilder: _failed,
    );
  }
}

/// The opaque panel under the picture: a progress line while a file loads,
/// one caption line (progress, result or hint), then the buttons: Save and
/// Share, under a full-width Set as wallpaper when the device can set one.
///
/// Results are said here and not in a floating notice, which would sit on
/// top of these buttons.
class _Panel extends StatelessWidget {
  const _Panel({required this.controller});

  final WallpaperPreviewController controller;

  // The kit's buttons are 44 tall. Each sits in a 48 tall tap target (2
  // above, 2 below), and the paddings around the rows give those 2 back, so
  // the panel measures as if the rows were 44: 12 above, 12 below, 8 under
  // the caption and 8 between Set and the row under it.
  static const double _reach = 2;

  static const _targets = <(IconData, String, WallpaperTarget)>[
    (Icons.home_outlined, 'Home screen', WallpaperTarget.home),
    (Icons.lock_outline_rounded, 'Lock screen', WallpaperTarget.lock),
    (Icons.smartphone_rounded, 'Both', WallpaperTarget.both),
  ];

  /// Asks where to set it. A row closes the sheet and starts the action;
  /// the result is a line in this panel.
  void _chooseTarget(BuildContext context) {
    KiroSheet.show<void>(
      context,
      title: 'Set as wallpaper',
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, title, target) in _targets)
              KiroListRow(
                icon: icon,
                title: title,
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(controller.setAs(target));
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    // The bottom system bar, and a cutout beside a window held sideways.
    final inset = MediaQuery.paddingOf(context);
    return Material(
      key: const ValueKey('wallpaper-panel'),
      // Opaque: the picture never shows through the buttons.
      color: KiroTokens.surfaceContainerLowest,
      shape: const Border(top: BorderSide(color: KiroTokens.outlineVariant)),
      // Under the content: painted over it, the hairline would cover half
      // of the 2 dp progress line.
      borderOnForeground: false,
      child: Obx(() {
        final busy = c.busy.value;
        final idle = c.isUsable && busy == WallpaperBusy.none;
        final caption = c.caption;
        // Then Set is the page's one primary action, and Save steps down.
        final canSet = c.canSet.value && !c.wallpaper.isVideo;
        final onSet = idle ? () => _chooseTarget(context) : null;
        const saveIcon = Icons.download_rounded;
        final saveLabel = c.wallpaper.isVideo ? 'Save video' : 'Save';
        final saving = busy == WallpaperBusy.saving;
        final onSave = idle ? c.save : null;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (c.fetching.value)
              LinearProgressIndicator(
                key: const ValueKey('wallpaper-progress'),
                // Indeterminate while the size is not known.
                value: c.progress.value,
                minHeight: 2,
                color: KiroTokens.primary,
                backgroundColor: KiroTokens.outlineVariant,
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(16 + inset.left, 12 - _reach,
                  16 + inset.right, 12 - _reach + inset.bottom),
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (caption != null) ...[
                        const SizedBox(height: _reach),
                        _captionRow(
                          caption,
                          onRetry: caption == WallpaperCaptions.pictureFailed
                              ? (idle ? c.retryPicture : null)
                              : null,
                          retry: caption == WallpaperCaptions.pictureFailed,
                        ),
                        const SizedBox(height: 8 - _reach),
                      ],
                      if (canSet) ...[
                        _target(
                          onSet,
                          KiroPrimaryButton(
                            icon: Icons.wallpaper_rounded,
                            label: 'Set as wallpaper',
                            loading: busy == WallpaperBusy.setting,
                            onPressed: onSet,
                          ),
                        ),
                        const SizedBox(height: 8 - 2 * _reach),
                      ],
                      Row(
                        key: const ValueKey('wallpaper-actions'),
                        children: [
                          Expanded(
                            child: _target(
                              onSave,
                              canSet
                                  ? KiroSecondaryButton(
                                      icon: saveIcon,
                                      label: saveLabel,
                                      loading: saving,
                                      onPressed: onSave,
                                    )
                                  : KiroPrimaryButton(
                                      icon: saveIcon,
                                      label: saveLabel,
                                      loading: saving,
                                      onPressed: onSave,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _target(
                              idle ? c.share : null,
                              KiroSecondaryButton(
                                icon: Icons.share_rounded,
                                label: 'Share',
                                loading: busy == WallpaperBusy.sharing,
                                onPressed: idle ? c.share : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  /// [button] with a tap target that reaches [_reach] above and below it.
  /// A tap on the button itself is the button's own; one tap is one call.
  static Widget _target(VoidCallback? onTap, Widget button) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _reach),
        child: button,
      ),
    );
  }

  static Widget _captionRow(String caption,
      {required bool retry, required VoidCallback? onRetry}) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              caption,
              key: const ValueKey('wallpaper-caption'),
              // The longest line (a picture too large to preview) needs
              // three on a narrow phone with large text.
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: kKiroCaption,
            ),
          ),
        ),
        if (retry)
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: KiroTokens.onSurface,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Retry'),
          ),
      ],
    );
  }
}
