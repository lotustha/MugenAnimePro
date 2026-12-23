import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

// The watch-party module's own chrome (see party_chat_panel.dart /
// party_chat_overlay.dart) — kept identical so the chip row reads as part
// of the same card stack it sits above.
const _surface = KiroTokens.surfaceContainer;

/// Following / Free watch / episode-only chip plus the credits-overlay
/// toggle, directly above the party page's chat.
///
/// Reads the live mode off [WatchPartyController]; everything visual lives
/// in [PartyModeChipRowBody], which takes plain values and callbacks so
/// widget tests can drive it without the controller's service graph
/// (WatchPartyService/NotificationService need Firebase — the same reason
/// watch_party_rules.dart exists).
class PartyModeChipRow extends StatelessWidget {
  final WatchPartyController party;
  final bool creditsOn;
  final ValueChanged<bool> onCredits;

  const PartyModeChipRow({
    super.key,
    required this.party,
    required this.creditsOn,
    required this.onCredits,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => PartyModeChipRowBody(
        following: party.following.value,
        episodeOnly: party.episodeOnly.value,
        creditsOn: creditsOn,
        onModeTap: () => party.setFollowing(!party.following.value),
        onCredits: onCredits,
      ),
    );
  }
}

/// The row itself, controller-free. Tapping the chip toggles Following ↔
/// Free watch — except in episode-only mode, where time-follow is
/// impossible on the current embed, so the tap explains itself instead of
/// pretending to toggle (spec 6.3).
class PartyModeChipRowBody extends StatelessWidget {
  final bool following;
  final bool episodeOnly;
  final bool creditsOn;
  final VoidCallback onModeTap;
  final ValueChanged<bool> onCredits;

  const PartyModeChipRowBody({
    super.key,
    required this.following,
    required this.episodeOnly,
    required this.creditsOn,
    required this.onModeTap,
    required this.onCredits,
  });

  @override
  Widget build(BuildContext context) {
    final label =
        partyModeLabel(following: following, episodeOnly: episodeOnly);
    // Following is the selected pill: off-white fill, dark label. An
    // episode-only follow (still following, just not in time) is the soft
    // pill; Free watch is the pill at rest.
    final Color chipFill = !following
        ? _surface
        : episodeOnly
            ? KiroTokens.surfaceContainerHigh
            : KiroTokens.primaryContainer;
    final Color chipColor = !following
        ? KiroTokens.onSurfaceVariant
        : episodeOnly
            ? KiroTokens.onSurface
            : KiroTokens.onPrimaryContainer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(11, 6, 5, 0),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                onPressed: () {
                  if (episodeOnly) {
                    AppNotice.show(
                      title: 'Watch party',
                      message:
                          "This server can't sync time. Switch server to sync.",
                      icon: Icons.sync_problem_rounded,
                    );
                    return;
                  }
                  onModeTap();
                },
                backgroundColor: chipFill,
                side: BorderSide(
                  // A filled pill needs no outline; the pill at rest has one.
                  color: following
                      ? Colors.transparent
                      : KiroTokens.outlineVariant,
                ),
                avatar: Icon(
                  following ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                  size: 16,
                  color: chipColor,
                ),
                label: Text(
                  label,
                  style: TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: chipColor),
                ),
                // Keeps the whole chip inside a >= 44 dp touch target.
                materialTapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          ),
          IconButton(
            onPressed: () => onCredits(!creditsOn),
            tooltip: creditsOn
                ? 'Hide chat over the video'
                : 'Show chat over the video',
            icon: Icon(
              Icons.subtitles_rounded,
              color: creditsOn ? KiroTokens.onSurface : KiroTokens.outline,
            ),
          ),
        ],
      ),
    );
  }
}
