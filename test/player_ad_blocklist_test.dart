import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/player_ad_blocklist.dart';

/// Android's ContentBlockerHandler applies each urlFilter with
/// Pattern.matcher(url).matches() — a FULL match of the whole URL, not a
/// substring search. Mirror that here so a pattern that would silently
/// never fire on-device also fails in this test.
bool _fullMatchAny(List<ContentBlocker> blockers, String url) {
  return blockers.any((b) {
    final re = RegExp(b.trigger.urlFilter, caseSensitive: false);
    return re.stringMatch(url) == url;
  });
}

void main() {
  final blockers = buildPlayerContentBlockers();

  test('every filter is a valid regex with a BLOCK action', () {
    expect(blockers, isNotEmpty);
    for (final b in blockers) {
      expect(() => RegExp(b.trigger.urlFilter), returnsNormally);
      expect(b.action.type, ContentBlockerActionType.BLOCK);
    }
  });

  test('known ad and tracker requests are blocked', () {
    const adUrls = [
      'https://c1.popads.net/pop.js',
      'http://popcash.net/pop',
      'https://www.effectiveratecpm.com/abc123/invoke.js',
      'https://www.highperformanceformat.com/xyz/invoke.js',
      'https://a.exosrv.com/splash.php',
      'https://static.hilltopads.net/js/pop.js',
      'https://securepubads.g.doubleclick.net/tag/js/gpt.js',
      'https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js',
      'https://www.googletagmanager.com/gtag/js?id=G-ABC',
      'https://www.google-analytics.com/analytics.js',
      'https://cdn.monetag.com/tag.js',
      'https://propu.sh/afu.php?zoneid=1',
    ];
    for (final url in adUrls) {
      expect(_fullMatchAny(blockers, url), isTrue,
          reason: 'expected blocked: $url');
    }
  });

  test('playback traffic is never blocked', () {
    const playbackUrls = [
      // Embed page and its player assets.
      'https://megacloud.tv/embed-2/e-1/abcdef?autoPlay=1',
      'https://cdn.jsdelivr.net/npm/hls.js@1.5.0/dist/hls.min.js',
      // HLS manifest, segments, subtitles.
      'https://ef.netmagcdn.com/hls/12/master.m3u8',
      'https://ef.netmagcdn.com/hls/12/seg-4-v1-a1.ts',
      'https://cca.megaresources.co/subs/eng-2.vtt',
      // An ad domain appearing in query/path must not trigger the
      // host-anchored filters.
      'https://example.com/watch?ref=popads.net',
      'https://example.com/doubleclick.net/page',
    ];
    for (final url in playbackUrls) {
      expect(_fullMatchAny(blockers, url), isFalse,
          reason: 'expected allowed: $url');
    }
  });
}
