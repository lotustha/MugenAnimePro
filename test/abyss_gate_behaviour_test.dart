import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/embed_rules.dart';

import 'js/node_harness.dart';

/// What `abyssGateJs` DOES, not what it says: the script string is run in
/// Node against a stand-in page (test/js/abyss_gate_harness.js) and each test
/// reads what one situation left behind.
///
/// The stand-in is a `<video>` that records every call and every read or
/// write of `muted` / `volume`, with a clock moved by hand. It is not the
/// abyss player: these tests pin the script's own rules, and what the real
/// player then does is seen on a device.
///
/// Skipped as a whole where there is no `node` on the PATH; the string tests
/// in test/player_server_fallback_test.dart still run there.
void main() {
  late Map<String, dynamic> ran;

  Map<String, dynamic> of(String scenario) {
    final result = ran[scenario] as Map<String, dynamic>?;
    expect(result, isNotNull, reason: 'the harness has no "$scenario"');
    expect(result!['harnessError'], isNull, reason: scenario);
    return result;
  }

  List<int> playsOf(String scenario) =>
      (of(scenario)['plays'] as List).cast<int>();

  group('abyssGateJs, run against a stand-in page', () {
    setUpAll(() async {
      ran = await runNodeHarness('abyss_gate_harness.js', abyssGateJs);
    });

    /// The player saves mute and volume as the viewer's own choice, whoever
    /// wrote them -- so no situation may touch either, not even to look.
    test('never reads or writes mute or volume, whatever happens', () {
      for (final scenario in ran.keys.where((k) => k != 'hosts')) {
        final r = of(scenario);
        for (final counter in [
          'muteReads',
          'muteWrites',
          'volumeReads',
          'volumeWrites',
        ]) {
          expect(r[counter], 0, reason: '$scenario: $counter');
        }
        expect(r['pauses'], 0, reason: '$scenario: it never pauses either');
      }
      final player =
          of('prefersThePlayer')['player'] as Map<String, dynamic>;
      expect(player['mutedCalls'], 0);
      expect(player['volumeCalls'], 0);
    });

    test('asks once, after the video has a source, and stops when it plays',
        () {
      final r = of('startsOnce');
      expect(r['beforeSource'], 0, reason: 'nothing to start yet');
      expect(playsOf('startsOnce'), hasLength(1));
      expect(playsOf('startsOnce').single, inInclusiveRange(2000, 2300),
          reason: 'the tick after the source appeared (at 2000 ms)');
      expect(r['timersAfterStart'], 0, reason: 'done once it is seen playing');
    });

    test('a viewer who pauses afterwards is never played over', () {
      final r = of('startsOnce');
      expect(r['paused'], isTrue, reason: 'still paused 30 s after the pause');
      expect(playsOf('startsOnce'), hasLength(1));

      final tapped = of('alreadyPlaying');
      expect(tapped['plays'], isEmpty,
          reason: 'it was already playing: the viewer got there first');
      expect(tapped['timersAfter2s'], 0);
      expect(tapped['paused'], isTrue);
    });

    test('the start goes through the video.js player when there is one', () {
      final r = of('prefersThePlayer');
      expect((r['player'] as Map)['plays'], 1);
      expect(r['plays'], isEmpty, reason: 'not on the element behind its back');
      expect(r['liveTimers'], 0);
    });

    /// What the old script got wrong: play() un-pauses the element at once,
    /// so "not paused" on the next tick proved nothing, and a source re-set
    /// after it left the video stopped for good.
    test('a start the player interrupts by re-setting its source is re-asked',
        () {
      final r = of('sourceResetAfterTheAsk');
      expect(r['playsBeforeReset'], 1);
      expect(r['timersBeforeReset'], 1,
          reason: 'play() having been called is not the video playing');
      final plays = playsOf('sourceResetAfterTheAsk');
      expect(plays, hasLength(2));
      expect(plays[1] - 930, greaterThanOrEqualTo(1000),
          reason: 'the second ask waits a second after the first failed');
      expect(r['paused'], isFalse);
      expect(r['liveTimers'], 0);
    });

    test('rejected requests are re-asked with growing waits, five at most',
        () {
      final plays = playsOf('alwaysRejected');
      expect(plays, hasLength(5));
      final waits = [for (var i = 1; i < plays.length; i++) plays[i] - plays[i - 1]];
      expect(waits[0], inInclusiveRange(1000, 1300));
      expect(waits[1], inInclusiveRange(2000, 2300));
      expect(waits[2], inInclusiveRange(4000, 4300));
      expect(waits[3], inInclusiveRange(8000, 8300));
      expect(of('alwaysRejected')['liveTimers'], 0);
    });

    test('one request at a time, and twenty seconds by the clock', () {
      final r = of('neverSettles');
      expect(playsOf('neverSettles'), hasLength(1),
          reason: 'a request still pending is not asked again');
      expect(r['timersAt19s'], 1);
      expect(r['liveTimers'], 0, reason: 'given up 20 s after the source');
    });

    test('a web view that wants a gesture is left to the viewer', () {
      expect(playsOf('notAllowed'), hasLength(1));
      expect(of('notAllowed')['liveTimers'], 0);
    });

    test('a media error ends it', () {
      expect(of('mediaError')['plays'], isEmpty);
      expect(of('mediaError')['liveTimers'], 0);
      expect(playsOf('mediaErrorAfterAnAsk'), hasLength(1));
      expect(of('mediaErrorAfterAnAsk')['liveTimers'], 0);
    });

    test('nothing is started in a hidden document', () {
      expect(of('hiddenThroughout')['plays'], isEmpty);
      expect(of('hiddenThroughout')['liveTimers'], 0,
          reason: 'and it does not wait for ever');
      expect(of('overlayWhileHidden')['clicks'], 0);
    });

    test('a page shown again in time is started; one shown too late is not',
        () {
      final inTime = of('shownInTime');
      expect(inTime['playsWhileHidden'], 0);
      expect(playsOf('shownInTime'), hasLength(1));
      expect(playsOf('shownInTime').single, inInclusiveRange(5000, 5300));

      expect(of('shownTooLate')['plays'], isEmpty);
      expect(of('shownTooLate')['liveTimers'], 0);
    });

    test('a touch from the viewer before the start ends it', () {
      expect(playsOf('viewerTouches'), hasLength(1));
      expect(of('viewerTouches')['liveTimers'], 0);
      // An event the page synthesised is not the viewer.
      expect(playsOf('scriptedTouchIsNotTheViewer'), hasLength(5));
    });

    test('a player that never gets a source is given up on after a minute',
        () {
      final r = of('noSource');
      expect(r['plays'], isEmpty);
      expect(r['timersAt59s'], 1);
      expect(r['liveTimers'], 0);
    });

    test('runs once per frame', () {
      expect(of('runsOncePerFrame')['timersEverSet'], 1);
      expect(playsOf('runsOncePerFrame'), hasLength(1));
    });

    test('the older overlay + jwplayer embed is still walked through', () {
      final r = of('overlayThenJwplayer');
      expect(r['clicks'], 2, reason: 'until the overlay removed itself');
      expect(r['jwPlays'], 1);
      expect(r['plays'], isEmpty,
          reason: 'the <video> behind a jwplayer is the jwplayer\'s');
      expect(r['liveTimers'], 0, reason: 'stopped once it was buffering');
      expect(r['openReplaced'], isTrue);
      expect(r['openAsString'], 'function open() { [native code] }');
      expect(r['openReturnsAWindow'], isTrue);
    });

    /// The script is injected into EVERY frame. A look-alike host must be
    /// left exactly as it was found -- and the answer must be the one Dart
    /// gives for the same host.
    test('acts on abyss hosts only, and agrees with isAbyssHost', () {
      final hosts = of('hosts');
      expect(hosts, isNotEmpty);
      hosts.forEach((host, seen) {
        final r = seen as Map<String, dynamic>;
        final abyss = isAbyssHost(host);
        expect(r['gate'], abyss, reason: 'gate flag on "$host"');
        expect(r['timers'], abyss ? 1 : 0, reason: 'timer on "$host"');
        expect(r['openReplaced'], abyss, reason: 'window.open on "$host"');
        expect(r['plays'], abyss ? 1 : 0, reason: 'play() on "$host"');
      });
      for (final host in [
        'player.abyssplayer.com',
        'zplay.abyssplayer.com',
        'abyss.to',
        'abysscdn.com',
      ]) {
        expect((hosts[host] as Map)['gate'], isTrue, reason: host);
      }
      for (final host in [
        '',
        'megaplay.buzz',
        'notabyss.top',
        'abyss.tools',
        'myabysscdn.evil.example',
        'abyss.to.evil.example',
        'xabysscdn.com',
      ]) {
        expect((hosts[host] as Map)['gate'], isFalse, reason: host);
      }
    });
  }, skip: nodeMissing);
}
