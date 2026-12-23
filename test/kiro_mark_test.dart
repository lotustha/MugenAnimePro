import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

Widget _host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

// The canvas the mark is painted on.
Finder _canvas() => find.descendant(
      of: find.byType(KiroMark),
      matching: find.byType(CustomPaint),
    );

// Where the Android resources are, from the package root the tests run in.
const _res = 'android/app/src/main/res';

// The status-bar drawing of the mark: 24 dp in each density folder.
const _statusIcon = 'ic_stat_kiro';
const _statusIconPx = <String, int>{
  'mdpi': 24,
  'hdpi': 36,
  'xhdpi': 48,
  'xxhdpi': 72,
  'xxxhdpi': 96,
};

File _statusIconFile(String density) =>
    File('$_res/drawable-$density/$_statusIcon.png');

class _Bitmap {
  const _Bitmap(this.width, this.height, this.rgba);
  final int width;
  final int height;
  final Uint8List rgba;

  int alpha(int x, int y) => rgba[(y * width + x) * 4 + 3];

  /// How much of the image is drawn, 0 to 1.
  double get coverage {
    var sum = 0;
    for (var i = 3; i < rgba.length; i += 4) {
      sum += rgba[i];
    }
    return sum / 255 / (width * height);
  }
}

Future<_Bitmap> _decode(File file) async {
  final codec = await ui.instantiateImageCodec(await file.readAsBytes());
  final image = (await codec.getNextFrame()).image;
  final data =
      await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  final bitmap =
      _Bitmap(image.width, image.height, data!.buffer.asUint8List());
  image.dispose();
  return bitmap;
}

// The status icon keeps the sun and the M of the 88-unit design and brings
// the horizon in to x 12..76, y 46.5..50.5, so the drawing is 64 units wide
// and centred on (44, 33.25). Those 64 units are 22 of the icon's 24 dp.
int _statusX(double u, int px) => ((12 + (u - 44) * 22 / 64) * px / 24).floor();
int _statusY(double v, int px) =>
    ((12 + (v - 33.25) * 22 / 64) * px / 24).floor();

/// The Android resources a `@type/name` reference (a bare name is a
/// drawable, as flutter_local_notifications reads it) can resolve to.
List<File> _resourceFiles(String reference, String extension) {
  final parts = reference.replaceFirst('@', '').split('/');
  final type = parts.length == 2 ? parts.first : 'drawable';
  return [
    for (final dir in Directory(_res).listSync().whereType<Directory>())
      // drawable, drawable-xhdpi, drawable-anydpi-v26, ...
      if (dir.uri.pathSegments
          .lastWhere((segment) => segment.isNotEmpty)
          .split('-')
          .first ==
          type)
        File.fromUri(dir.uri.resolve('${parts.last}.$extension')),
  ].where((file) => file.existsSync()).toList();
}

bool _isAdaptiveIcon(String reference) => _resourceFiles(reference, 'xml')
    .any((file) => file.readAsStringSync().contains('<adaptive-icon'));

void main() {
  group('KiroMark', () {
    testWidgets('keeps the 88 x 54 box of the design at any width', (t) async {
      await t.pumpWidget(_host(const KiroMark()));
      expect(t.getSize(find.byType(KiroMark)), const Size(88, 54));

      await t.pumpWidget(_host(const KiroMark(width: 36)));
      final small = t.getSize(find.byType(KiroMark));
      expect(small.width, 36);
      expect(small.height, closeTo(22.09, 0.1));
    });

    testWidgets('is announced once, as an image called Mugen Pro', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(_host(const KiroMark()));
      expect(
        t.getSemantics(find.byType(KiroMark)),
        matchesSemantics(label: 'Mugen Pro', isImage: true),
      );
      expect(find.bySemanticsLabel('Mugen Pro'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('takes another label, or none when it is decoration',
        (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(
          _host(const KiroMark(semanticLabel: 'Mugen Pro is loading')));
      expect(find.bySemanticsLabel('Mugen Pro is loading'), findsOneWidget);

      await t.pumpWidget(_host(const KiroMark(semanticLabel: null)));
      expect(find.bySemanticsLabel(RegExp('Mugen Pro')), findsNothing);
      handle.dispose();
    });

    testWidgets('paints the sun, the M cut into it, then the horizon',
        (t) async {
      await t.pumpWidget(_host(const KiroMark()));
      expect(
        _canvas(),
        paints
          ..path(color: const Color(0xFF3EB489))
          ..path(color: const Color(0xFF1D1D1F))
          ..rrect(color: const Color(0xFFF5F5F7)),
      );
    });

    testWidgets('takes its three colours from the palette', (t) async {
      await t.pumpWidget(_host(const KiroMark()));
      expect(
        _canvas(),
        paints
          ..path(color: AppColors.brand)
          ..path(color: AppColors.background)
          ..rrect(color: AppColors.text),
      );
    });

    testWidgets('draws the shapes of the design at 88 wide', (t) async {
      await t.pumpWidget(_host(const KiroMark()));
      expect(
        _canvas(),
        paints
          // A half-disc of radius 28 centred on (44, 44): its top, both ends
          // of its flat edge, and not the corners of its bounding box or
          // anything under the flat edge.
          ..path(
            color: AppColors.brand,
            includes: const [
              Offset(44, 17),
              Offset(17, 43),
              Offset(71, 43),
              Offset(25, 25),
              Offset(63, 25),
            ],
            excludes: const [
              Offset(18, 18),
              Offset(70, 18),
              Offset(44, 45),
              Offset(44, 15),
              Offset(15, 43),
            ],
          )
          // The M: both stems and the point of its V; not the sun above
          // the V, under the V, beside it or above it.
          ..path(
            color: AppColors.background,
            includes: const [
              Offset(37, 30),
              Offset(37, 43),
              Offset(51, 30),
              Offset(51, 43),
              Offset(44, 38),
            ],
            excludes: const [
              Offset(44, 32),
              Offset(41, 43),
              Offset(47, 43),
              Offset(34, 36),
              Offset(44, 27),
            ],
          )
          ..rrect(
            rrect: RRect.fromRectAndRadius(
              const Rect.fromLTWH(4, 45, 80, 1.5),
              const Radius.circular(0.75),
            ),
            color: AppColors.text,
          ),
      );
    });

    testWidgets(
        'a small mark has a heavier horizon, as the design draws its header '
        'marks', (t) async {
      // The export's 32 and 36 wide marks use a 2-unit line (rx 1); only the
      // 88 wide splash mark uses 1.5.
      await t.pumpWidget(_host(const KiroMark(width: 44)));
      expect(
        _canvas(),
        paints
          ..path(color: AppColors.brand)
          ..path(color: AppColors.background)
          ..rrect(
            rrect: RRect.fromRectAndRadius(
              const Rect.fromLTWH(2, 22.5, 40, 1),
              const Radius.circular(0.5),
            ),
            color: AppColors.text,
          ),
      );
    });

    testWidgets('scales every shape with the width', (t) async {
      await t.pumpWidget(_host(const KiroMark(width: 176)));
      expect(t.getSize(find.byType(KiroMark)), const Size(176, 108));
      expect(
        _canvas(),
        paints
          ..path(
            color: AppColors.brand,
            includes: const [Offset(88, 34), Offset(34, 86), Offset(142, 86)],
            excludes: const [Offset(36, 36), Offset(88, 90)],
          )
          ..path(
            color: AppColors.background,
            includes: const [Offset(74, 60), Offset(102, 60), Offset(88, 76)],
            excludes: const [Offset(88, 64), Offset(82, 86)],
          )
          ..rrect(
            rrect: RRect.fromRectAndRadius(
              const Rect.fromLTWH(8, 90, 160, 3),
              const Radius.circular(1.5),
            ),
            color: AppColors.text,
          ),
      );
    });
  });

  group('KiroWordmark', () {
    testWidgets('is the mark, 8 px, then the name', (t) async {
      await t.pumpWidget(_host(const KiroWordmark()));
      expect(find.byType(KiroMark), findsOneWidget);
      expect(find.text('Mugen Pro'), findsOneWidget);
      expect(t.getSize(find.byType(KiroMark)).width, 36);

      final markRight = t.getTopRight(find.byType(KiroMark)).dx;
      final textLeft = t.getTopLeft(find.text('Mugen Pro')).dx;
      expect(textLeft - markRight, 8);

      final markCentre = t.getCenter(find.byType(KiroMark)).dy;
      final textCentre = t.getCenter(find.text('Mugen Pro')).dy;
      expect(markCentre, closeTo(textCentre, 0.01));
    });

    testWidgets('writes the name in the row title style by default',
        (t) async {
      await t.pumpWidget(_host(const KiroWordmark()));
      expect(t.widget<Text>(find.text('Mugen Pro')).style, kRowTitleStyle);
    });

    testWidgets('takes a mark width and a text style', (t) async {
      await t.pumpWidget(_host(
        const KiroWordmark(markWidth: 48, style: kPageTitleStyle),
      ));
      expect(t.getSize(find.byType(KiroMark)).width, 48);
      expect(t.widget<Text>(find.text('Mugen Pro')).style, kPageTitleStyle);
    });

    testWidgets('is no wider than its content', (t) async {
      await t.pumpWidget(_host(const KiroWordmark()));
      final whole = t.getSize(find.byType(KiroWordmark)).width;
      final text = t.getSize(find.text('Mugen Pro')).width;
      expect(whole, closeTo(36 + 8 + text, 0.01));
    });

    testWidgets('says Mugen Pro once to a screen reader', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(_host(const KiroWordmark()));
      expect(find.bySemanticsLabel('Mugen Pro'), findsOneWidget);
      handle.dispose();
    });
  });

  group('the status-bar drawing of the mark', () {
    test('is 24 dp in every density', () async {
      for (final MapEntry(key: density, value: px) in _statusIconPx.entries) {
        final file = _statusIconFile(density);
        expect(file.existsSync(), isTrue, reason: '${file.path} is missing');
        final bitmap = await _decode(file);
        expect((bitmap.width, bitmap.height), (px, px), reason: density);
      }
    });

    test('is white, with nothing but its alpha drawn', () async {
      // Android keeps only the alpha of a small icon and tints it itself.
      for (final density in _statusIconPx.keys) {
        final bitmap = await _decode(_statusIconFile(density));
        var clear = 0;
        var solid = 0;
        for (var i = 0; i < bitmap.rgba.length; i += 4) {
          final alpha = bitmap.rgba[i + 3];
          if (alpha == 0) clear++;
          if (alpha == 255) solid++;
          if (alpha > 0) {
            expect(bitmap.rgba.sublist(i, i + 3), [255, 255, 255],
                reason: '$density, pixel ${i ~/ 4}');
          }
        }
        expect(solid, greaterThan(0), reason: '$density has no solid pixel');
        // An icon with an opaque background would be a filled square.
        expect(clear, greaterThan(solid), reason: '$density is mostly ink');
      }
    });

    test('fills 22 of its 24 dp, centred, with a clear 1 dp edge', () async {
      for (final MapEntry(key: density, value: px) in _statusIconPx.entries) {
        final bitmap = await _decode(_statusIconFile(density));
        final edge = px ~/ 24;
        var left = px, right = -1, top = px, bottom = -1;
        for (var y = 0; y < px; y++) {
          for (var x = 0; x < px; x++) {
            final alpha = bitmap.alpha(x, y);
            final inEdge = x < edge ||
                y < edge ||
                x >= px - edge ||
                y >= px - edge;
            if (inEdge) {
              expect(alpha, 0, reason: '$density ($x, $y) is in the edge');
            }
            if (alpha > 127) {
              if (x < left) left = x;
              if (x > right) right = x;
              if (y < top) top = y;
              if (y > bottom) bottom = y;
            }
          }
        }
        final widthDp = (right - left + 1) * 24 / px;
        expect(widthDp, inInclusiveRange(20.5, 22.0), reason: density);
        expect((left - (px - 1 - right)).abs(), lessThanOrEqualTo(1),
            reason: '$density is off centre sideways');
        expect((top - (px - 1 - bottom)).abs(), lessThanOrEqualTo(1),
            reason: '$density is off centre up and down');
      }
    });

    test('is the sun with the M cut out of it, over the horizon', () async {
      const px = 96;
      final bitmap = await _decode(_statusIconFile('xxxhdpi'));
      int at(double u, double v) =>
          bitmap.alpha(_statusX(u, px), _statusY(v, px));

      // The sun: under its top, and on both sides of the M.
      expect(at(44, 19), 255);
      expect(at(28, 38), 255);
      expect(at(60, 38), 255);
      // The M is cut out: both stems and the point of its V are clear, and
      // the sun shows above the V and under it.
      expect(at(37, 36), 0);
      expect(at(51, 36), 0);
      expect(at(44, 38.5), 0);
      expect(at(44, 31), 255);
      expect(at(44, 42.6), 255);
      // A clear gap, then the horizon, which is wider than the sun.
      expect(at(20, 45.25), 0);
      expect(at(44, 48.5), 255);
      expect(at(14, 48.5), 255);
      expect(at(14, 43), 0);
      expect(at(10, 48.5), 0);
    });

    test('is the same picture in every density', () async {
      final large = await _decode(_statusIconFile('xxxhdpi'));
      for (final density in _statusIconPx.keys) {
        final bitmap = await _decode(_statusIconFile(density));
        expect(bitmap.coverage, closeTo(large.coverage, 0.01),
            reason: density);
      }
    });

    test('is five bitmaps and no adaptive icon, under either spelling', () {
      for (final reference in ['@drawable/$_statusIcon', _statusIcon]) {
        expect(_resourceFiles(reference, 'png'), hasLength(5),
            reason: reference);
        expect(_isAdaptiveIcon(reference), isFalse, reason: reference);
      }
    });
  });

  // Android draws a notification's small icon from its alpha alone. An
  // adaptive icon (mipmap-anydpi-v26) has an opaque background layer, so as a
  // small icon it is a filled shape on Android 8.1+, and on Android 8.0 it
  // crashes SystemUI. The launcher icon is adaptive, so no notification may
  // use it.
  group('the notification small icon', () {
    test('of a local notification is not an adaptive icon', () {
      final source = File('lib/app/data/notification_service_provider.dart')
          .readAsStringSync();
      final icon = RegExp(r"AndroidInitializationSettings\(\s*'([^']+)'")
          .firstMatch(source)
          ?.group(1);
      expect(icon, isNotNull,
          reason: 'no AndroidInitializationSettings icon found');
      expect(_isAdaptiveIcon(icon!), isFalse,
          reason: '$icon is an adaptive icon');
      expect(_resourceFiles(icon, 'png'), isNotEmpty,
          reason: '$icon has no bitmap');
    });

    test('of a notification Firebase draws is not an adaptive icon', () {
      // With no default_notification_icon Firebase uses the launcher icon.
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final element = RegExp(
        r'<meta-data[^>]*"com\.google\.firebase\.messaging'
        r'\.default_notification_icon"[^>]*>',
      ).firstMatch(manifest)?.group(0);
      final icon = RegExp(r'android:resource="([^"]+)"')
          .firstMatch(element ?? '')
          ?.group(1);
      expect(icon, isNotNull,
          reason: 'the manifest names no default_notification_icon');
      expect(_isAdaptiveIcon(icon!), isFalse,
          reason: '$icon is an adaptive icon');
      expect(_resourceFiles(icon, 'png'), isNotEmpty,
          reason: '$icon has no bitmap');
    });
  });
}
