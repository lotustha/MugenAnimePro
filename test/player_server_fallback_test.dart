import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/watch_player.dart';
import 'package:suraj_anime/app/utils/embed_rules.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';

/// What happens when the embed host behind a server stops working.
///
/// From 2026-08-22: the source site's first embed host, `play.zephyrix.top`,
/// stopped resolving. It was published as the first iframe on every episode
/// page, so it became "Server 1", and the app auto-selects the first label —
/// meaning every viewer without a saved server choice got
/// ERR_NAME_NOT_RESOLVED. The webview rendered Chrome's error page inside the
/// player; with no error callback registered the app believed the episode was
/// playing and offered no way out. Server 2 onwards worked the whole time.
void main() {
  Server srv(String id, String url) =>
      Server(id: id, serverId: url, label: id, type: 'iframe');

  final dead = srv('Server 1', 'https://play.zephyrix.top/video/abc?p=1');
  final hindi = srv('Server 2', 'https://zplay.abyssplayer.com/aaa?p=1');
  final tamil = srv('Server 3', 'https://zplay.abyssplayer.com/bbb?p=1');

  group('serversLeft', () {
    Server named(int n, String language, String url) => Server(
        id: 'Server $n',
        serverId: url,
        label: 'Server $n $language'.trim(),
        type: 'iframe');
    final multi = named(1, '',
        'https://ravok.buzz/video/0123456789abcdef0123456789abcdef');
    final info = EpisodeInfo(status: true, subServers: [], rawServers: [],
        dubServers: [
          multi,
          named(2, 'Hindi', 'https://player.abyssplayer.com/a?p=1'),
          named(5, 'English', 'https://player.abyssplayer.com/b?p=1'),
        ]);
    String? next(String? language, Set<String> dead) => serverForLanguage(
            serversLeft(info, dead), language,
            hindiCatalogue: true, preferDirect: true)
        ?.label;

    test('a dead multi-audio host leads to the viewer\u2019s language', () {
      expect(next('en', {}), 'Server 1');
      expect(next('en', {multi.serverId}), 'Server 5 English');
    });

    test('no language chosen leaves the list order to decide', () {
      expect(next(null, {multi.serverId}), isNull);
    });

    test('nothing left is nothing', () {
      expect(next('en', {for (final s in info.dubServers) s.serverId}), isNull);
    });
  });

  group('nextPlayableServer', () {
    test('takes the first server when nothing has failed yet', () {
      expect(nextPlayableServer([dead, hindi, tamil], {}), dead);
    });

    test('skips a server already proven unreachable', () {
      expect(nextPlayableServer([dead, hindi, tamil], {dead.serverId}), hindi);
    });

    test('walks the list as each one fails, and terminates', () {
      final failed = <String>{};
      final seen = <Server>[];
      for (var server = nextPlayableServer([dead, hindi, tamil], failed);
          server != null;
          server = nextPlayableServer([dead, hindi, tamil], failed)) {
        seen.add(server);
        failed.add(server.serverId);
      }
      // Every server tried exactly once, in order, then it stops. A cycle here
      // would be an infinite reload loop on a device.
      expect(seen, [dead, hindi, tamil]);
      expect(nextPlayableServer([dead, hindi, tamil], failed), isNull);
    });

    test('an exhausted list gives null, not a re-run of a dead server', () {
      expect(nextPlayableServer([dead], {dead.serverId}), isNull);
      expect(nextPlayableServer([], {}), isNull);
    });

    test('servers with no url are not offered', () {
      expect(nextPlayableServer([srv('Server 1', ''), hindi], {}), hindi);
    });
  });

  group('isDeadHostError', () {
    test('the host is unreachable — retire this server', () {
      expect(isDeadHostError(WebResourceErrorType.HOST_LOOKUP), isTrue);
      expect(
          isDeadHostError(WebResourceErrorType.CANNOT_CONNECT_TO_HOST), isTrue);
      expect(
          isDeadHostError(WebResourceErrorType.FAILED_SSL_HANDSHAKE), isTrue);
    });

    // The viewer's connection is not the server's fault. Treating these as a
    // dead host would march through every server on one flaky train journey
    // and then report the episode unavailable.
    test("the viewer's own connection — do not retire anything", () {
      expect(isDeadHostError(WebResourceErrorType.TIMEOUT), isFalse);
      expect(isDeadHostError(WebResourceErrorType.NOT_CONNECTED_TO_INTERNET),
          isFalse);
      expect(isDeadHostError(WebResourceErrorType.NETWORK_CONNECTION_LOST),
          isFalse);
      expect(isDeadHostError(null), isFalse);
    });
  });

  group('isDeadHostStatus', () {
    test('refused, gone, or broken on their side', () {
      expect(
          isDeadHostStatus(403), isTrue); // referer gate, the 2026-07 failure
      expect(isDeadHostStatus(404), isTrue);
      expect(isDeadHostStatus(410), isTrue);
      expect(isDeadHostStatus(500), isTrue);
      expect(isDeadHostStatus(503), isTrue);
    });

    test('a working response is not a reason to switch', () {
      expect(isDeadHostStatus(200), isFalse);
      expect(isDeadHostStatus(206), isFalse); // range request, normal for video
      expect(isDeadHostStatus(302), isFalse);
      expect(isDeadHostStatus(0), isFalse);
    });
  });

  group('playerHeaders', () {
    // as-cdn26.top answers 500 to any request carrying an Origin header and
    // 200 without one, reproducibly. Every episode whose only server is an
    // as-cdn host was a white nginx error page inside the player because of it.
    // Nothing needs Origin: the hosts that care about framing are iframe-
    // wrapped and never see these headers, and answer 200 with none at all.
    test('never sends Origin', () {
      final headers = playerHeaders('https://animesky.top/');
      expect(
          headers.keys.map((k) => k.toLowerCase()), isNot(contains('origin')));
    });

    test('sends the referer it was given, verbatim', () {
      expect(playerHeaders('https://animesky.top/')['Referer'],
          'https://animesky.top/');
      expect(playerHeaders('https://watchanimeworld.top/')['Referer'],
          'https://watchanimeworld.top/');
    });

    test('still identifies as a desktop browser', () {
      expect(playerHeaders('https://animesky.top/')['User-Agent'],
          contains('Chrome'));
    });
  });

  group('what counts as the player failing', () {
    // Matching by host alone was a regression: an embed pulls plenty from its
    // own domain, and one 404 on a favicon or an ad call retired the server.
    // On an episode with a single server that produced an instant crash panel
    // on first load, every time, which a manual reload then cleared.
    Uri player = Uri.parse('https://as-cdn26.top/video/abc123?p=1&autoPlay=1');

    bool isDocument(String failed) {
      final f = Uri.parse(failed);
      return f.host == player.host && f.path == player.path;
    }

    test('the embed document itself counts, query string aside', () {
      expect(isDocument('https://as-cdn26.top/video/abc123?p=1'), isTrue);
      expect(isDocument('https://as-cdn26.top/video/abc123'), isTrue);
    });

    test('subresources on the same host do NOT count', () {
      expect(isDocument('https://as-cdn26.top/favicon.ico'), isFalse);
      expect(isDocument('https://as-cdn26.top/assets/player.js'), isFalse);
      expect(isDocument('https://as-cdn26.top/ads/track?x=1'), isFalse);
      expect(isDocument('https://as-cdn26.top/video/different'), isFalse);
    });

    test('another host never counts', () {
      expect(isDocument('https://ads.example.com/video/abc123'), isFalse);
    });
  });

  group('embed_rules helpers (public since the watch_player extraction)', () {
    WebResourceRequest req(String url, {bool? mainFrame}) =>
        WebResourceRequest(url: WebUri(url), isForMainFrame: mainFrame);

    const player = 'https://as-cdn26.top/video/abc123?p=1&autoPlay=1';

    test('isPlayerFrame: a main-frame request always counts', () {
      expect(
          isPlayerFrame(req('https://x/y', mainFrame: true), player), isTrue);
    });

    test('isPlayerFrame: the wrapped embed document counts by host+path', () {
      expect(
          isPlayerFrame(req('https://as-cdn26.top/video/abc123?p=1'), player),
          isTrue);
    });

    test('isPlayerFrame: subresources and other hosts do not count', () {
      expect(isPlayerFrame(req('https://as-cdn26.top/favicon.ico'), player),
          isFalse);
      expect(isPlayerFrame(req('https://ads.example.com/video/abc123'), player),
          isFalse);
    });

    test('sameHost matches hosts only, and never on an unparsable/empty one',
        () {
      expect(sameHost('https://a.top/x', 'https://a.top/y?z=1'), isTrue);
      expect(sameHost('https://a.top/x', 'https://b.top/x'), isFalse);
      expect(sameHost('', ''), isFalse);
    });

    test('isMegaUrl spots mega links case-insensitively', () {
      expect(isMegaUrl('https://MEGA.nz/file/abc'), isTrue);
      expect(isMegaUrl('https://as-cdn26.top/video/abc'), isFalse);
    });

    // 2026-12-14, on a phone: one tap on a megaplay.buzz episode opened an ad
    // page (inkvm.com) in Chrome. The rule was `url.contains('mega')`, so the
    // player's own host and every ad link that names it counted as "a Mega
    // link" and were handed to the browser instead of being blocked.
    test('isMegaUrl is about the Mega file host, not the letters "mega"', () {
      expect(isMegaUrl('https://mega.nz/file/abc#key'), isTrue);
      expect(isMegaUrl('https://mega.io/folder/abc'), isTrue);
      expect(isMegaUrl('https://www.mega.nz/file/abc'), isTrue);

      expect(isMegaUrl('https://megaplay.buzz/stream/s-2/27478/sub?p=1'),
          isFalse);
      expect(isMegaUrl('https://inkvm.com/go?ref=megaplay.buzz&z=1'), isFalse);
      expect(isMegaUrl('https://ads.example/mega.nz/landing'), isFalse);
      expect(isMegaUrl('https://notmega.nz/file/abc'), isFalse);
      expect(isMegaUrl('https://mega.nz.evil.example/file'), isFalse);
      expect(isMegaUrl(''), isFalse);
      expect(isMegaUrl('not a url'), isFalse);
    });
  });

  /// The script as a STRING: what a reader of it can check without running
  /// it. What it does -- one request, never a mute write, the back-off, the
  /// hidden document, which hosts it acts on -- is in
  /// test/abyss_gate_behaviour_test.dart, where the string is run in Node;
  /// these few stay for a machine without `node`, and say only things a
  /// string can truthfully say.
  group('abyssGateJs', () {
    int at(String needle) {
      final i = abyssGateJs.indexOf(needle);
      expect(i, isNonNegative, reason: 'missing: $needle');
      return i;
    }

    test('opens with the host check, before it touches the page', () {
      final guard = at(abyssHostGuardJs);
      for (final touch in [
        'window.__abyssGate = true',
        'window.open = open',
        'setInterval(',
        'addEventListener(',
        "querySelector('video')",
        '.play()',
      ]) {
        expect(at(touch), greaterThan(guard), reason: touch);
      }
      for (final url in [
        'https://player.abyssplayer.com/IIf3a1a8O?p=1',
        'https://abyss.to/x',
        'https://abysscdn.com/?v=K8R6OOjS7',
      ]) {
        expect(needsIframeWrapper(url), isTrue, reason: url);
        expect(isAbyssEmbed(url), isTrue, reason: url);
      }
    });

    /// A substring test let these through. Here the wrapper is still wider
    /// than abyss (anikoto's players, below), but the abyss half of it, and
    /// the host the script acts on, is exact.
    test('a host that only looks like abyss is not one', () {
      for (final url in [
        'https://notabyss.top/x',
        'https://abyss.tools/x',
        'https://myabysscdn.evil.example/?v=1',
        'https://abyss.to.evil.example/x',
        'https://xabysscdn.com/?v=1',
        'https://example.com/?next=https://abyss.to/x',
        'not a url',
        '',
      ]) {
        expect(isAbyssEmbed(url), isFalse, reason: url);
        expect(needsIframeWrapper(url), isFalse, reason: url);
      }
      for (final host in [
        'abyss.to',
        'ABYSS.TO',
        'player.abyssplayer.com',
        'zplay.abyssplayer.com',
        'abysscdn.com',
      ]) {
        expect(isAbyssHost(host), isTrue, reason: host);
      }
      for (final host in ['', 'abyss', 'abyssplayer', 'notabyss.to', 'to']) {
        expect(isAbyssHost(host), isFalse, reason: host);
      }
    });

    // Here the wrapper also frames anikoto's players, so their frames are
    // handed this script too. It names abyss hosts and nothing else: on those
    // players it has to be the early return above, never a played video.
    test('names no host but the abyss ones', () {
      for (final other in ['megaplay', 'vidtube', 'vidwish', 'vidstream']) {
        final url = 'https://$other.example/stream/1';
        expect(needsIframeWrapper(url), isTrue, reason: other);
        expect(isAbyssEmbed(url), isFalse, reason: other);
        expect(abyssGateJs, isNot(contains(other)));
      }
      expect(abyssHostGuardJs.allMatches(abyssGateJs), hasLength(1));
      expect('location.hostname'.allMatches(abyssGateJs), hasLength(1));
    });

    test('runs once per frame', () {
      expect(at('if (window.__abyssGate) return;'),
          lessThan(at('window.__abyssGate = true')));
    });

    test('window.open still passes for the native one', () {
      at("return 'function open() { [native code] }';");
      at('try { window.open = open; } catch (e) {}');
    });

    test('the older overlay + jwplayer embed is still walked through', () {
      at("document.getElementById('overlay')");
      at('o.onclick()');
      at("typeof window.jwplayer === 'function'");
      at("s === 'playing' || s === 'buffering'");
    });

    /// The player saves both as the viewer's choice whoever wrote them. Not
    /// one mention, so not one read either.
    test('the words mute and volume are not in it', () {
      final lower = abyssGateJs.toLowerCase();
      expect(lower.contains('mute'), isFalse);
      expect(lower.contains('volume'), isFalse);
    });

    test('it never pauses anything, and counts time by the clock', () {
      expect(abyssGateJs.contains('.pause('), isFalse);
      at('Date.now()');
      at('document.hidden === true');
    });

    test('it is one self-contained statement', () {
      expect(abyssGateJs.trim(), startsWith('(function () {'));
      expect(abyssGateJs.trim(), endsWith('})();'));
    });
  });

  // The script only does anything if the web view is handed it. A wrapped
  // embed's player is in a cross-origin iframe, which evaluateJavascript
  // cannot reach: a user script for every frame is the one way in.
  group('playerUserScripts', () {
    test('a wrapped embed gets the abyss gate, at document start, every frame',
        () {
      final scripts = playerUserScripts(wrapped: true);
      expect(scripts, hasLength(1));
      final gate = scripts!.single;
      expect(gate.source, abyssGateJs);
      expect(gate.injectionTime, UserScriptInjectionTime.AT_DOCUMENT_START);
      expect(gate.forMainFrameOnly, isFalse);
    });

    test('a direct embed gets none', () {
      expect(playerUserScripts(wrapped: false), isNull);
    });

    /// The two tests above hold the function; this holds that the player's
    /// web view is built with it. Pumping a real InAppWebView needs the
    /// platform, so the source is read instead: the one InAppWebView in the
    /// watch player is given `playerUserScripts(wrapped: wrapped)`, and
    /// `wrapped` is the needsIframeWrapper answer for the embed.
    test('the player web view is handed them', () {
      final source = File('lib/app/modules/watch-anime/views/watch_player.dart')
          .readAsStringSync()
          .replaceAll('\r\n', '\n');
      int once(String needle) {
        final all = needle.allMatches(source).toList();
        expect(all, hasLength(1), reason: needle);
        return all.single.start;
      }

      final widget = once('class PlayerWebView extends StatelessWidget');
      final view = once('InAppWebView(');
      final scripts =
          once('initialUserScripts: playerUserScripts(wrapped: wrapped),');
      expect(view, greaterThan(widget));
      expect(scripts, greaterThan(view));
      // A named argument of that constructor, not of a later one: before the
      // first callback it is given.
      expect(scripts, lessThan(source.indexOf('onWebViewCreated:', view)));
      // And the flag it is built with is the wrapper's own answer.
      final decided = once("final wrapped = src.type == 'iframe' && "
          'needsIframeWrapper(rawLink);');
      final built = RegExp(r'PlayerWebView\(\s*controller:')
          .allMatches(source)
          .toList();
      expect(built, hasLength(1));
      expect(built.single.start, greaterThan(decided));
      final flag = source.indexOf('wrapped: wrapped,', built.single.start);
      expect(flag, greaterThan(built.single.start));
      // Among its arguments: before the one that follows it there.
      expect(flag,
          lessThan(source.indexOf('referer: referer,', built.single.start)));
      expect(flag, lessThan(widget));
    });
  });
}
