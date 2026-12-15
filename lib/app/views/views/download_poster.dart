import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';

/// Finds a poster in the image cache without touching the network: the file
/// CachedNetworkImage saved when the poster was last shown online, or null.
typedef PosterFileLookup = Future<File?> Function(String url);

Future<File?> _cachedPosterFile(String url) async {
  try {
    final info = await CachedNetworkImageProvider.defaultCacheManager
        .getFileFromCache(url);
    final file = info?.file;
    if (file == null || !await file.exists()) return null;
    return file;
  } catch (_) {
    return null;
  }
}

/// A download's poster on the offline home: from the image cache only --
/// never a request, never a broken image. A poster that was never cached
/// (or an empty url) is a [TitleTile].
///
/// Decoded at the size of its box ([width] x device pixel ratio), so a
/// 64 dp thumbnail never holds a full-size poster in memory.
class DownloadPoster extends StatefulWidget {
  final String url;
  final String title;
  final double width;
  final double height;
  final double titleSize;
  final Alignment alignment;

  /// Swapped in tests; the image cache in the app.
  static PosterFileLookup lookup = _cachedPosterFile;

  /// Answers already looked up this session, so scrolling back to a card or
  /// rebuilding the home does not flash the placeholder again.
  static final Map<String, File?> _known = {};
  static final Map<String, Future<File?>> _pending = {};

  @visibleForTesting
  static void resetForTest() {
    _known.clear();
    _pending.clear();
    lookup = _cachedPosterFile;
  }

  const DownloadPoster({
    super.key,
    required this.url,
    required this.title,
    required this.width,
    required this.height,
    this.titleSize = 9,
    this.alignment = Alignment.center,
  });

  @override
  State<DownloadPoster> createState() => _DownloadPosterState();
}

class _DownloadPosterState extends State<DownloadPoster> {
  File? _file;
  bool _resolved = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(DownloadPoster old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _resolved = false;
      _file = null;
      _resolve();
    }
  }

  void _resolve() {
    if (widget.url.isEmpty) return;
    final url = widget.url;
    if (DownloadPoster._known.containsKey(url)) {
      _file = DownloadPoster._known[url];
      _resolved = true;
      return;
    }
    final future = DownloadPoster._pending[url] ??=
        DownloadPoster.lookup(url).catchError((Object _) => null);
    future.then((file) {
      DownloadPoster._known[url] = file;
      DownloadPoster._pending.remove(url);
      if (!mounted || widget.url != url) return;
      setState(() {
        _file = file;
        _resolved = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    final file = _file;
    if (widget.url.isEmpty || (_resolved && file == null)) {
      child = TitleTile(title: widget.title, fontSize: widget.titleSize);
    } else if (file == null) {
      child = const ColoredBox(color: KiroTokens.surfaceContainerHigh);
    } else {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
      child = Image.file(
        file,
        fit: BoxFit.cover,
        alignment: widget.alignment,
        cacheWidth: (widget.width * dpr).round(),
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) =>
            TitleTile(title: widget.title, fontSize: widget.titleSize),
      );
    }
    return SizedBox(width: widget.width, height: widget.height, child: child);
  }
}

/// A poster that was never cached: a colour picked from the title, so the
/// same title always gets the same tile, with the title written on it.
class TitleTile extends StatelessWidget {
  final String title;
  final double fontSize;
  const TitleTile({super.key, required this.title, this.fontSize = 9});

  /// Deep, muted shades that sit under the Kiro blues on the near-black
  /// surface -- never louder than the accent itself.
  static const _palette = <Color>[
    Color(0xFF1E3A6E), // deep blue
    Color(0xFF0E4A5E), // deep cyan
    Color(0xFF33467E), // secondary-container
    Color(0xFF3B2C5E), // indigo
    Color(0xFF4A2A4A), // plum
    Color(0xFF1F4D3A), // pine
    Color(0xFF4A3524), // umber
    Color(0xFF2E3B4E), // slate
  ];

  static Color colorFor(String title) {
    var h = 0;
    for (final c in title.trim().toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return _palette[h % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final base = colorFor(title);
    final shown = title.trim().isEmpty ? kAppName : title.trim();
    return DecoratedBox(
      key: const ValueKey('title-tile'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(base, Colors.white, 0.08)!,
            Color.lerp(base, Colors.black, 0.35)!,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Text(
            shown,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: KiroTokens.bodyFont,
              color: KiroTokens.onSurface.withValues(alpha: 0.92),
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }
}
