import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';

/// What the user chose when offered more than "watch / decline".
enum UnlockChoice {
  /// Watch a rewarded ad to unlock this one episode.
  watchAd,

  /// Go to the VIP page and unlock everything.
  goVip,

  /// Try loading the ad again (shown when no ad could be fetched).
  retry,

  /// Backed out — the episode stays locked.
  dismissed,

  /// AdMob was blocked or had nothing to show, and the viewer sat through one
  /// of our own promos instead. Pays exactly what an earned rewarded ad pays.
  promoEarned,
}

/// AdMob User Choice opt-in prompt shown before every rewarded ad.
///
/// Two-button mode (the default) pops with `true` (watch) / `false` (decline).
/// When [showVipOption] is set it pops an [UnlockChoice] instead, adding a
/// "Go VIP" action beside the primary one.
///
/// It pops via [Navigator] rather than `Get.back()` on purpose:
/// `GetNavigation.back` closes an open snackbar and returns *without* popping
/// the route, which left this dialog hanging forever and meant no ad was ever
/// requested.
class RewardedOptInDialog extends StatelessWidget {
  static const _vipAccent = AppColors.gold;

  final String title;
  final String message;

  /// Optional context header — poster art, anime title and episode label.
  final String? posterUrl;
  final String? animeTitle;
  final String? episodeLabel;

  /// Adds a "Go VIP" action and switches the result type to [UnlockChoice].
  final bool showVipOption;

  /// Whether the VIP button appears within the choice layout.
  ///
  /// Separate from [showVipOption], which selects the layout AND the result
  /// type. Conflating the two meant that hiding VIP on a device with no Play
  /// Store silently dropped the dialog back to the opt-in layout: it returned a
  /// bool to a caller awaiting an UnlockChoice, and the ad-failure prompt lost
  /// its Retry button.
  final bool offerVip;

  /// Label of the primary action in [UnlockChoice] mode.
  final String primaryLabel;

  /// What the primary action pops in [UnlockChoice] mode.
  final UnlockChoice primaryChoice;

  /// Icon of the primary action in [UnlockChoice] mode.
  final IconData primaryIcon;

  const RewardedOptInDialog({
    super.key,
    required this.title,
    required this.message,
    this.posterUrl,
    this.animeTitle,
    this.episodeLabel,
    this.showVipOption = false,
    this.offerVip = true,
    this.primaryLabel = 'Watch ad',
    this.primaryChoice = UnlockChoice.watchAd,
    this.primaryIcon = Icons.play_arrow_rounded,
  });

  /// Closes this dialog with [result], and only this dialog.
  ///
  /// A tap can still land after the dialog's route stopped being the current
  /// one: the route was removed by navigation in the same frame. `pop` then
  /// closes whatever is underneath, and with nothing left in the navigator
  /// throws "Bad state: No element" (NooN Crashlytics 8860ec49). In that case
  /// the route has been handled already, so the tap does nothing.
  static void _close<T>(BuildContext context, T result) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    Navigator.of(context).pop<T>(result);
  }

  bool get _hasHeader =>
      (posterUrl?.isNotEmpty ?? false) || (animeTitle?.isNotEmpty ?? false);

  /// Below this much height (the room the dialog is given, inside its
  /// insets) and with at least [_sideBySideMinWidth] of width, the choice
  /// layout puts its buttons beside the text instead of under it.
  ///
  /// A landscape phone gives about 340-360: the stacked card is ~430 tall,
  /// so `Go VIP` was cut off and `Not now` could not be reached. A portrait
  /// phone or a tablet has far more than this and keeps the stacked card.
  static const double _sideBySideBelowHeight = 480;
  static const double _sideBySideMinWidth = 560;
  static const double _sideBySideMaxWidth = 640;
  static const double _sideBySideActionsWidth = 236;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: LayoutBuilder(builder: (context, room) {
        final sideBySide = showVipOption &&
            room.maxHeight < _sideBySideBelowHeight &&
            room.maxWidth >= _sideBySideMinWidth;
        return Container(
          constraints:
              BoxConstraints(maxWidth: sideBySide ? _sideBySideMaxWidth : 400),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          // Scrolled, the content stays inside the rounded corners.
          clipBehavior: Clip.antiAlias,
          // Scrolls only when even its layout does not fit (a large system
          // font in a short window); otherwise it is exactly the card.
          child: SingleChildScrollView(
            child:
                sideBySide ? _sideBySideBody(context) : _stackedBody(context),
          ),
        );
      }),
    );
  }

  /// The card as it always was: header, text, then the buttons.
  Widget _stackedBody(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_hasHeader)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: _header(),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, _hasHeader ? 16 : 24, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._texts(),
              const SizedBox(height: 20),
              _actions(context),
            ],
          ),
        ),
      ],
    );
  }

  /// A short, wide window: the same header and text on the left, the same
  /// buttons in a column on the right.
  Widget _sideBySideBody(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_hasHeader) ...[_header(), const SizedBox(height: 16)],
                ..._texts(),
              ],
            ),
          ),
          const SizedBox(width: 24),
          SizedBox(width: _sideBySideActionsWidth, child: _actions(context)),
        ],
      ),
    );
  }

  List<Widget> _texts() => [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 13.5,
            height: 1.45,
          ),
        ),
      ];

  Widget _header() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _poster(),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (animeTitle?.isNotEmpty ?? false)
                Text(
                  animeTitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              if (episodeLabel?.isNotEmpty ?? false) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.actionSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    episodeLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _poster() {
    const w = 62.0, h = 86.0;
    final url = posterUrl ?? '';

    Widget placeholder() => Container(
          width: w,
          height: h,
          color: AppColors.surface,
          child: const Icon(
            Icons.movie_rounded,
            size: 24,
            color: AppColors.textFaint,
          ),
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: url.isEmpty
          ? placeholder()
          : CachedNetworkImage(
              imageUrl: url,
              width: w,
              height: h,
              fit: BoxFit.cover,
              placeholder: (_, __) => placeholder(),
              errorWidget: (_, __, ___) => placeholder(),
            ),
    );
  }

  Widget _actions(BuildContext context) {
    return showVipOption ? _choiceActions(context) : _optInActions(context);
  }

  /// Ad / VIP / dismiss. Stacked rather than in a row: three targets side by
  /// side leave the labels too cramped to read on a phone.
  Widget _choiceActions(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PrimaryButton(
          label: primaryLabel,
          icon: primaryIcon,
          iconSize: 20,
          onPressed: () => _close<UnlockChoice>(context, primaryChoice),
        ),
        if (offerVip) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () =>
                  _close<UnlockChoice>(context, UnlockChoice.goVip),
              icon: const Icon(Icons.workspace_premium, size: 20),
              label: const Text(
                'Go VIP',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: _vipAccent,
                side: BorderSide(color: _vipAccent.withValues(alpha: 0.55)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: () =>
                _close<UnlockChoice>(context, UnlockChoice.dismissed),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              foregroundColor: AppColors.textMuted,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Not now',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }

  Widget _optInActions(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: () => _close<bool>(context, false),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              foregroundColor: AppColors.textMuted,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Not now',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: PrimaryButton(
            label: 'Watch',
            icon: Icons.play_arrow_rounded,
            iconSize: 20,
            onPressed: () => _close<bool>(context, true),
          ),
        ),
      ],
    );
  }
}
