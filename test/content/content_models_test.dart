import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';

import 'content_test_support.dart';

// The list item of GET /api/posts, as the server returns it.
Map<String, dynamic> _postJson() => {
      'id': '8a8f6582-fd2c-4918-a061-2d7e05b82b9d',
      'title':
          "Frieren: Beyond Journey's End Manga Creators 'Plan' to Resume Serialization in 2027",
      'slug':
          'frieren-beyond-journey-s-end-manga-creators-plan-to-resume-serialization-in-2027-1i6i2e',
      'summary':
          "The January issue of Shogakukan's Shonen Sunday magazine reported on Wednesday…",
      'featuredImage':
          'https://www.animenewsnetwork.com/thumbnails/crop600x315gFH/encyc/A24449-2577738890.1732759356.jpg',
      'createdAt': '2026-12-03T03:52:02.340Z',
    };

// An IMAGE item of GET /api/wallpapers as it is today: no thumbUrl, no
// previewUrl.
Map<String, dynamic> _imageJson() => {
      'id': 'fed93eb9-4d5f-46c6-8643-cc20e043a0c3',
      'title': 'Anime scenery',
      'description': null,
      'fileUrl': 'https://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg',
      'type': 'IMAGE',
      'uploaderId': null,
      'downloadsCount': 8,
      'sourceId': 'wh_8gpwmy',
      'posterUrl': null,
      'hlsUrl': null,
      'transcodeStatus': null,
      'transcodeError': null,
      'appliedCount': 1,
      'createdAt': '2026-12-03T00:32:02.486Z',
      'categories': [],
      'tags': [],
    };

const _videoBase =
    'https://mugenstream.fun/uploads/wallpapers/a7758a1b-1bd8-4ab2-b2d3-7d5849736caa';

Map<String, dynamic> _videoJson() => {
      'id': 'a7758a1b-1bd8-4ab2-b2d3-7d5849736caa',
      'title': 'This may contain: a man standing on top of a tall building…',
      'description': null,
      'fileUrl':
          'https://v1.pinimg.com/videos/iht/expMp4/dc/75/45/dc754515afb703b0cceb5b530496c657_720w.mp4',
      'type': 'VIDEO',
      'uploaderId': 'df89fed4-169e-414c-b945-4733abb72d0c',
      'downloadsCount': 3245,
      'sourceId': '617837642705325786',
      'posterUrl': '$_videoBase/poster.jpg',
      'hlsUrl': '$_videoBase/index.m3u8',
      'transcodeStatus': 'ready',
      'transcodeError': null,
      'appliedCount': 46,
      'createdAt': '2026-08-07T06:06:53.145Z',
      'categories': [],
      'tags': [],
    };

/// `P` in the brief's table.
const _p = 'https://mugenstream.fun/uploads/wallpapers/w1';
const _wh = 'https://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg';
const _whThumb = 'https://th.wallhaven.cc/lg/8g/8gpwmy.jpg';
const _pin =
    'https://i.pinimg.com/736x/1a/2b/3c/1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d.jpg';
const _pin474 =
    'https://i.pinimg.com/474x/1a/2b/3c/1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d.jpg';
const _mp4 =
    'https://v1.pinimg.com/videos/iht/expMp4/dc/75/45/dc754515afb703b0cceb5b530496c657_720w.mp4';

Wallpaper _w(Map<String, dynamic> fields) =>
    Wallpaper.fromJson({'id': 'w1', 'title': 'T', ...fields});

void main() {
  group('Post', () {
    test('parses the list item', () {
      final p = Post.fromJson(_postJson());
      expect(p.id, '8a8f6582-fd2c-4918-a061-2d7e05b82b9d');
      expect(p.slug,
          'frieren-beyond-journey-s-end-manga-creators-plan-to-resume-serialization-in-2027-1i6i2e');
      expect(p.title, startsWith('Frieren: Beyond'));
      expect(p.summary, startsWith('The January issue'));
      expect(p.imageUrl,
          'https://www.animenewsnetwork.com/thumbnails/crop600x315gFH/encyc/A24449-2577738890.1732759356.jpg');
      expect(p.createdAt, '2026-12-03T03:52:02.340Z');
      expect(p.content, isNull);
      expect(p.isValid, isTrue);
    });

    test('an image that is null or not an http URL is no image', () {
      expect(Post.fromJson({..._postJson(), 'featuredImage': null}).imageUrl, '');
      expect(
          Post.fromJson({..._postJson(), 'featuredImage': '/uploads/x.jpg'})
              .imageUrl,
          '');
      expect(Post.fromJson({..._postJson(), 'featuredImage': 7}).imageUrl, '');
    });

    test('a numeric id becomes a string', () {
      expect(Post.fromJson({..._postJson(), 'id': 42}).id, '42');
    });

    test('title and slug are trimmed; summary falls back to excerpt', () {
      final p = Post.fromJson({
        'id': 'a',
        'title': '  Hello  ',
        'slug': ' hello-1 ',
        'excerpt': 'From the excerpt',
      });
      expect(p.title, 'Hello');
      expect(p.slug, 'hello-1');
      expect(p.summary, 'From the excerpt');
      expect(p.imageUrl, '');
      expect(p.createdAt, '');
      expect(p.isValid, isTrue);
    });

    // A summary of spaces or line breaks is no summary, wherever it is
    // shown, shared or compared with the body.
    test('the summary is trimmed, and a blank one falls back to the excerpt',
        () {
      expect(
          Post.fromJson({..._postJson(), 'summary': '\n  Padded.  \n'}).summary,
          'Padded.');
      expect(Post.fromJson({..._postJson(), 'summary': ' \n '}).summary, '');
      expect(
          Post.fromJson(
              {..._postJson(), 'summary': '  ', 'excerpt': ' Excerpt '}).summary,
          'Excerpt');
    });

    test('no slug, or no title, is not valid', () {
      expect(Post.fromJson(_postJson()..remove('slug')).isValid, isFalse);
      expect(Post.fromJson({..._postJson(), 'slug': '  '}).isValid, isFalse);
      expect(Post.fromJson(_postJson()..remove('title')).isValid, isFalse);
      expect(Post.fromJson(const {}).isValid, isFalse);
    });

    test('the detail carries its content', () {
      final p = Post.fromJson({..._postJson(), 'content': '<p>Body</p>'});
      expect(p.content, '<p>Body</p>');
      expect(Post.fromJson({..._postJson(), 'content': 5}).content, isNull);
    });

    test('toJson uses the API key names and round-trips', () {
      final p = Post.fromJson({..._postJson(), 'content': '<p>Body</p>'});
      final json = p.toJson();
      expect(json.keys.toSet(),
          {'id', 'title', 'slug', 'summary', 'featuredImage', 'createdAt'});
      final back = Post.fromJson(json);
      expect(back.id, p.id);
      expect(back.title, p.title);
      expect(back.slug, p.slug);
      expect(back.summary, p.summary);
      expect(back.imageUrl, p.imageUrl);
      expect(back.createdAt, p.createdAt);
      expect(back.isValid, isTrue);

      final bare = Post.fromJson(
          Post.fromJson({..._postJson(), 'featuredImage': null}).toJson());
      expect(bare.imageUrl, '');
    });

    test('ageLabel: no label for a date that cannot be read, never "now"', () {
      expect(Post.fromJson({..._postJson(), 'createdAt': 'garbage'}).ageLabel,
          isNull);
      expect(Post.fromJson({..._postJson(), 'createdAt': ''}).ageLabel, isNull);
      expect(Post.fromJson(_postJson()..remove('createdAt')).ageLabel, isNull);
    });

    test('ageLabel: three hours ago', () {
      final at = DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 3, minutes: 5))
          .toIso8601String();
      expect(at, endsWith('Z'));
      expect(Post.fromJson({..._postJson(), 'createdAt': at}).ageLabel,
          '3 hours ago');
    });
  });

  group('Wallpaper', () {
    test('an image as the API returns it today is valid', () {
      final w = Wallpaper.fromJson(_imageJson());
      expect(w.id, 'fed93eb9-4d5f-46c6-8643-cc20e043a0c3');
      expect(w.title, 'Anime scenery');
      expect(w.kind, WallpaperKind.image);
      expect(w.isVideo, isFalse);
      expect(w.fileUrl, 'https://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg');
      expect(w.sourceId, 'wh_8gpwmy');
      expect(w.thumbUrl, '');
      expect(w.previewUrl, '');
      expect(w.posterUrl, '');
      expect(w.hlsUrl, '');
      expect(w.hlsReady, isFalse);
      expect(w.isValid, isTrue);
    });

    test('a video with its poster and stream', () {
      final w = Wallpaper.fromJson(_videoJson());
      expect(w.kind, WallpaperKind.video);
      expect(w.isVideo, isTrue);
      expect(w.posterUrl, '$_videoBase/poster.jpg');
      expect(w.hlsUrl, '$_videoBase/index.m3u8');
      expect(w.hlsReady, isTrue);
      expect(w.sourceId, '617837642705325786');
      expect(w.isValid, isTrue);
    });

    test('a video with no poster is still valid', () {
      final w = Wallpaper.fromJson({..._videoJson(), 'posterUrl': null});
      expect(w.posterUrl, '');
      expect(w.isValid, isTrue);
    });

    test('hlsReady needs the ready status and a stream URL', () {
      expect(
          Wallpaper.fromJson({..._videoJson(), 'transcodeStatus': 'processing'})
              .hlsReady,
          isFalse);
      expect(
          Wallpaper.fromJson({..._videoJson(), 'hlsUrl': null}).hlsReady, isFalse);
    });

    test('only the exact type VIDEO is a video', () {
      expect(Wallpaper.fromJson({..._videoJson(), 'type': 'GIF'}).kind,
          WallpaperKind.image);
      expect(Wallpaper.fromJson({..._videoJson(), 'type': 'video'}).kind,
          WallpaperKind.image);
      expect(Wallpaper.fromJson(_videoJson()..remove('type')).kind,
          WallpaperKind.image);
    });

    test('a missing, non-string or relative fileUrl is not valid', () {
      final none = Wallpaper.fromJson({..._imageJson(), 'fileUrl': null});
      expect(none.fileUrl, '');
      expect(none.isValid, isFalse);
      final number = Wallpaper.fromJson({..._imageJson(), 'fileUrl': 7});
      expect(number.fileUrl, '');
      expect(number.isValid, isFalse);
      expect(Wallpaper.fromJson({..._imageJson(), 'fileUrl': '/rel.jpg'}).isValid,
          isFalse);
      expect(Wallpaper.fromJson(_imageJson()..remove('id')).isValid, isFalse);
    });

    test('fileUrl is trimmed; sourceId is empty when null', () {
      final w = Wallpaper.fromJson(
          {..._imageJson(), 'fileUrl': '  $_wh ', 'sourceId': null});
      expect(w.fileUrl, _wh);
      expect(w.sourceId, '');
      expect(w.isValid, isTrue);
    });

    test('the optional URLs must start with http', () {
      final w = Wallpaper.fromJson({
        ..._imageJson(),
        'thumbUrl': '/rel.jpg',
        'previewUrl': 3,
        'posterUrl': 'poster.jpg',
        'hlsUrl': 'index.m3u8',
      });
      expect(w.thumbUrl, '');
      expect(w.previewUrl, '');
      expect(w.posterUrl, '');
      expect(w.hlsUrl, '');
    });

    test('round trip keeps thumbUrl and previewUrl when they are set', () {
      final w = Wallpaper.fromJson({
        ..._videoJson(),
        'thumbUrl': '$_p/thumb.jpg',
        'previewUrl': '$_p/preview.jpg',
      });
      final json = w.toJson();
      expect(json['type'], 'VIDEO');
      expect(json['transcodeStatus'], 'ready');
      expect(json['thumbUrl'], '$_p/thumb.jpg');
      final back = Wallpaper.fromJson(json);
      expect(back.id, w.id);
      expect(back.title, w.title);
      expect(back.fileUrl, w.fileUrl);
      expect(back.kind, WallpaperKind.video);
      expect(back.thumbUrl, '$_p/thumb.jpg');
      expect(back.previewUrl, '$_p/preview.jpg');
      expect(back.posterUrl, w.posterUrl);
      expect(back.hlsUrl, w.hlsUrl);
      expect(back.hlsReady, isTrue);
      expect(back.sourceId, w.sourceId);
      expect(back.isValid, isTrue);
    });

    test('round trip leaves thumbUrl and previewUrl empty when they are not set',
        () {
      final w = Wallpaper.fromJson(_imageJson());
      final json = w.toJson();
      expect(json['type'], 'IMAGE');
      expect(json['transcodeStatus'], isNull);
      expect(json['thumbUrl'], isNull);
      expect(json['previewUrl'], isNull);
      expect(json['posterUrl'], isNull);
      expect(json['hlsUrl'], isNull);
      final back = Wallpaper.fromJson(json);
      expect(back.thumbUrl, '');
      expect(back.previewUrl, '');
      expect(back.fileUrl, w.fileUrl);
      expect(back.sourceId, 'wh_8gpwmy');
      expect(back.kind, WallpaperKind.image);
      expect(back.hlsReady, isFalse);
      expect(back.isValid, isTrue);
    });
  });

  group('wallpaperTileUrl / wallpaperTileAspect', () {
    const wide = 16 / 9;
    const tall = 9 / 16;
    // (case, fields, tile URL, tile aspect)
    final cases = <(String, Map<String, dynamic>, String, double)>[
      ('1 wallhaven jpg', {'type': 'IMAGE', 'fileUrl': _wh}, _whThumb, wide),
      (
        '2 wallhaven png → .jpg thumbnail',
        {
          'type': 'IMAGE',
          'fileUrl': 'https://w.wallhaven.cc/full/zy/wallhaven-zyg4kw.png'
        },
        'https://th.wallhaven.cc/lg/zy/zyg4kw.jpg',
        wide
      ),
      (
        '3 upper-case host',
        {
          'type': 'IMAGE',
          'fileUrl': 'https://W.WALLHAVEN.CC/full/8g/wallhaven-8gpwmy.jpg'
        },
        _whThumb,
        wide
      ),
      (
        '4 thumbUrl wins',
        {'type': 'IMAGE', 'fileUrl': _wh, 'thumbUrl': '$_p/thumb.jpg'},
        '$_p/thumb.jpg',
        tall
      ),
      (
        '5 empty thumbUrl is no thumbUrl',
        {'type': 'IMAGE', 'fileUrl': _wh, 'thumbUrl': ''},
        _whThumb,
        wide
      ),
      ('6 pinterest 736x → 474x', {'type': 'IMAGE', 'fileUrl': _pin}, _pin474, tall),
      (
        '7 pinterest already 474x',
        {'type': 'IMAGE', 'fileUrl': _pin474},
        _pin474,
        tall
      ),
      (
        '8 pinterest originals',
        {
          'type': 'IMAGE',
          'fileUrl': 'https://i.pinimg.com/originals/1a/2b/3c/x.png'
        },
        'https://i.pinimg.com/474x/1a/2b/3c/x.png',
        tall
      ),
      (
        '9 pinterest, one path segment',
        {'type': 'IMAGE', 'fileUrl': 'https://i.pinimg.com/x.jpg'},
        'https://i.pinimg.com/x.jpg',
        tall
      ),
      (
        '10 unknown host',
        {'type': 'IMAGE', 'fileUrl': 'https://cdn.example.com/a/b.jpg'},
        'https://cdn.example.com/a/b.jpg',
        tall
      ),
      (
        '11 wallhaven host, another path',
        {
          'type': 'IMAGE',
          'fileUrl': 'https://w.wallhaven.cc/full/8g/other-8gpwmy.jpg'
        },
        'https://w.wallhaven.cc/full/8g/other-8gpwmy.jpg',
        tall
      ),
      (
        '12 folder is not the id\'s first two characters',
        {
          'type': 'IMAGE',
          'fileUrl': 'https://w.wallhaven.cc/full/zz/wallhaven-8gpwmy.jpg'
        },
        'https://w.wallhaven.cc/full/zz/wallhaven-8gpwmy.jpg',
        tall
      ),
      ('13 empty fileUrl', {'type': 'IMAGE', 'fileUrl': ''}, '', tall),
      (
        '14 ftp',
        {
          'type': 'IMAGE',
          'fileUrl': 'ftp://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg'
        },
        '',
        tall
      ),
      (
        '15 does not parse as a URL',
        {'type': 'IMAGE', 'fileUrl': 'http://[bad'},
        'http://[bad',
        tall
      ),
      (
        '16 video → poster',
        {'type': 'VIDEO', 'fileUrl': _mp4, 'posterUrl': '$_p/poster.jpg'},
        '$_p/poster.jpg',
        tall
      ),
      (
        '17 video with no poster → no picture, never the mp4',
        {'type': 'VIDEO', 'fileUrl': _mp4, 'posterUrl': null},
        '',
        tall
      ),
      (
        '18 video with a thumbUrl',
        {
          'type': 'VIDEO',
          'fileUrl': _mp4,
          'posterUrl': '$_p/poster.jpg',
          'thumbUrl': '$_p/thumb.jpg'
        },
        '$_p/thumb.jpg',
        tall
      ),
    ];

    for (final (name, fields, url, aspect) in cases) {
      test('case $name', () {
        final w = _w(fields);
        expect(wallpaperTileUrl(w), url);
        expect(wallpaperTileAspect(w), aspect);
      });
    }

    test('the fixtures land on the rules they are named for', () {
      expect(wallpaperTileUrl(wallpaperFixture(1)),
          'https://th.wallhaven.cc/lg/ab/ab0001.jpg');
      expect(wallpaperTileAspect(wallpaperFixture(1)), 16 / 9);
      expect(wallpaperTileUrl(wallpaperFixture(2, pinterest: true)),
          'https://i.pinimg.com/474x/aa/bb/cc/pin2.jpg');
      expect(wallpaperTileUrl(wallpaperFixture(3, video: true)),
          'https://mugenstream.fun/uploads/wallpapers/w3/poster.jpg');
      expect(wallpaperTileUrl(wallpaperFixture(3, video: true, poster: false)),
          '');
      expect(wallpaperFixture(3, video: true).hlsReady, isTrue);
      expect(wallpaperFixture(1).thumbUrl, '');
      expect(wallpaperFixture(1).previewUrl, '');
      expect(wallpaperFixture(1).isValid, isTrue);
      expect(wallpaperFixture(3, video: true, poster: false).isValid, isTrue);
    });
  });

  group('wallhavenThumbUrl / pinimgThumbUrl', () {
    test('null for empty, unparsable and each other\'s URLs', () {
      expect(wallhavenThumbUrl(''), isNull);
      expect(wallhavenThumbUrl('http://[bad'), isNull);
      expect(wallhavenThumbUrl(_pin), isNull);
      expect(pinimgThumbUrl(''), isNull);
      expect(pinimgThumbUrl('http://[bad'), isNull);
      expect(pinimgThumbUrl(_wh), isNull);
    });

    test('wallhaven: always https and .jpg, whatever the original', () {
      expect(
          wallhavenThumbUrl('http://w.wallhaven.cc/full/8g/wallhaven-8gpwmy.png'),
          _whThumb);
      // Another wallhaven host, a query-less look-alike and a short id.
      expect(wallhavenThumbUrl('https://th.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg'),
          isNull);
      expect(
          wallhavenThumbUrl(
              'https://w.wallhaven.cc.evil.test/full/8g/wallhaven-8gpwmy.jpg'),
          isNull);
      expect(wallhavenThumbUrl('https://w.wallhaven.cc/full/8g/wallhaven-8gp.jpg'),
          isNull);
      expect(wallhavenThumbUrl('w.wallhaven.cc/full/8g/wallhaven-8gpwmy.jpg'),
          isNull);
    });

    test('pinterest: scheme, host and the other segments are kept', () {
      expect(pinimgThumbUrl('http://i.pinimg.com/736x/aa/bb/cc/p.jpg'),
          'http://i.pinimg.com/474x/aa/bb/cc/p.jpg');
      expect(pinimgThumbUrl(_pin474), _pin474);
      expect(pinimgThumbUrl('https://v1.pinimg.com/videos/a/b.mp4'), isNull);
      expect(pinimgThumbUrl('ftp://i.pinimg.com/736x/aa/p.jpg'), isNull);
      expect(pinimgThumbUrl('https://i.pinimg.com/'), isNull);
    });
  });

  group('wallpaperPreviewUrl', () {
    test('the original unless the server sent a preview', () {
      expect(wallpaperPreviewUrl(_w({'type': 'IMAGE', 'fileUrl': _wh})), _wh);
      expect(
          wallpaperPreviewUrl(_w({
            'type': 'IMAGE',
            'fileUrl': _wh,
            'previewUrl': '$_p/preview.jpg',
          })),
          '$_p/preview.jpg');
      // The 736x file, not the 474x one the tile shows.
      expect(wallpaperPreviewUrl(_w({'type': 'IMAGE', 'fileUrl': _pin})), _pin);
    });
  });
}
