import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../modules/settings/bindings/settings_binding.dart';
import '../../modules/settings/controllers/profile_controller.dart';
import '../../modules/settings/views/settings_view.dart';
import '../../../theme/kiro_tokens.dart';
import '../../../widget/kiro/kiro_page_parts.dart';
import '../../../widget/ui/adaptive.dart';
import '../../../widget/ui/ui_tokens.dart';
import 'profile_avatar.dart';

/// Who you are, at the top of your list, and the way into settings.
///
/// The settings gear in the app bar is a 24pt icon that says nothing about the
/// account behind it -- no name, no picture, no sense that there is a profile
/// to edit at all. This card is the same destination with the account actually
/// shown, which is what makes anyone tap it.
class ProfileSummaryCard extends StatelessWidget {
  const ProfileSummaryCard({super.key});

  /// Created on first use rather than at startup.
  ///
  /// ProfileController fetches account stats in onInit, and this card is the
  /// first thing that needs it outside the settings page -- registering it in
  /// InitialBinding would put that request on the startup path, which is the
  /// one place this app cannot afford another network call.
  ProfileController get _profile => Get.isRegistered<ProfileController>()
      ? Get.find<ProfileController>()
      : Get.put(ProfileController(), permanent: true);

  @override
  Widget build(BuildContext context) {
    final c = _profile;
    final gutter = pageGutter(context);

    return Obx(() {
      // Read so a rename or a new picture repaints here too: Firebase's
      // currentUser is not itself reactive.
      c.profileRevision.value;
      final user = c.user;

      final card = KiroSurfaceCard(
        padding: const EdgeInsets.all(KiroTokens.gutterMd),
        onTap: () => Get.to(() => SettingsView(), binding: SettingsBinding()),
        child: Row(
          children: [
            ProfileAvatar(
              photoUrl: user?.photoURL,
              displayName: c.displayName,
              uid: c.uid,
              size: 48,
            ),
            const SizedBox(width: KiroTokens.gutterMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    c.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.titleMd,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    user == null
                        ? 'Sign in to sync your list'
                        : 'Profile and settings',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.bodySm
                        .copyWith(color: KiroTokens.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Counts this screen already knows locally, so they are right
            // on the first frame and never leave a gap waiting on a
            // request.
            _Stat(label: 'Saved', value: c.favouriteCount),
            const SizedBox(width: KiroTokens.gutterMd),
            _Stat(label: 'Watched', value: c.historyCount),
            const SizedBox(width: KiroTokens.gutterXs),
            const Icon(Icons.chevron_right_rounded,
                color: KiroTokens.onSurfaceVariant),
          ],
        ),
      );

      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
        // On a tablet the card is a centred column, not a strip as wide as
        // the pane. On a phone this is the card itself.
        child: CenteredColumn(child: card),
      );
    });
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final int value;
  const _Stat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$value',
            style: KiroText.headlineMd
                .copyWith(fontSize: 18, fontFeatures: KiroText.tabular)),
        Text(label,
            style:
                KiroText.labelSm.copyWith(color: KiroTokens.onSurfaceVariant)),
      ],
    );
  }
}
