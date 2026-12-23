import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// A network picture for the News and Wallpapers tabs: always decoded to a
/// bound, loaded through one of the content caches (15 s timeout, six at a
/// time), and with three states that look different:
///
/// - no [url] → the plain surface box;
/// - loading / loaded → the surface box with the picture fading in over it;
/// - failed → the surface box with a small broken-image glyph.
///
/// A failed picture loads again when [retryToken] changes (pull to refresh
/// passes the feed's reload count), and when its tile scrolls away and back:
/// that is a new State, and Flutter does not cache a failed load.
///
/// When [url] changes under a picture that is showing, that picture stays
/// up until the new one has its first frame (no flash of the empty box on a
/// refresh); the new one then replaces it with no fade.
///
/// It fills the box its parent gives it, so the parent sizes it.
class ContentImage extends StatefulWidget {
  const ContentImage({
    super.key,
    required this.url,
    required this.cache,
    this.cacheWidth,
    this.cacheHeight,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.background = AppColors.surface,
    this.retryToken,
    this.onError,
    this.fadeDuration = const Duration(milliseconds: 90),
  }) : assert((cacheWidth == null) != (cacheHeight == null),
            'Give exactly one of cacheWidth and cacheHeight.');

  final String url;
  final ContentCache cache;

  /// The decode bound, in physical pixels. Exactly one of the two: the other
  /// side follows the picture's shape.
  final int? cacheWidth;
  final int? cacheHeight;
  final BoxFit fit;
  final Alignment alignment;

  /// The box under the picture: what shows while it loads, when it fails,
  /// and beside a picture that does not fill the box ([BoxFit.contain]).
  final Color background;

  /// Change it to load a failed picture again. A picture that has not failed
  /// is left alone.
  final Object? retryToken;

  /// Called after the frame in which a load fails: once for the first load,
  /// and once more for each retry or new [url] that fails. Flutter may try a
  /// failed picture again by itself (when a route is pushed over it, on
  /// rotation); those extra tries are not reported, unless the picture came
  /// good in between.
  final VoidCallback? onError;

  /// How long a picture that was not ready at once takes to fade in over the
  /// box. 90 ms unless a page asks for a slower one (an article's pictures);
  /// zero shows it as soon as it is decoded.
  final Duration fadeDuration;

  /// Replaces the network provider in tests.
  @visibleForTesting
  static ImageProvider Function(String url)? debugProvider;

  /// Replaces the file provider in tests.
  @visibleForTesting
  static ImageProvider Function(File file)? debugFileProvider;

  /// The provider a [ContentImage] with these arguments draws: the cached
  /// network file, decoded no larger than the bound and never enlarged.
  static ImageProvider providerFor(String url, ContentCache cache,
          {int? cacheWidth, int? cacheHeight}) =>
      ResizeImage.resizeIfNeeded(
          cacheWidth,
          cacheHeight,
          debugProvider?.call(url) ??
              CachedNetworkImageProvider(url, cacheManager: cache.manager));

  /// Drops the decoded picture from Flutter's image cache (not the file).
  static Future<bool> evict(String url, ContentCache cache,
          {int? cacheWidth, int? cacheHeight}) =>
      providerFor(url, cache, cacheWidth: cacheWidth, cacheHeight: cacheHeight)
          .evict();

  /// A downloaded picture scaled to fit inside a [longSide] square, keeping
  /// its shape and never enlarged. The wallpaper preview draws its file with
  /// it.
  static ImageProvider fileProviderFor(File file, {required int longSide}) =>
      ResizeImage(debugFileProvider?.call(file) ?? FileImage(file),
          width: longSide, height: longSide, policy: ResizeImagePolicy.fit);

  @override
  State<ContentImage> createState() => _ContentImageState();
}

class _ContentImageState extends State<ContentImage> {
  // Kept across rebuilds. ResizeImage has no ==, so a provider made in build
  // would look new to Image on every rebuild, and a failed picture would hit
  // the network again each time its parent rebuilt.
  ImageProvider? _provider;

  // Keys the Image, so a retry starts from a clean element.
  int _attempt = 0;

  // The last thing this Image did was fail. Cleared by a retry and by a
  // frame: Flutter resolves a failed picture again whenever the Image's
  // dependencies change, so it can come good with no retry from here.
  bool _failed = false;

  // This Image element has drawn a picture, and (gaplessPlayback) still
  // holds it while a new provider loads.
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _provider = _makeProvider();
  }

  ImageProvider? _makeProvider() => widget.url.isEmpty
      ? null
      : ContentImage.providerFor(widget.url, widget.cache,
          cacheWidth: widget.cacheWidth, cacheHeight: widget.cacheHeight);

  @override
  void didUpdateWidget(ContentImage old) {
    super.didUpdateWidget(old);
    final another = old.url != widget.url ||
        old.cache != widget.cache ||
        old.cacheWidth != widget.cacheWidth ||
        old.cacheHeight != widget.cacheHeight;
    if (another) {
      // The same Image element takes the new provider and keeps its old
      // picture until the new one is ready (gaplessPlayback, with _shown
      // holding the fade open). After a failure there is no picture to
      // keep, and Image would go on showing the old error until the new
      // picture arrived; and with no url there is no Image at all. Start
      // clean in both cases.
      _provider = _makeProvider();
      if (_failed || _provider == null) _restart();
    } else if (_failed && old.retryToken != widget.retryToken) {
      // The key is a SynchronousFuture (ResizeImage over the cached network
      // provider), so this eviction is done before the new Image resolves
      // and cannot throw the retry's own load out of the cache.
      _provider?.evict();
      _provider = _makeProvider();
      _restart();
    }
  }

  void _restart() {
    _attempt++;
    _failed = false;
    _shown = false;
  }

  // Runs inside Image's build, so it only notes the failure; the callback
  // waits for the end of the frame, where its owner is free to setState.
  Widget _onLoadFailed(BuildContext context, Object error, StackTrace? stack) {
    if (!_failed) {
      _failed = true;
      final attempt = _attempt;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _failed && attempt == _attempt) widget.onError?.call();
      });
    }
    return const Center(
      child: Icon(Icons.broken_image_outlined,
          size: 20, color: AppColors.textFaint),
    );
  }

  // Runs inside Image's build, and only when the Image has no error to
  // show, so a frame here means a picture is on screen: it notes that and
  // asks for no rebuild.
  //
  // `frame` alone cannot drive the fade: Image sets it back to null when its
  // provider changes, while it goes on drawing the old picture, which would
  // then fade out and leave the empty box until the new one arrived.
  Widget _fadeIn(BuildContext context, Widget child, int? frame, bool sync) {
    if (frame != null) {
      _shown = true;
      _failed = false;
    }
    if (sync) return child;
    return AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: widget.fadeDuration,
      curve: Curves.easeOut,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    return ColoredBox(
      color: widget.background,
      child: SizedBox.expand(
        child: provider == null
            ? null
            : Image(
                key: ValueKey<int>(_attempt),
                image: provider,
                fit: widget.fit,
                alignment: widget.alignment,
                gaplessPlayback: true,
                frameBuilder: _fadeIn,
                errorBuilder: _onLoadFailed,
              ),
      ),
    );
  }
}
