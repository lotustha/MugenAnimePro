import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Each of these fixes is a small rule with tests of its own
/// (server_choice_test.dart, ad_wakelock_test.dart). What those cannot see is
/// whether the app still CALLS the rule: the call sites sit in controllers no
/// test can drive without a device, and each could be taken back there with
/// the suite green.
///
/// So the call sites are read as source. A failure here means the line that
/// makes a fix real was changed: read the rule's own test before deciding
/// that was right.
void main() {
  String source(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  /// The body of the first function in [text] whose header starts with
  /// [header]: from the opening brace after its parameter list to the
  /// matching one.
  String bodyOf(String text, String header) {
    final at = text.indexOf(header);
    expect(at, isNonNegative, reason: 'no "$header": the scan is not looking');
    var parens = 0;
    var open = -1;
    for (var i = at; i < text.length && open < 0; i++) {
      final c = text[i];
      if (c == '(') parens++;
      if (c == ')') parens--;
      // A brace inside the parentheses is the named parameters.
      if (c == '{' && parens == 0) open = i;
    }
    expect(open, isNonNegative, reason: '"$header" has no body');
    var depth = 0;
    for (var i = open; i < text.length; i++) {
      final c = text[i];
      if (c == '{') depth++;
      if (c == '}' && --depth == 0) return text.substring(open, i + 1);
    }
    fail('"$header" is never closed');
  }

  const watchController =
      'lib/app/modules/watch-anime/controllers/watch_anime_controller.dart';
  const offlineController =
      'lib/app/modules/offline-player/controllers/offline_player_controller.dart';

  group('a pick made where there is no Hindi stays apart', () {
    test('a tapped server is filed by the episode it was tapped on', () {
      final tap =
          bodyOf(source(watchController), 'void onServerSelected(Server');
      expect(tap, contains('isStopgapPick('));
      expect(tap, contains('hindiCatalogue: _source.id == CatalogueId.hindi'));
      expect(tap, contains('_storage.setStopgapServer(shortAnimeDetail'));
      expect(tap, contains('_storage.setSelectedServer(shortAnimeDetail'));
    });

    test('nothing else writes the pick', () {
      final text = source(watchController);
      expect('_storage.setSelectedServer('.allMatches(text), hasLength(1));
      expect('_storage.setStopgapServer('.allMatches(text), hasLength(1));
    });

    test('an episode opens on both picks, for a Hindi title only', () {
      final text = source(watchController);
      final call = RegExp(r'chooseServer\(([^;]*)\)\s*\?\?\s*_noServer;')
          .firstMatch(text);
      expect(call, isNotNull, reason: 'the scan is not looking');
      final args = call!.group(1)!;
      expect(args, contains('stopgap: stopgap'));
      expect(args, contains('savedIsFiled: savedIsFiled'));
      expect(args, contains('hindiCatalogue: hindiTitle'));
      expect(args,
          contains('preferDirect: viewerWantsNative || castingHere'));
      expect(text,
          contains('final hindiTitle = _source.id == CatalogueId.hindi;'));
      expect('chooseServer('.allMatches(text), hasLength(1));
    });
  });

  group('the rewarded ad gives the wakelock up through one door', () {
    test('no bare disable beside it', () {
      final text = source('lib/app/controllers/admob_ads_controller.dart');
      final door = bodyOf(text, 'void releaseAdWakelock() {');
      expect(door, contains('routeHoldsPlaybackWakelock(Get.currentRoute)'));
      expect(door, contains('Get.isRegistered<WatchAnimeController>()'));
      expect(door, contains('shouldReleaseWakelockAfterAd('));
      expect('WakelockPlus.disable()'.allMatches(text), hasLength(1),
          reason: 'a bare disable() outside releaseAdWakelock');
      expect(RegExp(r'^\s+releaseAdWakelock\(\);$', multiLine: true)
              .allMatches(text),
          hasLength(4),
          reason: 'dismissed, failed to show, show threw, result in');
    });
  });

  group('an offline open that was overtaken says nothing', () {
    test('asked after every wait that follows the player opening', () {
      final open = bodyOf(source(offlineController), 'Future<void> _init({bool play = true})');
      final afterInit =
          open.substring(open.indexOf('await c.initialize()'));
      for (final wait in [
        'await _preferHindiAudio(c);',
        'await c.seekTo(Duration(milliseconds: pos));',
        'await c.play();',
      ]) {
        expect(
            afterInit,
            contains(RegExp('${RegExp.escape(wait)}\\s*'
                r'if \(_overtaken\(attempt, c\)\) return;')),
            reason: wait);
      }
      // ready, playing and the resume position are only ever set past one.
      expect(afterInit.indexOf('ready.value = true'),
          greaterThan(afterInit.indexOf('if (_overtaken(attempt, c)) return;')));
    });

    test('and its player is let go of', () {
      final gone = bodyOf(
          source(offlineController), 'bool _overtaken(int attempt,');
      expect(gone, contains('attempt == _openAttempt && !isClosed'));
      expect(gone, contains('c.dispose()'));
    });
  });

  group('a closed watch page does not free rotation', () {
    test('the embed leaving fullscreen is ignored once the page has closed',
        () {
      final exit =
          bodyOf(source(watchController), 'void onEmbedFullscreenExit() {');
      expect(exit.trimLeft().substring(1).trimLeft(),
          startsWith('if (isClosed) return;'));
    });

    test('so is the end of the wait for an embed that would not leave', () {
      final wait = bodyOf(
          source(watchController), '_leaveFullscreenForFlutterUi() async {');
      final closed = wait.indexOf('if (isClosed) return;');
      expect(closed, isNonNegative);
      expect(wait.indexOf('onEmbedFullscreenExit();'), greaterThan(closed));
    });
  });
}
