import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_rating_bar/flutter_rating_bar.dart';
import 'package:get/get.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/app_color.dart'; // Assuming your colors are here
import 'package:suraj_anime/widget/ui/adaptive.dart';

// A map to hold dynamic feedback messages based on the rating.
const Map<int, String> _ratingFeedback = {
  1: 'Oh no! What went wrong?',
  2: 'We can do better. Thanks!',
  3: 'Good, but what can we improve?',
  4: 'Awesome! Glad you like it!',
  5: 'You rock! Thanks for the love!',
};

void showFancyReviewDialog() {
  final InAppReview inAppReview = InAppReview.instance;
  double userRating = 0.0;

  // Shown once: record it now, so "Maybe Later" and dismissing count too.
  if (Get.isRegistered<LocalStorageService>()) {
    final storage = Get.find<LocalStorageService>();
    storage.didDisplayInAppReview.value = true;
    storage.setDidDisplayInAppReview();
  }
  String feedbackMessage = 'Tap the stars to rate!';

  // Use Get.dialog for more control over the content and background.
  Get.dialog(
      // Use a BackdropFilter for a modern "frosted glass" effect on the background.
      Dialog(
    elevation: 0,
    backgroundColor: Colors.transparent,
    // Make dialog background transparent
    child: StatefulBuilder(
      builder: (context, setState) {
        // Scrolls when it does not fit (a landscape phone, a large system
        // font) rather than pushing its buttons off the screen.
        return SingleChildScrollView(
            child: Container(
          padding: const EdgeInsets.all(24),
          // The buttons' row takes all the width there is, so on a tablet
          // the prompt ran to 40 from each edge. There it is capped like
          // every dialog (the Dialog centres it); a phone keeps its width.
          constraints: context.isTabletUi
              ? const BoxConstraints(maxWidth: kTabletDialogMaxWidth)
              : null,
          decoration: BoxDecoration(
            // A dialog surface with a hairline, like every other dialog.
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // --- Animated Header Stars ---
              // These stars have a staggered entrance animation and a subtle shimmer.
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (index) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.0),
                    child: Icon(Icons.star, color: AppColors.gold, size: 30),
                  );
                }),
              )
                  .animate(
                      onPlay: (controller) => controller.repeat(),
                      delay: 800.ms)
                  .shimmer(
                    delay: 1500.ms,
                    duration: 1800.ms,
                    color: AppColors.text.withValues(alpha: 0.5),
                  )
                  .animate() // This is the entrance animation
                  .slideY(
                      begin: -2,
                      end: 0,
                      duration: 600.ms,
                      curve: Curves.easeOutCubic)
                  .fadeIn(duration: 600.ms),

              const SizedBox(height: 20),

              // --- Animated Title and Subtitle ---
              // Staggered slide-in for the main text.
              const Text(
                'Enjoying $kAppName?',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: AppColors.text),
              )
                  .animate()
                  .slideY(
                      begin: 0.5,
                      end: 0,
                      delay: 200.ms,
                      duration: 500.ms,
                      curve: Curves.easeOutCubic)
                  .fadeIn(),

              const SizedBox(height: 12),

              // --- Animated Switcher for Dynamic Feedback Text ---
              // This widget smoothly animates between different feedback messages.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.0, 0.5),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: Text(
                  feedbackMessage,
                  // Using a Key is crucial for AnimatedSwitcher to detect changes.
                  key: ValueKey<String>(feedbackMessage),
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(fontSize: 14, color: AppColors.textMuted),
                ),
              ).animate().fadeIn(delay: 400.ms, duration: 500.ms),

              const SizedBox(height: 24),

              // --- Interactive Rating Bar with Pop Effect ---
              RatingBar.builder(
                initialRating: userRating,
                minRating: 1,
                itemCount: 5,
                itemPadding: const EdgeInsets.symmetric(horizontal: 4.0),
                itemBuilder: (context, index) => const Icon(
                  Icons.star_rounded,
                  color: AppColors.gold,
                ),
                onRatingUpdate: (rating) {
                  setState(() {
                    userRating = rating;
                    // Update the feedback message based on the new rating.
                    feedbackMessage =
                        _ratingFeedback[rating.ceil()] ?? feedbackMessage;
                  });
                },
              )
                  .animate()
                  .scale(
                      delay: 600.ms, duration: 500.ms, curve: Curves.elasticOut)
                  .fadeIn(),

              const SizedBox(height: 28),

              // --- Animated Buttons ---
              // Animate the buttons in from the bottom.
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: Get.back,
                    child: const Text(
                      'Maybe Later',
                      style:
                          TextStyle(color: AppColors.textFaint, fontSize: 14),
                    ),
                  ),
                  // The primary action: the off-white pill, once there is a
                  // rating to send.
                  Animate(
                    effects: [
                      if (userRating > 0) ShakeEffect(hz: 2, duration: 300.ms),
                    ],
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.action,
                        foregroundColor: AppColors.onAction,
                        disabledBackgroundColor: AppColors.actionSoft,
                        disabledForegroundColor: AppColors.textFaint,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 30, vertical: 14),
                      ),
                      onPressed: userRating >= 1
                          ? () {
                              Get.back();
                              if (userRating >= 4) {
                                // The in-app review box often never shows
                                // (sideloads, quota); go to the store page.
                                inAppReview.openStoreListing();
                              } else {
                                AppNotice.show(
                                  title: 'Thanks for the feedback!',
                                  message: "We'll keep improving.",
                                  icon: Icons.favorite_rounded,
                                );
                              }
                            }
                          : null,
                      // Button is disabled if no rating is given
                      child: const Text(
                        'Rate Now',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              )
                  .animate()
                  .slideY(
                      begin: 1,
                      end: 0,
                      delay: 700.ms,
                      duration: 500.ms,
                      curve: Curves.easeOutCubic)
                  .fadeIn(),
            ],
          ),
        ));
      },
    ),
  )
          .animate()
          .fadeIn(duration: 300.ms)
          .scale(begin: const Offset(0.9, 0.9), curve: Curves.easeOutBack));
}
