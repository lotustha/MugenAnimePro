import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/stream_proxy.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'support/fake_video_platform.dart';

const _embed = 'https://as-cdn26.top/video/eb163727917cbba1eea208541a643e74';
const _masterUrl =
    'https://as-cdn26.top/cdn/hls/abc123/master.m3u8?md5=x&expires=1';

/// The playlist a player was created on, when it was handed one inline.
///
/// The shape is what ExoPlayer's `DataSchemeDataSource` reads: one comma,
/// `;base64` before it, and after it plain base64 (it is not URL-decoded, so
/// nothing percent-encoded and no `#`, which would start a fragment).
String _inlinePlaylist(DataSource source) {
  final text = source.uri!;
  final uri = Uri.parse(text);
  expect(uri.scheme, 'data', reason: 'played $text');
  expect(uri.data!.mimeType, 'application/vnd.apple.mpegurl');
  final parts = text.split(',');
  expect(parts, hasLength(2));
  expect(parts[0], endsWith(';base64'));
  expect(parts[1], matches(RegExp(r'^[A-Za-z0-9+/]+={0,2}$')));
  return uri.data!.contentAsString();
}

/// Stands in for the loopback proxy: hands out local URLs that name their
/// upstream, and counts how often it was closed.
class _FakeProxy implements StreamProxy {
  var closed = 0;

  @override
  int get port => 4321;

  @override
  bool get forCast => false;

  @override
  Uri urlFor(Uri upstream, {int? variant, String? audio}) =>
      Uri.parse('http://127.0.0.1:$port/tok/s'
          '?u=${base64Url.encode(utf8.encode('$upstream'))}');

  /// The upstream URL [local] stands for.
  static String upstreamOf(Uri local) =>
      utf8.decode(base64Url.decode(local.queryParameters['u']!));

  @override
  Future<void> close() async => closed++;
}

/// A proxy that cannot bind: the stream plays from its own URL, as it did
/// before there was a proxy.
Future<StreamProxy> _noProxy(Map<String, String> headers) async =>
    throw const SocketException('cannot bind');

/// A Hindi (fireplayer) stream: the master names its audio in separate
/// renditions, so each variant's own playlist is video only.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Shape of a live as-cdn26.top master (2026-08-28): three video variants
  // that all play with the "audio" group, Japanese and Hindi renditions.
  final fireplayerMaster =
      File('test/fixtures/fireplayer_master.m3u8').readAsStringSync();

  late FakeVideoPlatform platform;
  late List<(Uri, Map<String, String>)> fetched;
  Map<String, String>? proxyHeaders;

  setUp(() {
    afterNextFrame = (action) => action();
    platform = FakeVideoPlatform()
      ..autoInitDuration = const Duration(seconds: 1400);
    VideoPlayerPlatform.instance = platform;
    fetched = [];
    proxyHeaders = null;
  });

  /// Resolves the fireplayer server the way the watch page does and starts
  /// the native player on the plan it gets.
  ///
  /// Without [proxy] the proxy cannot start, and the stream is played from
  /// its own URL with its own headers.
  Future<NativePlaybackController> start({
    NativePlayerPrefs? prefs,
    String? master,
    _FakeProxy? proxy,
  }) async {
    final plan = await resolvePlayback(
        Server(id: 'S', serverId: _embed, label: 'S', type: 'hindi'),
        PlayerPreference.native,
        fireplayerLink: (_) async => _masterUrl);
    final c = NativePlaybackController(
      plan: plan as NativePlan,
      startProxy: proxy == null
          ? _noProxy
          : (headers) async {
              proxyHeaders = headers;
              return proxy;
            },
      host: NativePlaybackHost(
        updateWatchProgress: (f, {positionSeconds}) {},
        onPlaybackStateChanged: (_) {},
        onEpisodeFinished: () {},
        autoSkip: () => false,
        noteAutoSkipped: (_) {},
        onFailed: () => fail('the stream must not fall back'),
      ),
      prefs: prefs,
      fetchText: (uri, headers) async {
        fetched.add((uri, headers));
        final text = master ?? fireplayerMaster;
        // What the proxy serves for the master: every URI through itself.
        return proxy == null
            ? text
            : rewritePlaylist(text, Uri.parse(_masterUrl), proxy.urlFor);
      },
    );
    addTearDown(c.dispose);
    await c.start();
    await Future<void>.delayed(Duration.zero);
    return c;
  }

  // Phone, 2026-12-03: ExoPlayer got 403 on the playlist of a link the app
  // had just looked up, because its requests left over another IP family
  // than the lookup's. Under the proxy the player only ever talks to
  // 127.0.0.1, and sends no headers of its own.
  group('through the proxy', () {
    test('the player is given the local URL of the master and no headers',
        () async {
      final proxy = _FakeProxy();
      final c = await start(proxy: proxy);

      final source = platform.created.single;
      final played = Uri.parse(source.uri!);
      expect(played.host, '127.0.0.1');
      expect(_FakeProxy.upstreamOf(played), _masterUrl);
      expect(source.httpHeaders, isEmpty);
      expect(source.formatHint, VideoFormat.hls);
      // The stream's headers went to the proxy, which sends them upstream.
      expect(proxyHeaders, fireplayerMediaHeaders(_embed));

      // The player's own fetch of the master goes to the proxy too, bare.
      expect(fetched.single.$1, played);
      expect(fetched.single.$2, isEmpty);
      expect(c.qualities, ['Auto', '720p', '480p', '240p']);
      expect(proxy.closed, 0);
    });

    test('a chosen quality names nothing but the proxy', () async {
      final proxy = _FakeProxy();
      final c = await start(proxy: proxy);

      await c.selectQuality('720p');

      final source = platform.created.last;
      expect(source.httpHeaders, isEmpty);
      final cut = HlsMaster.parse(
          _inlinePlaylist(source), Uri.parse('https://elsewhere.invalid/x'));
      final named = [cut.variants.single.uri, ...cut.audios.map((a) => a.uri)];
      expect(named.every((u) => u.host == '127.0.0.1'), isTrue,
          reason: '$named');
      expect(named.map(_FakeProxy.upstreamOf), [
        'https://as-cdn26.top/hls/VID720',
        'https://as-cdn26.top/hls/JPNAUDIO',
        'https://as-cdn26.top/hls/HINAUDIO',
      ]);

      // Back to Auto is the proxied master again.
      await c.selectQuality('Auto');
      expect(_FakeProxy.upstreamOf(Uri.parse(platform.created.last.uri!)),
          _masterUrl);
      expect(platform.created.last.httpHeaders, isEmpty);
    });

    test('the proxy is closed with the player, once', () async {
      final proxy = _FakeProxy();
      final c = await start(proxy: proxy);
      await c.selectQuality('480p');
      expect(proxy.closed, 0, reason: 'a quality switch keeps the proxy');

      await c.dispose();
      expect(proxy.closed, 1);
      await c.dispose();
      expect(proxy.closed, 1);
    });

    test('a proxy that cannot start: the stream plays from its own URL',
        () async {
      await start();

      expect(platform.created.single.uri, _masterUrl);
      expect(
          platform.created.single.httpHeaders, fireplayerMediaHeaders(_embed));
      expect(fetched.single.$1.toString(), _masterUrl);
      expect(fetched.single.$2, fireplayerMediaHeaders(_embed));
    });

    NativePlaybackController build(StreamProxyStarter startProxy,
            {bool viaProxy = true, void Function()? onFailed}) =>
        NativePlaybackController(
          plan: NativePlan(_masterUrl, fireplayerMediaHeaders(_embed), const [],
              viaProxy: viaProxy),
          host: NativePlaybackHost(
            updateWatchProgress: (f, {positionSeconds}) {},
            onPlaybackStateChanged: (_) {},
            onEpisodeFinished: () {},
            autoSkip: () => false,
            noteAutoSkipped: (_) {},
            onFailed: onFailed ?? () => fail('must not fall back'),
          ),
          startProxy: startProxy,
          fetchText: (uri, headers) async => fireplayerMaster,
        );

    test('a proxy that never starts does not hold the load: direct after 2 s',
        () {
      fakeAsync((async) {
        final c = build((_) => Completer<StreamProxy>().future);
        c.start();
        async.elapse(const Duration(milliseconds: 1900));
        expect(platform.created, isEmpty);

        async.elapse(const Duration(milliseconds: 200));
        expect(platform.created.single.uri, _masterUrl);
        expect(platform.created.single.httpHeaders,
            fireplayerMediaHeaders(_embed));
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('a proxy that starts after it was given up on is closed', () {
      fakeAsync((async) {
        final late = Completer<StreamProxy>();
        final proxy = _FakeProxy();
        final c = build((_) => late.future);
        c.start();
        async.elapse(const Duration(seconds: 3));
        expect(platform.created.single.uri, _masterUrl);

        late.complete(proxy);
        async.flushMicrotasks();
        expect(proxy.closed, 1);
        expect(platform.created, hasLength(1));
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('released while its proxy was starting: closed, and nothing loads',
        () {
      fakeAsync((async) {
        final starting = Completer<StreamProxy>();
        final proxy = _FakeProxy();
        final c = build((_) => starting.future);
        c.start();
        async.flushMicrotasks();
        c.dispose();
        async.flushMicrotasks();

        starting.complete(proxy);
        async.elapse(const Duration(seconds: 10));
        expect(proxy.closed, 1);
        expect(platform.created, isEmpty);
      });
    });

    test('a plan that is not marked never starts a proxy', () {
      fakeAsync((async) {
        final c = build((_) => fail('no proxy for this plan'), viaProxy: false);
        c.start();
        async.flushMicrotasks();
        expect(platform.created.single.uri, _masterUrl);
        expect(platform.created.single.httpHeaders,
            fireplayerMediaHeaders(_embed));
        c.dispose();
        async.flushMicrotasks();
      });
    });
  });

  test('lists the qualities, fetching the master with the download headers',
      () async {
    final c = await start();

    expect(c.qualities, ['Auto', '720p', '480p', '240p']);
    expect(c.quality.value, 'Auto');
    expect(fetched.single.$1.toString(), _masterUrl);
    expect(fetched.single.$2, fireplayerMediaHeaders(_embed));
    // Auto is the master itself, on the same headers.
    expect(platform.created.single.uri, _masterUrl);
    expect(platform.created.single.httpHeaders, fireplayerMediaHeaders(_embed));
  });

  test('a chosen quality still plays with every audio rendition', () async {
    final c = await start();

    await c.selectQuality('720p');

    expect(c.quality.value, '720p');
    expect(platform.created, hasLength(2));
    final source = platform.created.last;
    expect(source.httpHeaders, fireplayerMediaHeaders(_embed));
    expect(source.formatHint, VideoFormat.hls);

    // Not the variant's own playlist (no sound in it): a master cut down to
    // that variant, which plays wherever it is loaded from.
    final text = _inlinePlaylist(source);
    expect(text.trimLeft(), startsWith('#EXTM3U'));
    final played =
        HlsMaster.parse(text, Uri.parse('https://elsewhere.invalid/x'));
    expect(played.variants.single.uri.toString(),
        'https://as-cdn26.top/hls/VID720');
    expect(played.variants.single.resolution, '1280x720');
    expect(played.audios.map((a) => a.name), ['Japanese', 'Hindi']);
    expect(played.audios.map((a) => a.uri.toString()), [
      'https://as-cdn26.top/hls/JPNAUDIO',
      'https://as-cdn26.top/hls/HINAUDIO',
    ]);
    final variantLine =
        text.split('\n').singleWhere((l) => l.startsWith('#EXT-X-STREAM-INF:'));
    expect(variantLine, contains('AUDIO="audio"'));
  });

  test('the remembered quality starts on its one-variant master', () async {
    final c = await start(prefs: NativePlayerPrefs(quality: '480p'));

    expect(c.quality.value, '480p');
    final played = HlsMaster.parse(_inlinePlaylist(platform.created.single),
        Uri.parse('https://elsewhere.invalid/x'));
    expect(played.variants.single.uri.toString(),
        'https://as-cdn26.top/hls/VID480');
    expect(played.audios, hasLength(2));
  });

  test('back to Auto plays the master again', () async {
    final c = await start();
    await c.selectQuality('240p');

    await c.selectQuality('Auto');

    expect(platform.created, hasLength(3));
    expect(platform.created.last.uri, _masterUrl);
    expect(c.quality.value, 'Auto');
  });

  test('a rendition name outside ASCII survives the switch', () async {
    final c = await start(
        master: fireplayerMaster.replaceAll('NAME="Hindi"', 'NAME="हिन्दी"'));

    await c.selectQuality('720p');

    expect(_inlinePlaylist(platform.created.last), contains('NAME="हिन्दी"'));
  });

  test('one variant is no choice: no quality menu', () async {
    final lines = fireplayerMaster.trim().split('\n');
    final c = await start(master: lines.take(7).join('\n'));

    expect(c.qualities, isEmpty);
    expect(platform.created.single.uri, _masterUrl);
  });

  test('off Android such a master only ever plays as Auto', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final c = await start(prefs: NativePlayerPrefs(quality: '720p'));

    expect(c.qualities, isEmpty);
    expect(c.quality.value, 'Auto');
    expect(platform.created.single.uri, _masterUrl);
  });

  // A fixed quality is the viewer's choice, not the stream. When it hits an
  // error the master takes over inside the same 8 s; drawing nothing in 8 s is
  // the stream's rule, and that one never changes: the web player.
  group('a fixed quality that fails', () {
    late int failed;
    late List<String> saved;

    setUp(() {
      failed = 0;
      saved = [];
    });

    NativePlaybackController build({
      NativePlayerPrefs? prefs,
      String? master,
      int startAt = 0,
      Duration masterArrivesAfter = Duration.zero,
    }) =>
        NativePlaybackController(
          plan:
              NativePlan(_masterUrl, fireplayerMediaHeaders(_embed), const []),
          host: NativePlaybackHost(
            updateWatchProgress: (f, {positionSeconds}) {},
            onPlaybackStateChanged: (_) {},
            onEpisodeFinished: () {},
            autoSkip: () => false,
            noteAutoSkipped: (_) {},
            onFailed: () => failed++,
          ),
          startAt: startAt,
          prefs: prefs,
          onPrefsChanged: (p) => saved.add(p.quality),
          fetchText: (uri, headers) async {
            if (masterArrivesAfter > Duration.zero) {
              await Future<void>.delayed(masterArrivesAfter);
            }
            return master ?? fireplayerMaster;
          },
        );

    bool inline(DataSource source) => Uri.parse(source.uri!).scheme == 'data';

    /// Player [id] draws: its playhead moves on to [seconds].
    void plays(FakeAsync async, int id, int seconds) {
      platform.positions[id] = Duration(seconds: seconds);
      async.elapse(const Duration(seconds: 1));
    }

    test(
        'remembered, and the player errors: plays the master, and the choice '
        'is forgotten once the master draws', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs, startAt: 95);
        c.start();
        async.flushMicrotasks();
        expect(inline(platform.created.single), isTrue);
        expect(c.quality.value, '720p');

        platform.emitError(0);
        async.flushMicrotasks();

        expect(failed, 0, reason: 'the stream itself has not been tried');
        expect(platform.created, hasLength(2));
        expect(platform.created.last.uri, _masterUrl);
        expect(
            platform.created.last.httpHeaders, fireplayerMediaHeaders(_embed));
        expect(platform.created.last.formatHint, VideoFormat.hls);
        expect(platform.seeks, contains((1, const Duration(seconds: 95))));
        expect(platform.disposed, contains(0));
        expect(c.quality.value, 'Auto');
        // Not known yet whether it was the quality or the stream.
        expect(prefs.quality, '720p');
        expect(saved, isEmpty);

        plays(async, 1, 96);

        // The master plays, so it was the quality: the next episode starts on
        // its master, not on this again.
        expect(failed, 0);
        expect(prefs.quality, 'Auto');
        expect(saved, ['Auto']);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('remembered, and the player never initialises: the same', () {
      fakeAsync((async) {
        platform.autoInitDuration = null;
        final prefs = NativePlayerPrefs(quality: '480p');
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        expect(inline(platform.created.single), isTrue);

        platform.autoInitDuration = const Duration(seconds: 1400);
        platform.emitError(0);
        async.flushMicrotasks();

        expect(failed, 0);
        expect(platform.created, hasLength(2));
        expect(platform.created.last.uri, _masterUrl);
        expect(c.quality.value, 'Auto');
        expect(prefs.quality, '480p');

        plays(async, 1, 2);

        expect(prefs.quality, 'Auto');
        expect(saved, ['Auto']);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'remembered, and no frame in 8 s: the web player at 8 s like any '
        'stream, the choice kept', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs);
        c.start();
        async.elapse(const Duration(milliseconds: 7900));
        expect(failed, 0);

        async.elapse(const Duration(milliseconds: 200));

        expect(failed, 1);
        expect(platform.created, hasLength(1), reason: 'no second attempt');
        // A stall is the connection or the stream, not the quality.
        expect(prefs.quality, '720p');
        expect(saved, isEmpty);
        async.elapse(const Duration(seconds: 20));
        expect(failed, 1);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'remembered, and the master playlist is slow to arrive: still 8 s '
        'from the start, the choice kept', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c =
            build(prefs: prefs, masterArrivesAfter: const Duration(seconds: 5));
        c.start();
        async.elapse(const Duration(milliseconds: 5100));
        expect(inline(platform.created.single), isTrue);
        expect(c.quality.value, '720p');

        async.elapse(const Duration(milliseconds: 2800));
        expect(failed, 0);
        async.elapse(const Duration(milliseconds: 200));

        expect(failed, 1);
        expect(platform.created, hasLength(1));
        expect(prefs.quality, '720p');
        expect(saved, isEmpty);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'remembered, errors, and the master draws nothing either: the web '
        'player 8 s after the episode started, not later', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs);
        c.start();
        async.elapse(const Duration(seconds: 3));
        platform.emitError(0);
        async.flushMicrotasks();
        expect(failed, 0);
        expect(platform.created, hasLength(2));
        expect(platform.created.last.uri, _masterUrl);

        async.elapse(const Duration(milliseconds: 4900));
        expect(failed, 0);
        async.elapse(const Duration(milliseconds: 200));

        expect(failed, 1);
        expect(platform.created, hasLength(2));
        // Nothing played, so nothing says the quality was at fault.
        expect(prefs.quality, '720p');
        expect(saved, isEmpty);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('picked mid-episode: back on the master where the viewer was', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs();
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        plays(async, 0, 300);

        c.selectQuality('720p');
        async.flushMicrotasks();
        expect(inline(platform.created.last), isTrue);
        expect(prefs.quality, '720p');

        platform.emitError(1);
        async.flushMicrotasks();

        expect(failed, 0, reason: 'Auto was playing; it must come back');
        expect(platform.created, hasLength(3));
        expect(platform.created.last.uri, _masterUrl);
        expect(platform.seeks, contains((2, const Duration(seconds: 300))));
        expect(c.quality.value, 'Auto');
        expect(saved, ['720p']);

        plays(async, 2, 301);

        expect(prefs.quality, 'Auto');
        expect(saved, ['720p', 'Auto']);
        // Still offered: the viewer may try it again.
        expect(c.qualities, contains('720p'));
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('picked mid-episode and nothing draws in 8 s: the web player', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs();
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        plays(async, 0, 300);

        c.selectQuality('720p');
        async.elapse(const Duration(milliseconds: 7900));
        expect(failed, 0);
        async.elapse(const Duration(milliseconds: 200));

        expect(failed, 1);
        expect(platform.created, hasLength(2));
        expect(prefs.quality, '720p');
        // The web player picks up where the viewer was.
        expect(c.lastPlayedSeconds, 300);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('a paused viewer stays paused on the master', () {
      fakeAsync((async) {
        final c = build();
        c.start();
        async.flushMicrotasks();
        plays(async, 0, 300);
        c.pause();
        async.flushMicrotasks();

        c.selectQuality('720p');
        async.flushMicrotasks();
        platform.emitError(1);
        async.elapse(const Duration(seconds: 20));

        expect(failed, 0);
        expect(platform.created.last.uri, _masterUrl);
        expect(c.paused, isTrue);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'paused before it loaded: the choice is forgotten when the master '
        'plays on, not when it merely loads', () {
      fakeAsync((async) {
        platform.autoInitDuration = null;
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        c.pause();
        async.flushMicrotasks();

        platform.autoInitDuration = const Duration(seconds: 1400);
        platform.emitError(0);
        async.elapse(const Duration(seconds: 20));

        expect(failed, 0, reason: 'paused on purpose is not a stall');
        expect(platform.created.last.uri, _masterUrl);
        expect(c.paused, isTrue);
        expect(prefs.quality, '720p');

        c.play();
        async.flushMicrotasks();
        plays(async, 1, 3);

        expect(prefs.quality, 'Auto');
        expect(saved, ['Auto']);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'the master failing after that is the stream failing, once, and the '
        'choice is kept for an episode that does play', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        platform.emitError(0);
        async.flushMicrotasks();
        expect(failed, 0);

        platform.emitError(1);
        async.elapse(const Duration(seconds: 20));

        expect(failed, 1);
        expect(platform.created, hasLength(2));
        expect(prefs.quality, '720p');
        expect(saved, isEmpty);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'a quality picked while the master is taking over is the choice '
        'that stays', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        platform.emitError(0);
        async.flushMicrotasks();
        expect(c.quality.value, 'Auto');

        c.selectQuality('480p');
        async.flushMicrotasks();
        plays(async, 2, 5);

        expect(failed, 0);
        expect(c.quality.value, '480p');
        expect(prefs.quality, '480p');
        expect(saved, ['480p']);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test(
        'it was playing and then broke: the master takes over, and the '
        'choice is kept for the next episode', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs);
        c.start();
        async.flushMicrotasks();
        plays(async, 0, 640);

        platform.emitError(0);
        async.flushMicrotasks();

        expect(failed, 0);
        expect(platform.created, hasLength(2));
        expect(platform.created.last.uri, _masterUrl);
        expect(platform.seeks, contains((1, const Duration(seconds: 640))));
        expect(c.quality.value, 'Auto');

        plays(async, 1, 641);

        // 720p did play here: a dropped connection is no reason to lose it.
        expect(prefs.quality, '720p');
        expect(saved, isEmpty);
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('a variant with its own sound (Sub/Dub) is covered the same way', () {
      fakeAsync((async) {
        final prefs = NativePlayerPrefs(quality: '720p');
        final c = build(prefs: prefs, master: kFakeMaster);
        c.start();
        async.flushMicrotasks();
        expect(platform.created.single.uri,
            'https://as-cdn26.top/cdn/hls/abc123/720/index.m3u8');

        platform.emitError(0);
        async.flushMicrotasks();

        expect(failed, 0);
        expect(platform.created.last.uri, _masterUrl);
        expect(prefs.quality, '720p');

        plays(async, 1, 2);

        expect(prefs.quality, 'Auto');
        c.dispose();
        async.flushMicrotasks();
      });
    });

    test('Auto failing still goes straight to the web player', () {
      fakeAsync((async) {
        final c = build();
        c.start();
        async.flushMicrotasks();

        platform.emitError(0);
        async.flushMicrotasks();

        expect(failed, 1);
        expect(platform.created, hasLength(1));
        c.dispose();
        async.flushMicrotasks();
      });
    });
  });
}
