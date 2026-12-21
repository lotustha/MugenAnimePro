import 'package:cached_network_image/cached_network_image.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/billing_service.dart';
import 'package:suraj_anime/app/data/auth_service_provider.dart';
import 'package:suraj_anime/app/data/mugen_api_service.dart';
import 'package:suraj_anime/app/model/app_settings.dart';
import 'package:suraj_anime/app/model/catalog_app.dart';
import 'package:suraj_anime/app/modules/settings/controllers/settings_controller.dart';
import 'package:suraj_anime/app/modules/settings/views/community_rules_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/app/views/views/profile_header.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/preferred_language_widgets.dart';
import 'package:suraj_anime/app/views/views/hindi_switch_widgets.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// A captioned group of settings rows in one `surface` card.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KiroGroupLabel(title),
        KiroListGroup(children: rows),
      ],
    );
  }
}

/// The Settings -> Playback -> Player choice: native or web player.
class PlayerSelector extends StatelessWidget {
  const PlayerSelector(
      {super.key, required this.value, required this.onChanged});

  final PlayerPreference value;
  final ValueChanged<PlayerPreference> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Player', style: KiroText.titleMd),
          const SizedBox(height: 4),
          const Text(
            "Native is faster and lets you pick quality and subtitles. Use the web player if a server won't play.",
            style: kKiroRowSubtitle,
          ),
          const SizedBox(height: 8),
          // IntrinsicWidth: a KiroPill centres itself in the width it is
          // given, which in a Wrap is the whole line.
          Wrap(
            spacing: 8,
            children: [
              IntrinsicWidth(
                child: KiroPill(
                  label: 'Native (recommended)',
                  selected: value == PlayerPreference.native,
                  onTap: () => onChanged(PlayerPreference.native),
                ),
              ),
              IntrinsicWidth(
                child: KiroPill(
                  label: 'Web player',
                  selected: value == PlayerPreference.web,
                  onTap: () => onChanged(PlayerPreference.web),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The page's list. On a tablet its rows are a centred column while the list
/// keeps the width of the page, so it still scrolls from the margins; on a
/// phone the side padding is the page gutter, as before.
///
/// The column is cut from the width the page is given, not the window's:
/// beside the shell's side bar the pane is narrower.
class _SettingsList extends StatelessWidget {
  const _SettingsList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final inset = columnInset(context, box.maxWidth);
      return ListView(
        padding: EdgeInsets.fromLTRB(
            inset, 8, inset, 32 + MediaQuery.paddingOf(context).bottom),
        children: children,
      );
    });
  }
}

class SettingsView extends StatelessWidget {
  const SettingsView({super.key, this.focusAdultMode = false});

  /// Opened from a title's adult-content banner: scroll to the 18+ mode
  /// switch and light it up for a moment.
  final bool focusAdultMode;

  @override
  Widget build(BuildContext context) {
    final SettingsController settingsController =
        Get.find<SettingsController>();
    final AuthServiceProvider authServiceProvider =
        Get.find<AuthServiceProvider>();

    return KiroPage(
        child: Scaffold(
      backgroundColor: KiroTokens.background,
      appBar: const KiroPageAppBar(title: 'Settings'),
      body: Obx(() {
        final settings = settingsController.appSettings.value;
        return _SettingsList(
          children: [
            // Inside the scroll body, below the app bar: the profile
            // is the page's subject, not a second title bar, and it
            // has to scroll away like everything else.
            const ProfileHeader(),
            SettingsSection(
              title: 'Playback',
              rows: [
                PlayerSelector(
                  value: settings.general.player,
                  onChanged: settingsController.setPlayer,
                ),
              ],
            ),
            // The preferred language, the Hindi switch, then 18+ mode:
            // what the catalogue includes. Flipping 18+ reloads the home shelves on the spot.
            SettingsSection(
              title: 'Content',
              rows: [
                const PreferredLanguageRow(),
                const ShowHindiRow(),
                AdultModeRow(highlight: focusAdultMode),
              ],
            ),
            SettingsSection(
              title: 'Notifications',
              rows: [
                _switchRow(
                    settings.notifications.newEpisodeAlerts
                        ? 'All Episode Alerts On'
                        : 'Favorite Anime Episode Alerts on',
                    settings.notifications.newEpisodeAlerts,
                    (val) => settingsController.toggleEpisodeAlerts(val)),
                _switchRow(
                    'Anime Recommendations',
                    settings.notifications.animeRecommendations,
                    (val) =>
                        settingsController.toggleAnimeRecommendations(val)),
                _switchRow(
                    'Replies to My Comments',
                    settings.notifications.commentReplies,
                    (val) => settingsController.toggleCommentReplies(val)),
                _switchRow(
                    'Likes on My Comments',
                    settings.notifications.commentLikes,
                    (val) => settingsController.toggleCommentLikes(val)),
                _switchRow(
                    'Comments on My Favourites',
                    settings.notifications.commentsOnFavourites,
                    (val) =>
                        settingsController.toggleCommentsOnFavourites(val)),
              ],
            ),
            // The whole section disappears where Play cannot sell:
            // a device with no usable Play Store keeps the ad path
            // and is never walked toward a checkout that cannot open.
            Obx(() => !Get.find<BillingService>().storeAvailable.value
                ? const SizedBox.shrink()
                : SettingsSection(
                    title: 'VIP',
                    rows: [
                      // Play's price is localized to the buyer's
                      // country; until it loads we quote none at all
                      // rather than a USD figure they won't be charged.
                      Obx(() => KiroListRow(
                            leading: const Icon(Icons.workspace_premium,
                                size: 22, color: AppColors.gold),
                            title: 'Go VIP',
                            subtitle: Get.find<BillingService>().vipTeaser,
                            subtitleMaxLines: 2,
                            chevron: true,
                            onTap: () => Get.toNamed(Routes.VIP_PAGE),
                          )),
                    ],
                  )),
            SettingsSection(
              title: 'Storage',
              rows: [
                KiroListRow(
                  icon: Icons.download_rounded,
                  title: 'Downloads',
                  subtitle: 'Episodes saved for offline',
                  chevron: true,
                  onTap: () => Get.toNamed(Routes.DOWNLOADS),
                ),
                const OfflineModeRow(),
              ],
            ),
            // The rules, and why commenting is paused while it is.
            const CommunitySettingsSection(),
            SettingsSection(
              title: 'About & Support',
              rows: [
                _linkRow('Privacy Policy',
                    'https://hindianime.mugenstream.fun/privacy/mugen-pro.html'),
                Obx(() => _linkRow(
                    'App Version',
                    settingsController.appVersion.value.isEmpty
                        ? '…'
                        : settingsController.appVersion.value,
                    showArrow: false)),
                _linkRow(
                    'Contact Support', 'https://mugenstream.fun/apps/mugen-pro'),
                _linkRow('Discord Community', 'https://discord.gg/NFzXVHS4Q9'),
              ],
            ),
            const _MoreAppsSection(),
            SettingsSection(
              title: 'Account',
              rows: [
                _clearDataRow(
                  icon: Icons.history_toggle_off,
                  title: 'Clear watch history',
                  subtitle:
                      'Removes what you have watched, on this device and the server.',
                  confirm: 'Clear history?',
                  onConfirmed: () =>
                      Get.find<ProfileController>().clearHistory(),
                  done: 'Watch history cleared.',
                ),
                _clearDataRow(
                  icon: Icons.bookmark_remove_outlined,
                  title: 'Clear My List',
                  subtitle:
                      'Removes every saved title, on this device and the server.',
                  confirm: 'Clear My List?',
                  onConfirmed: () =>
                      Get.find<ProfileController>().clearFavourites(),
                  done: 'My List cleared.',
                ),
                _deleteAccountRow(settingsController),
              ],
            ),
            const SizedBox(height: 24),
            KiroListGroup(children: [
              _logoutRow(settingsController, authServiceProvider),
            ]),
          ],
        );
      }),
    ));
  }

  Widget _switchRow(String title, bool value, void Function(bool) onChanged) {
    return KiroListRow(
      title: title,
      trailing: KiroSwitch(value: value, onChanged: onChanged),
      onTap: () => onChanged(!value),
    );
  }

  Widget _linkRow(String title, String subtitle, {bool showArrow = true}) {
    return KiroListRow(
      title: title,
      subtitle: subtitle,
      subtitleMaxLines: 2,
      chevron: showArrow,
      onTap: showArrow ? () => _launchMyUrl(subtitle) : null,
    );
  }

  Future<void> _launchMyUrl(String urlString) async {
    // Was: throw on failure. An uncaught throw from a tap handler is an
    // unhandled async error, i.e. a fatal crash for a link that simply had no
    // handler installed. Now it tells the user and stays alive.
    await openExternalUrl(urlString);
  }

  /// A destructive data action, always behind a confirmation.
  ///
  /// Clearing history or My List cannot be undone and both are one tap from
  /// ordinary settings, so each one asks first and says plainly that the server
  /// copy goes too — otherwise the next sync would pull it all back and the
  /// button would look broken.
  Widget _clearDataRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required String confirm,
    required Future<void> Function() onConfirmed,
    required String done,
  }) {
    return Builder(
      builder: (context) => KiroListRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        subtitleMaxLines: 3,
        onTap: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: KiroTokens.surfaceContainerHigh,
              surfaceTintColor: Colors.transparent,
              shape: kKiroDialogShape,
              title: Text(confirm, style: KiroText.headlineMd),
              content: Text(subtitle, style: kKiroDialogBody),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel', style: kKiroDialogAction),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Clear', style: kKiroDialogDanger),
                ),
              ],
            ),
          );
          if (ok != true) return;
          await onConfirmed();
          AppNotice.show(title: 'Done', message: done);
        },
      ),
    );
  }

  Widget _deleteAccountRow(SettingsController settingsController) {
    return KiroListRow(
      leading:
          const Icon(Icons.delete_forever, size: 22, color: KiroTokens.error),
      title: 'Delete Account',
      titleColor: KiroTokens.error,
      subtitle: 'Permanently delete your account and data.',
      subtitleMaxLines: 2,
      onTap: () => _showDeleteAccountDialog(settingsController),
    );
  }

  Widget _logoutRow(SettingsController settingsController,
      AuthServiceProvider authServiceProvider) {
    return KiroListRow(
      leading: const Icon(Icons.exit_to_app, size: 22, color: KiroTokens.error),
      title: 'Logout',
      titleColor: KiroTokens.error,
      onTap: () {
        Get.defaultDialog(
          title: "Confirm Logout",
          middleText: "Are you sure you want to log out?",
          backgroundColor: KiroTokens.surfaceContainerHigh,
          radius: KiroTokens.radiusLg,
          titleStyle: KiroText.headlineMd,
          middleTextStyle: kKiroDialogBody,
          cancel: TextButton(
            onPressed: () => Get.back(),
            child: const Text('Cancel', style: kKiroDialogAction),
          ),
          confirm: TextButton(
            onPressed: () {
              settingsController.clearCache();
              authServiceProvider.signOut();
              Get.back(); // Close the dialog
              AppNotice.show(
                title: "Logged Out",
                message: "You have been successfully logged out.",
                icon: Icons.check_circle_rounded,
              );
            },
            child: const Text('Yes, Logout', style: kKiroDialogDanger),
          ),
        );
      },
    );
  }

  /// Shows a secure dialog to confirm account deletion.
  void _showDeleteAccountDialog(SettingsController settingsController) {
    final TextEditingController confirmController = TextEditingController();
    final RxBool isButtonEnabled = false.obs;

    // Listen to the text field to enable/disable the button
    confirmController.addListener(() {
      isButtonEnabled.value = confirmController.text == 'DELETE';
    });

    Get.dialog(
      AlertDialog(
        backgroundColor: KiroTokens.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: kKiroDialogShape,
        title: const Text('Are you sure?', style: KiroText.headlineMd),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'This action is irreversible. All your data, including watch history and preferences, will be permanently deleted. \n\nTo confirm, please type "DELETE" in the box below.',
              style: kKiroDialogBody,
            ),
            const SizedBox(height: 20),
            TextField(
              controller: confirmController,
              style: KiroText.bodyMd,
              decoration: InputDecoration(
                hintText: 'Type DELETE to confirm',
                hintStyle: KiroText.bodyMd.copyWith(color: KiroTokens.outline),
                enabledBorder: OutlineInputBorder(
                  borderRadius: KiroTokens.borderSm,
                  borderSide:
                      const BorderSide(color: KiroTokens.outlineVariant),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: KiroTokens.borderSm,
                  borderSide: const BorderSide(color: KiroTokens.error),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            child: const Text('Cancel', style: kKiroDialogAction),
            onPressed: () => Get.back(),
          ),
          Obx(() => TextButton(
                onPressed: isButtonEnabled.value
                    ? () {
                        Get.back(); // Close the dialog
                        // The controller says how it went: deleted, or why
                        // not (and that nothing was deleted).
                        settingsController.deleteAccount();
                      }
                    : null, // Button is disabled if text doesn't match
                child: Text('Delete My Account',
                    style: kKiroDialogDanger.copyWith(
                        color: isButtonEnabled.value
                            ? KiroTokens.error
                            : KiroTokens.outline)),
              )),
        ],
      ),
      barrierDismissible: false, // Prevent closing by tapping outside
    );
  }
}

/// Cross-promotion list of our other apps, fetched from mugenstream.fun.
/// Renders nothing while loading or if there are no other apps to show.
class _MoreAppsSection extends StatefulWidget {
  const _MoreAppsSection();

  @override
  State<_MoreAppsSection> createState() => _MoreAppsSectionState();
}

class _MoreAppsSectionState extends State<_MoreAppsSection> {
  late final Future<List<CatalogApp>> _future =
      Get.find<MugenApiService>().getCatalogApps();

  Future<void> _open(CatalogApp app) async {
    await openExternalUrl(app.pageUrl,
        failureMessage: 'Could not open ${app.name}.');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CatalogApp>>(
      future: _future,
      builder: (context, snapshot) {
        final apps = snapshot.data ?? const <CatalogApp>[];
        if (apps.isEmpty) return const SizedBox.shrink();
        return SettingsSection(
          title: 'More Apps From Us',
          rows: [
            for (final app in apps)
              KiroListRow(
                leading: ClipRRect(
                  borderRadius: KiroTokens.borderSm,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: app.iconUrl == null
                        ? const _AppIconFallback()
                        : CachedNetworkImage(
                            imageUrl: app.iconUrl!,
                            fit: BoxFit.cover,
                            memCacheWidth: 120,
                            errorWidget: (_, __, ___) =>
                                const _AppIconFallback(),
                          ),
                  ),
                ),
                title: app.name,
                subtitle: app.tagline.isEmpty ? null : app.tagline,
                trailing: const Icon(Icons.open_in_new_rounded,
                    size: 18, color: KiroTokens.onSurfaceVariant),
                onTap: () => _open(app),
              ),
          ],
        );
      },
    );
  }
}

class _AppIconFallback extends StatelessWidget {
  const _AppIconFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: KiroTokens.surfaceContainerHigh,
      alignment: Alignment.center,
      child: const Icon(Icons.apps_rounded,
          color: KiroTokens.onSurfaceVariant, size: 22),
    );
  }
}

/// "Offline mode": watch downloads only; the home swaps for the offline one.
/// The same switch as on the Downloads page and the offline home's Storage
/// tab; all of them read and write [OfflineModeService].
class OfflineModeRow extends StatelessWidget {
  const OfflineModeRow({super.key});

  @override
  Widget build(BuildContext context) {
    final mode = OfflineModeService.maybe;
    if (mode == null) return const SizedBox.shrink();
    return Obx(() {
      final on = mode.state.value.manual;
      return KiroListRow(
        icon: Icons.cloud_off_outlined,
        title: 'Offline mode',
        subtitle: 'Watch downloads only, no data used',
        trailing: KiroSwitch(value: on, onChanged: mode.setManual),
        onTap: () => mode.setManual(!on),
      );
    });
  }
}
