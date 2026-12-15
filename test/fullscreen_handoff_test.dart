import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';

void main() {
  group('fullscreenHandoffForSwitch', () {
    test('portrait (no HTML5 fullscreen): nothing to do', () {
      final plan = fullscreenHandoffForSwitch(
          html5Fullscreen: false, appFullscreen: false);
      expect(plan.leaveHtml5, isFalse);
      expect(plan.enterApp, isFalse);
    });

    test(
        'HTML5 fullscreen: leave it, and keep the viewer sideways via app '
        'fullscreen', () {
      // The reproduced case: episode ends in the page's fullscreen, the keyed
      // webview is about to be replaced.
      final plan = fullscreenHandoffForSwitch(
          html5Fullscreen: true, appFullscreen: false);
      expect(plan.leaveHtml5, isTrue);
      expect(plan.enterApp, isTrue);
    });

    test('HTML5 fullscreen with app fullscreen already on: just leave', () {
      final plan = fullscreenHandoffForSwitch(
          html5Fullscreen: true, appFullscreen: true);
      expect(plan.leaveHtml5, isTrue);
      expect(plan.enterApp, isFalse);
    });

    test('app fullscreen alone is not the page\'s layer: nothing to leave', () {
      final plan = fullscreenHandoffForSwitch(
          html5Fullscreen: false, appFullscreen: true);
      expect(plan.leaveHtml5, isFalse);
      expect(plan.enterApp, isFalse);
    });
  });
}
