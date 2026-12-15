import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';

/// Modal dialog for pull-based MugenStream in-app messages.
/// Shown via [MugenMessageCenter.checkAndShow] on app launch.
class MugenMessageModal extends StatelessWidget {
  final MugenStreamMessage message;
  final Future<void> Function() onButtonTap;
  final VoidCallback onDismiss;

  const MugenMessageModal({
    super.key,
    required this.message,
    required this.onButtonTap,
    required this.onDismiss,
  });

  /// The colour of the style badge and of the card's outline: a state
  /// colour for a warning or an alert, neutral otherwise. The button does
  /// not take it.
  Color get _accent => switch (message.style) {
        MugenMessageStyle.warning => AppColors.warning,
        MugenMessageStyle.alert => AppColors.danger,
        _ => AppColors.textMuted,
      };

  // A non-cancelable message with no button would trap the user — allow
  // dismissal in that case regardless of the flag.
  bool get _cancelable => message.cancelable || message.buttonText == null;

  @override
  Widget build(BuildContext context) {
    final tablet = context.isTabletUi;
    final card = _card(tablet);
    return PopScope(
      canPop: _cancelable,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        // The card sets its own width (its column stretches), so the tablet
        // cap on dialogs is repeated here by hand: 20 from each edge it was
        // a poster across the whole screen. Capped, a picture makes it tall,
        // so in a short window (split screen, the keyboard) it scrolls
        // instead of overflowing. A phone keeps the card's width, and
        // scrolls too: in landscape a 160 picture over the text and button
        // is taller than the ~360 a phone has, and the button fell off.
        child: tablet
            ? ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: kTabletDialogMaxWidth),
                child: SingleChildScrollView(child: card),
              )
            : SingleChildScrollView(child: card),
      ),
    );
  }

  Widget _card(bool tablet) {
    return Container(
      decoration: BoxDecoration(
        // A dialog surface with a hairline in the style's colour; no
        // coloured glow.
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message.imageUrl != null)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: tablet
                  // Shown whole in a 16:9 box: cropped to a 160 strip of a
                  // 480 card, a tall store graphic lost most of itself.
                  ? AspectRatio(
                      aspectRatio: 16 / 9,
                      child: CachedNetworkImage(
                        imageUrl: message.imageUrl!,
                        fit: BoxFit.contain,
                        errorWidget: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    )
                  : CachedNetworkImage(
                      imageUrl: message.imageUrl!,
                      height: 160,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
            ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  _Badge(
                      label: message.style.name.toUpperCase(), color: _accent),
                  if (message.persistent) ...[
                    const SizedBox(width: 6),
                    const _Badge(label: 'PERSISTENT', color: AppColors.gold),
                  ],
                  if (!_cancelable) ...[
                    const SizedBox(width: 6),
                    const _Badge(label: 'REQUIRED', color: AppColors.danger),
                  ],
                ]),
                const SizedBox(height: 12),
                Text(
                  message.title,
                  style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  message.body,
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 20),
                Row(children: [
                  if (message.buttonText != null)
                    Expanded(
                      child: PrimaryButton(
                        label: message.buttonText!,
                        onPressed: onButtonTap,
                      ),
                    ),
                  if (message.buttonText != null && _cancelable)
                    const SizedBox(width: 10),
                  if (_cancelable)
                    TextButton(
                      onPressed: onDismiss,
                      style: TextButton.styleFrom(
                          foregroundColor: AppColors.textFaint),
                      child: const Text('Dismiss'),
                    ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
              color: color,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2),
        ),
      );
}
