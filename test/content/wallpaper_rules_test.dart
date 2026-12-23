import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';

import 'content_test_support.dart';

Wallpaper _from(String sourceId) => Wallpaper(
      id: 'w',
      title: 't',
      fileUrl: 'https://w.wallhaven.cc/full/ab/wallhaven-ab0001.jpg',
      sourceId: sourceId,
    );

void main() {
  test('the decode bounds', () {
    expect(kWallpaperTileMinDecode, 160);
    expect(kWallpaperTileMaxDecode, 480);
    expect(kWallpaperPreviewLongSide, 2400);
  });

  group('wallpaperGridColumns', () {
    test('two below 600, three from 600, four from 900', () {
      expect(wallpaperGridColumns(360), 2);
      expect(wallpaperGridColumns(599), 2);
      expect(wallpaperGridColumns(600), 3);
      expect(wallpaperGridColumns(899), 3);
      expect(wallpaperGridColumns(900), 4);
      expect(wallpaperGridColumns(1280), 4);
    });

    test('a width that is no width is still a grid', () {
      expect(wallpaperGridColumns(0), 2);
      expect(wallpaperGridColumns(double.nan), 2);
      expect(wallpaperGridColumns(double.infinity), 4);
    });
  });

  group('wallpaperColumnsForWidth', () {
    test('a phone keeps the rule by its window', () {
      for (final w in <double>[0, 360, 390, 599, 600, 832, 899, 900, 1280]) {
        expect(wallpaperColumnsForWidth(w, tablet: false),
            wallpaperGridColumns(w),
            reason: '$w');
      }
      expect(wallpaperColumnsForWidth(390, tablet: false), 2);
      expect(wallpaperColumnsForWidth(832, tablet: false), 3);
      expect(wallpaperColumnsForWidth(double.nan, tablet: false), 2);
    });

    test('a tablet has as many as keep a tile at most 200 dp wide', () {
      expect(kWallpaperTabletMaxTile, 200);
      // What the tiles share in a 688-wide pane (upright, beside the rail)
      // and a 944-wide one (sideways), less the 24 dp gutters.
      expect(wallpaperColumnsForWidth(688 - 48, tablet: true), 4);
      expect(wallpaperColumnsForWidth(944 - 48, tablet: true), 5);
      // A pushed page: the whole window.
      expect(wallpaperColumnsForWidth(776 - 48, tablet: true), 4);
      expect(wallpaperColumnsForWidth(1164 - 48, tablet: true), 6);
      // Exactly n tiles of 200 and their 8 dp gaps is n columns, not n + 1.
      expect(wallpaperColumnsForWidth(4 * 200 + 3 * 8, tablet: true), 4);
      expect(wallpaperColumnsForWidth(4 * 200 + 3 * 8 + 1, tablet: true), 5);
    });

    test('a tablet never has fewer than three', () {
      expect(wallpaperColumnsForWidth(300, tablet: true), 3);
      expect(wallpaperColumnsForWidth(0, tablet: true), 3);
      expect(wallpaperColumnsForWidth(-20, tablet: true), 3);
      expect(wallpaperColumnsForWidth(double.nan, tablet: true), 3);
      expect(wallpaperColumnsForWidth(double.infinity, tablet: true), 3);
    });
  });

  group('wallpaperTileCacheWidth', () {
    test('the slot in physical pixels, clamped to 160…480', () {
      expect(wallpaperTileCacheWidth(tileWidth: 160, devicePixelRatio: 2), 320);
      // 485 clamped.
      expect(wallpaperTileCacheWidth(tileWidth: 176.4, devicePixelRatio: 2.75),
          480);
      expect(wallpaperTileCacheWidth(tileWidth: 160, devicePixelRatio: 3), 480);
      expect(wallpaperTileCacheWidth(tileWidth: 180, devicePixelRatio: 1), 180);
      expect(wallpaperTileCacheWidth(tileWidth: 40, devicePixelRatio: 1), 160);
    });

    test('a slot with no width never throws', () {
      expect(
          wallpaperTileCacheWidth(
              tileWidth: double.infinity, devicePixelRatio: 2),
          480);
      expect(
          wallpaperTileCacheWidth(tileWidth: double.nan, devicePixelRatio: 2),
          480);
      expect(wallpaperTileCacheWidth(tileWidth: 0, devicePixelRatio: 2), 160);
      expect(wallpaperTileCacheWidth(tileWidth: -5, devicePixelRatio: 2), 160);
      expect(
          wallpaperTileCacheWidth(
              tileWidth: 180, devicePixelRatio: double.infinity),
          480);
    });

    test('decode against slot on the 1080×2400 phone of the spec', () {
      // 393 dp wide at 2.75×, two columns, 16 dp gutters, one 8 dp gap.
      const dpr = 2.75;
      const tile = (393 - 32 - 8) / 2;
      expect(tile, 176.5);
      expect(wallpaperGridColumns(393), 2);
      final slot = (tile * dpr).round();
      expect(slot, 485);
      // The bound never asks for more than the hosts' files hold…
      expect(
          wallpaperTileCacheWidth(tileWidth: tile, devicePixelRatio: dpr), 480);
      // …and those are 432 px (wallhaven) and 474 px (Pinterest) wide, so
      // the slot enlarges them by this much. The spec allows 1.15 for a
      // 1080-pixel-wide phone.
      const wallhaven = 432;
      const pinterest = 474;
      expect(slot / wallhaven, closeTo(1.12, 0.005));
      expect(slot / pinterest, closeTo(1.02, 0.005));
      expect(slot / wallhaven, lessThan(1.15));
      expect(slot / pinterest, lessThan(1.15));
    });
  });

  group('wallpaperPosterCacheHeight', () {
    test('the screen in physical pixels, clamped to 800…1920', () {
      expect(
          wallpaperPosterCacheHeight(screenHeight: 873, devicePixelRatio: 2.75),
          1920);
      expect(wallpaperPosterCacheHeight(screenHeight: 800, devicePixelRatio: 1),
          800);
      expect(wallpaperPosterCacheHeight(screenHeight: 640, devicePixelRatio: 1),
          800);
      expect(wallpaperPosterCacheHeight(screenHeight: 700, devicePixelRatio: 2),
          1400);
    });

    test('a screen with no height never throws', () {
      expect(
          wallpaperPosterCacheHeight(
              screenHeight: double.infinity, devicePixelRatio: 1),
          1920);
      expect(
          wallpaperPosterCacheHeight(
              screenHeight: double.nan, devicePixelRatio: 1),
          1920);
      expect(wallpaperPosterCacheHeight(screenHeight: 0, devicePixelRatio: 3),
          800);
    });
  });

  group('wallpaperSource', () {
    test('a wallhaven id', () {
      final s = wallpaperSource(_from('wh_8gpwmy'));
      expect(s, isNotNull);
      expect(s!.label, 'wallhaven.cc');
      expect(s.url, 'https://wallhaven.cc/w/8gpwmy');
    });

    test('a Pinterest pin id', () {
      final s = wallpaperSource(_from('617837642705325786'));
      expect(s, isNotNull);
      expect(s!.label, 'pinterest.com');
      expect(s.url, 'https://www.pinterest.com/pin/617837642705325786/');
    });

    test('the shortest ids that count', () {
      expect(wallpaperSource(_from('wh_abcd'))!.url,
          'https://wallhaven.cc/w/abcd');
      expect(wallpaperSource(_from('wh_abcd1234'))!.url,
          'https://wallhaven.cc/w/abcd1234');
      expect(wallpaperSource(_from('123456'))!.url,
          'https://www.pinterest.com/pin/123456/');
    });

    test('anything else has no source page', () {
      for (final id in [
        '',
        'abc',
        'wh_',
        'wh_../x',
        // 40 hex characters.
        'da39a3ee5e6b4b0d3255bfef95601890afd80709',
        'wh_abc',
        'wh_abcd12345',
        'wh_ABCDEF',
        '12345',
        ' wh_8gpwmy',
        'wh_8gpwmy\n',
        'wh_8gpwmy/../../x',
        '617837642705325786?x=1',
        '6178376427053257a6',
      ]) {
        expect(wallpaperSource(_from(id)), isNull, reason: '"$id"');
      }
    });

    test('the fixtures have the sources the API has today', () {
      expect(wallpaperSource(wallpaperFixture(1))!.label, 'wallhaven.cc');
      expect(wallpaperSource(wallpaperFixture(2, pinterest: true))!.label,
          'pinterest.com');
      expect(wallpaperSource(wallpaperFixture(4, video: true))!.label,
          'pinterest.com');
    });
  });

  group('WallpaperFilter', () {
    test('labels and kinds', () {
      expect(WallpaperFilter.values,
          [WallpaperFilter.all, WallpaperFilter.images, WallpaperFilter.live]);
      expect([for (final f in WallpaperFilter.values) f.label],
          ['All', 'Images', 'Live']);
      expect(WallpaperFilter.all.kind, isNull);
      expect(WallpaperFilter.images.kind, WallpaperKind.image);
      expect(WallpaperFilter.live.kind, WallpaperKind.video);
    });
  });

  group('imagePixelSize', () {
    test('a PNG: the two sizes of its first chunk', () {
      final head = pngHeader(10335, 4134);
      expect(head, hasLength(24));
      expect(imagePixelSize(head), (width: 10335, height: 4134));
      expect(
          imagePixelSize(pngHeader(3840, 2160)), (width: 3840, height: 2160));
      expect(imagePixelSize(kOnePixelPng), (width: 1, height: 1));
    });

    test('a JPEG: the first frame header, baseline, extended or progressive',
        () {
      for (final sof in [0xC0, 0xC1, 0xC2]) {
        expect(imagePixelSize(jpegHeader(12000, 8000, sof: sof)),
            (width: 12000, height: 8000),
            reason: 'FF ${sof.toRadixString(16)}');
      }
      expect(imagePixelSize(jpegHeader(736, 1308)), (width: 736, height: 1308));
    });

    test('a JPEG whose markers are padded with fill bytes', () {
      // SOI, then FF FF FF C0: any number of FF may come before a marker.
      final head = Uint8List.fromList([
        0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xC0, 0x00, 0x11, 0x08, //
        0x01, 0x00, 0x02, 0x00, 0x03, 0x01,
      ]);
      expect(imagePixelSize(head), (width: 512, height: 256));
    });

    test('anything else is unknown', () {
      expect(imagePixelSize(Uint8List(0)), isNull);
      expect(
          imagePixelSize(Uint8List.fromList(
              [0x13, 0x37, 0xC0, 0xFF, 0xEE, 0x00, 0x42, 0x99, 0x10, 0x7F])),
          isNull);
      // WebP and GIF are not read.
      expect(
          imagePixelSize(Uint8List.fromList(
              [0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])),
          isNull);
    });

    test('a buffer that ends too soon is unknown, and nothing throws', () {
      final png = pngHeader(10335, 4134);
      for (var n = 0; n < png.length; n++) {
        expect(imagePixelSize(Uint8List.sublistView(png, 0, n)), isNull,
            reason: 'png cut at $n');
      }
      final jpeg = jpegHeader(12000, 8000);
      // The frame header's sizes end 9 bytes after its marker.
      final end = jpeg.length - 10;
      for (var n = 0; n < end; n++) {
        expect(imagePixelSize(Uint8List.sublistView(jpeg, 0, n)), isNull,
            reason: 'jpeg cut at $n');
      }
      expect(imagePixelSize(Uint8List.sublistView(jpeg, 0, end)),
          (width: 12000, height: 8000));
    });

    test('a zero size is unknown', () {
      expect(imagePixelSize(pngHeader(0, 4134)), isNull);
      expect(imagePixelSize(pngHeader(10335, 0)), isNull);
      expect(imagePixelSize(jpegHeader(0, 8000)), isNull);
      expect(imagePixelSize(jpegHeader(12000, 0)), isNull);
    });

    test('a JPEG with no frame header before its picture data is unknown', () {
      // SOI, a segment, then SOS (the picture data) with no SOF first.
      expect(
          imagePixelSize(Uint8List.fromList([
            0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, //
            0xFF, 0xDA, 0x00, 0x08, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x01, 0x00,
            0x02, 0x00,
          ])),
          isNull);
      // A segment whose length is below the two bytes of the length itself:
      // it would never move on.
      expect(
          imagePixelSize(Uint8List.fromList([
            0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x00, 0xFF, 0xE0, 0x00, 0x01, //
            0xFF, 0xC0, 0x00, 0x11, 0x08, 0x01, 0x00, 0x02, 0x00,
          ])),
          isNull);
      // Not a marker where one must be.
      expect(
          imagePixelSize(Uint8List.fromList(
              [0xFF, 0xD8, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77])),
          isNull);
    });
  });

  group('previewTooLarge', () {
    test('the limit is 24 megapixels, and the head is 64 KiB', () {
      expect(kPreviewMaxPixels, 24000000);
      expect(kImageHeadBytes, 65536);
    });

    test('a PNG above 24 megapixels is too large; at the limit it is not', () {
      bool png(int w, int h) =>
          previewTooLarge(isJpeg: false, width: w, height: h);
      expect(png(10335, 4134), isTrue);
      expect(png(3840, 2160), isFalse);
      expect(png(6000, 4000), isFalse);
      expect(png(4000, 6000), isFalse);
      expect(png(6001, 4000), isTrue);
      expect(png(4000, 6001), isTrue);
    });

    test('a JPEG never is: it is scaled while it is decoded', () {
      expect(
          previewTooLarge(isJpeg: true, width: 12000, height: 8000), isFalse);
      expect(
          previewTooLarge(isJpeg: true, width: 65535, height: 65535), isFalse);
    });

    test('sizes no picture has do not wrap round to "small"', () {
      expect(
          previewTooLarge(isJpeg: false, width: 0xFFFFFFFF, height: 0xFFFFFFFF),
          isTrue);
      expect(previewTooLarge(isJpeg: false, width: 0, height: 0), isFalse);
      expect(
          previewTooLarge(isJpeg: false, width: -5, height: 9000000), isFalse);
    });
  });

  group('headTooLargeToPreview', () {
    test('reads the kind and the size from the same bytes', () {
      expect(headTooLargeToPreview(pngHeader(10335, 4134)), isTrue);
      expect(headTooLargeToPreview(pngHeader(6001, 4000)), isTrue);
      expect(headTooLargeToPreview(pngHeader(6000, 4000)), isFalse);
      expect(headTooLargeToPreview(pngHeader(3840, 2160)), isFalse);
      expect(headTooLargeToPreview(jpegHeader(12000, 8000)), isFalse);
      expect(headTooLargeToPreview(kOnePixelPng), isFalse);
    });

    test('an unknown size is not too large', () {
      expect(headTooLargeToPreview(Uint8List(0)), isFalse);
      expect(
          headTooLargeToPreview(Uint8List.fromList(
              [0x13, 0x37, 0xC0, 0xFF, 0xEE, 0x00, 0x42, 0x99, 0x10, 0x7F])),
          isFalse);
      expect(
          headTooLargeToPreview(
              Uint8List.sublistView(pngHeader(10335, 4134), 0, 20)),
          isFalse);
    });
  });
}
