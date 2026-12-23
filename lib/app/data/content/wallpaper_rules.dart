import 'dart:typed_data';

import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart' show columnsForWidth;

// The Wallpapers tab's numbers and small rules, kept apart from the widgets
// so each is tested as arithmetic. Which URL a tile loads and what shape it
// has are next to the model, in wallpaper.dart.

/// A grid tile is decoded at its slot's width in physical pixels, and never
/// below or above these.
const kWallpaperTileMinDecode = 160;
const kWallpaperTileMaxDecode = 480;

/// The longest side the preview decodes a downloaded picture to.
const kWallpaperPreviewLongSide = 2400;

/// Columns of the wallpaper masonry for a window this wide: two on a phone,
/// three from 600 dp, four from 900 dp.
///
/// Not `posterGridColumns`: that one is for small portrait posters, and its
/// three, four and six columns would make a 16:9 tile 104 dp wide on a phone.
int wallpaperGridColumns(double windowWidth) {
  if (windowWidth >= 900) return 4;
  if (windowWidth >= 600) return 3;
  return 2;
}

/// The gap between two wallpaper tiles, across and down (the poster grids'
/// `kPosterGap`).
const double kWallpaperGap = 8;

/// Widest a wallpaper tile gets on a tablet: a wider grid gains columns
/// instead of bigger tiles.
const double kWallpaperTabletMaxTile = 200;

/// Fewest columns the masonry has on a tablet, however narrow its pane.
const int _kWallpaperTabletMinColumns = 3;

/// Columns of the wallpaper masonry.
///
/// On a phone [width] is the window's and the rule is [wallpaperGridColumns],
/// as it always was. On a tablet [width] is what the tiles share (the width
/// the grid is given, less its side gutters) and there are as many columns
/// as keep a tile at most [kWallpaperTabletMaxTile] wide: inside the shell
/// the page is narrower than the window by the rail, and a count taken from
/// the window made the tiles of every pane a different size.
int wallpaperColumnsForWidth(double width, {required bool tablet}) {
  if (!tablet) return wallpaperGridColumns(width);
  return columnsForWidth(
    width,
    maxTile: kWallpaperTabletMaxTile,
    gap: kWallpaperGap,
    min: _kWallpaperTabletMinColumns,
  );
}

int _physical(double logical, double devicePixelRatio, int min, int max) {
  final pixels = logical * devicePixelRatio;
  // An unbounded slot, or a ratio that is not a number: the largest bound,
  // rather than an exception from round().
  if (!pixels.isFinite) return max;
  return pixels.round().clamp(min, max);
}

/// The decode bound of a grid tile: its width in physical pixels, clamped to
/// [kWallpaperTileMinDecode]…[kWallpaperTileMaxDecode].
///
/// `ResizeImage` never enlarges, so a 432×243 wallhaven thumbnail is decoded
/// at 432×243 at most (about 0.42 MB) and a 474×842 Pinterest file at 474×842
/// (about 1.6 MB), whatever this returns.
int wallpaperTileCacheWidth(
        {required double tileWidth, required double devicePixelRatio}) =>
    _physical(tileWidth, devicePixelRatio, kWallpaperTileMinDecode,
        kWallpaperTileMaxDecode);

/// The decode bound of a live wallpaper's poster in the preview: the screen's
/// height in physical pixels, clamped to 800…1920. Posters are at most
/// 720×1280 on the server.
int wallpaperPosterCacheHeight(
        {required double screenHeight, required double devicePixelRatio}) =>
    _physical(screenHeight, devicePixelRatio, 800, 1920);

final RegExp _wallhavenSource = RegExp(r'^wh_([a-z0-9]{4,8})$');
final RegExp _pinterestSource = RegExp(r'^[0-9]{6,}$');

/// The page a wallpaper came from, worked out from its `sourceId`:
/// `wh_<id>` is wallhaven, a run of six or more digits is a Pinterest pin.
/// Null for anything else: the id goes into a URL that is opened, so it is
/// matched whole and nothing is guessed.
({String label, String url})? wallpaperSource(Wallpaper w) {
  final id = w.sourceId;
  final wallhaven = _wallhavenSource.firstMatch(id);
  if (wallhaven != null) {
    return (
      label: 'wallhaven.cc',
      url: 'https://wallhaven.cc/w/${wallhaven.group(1)}',
    );
  }
  if (_pinterestSource.hasMatch(id)) {
    return (
      label: 'pinterest.com',
      url: 'https://www.pinterest.com/pin/$id/',
    );
  }
  return null;
}

/// The pills over the grid.
enum WallpaperFilter {
  all('All'),
  images('Images'),
  live('Live');

  const WallpaperFilter(this.label);

  final String label;

  /// The `type` the list is asked for; null is every wallpaper.
  WallpaperKind? get kind => switch (this) {
        WallpaperFilter.all => null,
        WallpaperFilter.images => WallpaperKind.image,
        WallpaperFilter.live => WallpaperKind.video,
      };
}

/// How much of a downloaded picture is read to learn its size: a JPEG's
/// frame header can sit behind its EXIF and colour-profile segments.
const kImageHeadBytes = 65536;

/// The most pixels a picture that is unpacked whole may have and still be
/// decoded for the preview. Unpacked, 24 megapixels are about 96 MB.
const kPreviewMaxPixels = 24000000;

bool _startsWith(Uint8List bytes, List<int> magic) {
  if (bytes.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) return false;
  }
  return true;
}

const _pngMagic = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
const _jpegMagic = <int>[0xFF, 0xD8];

int _u16(Uint8List b, int at) => (b[at] << 8) | b[at + 1];

int _u32(Uint8List b, int at) =>
    (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];

({int width, int height})? _sized(int width, int height) =>
    width > 0 && height > 0 ? (width: width, height: height) : null;

/// A JPEG's size, from the first frame header (`FF C0` baseline, `FF C1`
/// extended, `FF C2` progressive) among its segments.
({int width, int height})? _jpegSize(Uint8List b) {
  var at = 2;
  while (at + 1 < b.length) {
    if (b[at] != 0xFF) return null;
    final marker = b[at + 1];
    if (marker == 0xFF) {
      // A fill byte: any number of them may come before a marker.
      at++;
      continue;
    }
    if (marker == 0xC0 || marker == 0xC1 || marker == 0xC2) {
      // Marker, a length, the sample precision, then height and width.
      if (at + 9 > b.length) return null;
      return _sized(_u16(b, at + 7), _u16(b, at + 5));
    }
    // The picture data, or the end: a frame header would have come first.
    if (marker == 0xDA || marker == 0xD9) return null;
    // Markers that stand alone, with no length after them.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
      at += 2;
      continue;
    }
    if (at + 4 > b.length) return null;
    final length = _u16(b, at + 2);
    // The length counts its own two bytes.
    if (length < 2) return null;
    at += 2 + length;
  }
  return null;
}

/// The size in pixels a PNG or JPEG file says it has, read from its first
/// bytes ([kImageHeadBytes] of them are enough). Nothing is decoded.
///
/// Null for any other kind of file, for a buffer that ends before the size,
/// and for a zero size. Never throws.
({int width, int height})? imagePixelSize(Uint8List head) {
  try {
    if (_startsWith(head, _pngMagic)) {
      // The first chunk is always the header: its length and name, then the
      // width at 16 and the height at 20.
      if (head.length < 24) return null;
      return _sized(_u32(head, 16), _u32(head, 20));
    }
    if (_startsWith(head, _jpegMagic)) return _jpegSize(head);
    return null;
  } catch (_) {
    return null;
  }
}

/// Whether a picture of this size is left out of the preview.
///
/// A PNG is unpacked at its full size before it is scaled down (about
/// 170 MB for a 10335×4134 one), so the preview's decode bound does not
/// protect a phone with little memory from it. A JPEG is scaled while it is
/// decoded, and is never too large.
bool previewTooLarge(
    {required bool isJpeg, required int width, required int height}) {
  if (isJpeg || width <= 0 || height <= 0) return false;
  // width × height > the limit, without the product: sizes no real picture
  // has (a PNG's header holds 32 bits each) must not wrap round to "small".
  return width > kPreviewMaxPixels ~/ height;
}

/// [previewTooLarge] for a file's first bytes. A size that cannot be read is
/// not too large: the decoder then says what it makes of the file.
bool headTooLargeToPreview(Uint8List head) {
  final size = imagePixelSize(head);
  if (size == null) return false;
  return previewTooLarge(
    isJpeg: _startsWith(head, _jpegMagic),
    width: size.width,
    height: size.height,
  );
}
