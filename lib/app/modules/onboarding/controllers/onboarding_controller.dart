import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';

/// Asks the 18+ question; null when there was no screen to ask it on.
typedef AdultModeAsker = Future<bool?> Function();

class OnboardingController extends GetxController {
  OnboardingController({AdultMode? adultMode, AdultModeAsker? askAdultMode})
      : _adultMode = adultMode,
        _askAdultMode = askAdultMode;

  final AdultMode? _adultMode;
  final AdultModeAsker? _askAdultMode;
  final pageController = PageController();
  final currentPage = 0.obs;
  late final storage = GetStorage();

  /// Set once onboarding is on its way out, so a second tap on Get started
  /// (or Skip) while the 18+ question is up does not ask it twice.
  bool _finishing = false;

  /// The copy of the three slides, in order. The art of slide `i` is drawn in
  /// the app by `OnboardingArt(slide: i)`; there are no image files.
  final onboardingPages = [
    {
      'title': "Anime in Sub, Dub & Hindi",
      'description': "Stream top series and films in the language you love.",
    },
    {
      'title': "Manga, news and wallpapers",
      'description': "Everything around your favourite shows, in one place.",
    },
    {
      'title': "Watch together",
      'description':
          "Start a watch party and react with friends in real time.",
    },
  ];

  void onPageChanged(int index) {
    currentPage.value = index;
  }

  void skipOnboarding() {
    pageController.animateToPage(
      onboardingPages.length - 1,
      duration: Duration(milliseconds: 500),
      curve: Curves.ease,
    );
  }

  /// Leaves onboarding (Get started, or Skip): asks the 18+ question first,
  /// then goes on to sign-in.
  void completeOnboarding() {
    if (_finishing) return;
    _finishing = true;
    unawaited(_finish());
  }

  Future<void> _finish() async {
    await askAdultModeIfNeeded();
    storage.write('onboardingCompleted', true);
    Get.offNamed('/login');
  }

  /// Asks "Do you want to turn on 18+ mode?" (No preselected) and stores the
  /// answer, marking the question asked so home never asks a new viewer
  /// again. Dismissing the sheet counts as No. With no screen to ask on,
  /// nothing is stored and home asks once instead.
  Future<void> askAdultModeIfNeeded() async {
    final mode = _adultMode ?? AdultMode.instance;
    if (mode.asked) return;
    final answer = await (_askAdultMode ?? _askOnScreen)();
    // A first launch has no lists cached under another mode, so recording
    // the answer is all there is to do.
    if (answer != null) mode.answer(answer);
  }

  static Future<bool?> _askOnScreen() async {
    final context = Get.overlayContext ?? Get.context;
    if (context == null || !context.mounted) return null;
    return askAdultModeQuestion(context);
  }
}
