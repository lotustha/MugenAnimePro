import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../modules/settings/controllers/profile_controller.dart';
import 'app_notice.dart';
import 'profile_avatar.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _surface = KiroTokens.surfaceContainerHigh;

/// The profile block at the top of the settings page: who you are, what you
/// have done, and the things you do to your own account.
///
/// Gathered in one place because they were scattered or missing: logout and
/// delete lived at the bottom of a settings list, clearing history or
/// favourites was not possible at all, and nothing ever showed the account's
/// name, picture or activity back to it.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<ProfileController>();

    return Obx(() {
      // Read so this rebuilds after a Firebase profile edit; currentUser is not
      // itself reactive, so nothing else here would notice a rename.
      c.profileRevision.value;

      return Container(
        margin: const EdgeInsets.fromLTRB(0, 8, 0, 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: KiroTokens.borderMd,
          color: KiroTokens.surfaceContainer,
          border: Border.all(color: KiroTokens.outlineVariant),
        ),
        child: Column(
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () => _pickAvatar(context, c),
                  child: Stack(
                    children: [
                      ProfileAvatar(
                        photoUrl: c.photoUrl,
                        displayName: c.displayName,
                        uid: c.uid,
                        size: 62,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                              color: KiroTokens.primaryContainer,
                              shape: BoxShape.circle),
                          child: const Icon(Icons.edit,
                              size: 11, color: KiroTokens.onPrimaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              c.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KiroText.headlineMd,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.drive_file_rename_outline,
                                color: KiroTokens.onSurfaceVariant, size: 17),
                            onPressed: () => _editName(context, c),
                          ),
                        ],
                      ),
                      if ((c.email ?? '').isNotEmpty)
                        Text(
                          c.email!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: kKiroCaption,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _stat('Rated',
                    c.loadingStats.value ? null : c.stats.value.ratings),
                _stat('Comments',
                    c.loadingStats.value ? null : c.stats.value.comments),
                _stat('My List', c.favouriteCount),
                _stat('History', c.historyCount),
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _stat(String label, int? value) {
    return Expanded(
      child: Column(
        children: [
          value == null
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: KiroTokens.onSurfaceVariant),
                )
              : Text('$value',
                  style: KiroText.headlineMd
                      .copyWith(fontSize: 18, fontFeatures: KiroText.tabular)),
          const SizedBox(height: 2),
          Text(label, style: kKiroCaption),
        ],
      ),
    );
  }

  Future<void> _editName(BuildContext context, ProfileController c) async {
    final input = TextEditingController(text: c.displayName);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surface,
        title: const Text('Your name',
            style: TextStyle(color: KiroTokens.onSurface)),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: 40,
          style: const TextStyle(color: KiroTokens.onSurface),
          decoration: const InputDecoration(
            hintText: 'Shown on your comments',
            hintStyle: TextStyle(color: KiroTokens.outline),
            counterStyle: TextStyle(color: KiroTokens.outline),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: kKiroDialogAction),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save',
                style: TextStyle(color: KiroTokens.onSurface)),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final error = await c.updateName(input.text);
    AppNotice.show(
      title: error == null ? 'Saved' : 'Not saved',
      message: error ?? 'Your name is now ${c.displayName}.',
    );
  }

  Future<void> _pickAvatar(BuildContext context, ProfileController c) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: _surface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Pick your look',
                  style: TextStyle(
                      color: KiroTokens.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text(
                'Your initial, your colours.',
                style: TextStyle(color: KiroTokens.outline, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (var i = 0; i < kAvatarPalettes.length; i++)
                    GestureDetector(
                      onTap: () => Navigator.pop(sheetContext, i),
                      child: ProfileAvatar(
                        photoUrl: avatarValueFor(i),
                        displayName: c.displayName,
                        uid: c.uid,
                        size: 52,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen == null) return;
    final ok = await c.updateAvatar(chosen);
    if (!ok) {
      AppNotice.show(
          title: 'Not saved', message: 'Could not change your picture.');
    }
  }
}
