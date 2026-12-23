import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';

import 'content_test_support.dart';

const _url = 'https://x.test/a.jpg';

Widget _host(Widget child) => MaterialApp(
      home: Center(child: SizedBox(width: 120, height: 200, child: child)),
    );

final _glyph = find.byIcon(Icons.broken_image_outlined);

/// A picture the test scripts: each load takes the next answer (the last one
/// again when they run out), and a load can hand over a real decoded frame,
/// which `MemoryImage` never does under fake async.
class _Scripted extends ImageProvider<_Scripted> {
  _Scripted(this.loads);
  final List<ImageStreamCompleter Function()> loads;
  int asked = 0;

  @override
  Future<_Scripted> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_Scripted>(this);

  @override
  ImageStreamCompleter loadImage(_Scripted key, ImageDecoderCallback decode) {
    final load = loads[asked < loads.length ? asked : loads.length - 1];
    asked++;
    return load();
  }
}

/// The frame is there before anyone listens (a picture already decoded).
ImageStreamCompleter _atOnce(ui.Image picture) => OneFrameImageStreamCompleter(
    SynchronousFuture<ImageInfo>(ImageInfo(image: picture.clone())));

/// The frame comes when the test completes [frame].
ImageStreamCompleter _later(Completer<ImageInfo> frame) =>
    OneFrameImageStreamCompleter(frame.future);

ImageStreamCompleter _fails() => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(const FormatException('test image: no')));

Future<ui.Image> _picture(WidgetTester tester, int side) async =>
    (await tester.runAsync(() => createTestImage(width: side, height: side)))!;

final _fade = find.descendant(
    of: find.byType(ContentImage), matching: find.byType(AnimatedOpacity));

/// The picture the slot is drawing right now, if any.
ui.Image? _drawn(WidgetTester tester) =>
    tester.widget<RawImage>(find.byType(RawImage)).image;

void main() {
  testWidgets('an empty url is the surface box: no image, no glyph',
      (tester) async {
    await tester.pumpWidget(_host(const ContentImage(
        url: '', cache: ContentCache.news, cacheWidth: 384)));
    final box = find.descendant(
        of: find.byType(ContentImage), matching: find.byType(ColoredBox));
    expect(box, findsOneWidget);
    expect(tester.widget<ColoredBox>(box).color, AppColors.surface);
    expect(tester.getSize(box), const Size(120, 200));
    expect(find.byType(Image), findsNothing);
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('a background of the caller’s takes the surface box’s place',
      (tester) async {
    await tester.pumpWidget(_host(const ContentImage(
        url: '',
        cache: ContentCache.wallpapers,
        cacheWidth: 384,
        background: Colors.black)));
    final box = find.descendant(
        of: find.byType(ContentImage), matching: find.byType(ColoredBox));
    expect(tester.widget<ColoredBox>(box).color, Colors.black);
    expect(tester.getSize(box), const Size(120, 200));
  });

  testWidgets('cacheWidth bounds the decode by width', (tester) async {
    useFakeImages();
    await tester.pumpWidget(_host(const ContentImage(
        url: _url, cache: ContentCache.wallpapers, cacheWidth: 384)));
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).width, 384);
    expect(provider.height, isNull);
    expect(provider.allowUpscaling, isFalse);
    expect(provider.imageProvider, isA<MemoryImage>());
    expect(image.fit, BoxFit.cover);
    expect(image.alignment, Alignment.center);
    expect(image.gaplessPlayback, isTrue);
    expect(_glyph, findsNothing);
    // The picture sits on the surface box and fills the slot.
    final box = find.descendant(
        of: find.byType(ContentImage), matching: find.byType(ColoredBox));
    expect(tester.widget<ColoredBox>(box).color, AppColors.surface);
    expect(tester.getSize(find.byType(Image)), const Size(120, 200));
    // It fades in over 90 ms.
    final fade = tester.widget<AnimatedOpacity>(find.descendant(
        of: find.byType(ContentImage), matching: find.byType(AnimatedOpacity)));
    expect(fade.duration, const Duration(milliseconds: 90));
  });

  testWidgets('cacheHeight bounds the decode by height; fit and alignment pass',
      (tester) async {
    useFakeImages();
    await tester.pumpWidget(_host(const ContentImage(
        url: _url,
        cache: ContentCache.news,
        cacheHeight: 800,
        fit: BoxFit.contain,
        alignment: Alignment.topCenter)));
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as ResizeImage;
    expect(provider.height, 800);
    expect(provider.width, isNull);
    expect(image.fit, BoxFit.contain);
    expect(image.alignment, Alignment.topCenter);
  });

  test('exactly one of cacheWidth and cacheHeight', () {
    // Not const: a const one would not compile, which is the point of the
    // assert, but a test can only watch it trip at run time.
    final url = [_url].first;
    expect(
        () => ContentImage(
            url: url, cache: ContentCache.news, cacheWidth: 1, cacheHeight: 1),
        throwsAssertionError);
    expect(() => ContentImage(url: url, cache: ContentCache.news),
        throwsAssertionError);
    expect(ContentImage(url: url, cache: ContentCache.news, cacheWidth: 1),
        isA<ContentImage>());
    expect(ContentImage(url: url, cache: ContentCache.news, cacheHeight: 1),
        isA<ContentImage>());
  });

  testWidgets('a failed image shows the glyph and reports once; it loads '
      'again only when retryToken changes', (tester) async {
    useBrokenImages();
    var errors = 0;
    Widget build(Object? token) => _host(ContentImage(
        url: _url,
        cache: ContentCache.wallpapers,
        cacheWidth: 384,
        retryToken: token,
        onError: () => errors++));

    await tester.pumpWidget(build(0));
    await tester.pumpAndSettle();
    expect(_glyph, findsOneWidget);
    final icon = tester.widget<Icon>(_glyph);
    expect(icon.color, AppColors.textFaint);
    expect(icon.size, 20);
    expect(tester.getCenter(_glyph), tester.getCenter(find.byType(ContentImage)));
    final box = find.descendant(
        of: find.byType(ContentImage), matching: find.byType(ColoredBox));
    expect(tester.widget<ColoredBox>(box).color, AppColors.surface);
    expect(errors, 1);

    // The image would load now, but nothing asked for a retry.
    ContentImage.debugProvider = (_) => MemoryImage(kOnePixelPng);
    await tester.pumpWidget(build(0));
    await tester.pumpAndSettle();
    expect(_glyph, findsOneWidget);
    expect(errors, 1);

    await tester.pumpWidget(build(1));
    await tester.pump();
    expect(_glyph, findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(
        (tester.widget<Image>(find.byType(Image)).image as ResizeImage)
            .imageProvider,
        isA<MemoryImage>());
    expect(errors, 1);
  });

  testWidgets('a retry that fails again shows the glyph and reports again',
      (tester) async {
    useBrokenImages();
    var errors = 0;
    Widget build(Object? token) => _host(ContentImage(
        url: _url,
        cache: ContentCache.wallpapers,
        cacheWidth: 384,
        retryToken: token,
        onError: () => errors++));
    await tester.pumpWidget(build(0));
    await tester.pumpAndSettle();
    expect(errors, 1);
    await tester.pumpWidget(build(1));
    await tester.pumpAndSettle();
    expect(_glyph, findsOneWidget);
    expect(errors, 2);
  });

  testWidgets('a new retryToken does not disturb an image that has not failed',
      (tester) async {
    useFakeImages();
    Widget build(Object? token) => _host(ContentImage(
        url: _url,
        cache: ContentCache.wallpapers,
        cacheWidth: 384,
        retryToken: token));
    await tester.pumpWidget(build(0));
    final before = tester.widget<Image>(find.byType(Image));
    await tester.pumpWidget(build(1));
    final after = tester.widget<Image>(find.byType(Image));
    expect(after.key, before.key);
    expect(identical(after.image, before.image), isTrue);
  });

  testWidgets('a new url or bound gives the same Image a new provider',
      (tester) async {
    useFakeImages();
    final asked = <String>[];
    ContentImage.debugProvider = (url) {
      asked.add(url);
      return MemoryImage(kOnePixelPng);
    };
    Widget build(String url) => _host(ContentImage(
        url: url, cache: ContentCache.news, cacheWidth: 384));
    await tester.pumpWidget(build(_url));
    final before = tester.widget<Image>(find.byType(Image));
    await tester.pumpWidget(build('https://x.test/b.jpg'));
    final after = tester.widget<Image>(find.byType(Image));
    expect(asked, [_url, 'https://x.test/b.jpg']);
    expect(identical(after.image, before.image), isFalse);
    expect(after.key, before.key);
    expect(after.gaplessPlayback, isTrue);

    // A new bound is a new decode of the same file.
    await tester.pumpWidget(_host(const ContentImage(
        url: 'https://x.test/b.jpg',
        cache: ContentCache.news,
        cacheWidth: 768)));
    expect(
        (tester.widget<Image>(find.byType(Image)).image as ResizeImage).width,
        768);
  });

  group('with real frames', () {
    Widget build(String url, {Object? token, VoidCallback? onError}) =>
        _host(ContentImage(
            url: url,
            cache: ContentCache.wallpapers,
            cacheWidth: 384,
            retryToken: token,
            onError: onError));

    testWidgets('a picture that is already decoded is drawn with no fade',
        (tester) async {
      final picture = await _picture(tester, 2);
      final image = _Scripted([() => _atOnce(picture)]);
      ContentImage.debugProvider = (_) => image;
      addTearDown(() => ContentImage.debugProvider = null);

      await tester.pumpWidget(build(_url));
      expect(_drawn(tester)!.isCloneOf(picture), isTrue);
      expect(_fade, findsNothing);
      expect(_glyph, findsNothing);
    });

    testWidgets('a picture that arrives later is hidden until its first '
        'frame, then fades in', (tester) async {
      final picture = await _picture(tester, 2);
      final frame = Completer<ImageInfo>();
      final image = _Scripted([() => _later(frame)]);
      ContentImage.debugProvider = (_) => image;
      addTearDown(() => ContentImage.debugProvider = null);

      await tester.pumpWidget(build(_url));
      await tester.pump();
      expect(_drawn(tester), isNull);
      expect(tester.widget<AnimatedOpacity>(_fade).opacity, 0);
      expect(_glyph, findsNothing);

      frame.complete(ImageInfo(image: picture.clone()));
      await tester.pump(); // the frame is handed over
      await tester.pump(); // and built
      expect(_drawn(tester)!.isCloneOf(picture), isTrue);
      final fade = tester.widget<AnimatedOpacity>(_fade);
      expect(fade.opacity, 1);
      expect(fade.duration, const Duration(milliseconds: 90));
      // Part of the way through the fade, then all the way.
      await tester.pump(const Duration(milliseconds: 45));
      final shown = tester.widget<FadeTransition>(
          find.descendant(of: _fade, matching: find.byType(FadeTransition)));
      expect(shown.opacity.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(shown.opacity.value, 1);
    });

    // Flutter's Image forgets its frame count when its provider changes, so
    // a fade that looks at the frame alone hides the old picture at once.
    for (final first in ['already decoded', 'loaded later']) {
      testWidgets('a new url keeps the old picture ($first) up until the new '
          'one is ready', (tester) async {
        final old = await _picture(tester, 2);
        final next = await _picture(tester, 3);
        final oldFrame = Completer<ImageInfo>();
        final nextFrame = Completer<ImageInfo>();
        final a = _Scripted([
          () => first == 'already decoded' ? _atOnce(old) : _later(oldFrame)
        ]);
        final b = _Scripted([() => _later(nextFrame)]);
        ContentImage.debugProvider = (url) => url == _url ? a : b;
        addTearDown(() => ContentImage.debugProvider = null);

        await tester.pumpWidget(build(_url));
        oldFrame.complete(ImageInfo(image: old.clone()));
        await tester.pumpAndSettle();
        expect(_drawn(tester)!.isCloneOf(old), isTrue);
        final before = tester.widget<Image>(find.byType(Image));

        await tester.pumpWidget(build('https://x.test/b.jpg'));
        await tester.pumpAndSettle();
        expect(tester.widget<Image>(find.byType(Image)).key, before.key);
        expect(b.asked, 1);
        // Still the old picture, and still visible.
        expect(_drawn(tester)!.isCloneOf(old), isTrue);
        expect(tester.widget<AnimatedOpacity>(_fade).opacity, 1);

        nextFrame.complete(ImageInfo(image: next.clone()));
        await tester.pumpAndSettle();
        expect(_drawn(tester)!.isCloneOf(next), isTrue);
        expect(tester.widget<AnimatedOpacity>(_fade).opacity, 1);
        expect(_glyph, findsNothing);
      });
    }

    testWidgets('a slot that was emptied fades its next picture in again',
        (tester) async {
      final old = await _picture(tester, 2);
      final next = await _picture(tester, 3);
      final nextFrame = Completer<ImageInfo>();
      final a = _Scripted([() => _atOnce(old)]);
      final b = _Scripted([() => _later(nextFrame)]);
      ContentImage.debugProvider = (url) => url == _url ? a : b;
      addTearDown(() => ContentImage.debugProvider = null);

      await tester.pumpWidget(build(_url));
      await tester.pumpWidget(build(''));
      expect(find.byType(Image), findsNothing);
      await tester.pumpWidget(build('https://x.test/b.jpg'));
      await tester.pump();
      expect(_drawn(tester), isNull);
      expect(tester.widget<AnimatedOpacity>(_fade).opacity, 0);

      nextFrame.complete(ImageInfo(image: next.clone()));
      await tester.pump();
      await tester.pump();
      expect(_drawn(tester)!.isCloneOf(next), isTrue);
      expect(tester.widget<AnimatedOpacity>(_fade).opacity, 1);
    });

    testWidgets('a retried picture fades in from nothing', (tester) async {
      final picture = await _picture(tester, 2);
      final frame = Completer<ImageInfo>();
      final image = _Scripted([_fails, () => _later(frame)]);
      ContentImage.debugProvider = (_) => image;
      addTearDown(() => ContentImage.debugProvider = null);

      await tester.pumpWidget(build(_url, token: 0));
      await tester.pumpAndSettle();
      expect(_glyph, findsOneWidget);

      await tester.pumpWidget(build(_url, token: 1));
      await tester.pump();
      expect(_glyph, findsNothing);
      expect(image.asked, 2);
      expect(tester.widget<AnimatedOpacity>(_fade).opacity, 0);

      frame.complete(ImageInfo(image: picture.clone()));
      await tester.pumpAndSettle();
      expect(_drawn(tester)!.isCloneOf(picture), isTrue);
      expect(tester.widget<AnimatedOpacity>(_fade).opacity, 1);
    });

    // The retry evicts the failed provider before it starts the new load.
    // That eviction must not catch the new load: a picture that never enters
    // the cache is decoded again every time its tile is built.
    testWidgets('a retried picture stays in the decoded-image cache',
        (tester) async {
      final picture = await _picture(tester, 2);
      final frame = Completer<ImageInfo>();
      final image = _Scripted([_fails, () => _later(frame)]);
      ContentImage.debugProvider = (_) => image;
      addTearDown(() => ContentImage.debugProvider = null);

      await tester.pumpWidget(build(_url, token: 0));
      await tester.pumpAndSettle();
      expect(_glyph, findsOneWidget);

      await tester.pumpWidget(build(_url, token: 1));
      await tester.pump();
      frame.complete(ImageInfo(image: picture.clone()));
      await tester.pumpAndSettle();
      expect(_glyph, findsNothing);
      expect(_drawn(tester)!.isCloneOf(picture), isTrue);
      expect(image.asked, 2);

      late Object key;
      tester
          .widget<Image>(find.byType(Image))
          .image
          .obtainKey(ImageConfiguration.empty)
          .then((k) => key = k);
      final status = imageCache.statusForKey(key);
      expect(status.live, isTrue);
      expect(status.keepAlive, isTrue);
    });

    // Flutter's Image resolves its provider again whenever its dependencies
    // change (a route pushed over the list, a rotation), and a failed load
    // is not cached, so a failed picture can come good with no retry.
    testWidgets('a picture that came good by itself is no longer failed',
        (tester) async {
      final picture = await _picture(tester, 2);
      final image = _Scripted([_fails, () => _atOnce(picture)]);
      ContentImage.debugProvider = (_) => image;
      addTearDown(() => ContentImage.debugProvider = null);
      var errors = 0;
      Widget under(TextDirection direction, Object token) => MaterialApp(
          home: Directionality(
              textDirection: direction,
              child: Center(
                  child: SizedBox(
                      width: 120,
                      height: 200,
                      child: ContentImage(
                          url: _url,
                          cache: ContentCache.wallpapers,
                          cacheWidth: 384,
                          retryToken: token,
                          onError: () => errors++)))));

      await tester.pumpWidget(under(TextDirection.ltr, 0));
      await tester.pumpAndSettle();
      expect(_glyph, findsOneWidget);
      expect(errors, 1);

      await tester.pumpWidget(under(TextDirection.rtl, 0));
      await tester.pumpAndSettle();
      expect(_glyph, findsNothing);
      expect(_drawn(tester)!.isCloneOf(picture), isTrue);
      expect(image.asked, 2);
      final before = tester.widget<Image>(find.byType(Image));

      // A refresh now must leave the healthy picture alone.
      await tester.pumpWidget(under(TextDirection.rtl, 1));
      await tester.pumpAndSettle();
      final after = tester.widget<Image>(find.byType(Image));
      expect(after.key, before.key);
      expect(identical(after.image, before.image), isTrue);
      expect(image.asked, 2);
      expect(errors, 1);
    });
  });

  testWidgets('a new url loads at once, also after a failure', (tester) async {
    useBrokenImages();
    Widget build(String url) => _host(ContentImage(
        url: url, cache: ContentCache.wallpapers, cacheWidth: 384));
    await tester.pumpWidget(build(_url));
    await tester.pumpAndSettle();
    expect(_glyph, findsOneWidget);

    ContentImage.debugProvider = (_) => MemoryImage(kOnePixelPng);
    await tester.pumpWidget(build('https://x.test/b.jpg'));
    await tester.pump();
    expect(_glyph, findsNothing);
    expect(find.byType(Image), findsOneWidget);

    await tester.pumpWidget(build(''));
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(_glyph, findsNothing);
  });

  testWidgets('no onError is fine', (tester) async {
    useBrokenImages();
    await tester.pumpWidget(_host(const ContentImage(
        url: _url, cache: ContentCache.news, cacheWidth: 100)));
    await tester.pumpAndSettle();
    expect(_glyph, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('providers', () {
    test('providerFor never decodes larger than the bound', () {
      useFakeImages();
      final p = ContentImage.providerFor(_url, ContentCache.wallpapers,
          cacheWidth: 480);
      expect(p, isA<ResizeImage>());
      expect((p as ResizeImage).width, 480);
      expect(p.height, isNull);
      // A 432-pixel-wide thumbnail is never decoded larger than its file.
      expect(p.allowUpscaling, isFalse);
    });

    test('providerFor loads through the cache it was given', () async {
      // The real provider builds its cache manager, which asks for folders.
      await tempBox('content_image_providers');
      final news = ContentImage.providerFor(_url, ContentCache.news,
          cacheWidth: 300) as ResizeImage;
      final inner = news.imageProvider;
      expect(inner, isA<CachedNetworkImageProvider>());
      expect((inner as CachedNetworkImageProvider).url, _url);
      expect(identical(inner.cacheManager, newsImageCache), isTrue);

      final tile = ContentImage.providerFor(_url, ContentCache.wallpapers,
          cacheWidth: 300) as ResizeImage;
      expect(
          identical(
              (tile.imageProvider as CachedNetworkImageProvider).cacheManager,
              wallpaperImageCache),
          isTrue);
    });

    test('providerFor asks the hook with the url', () {
      final asked = <String>[];
      final fake = MemoryImage(kOnePixelPng);
      ContentImage.debugProvider = (url) {
        asked.add(url);
        return fake;
      };
      addTearDown(() => ContentImage.debugProvider = null);
      final p = ContentImage.providerFor(_url, ContentCache.news,
          cacheHeight: 300) as ResizeImage;
      expect(asked, [_url]);
      expect(identical(p.imageProvider, fake), isTrue);
      expect(p.height, 300);
      expect(p.width, isNull);
    });

    test('evict answers false for an image that was never loaded', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      useFakeImages();
      expect(
          await ContentImage.evict(_url, ContentCache.wallpapers,
              cacheWidth: 480),
          isFalse);
    });

    test('fileProviderFor fits the picture inside a square, never enlarged',
        () {
      final p = ContentImage.fileProviderFor(File('a.png'), longSide: 2400);
      expect(p, isA<ResizeImage>());
      final r = p as ResizeImage;
      expect(r.width, 2400);
      expect(r.height, 2400);
      expect(r.policy, ResizeImagePolicy.fit);
      expect(r.allowUpscaling, isFalse);
      expect(r.imageProvider, isA<FileImage>());
      expect((r.imageProvider as FileImage).file.path, 'a.png');
    });

    test('fileProviderFor draws what the hook returns', () {
      final fake = MemoryImage(kOnePixelPng);
      final asked = <String>[];
      ContentImage.debugFileProvider = (file) {
        asked.add(file.path);
        return fake;
      };
      addTearDown(() => ContentImage.debugFileProvider = null);
      final r = ContentImage.fileProviderFor(File('a.png'), longSide: 2400)
          as ResizeImage;
      expect(identical(r.imageProvider, fake), isTrue);
      expect(asked, ['a.png']);
      expect(r.width, 2400);
      expect(r.height, 2400);
      expect(r.policy, ResizeImagePolicy.fit);
    });
  });

  group('the test helpers', () {
    test('useBrokenImages can break one kind only', () {
      useBrokenImages(files: false);
      expect(ContentImage.debugProvider, isNotNull);
      expect(ContentImage.debugFileProvider, isNull);
      ContentImage.debugProvider = null;
      useBrokenImages(network: false);
      expect(ContentImage.debugProvider, isNull);
      expect(ContentImage.debugFileProvider, isNotNull);
    });

    test('the hooks are back to null after a test', () {
      expect(ContentImage.debugProvider, isNull);
      expect(ContentImage.debugFileProvider, isNull);
    });
  });
}
