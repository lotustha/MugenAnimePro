import 'package:flutter/material.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_chat_body.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

const _surface = KiroTokens.surfaceContainer;

/// Portrait, embedded party chat.
///
/// Mounts exactly where `EpisodeCommentTicker` sits on the watch page --
/// inside `_EpisodeEngagementBar`, below the rating row, in the same card
/// chrome `_EngagementCard` uses -- so the page doesn't change shape when a
/// party starts or ends, only what fills that one card.
class PartyChatPanel extends StatelessWidget {
  final WatchPartyController controller;

  const PartyChatPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(11, 0, 11, 6),
      height: 340,
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 10, 10, 6),
            child: Row(
              children: [
                Icon(Icons.groups_rounded,
                    color: KiroTokens.onSurfaceVariant, size: 16),
                SizedBox(width: 7),
                Text(
                  'Watch party chat',
                  style: TextStyle(
                      fontFamily: KiroTokens.bodyFont,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: KiroTokens.onSurface),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: KiroTokens.outlineVariant),
          Expanded(child: PartyChatBody(controller: controller)),
        ],
      ),
    );
  }
}
