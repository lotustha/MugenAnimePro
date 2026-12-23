import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/watch_anime_view.dart'
    show confirmLeaveParty;
import 'package:suraj_anime/app/modules/watch-anime/views/watch_player.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_chat_overlay.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_chat_panel.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_mode_chip_row.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// A member's party page: the video player and the watch-party room,
/// nothing else — no episode list, no comments shelf, no up-next, no
/// downloads (spec 6.1). Same route arguments and binding as the watch
/// page, so [WatchAnimeController] (player, servers, progress bridge,
/// follow target) is reused unchanged; only this view differs. Hosts stay
/// on the full watch page — they need the episode picker to move the room.
class PartyRoomView extends GetView<WatchAnimeController> {
  const PartyRoomView({super.key});

  @override
  Widget build(BuildContext context) {
    final WatchAnimeController controller = this.controller;
    // Same back-press ladder as WatchAnimeView: fullscreen first, then the
    // leave-party confirm, then a normal pop. Wrapped in its own Obx so
    // canPop updates the instant either flips.
    final page = Obx(() {
      final hasParty = controller.party.value != null;
      return PopScope(
        canPop: !controller.isAppFullscreen.value && !hasParty,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (controller.isAppFullscreen.value) {
            controller.exitAppFullscreenIfOpen();
            return;
          }
          if (hasParty) {
            final isHost = controller.party.value?.isHost ?? false;
            final leave = await confirmLeaveParty(context, isHost: isHost);
            // Navigator.pop, never Get.back — see the snackbar/back trap
            // note in WatchAnimeView.
            if (leave == true && context.mounted) Navigator.of(context).pop();
          }
        },
        child: Scaffold(
          backgroundColor: KiroTokens.background,
          body: Obx(() {
            final filled = controller.isAppFullscreen.value;
            final party = controller.party.value;
            // Read here, not inside the LayoutBuilder below: LayoutBuilder's
            // builder runs during layout, after Obx's synchronous builder
            // call, so a .value read down there subscribes nothing and the
            // credits toggle would never repaint this page.
            final creditsOn = controller.creditsOverlayOn.value;
            return SafeArea(
              // Insets dropped while the player owns the window, exactly as
              // on the watch page (see the comment there on cutout padding).
              top: !filled,
              left: !filled,
              right: !filled,
              bottom: false,
              child: LayoutBuilder(builder: (context, constraints) {
                final sideways = constraints.maxWidth > constraints.maxHeight;
                final twoPane = sideways && !filled;

                final railWidth = twoPane
                    ? (constraints.maxWidth * 0.38)
                        .clamp(300.0, 420.0)
                        .toDouble()
                    : 0.0;
                final paneWidth = constraints.maxWidth - railWidth;
                final playerHeight = filled || twoPane
                    ? constraints.maxHeight
                    : paneWidth * 9 / 16;

                final room = party == null
                    ? const SizedBox.shrink()
                    : Column(children: [
                        PartyModeChipRow(
                          party: party,
                          creditsOn: creditsOn,
                          onCredits: controller.setCreditsOverlay,
                        ),
                        Expanded(child: PartyChatPanel(controller: party)),
                      ]);

                return Stack(children: [
                  // One Flex in every state, the player always child 0 —
                  // reparenting the live InAppWebView reloads the video
                  // mid-play (see _PhoneBody in watch_anime_view.dart).
                  Flex(
                    direction: twoPane ? Axis.horizontal : Axis.vertical,
                    children: [
                      SizedBox(
                        width: paneWidth,
                        height: playerHeight,
                        child: WatchPlayer(
                          controller: controller,
                          widthOverride: paneWidth,
                          heightOverride: playerHeight,
                        ),
                      ),
                      if (twoPane)
                        SizedBox(
                          width: railWidth,
                          height: constraints.maxHeight,
                          child: room,
                        )
                      else
                        // Fullscreen leaves this 0 px tall; the chat panel
                        // cannot lay out in that, so hand it a shrink and
                        // let the overlay below carry the room instead.
                        Expanded(
                            child: filled ? const SizedBox.shrink() : room),
                    ],
                  ),
                  // Fullscreen keeps chat reachable through the same
                  // overlay the watch page uses; mounted at page level (not
                  // inside the player's fixed-height box) so its composer
                  // can rise above the keyboard — see PartyChatOverlay's
                  // own doc comment.
                  if (party != null && filled)
                    Positioned.fill(child: PartyChatOverlay(controller: party)),
                ]);
              }),
            );
          }),
        ),
      );
    });
    // The controller is handed this page's route from a child, so the page
    // itself is not rebuilt each time a sheet opens over it.
    return OwnRoute(onRoute: controller.attachRoute, child: page);
  }
}
