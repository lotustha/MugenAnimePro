import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/utils/party_blocked_users.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _surface = KiroTokens.surfaceContainer;

/// Long-press actions for a watch-party member -- or, when opened from a
/// chat row, for that specific message.
///
/// Mirrors `comments_sheet.dart`'s report/block menu: Report and Block are a
/// plain tap with an [AppNotice] afterwards, and the host-only Kick/Ban rows
/// are drawn in `colorScheme.error` with a confirm step, since those two
/// actually remove someone from the party.
class PartyMemberSheet extends StatelessWidget {
  final WatchPartyController controller;
  final PartyMember member;

  /// Set when this sheet was opened by long-pressing a specific chat row.
  /// Report then acts on that message; null (opened from the presence
  /// strip) reports the member directly instead.
  final PartyMessage? message;

  const PartyMemberSheet({
    super.key,
    required this.controller,
    required this.member,
    this.message,
  });

  /// Shows the sheet, unless [member] is the signed-in viewer -- there is
  /// nothing to report, block or moderate about yourself.
  static Future<void> show(
    BuildContext context, {
    required WatchPartyController controller,
    required PartyMember member,
    PartyMessage? message,
  }) {
    final myUid = FirebaseAuth.instance.currentUser?.uid;
    if (member.uid.isNotEmpty && member.uid == myUid) return Future.value();
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surface,
      builder: (_) => PartyMemberSheet(
          controller: controller, member: member, message: message),
    );
  }

  Future<void> _report(BuildContext context) async {
    Navigator.pop(context);
    final m = message;
    final sent = m != null
        ? await controller.reportMessage(m)
        : await controller.reportMember(member);
    // A failure has already said why (a notice, or the ban sheet).
    if (!sent) return;
    AppNotice.show(
      title: 'Watch party',
      message: 'Thanks — this has been sent for review.',
      icon: Icons.flag_outlined,
    );
  }

  void _block(BuildContext context) {
    Navigator.pop(context);
    PartyBlockedUsers.block(member.uid);
    AppNotice.show(
      title: 'Blocked',
      message:
          "You won't see messages from ${member.displayName} in this party.",
      icon: Icons.block_rounded,
    );
  }

  Future<void> _confirmAndKick(BuildContext context) async {
    Navigator.pop(context);
    final ok = await _confirm(
      context,
      title: 'Remove ${member.displayName}?',
      body: 'They can rejoin the party unless you ban them.',
      confirmLabel: 'Kick',
    );
    if (ok == true) await controller.kick(member);
  }

  Future<void> _confirmAndBan(BuildContext context) async {
    Navigator.pop(context);
    final ok = await _confirm(
      context,
      title: 'Ban ${member.displayName}?',
      body: "They'll be removed and won't be able to rejoin this party.",
      confirmLabel: 'Ban',
    );
    if (ok == true) await controller.ban(member);
  }

  Future<bool?> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmLabel,
  }) {
    final error = Theme.of(context).colorScheme.error;
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surface,
        title: Text(title, style: KiroText.headlineMd),
        content: Text(body, style: kKiroDialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: kKiroDialogAction),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel,
                style: TextStyle(color: error, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: KiroTokens.outline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    member.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontFamily: KiroTokens.bodyFont,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: KiroTokens.onSurface),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          ListTile(
            leading: const Icon(Icons.flag_outlined,
                color: KiroTokens.onSurfaceVariant),
            title: Text(message != null ? 'Report this message' : 'Report',
                style: const TextStyle(color: KiroTokens.onSurface)),
            subtitle: const Text('Sends it for review',
                style: TextStyle(
                    fontFamily: KiroTokens.bodyFont,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: KiroTokens.outline)),
            onTap: () => _report(context),
          ),
          ListTile(
            leading:
                const Icon(Icons.block, color: KiroTokens.onSurfaceVariant),
            title: Text('Block ${member.displayName} for me',
                style: const TextStyle(color: KiroTokens.onSurface)),
            subtitle: const Text("You won't see their messages in this party",
                style: TextStyle(
                    fontFamily: KiroTokens.bodyFont,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: KiroTokens.outline)),
            onTap: () => _block(context),
          ),
          if (controller.isHost) ...[
            const Divider(color: KiroTokens.outlineVariant, height: 1),
            ListTile(
              leading: Icon(Icons.person_remove_rounded, color: error),
              title: Text('Kick from party', style: TextStyle(color: error)),
              onTap: () => _confirmAndKick(context),
            ),
            ListTile(
              leading: Icon(Icons.block_rounded, color: error),
              title: Text('Ban from party', style: TextStyle(color: error)),
              onTap: () => _confirmAndBan(context),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
