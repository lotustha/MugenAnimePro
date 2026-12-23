import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/widget/small_anime_list_grid_view.dart';

import '../controllers/watch_anime_history_controller.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

class WatchAnimeHistoryView extends GetView<WatchAnimeHistoryController> {
  const WatchAnimeHistoryView({super.key});

  @override
  Widget build(BuildContext context) {
    final WatchAnimeHistoryController watchAnimeHistoryController =
        Get.find<WatchAnimeHistoryController>();

    Future<void> showClearConfirmation() {
      return showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: KiroTokens.surfaceContainerHigh,
          surfaceTintColor: Colors.transparent,
          shape: kKiroDialogShape,
          title:
              const Text('Confirm Clear History', style: KiroText.headlineMd),
          content: const Text(
            'This will permanently delete your entire watch history. This action cannot be undone.',
            style: kKiroDialogBody,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel', style: kKiroDialogAction),
            ),
            TextButton(
              onPressed: () async {
                watchAnimeHistoryController.localStorageService
                    .clearMyWatchHistory();
                Navigator.pop(dialogContext);

                AppNotice.show(
                  title: "Success",
                  message: "Watch history cleared successfully",
                );
              },
              child: const Text('Delete All', style: kKiroDialogDanger),
            ),
          ],
        ),
      );
    }

    double width = MediaQuery.of(context).size.width;
    double height = MediaQuery.of(context).size.height;
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(
          title: 'Watch history',
          actions: [
            KiroPageIconButton(
              onPressed: showClearConfirmation,
              tooltip: 'Clear history',
              icon: Icons.delete_sweep_rounded,
            ),
          ],
        ),
        body: Obx(() {
          // Without the titles the 18+ lock hides while 18+ mode is off.
          final history = watchAnimeHistoryController
              .localStorageService.shownWatchedHistory;
          final hidden = watchAnimeHistoryController
              .localStorageService.myWatchedHistoryList.length;
          return history.isNotEmpty
              ? Padding(
                  padding: EdgeInsets.only(
                      bottom: MediaQuery.paddingOf(context).bottom),
                  child: KiroPosterTextClamp(
                    child: SmallAnimeListGridView(
                      animeList: history,
                      width: width,
                      height: height,
                      isManga: false,
                    ),
                  ),
                )
              : hidden > 0
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(KiroTokens.gutterMd),
                    child: AdultHiddenNote(
                        count: hidden, line: kAdultHiddenTitlesLine),
                  ),
                )
              : const KiroEmptyState(
                  icon: Icons.history_rounded,
                  title: 'No history yet',
                  body: 'Episodes you watch show up here.',
                );
        }),
      ),
    );
  }
}
