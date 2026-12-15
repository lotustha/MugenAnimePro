import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';

void main() {
  group('MangaCover', () {
    // The image package fades a placeholder out over a second unless told
    // otherwise: the plain surface box lingered over art that had already
    // loaded. 160 ms is inside the design system's motion range.
    testWidgets('the placeholder is gone in 160 ms, not the default second',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: SizedBox(
              width: 120,
              height: 180,
              child: MangaCover(url: 'https://covers.example.test/a.jpg'))));
      final image =
          tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
      expect(image.fadeOutDuration, const Duration(milliseconds: 160));
      // What it already set stays.
      expect(image.fadeInDuration, const Duration(milliseconds: 90));
      expect(image.placeholderFadeInDuration, Duration.zero);
      expect(image.fit, BoxFit.cover);
      expect(image.memCacheWidth, 300);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no url is the plain surface box, with no image at all',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: SizedBox(width: 120, height: 180, child: MangaCover(url: ''))));
      expect(find.byType(CachedNetworkImage), findsNothing);
    });
  });
}
