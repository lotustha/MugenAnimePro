import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/adblock/ad_env.dart';
import 'package:suraj_anime/app/data/adblock/promo_rules.dart';
import 'package:suraj_anime/app/data/adblock/unlock_config.dart';
import 'package:suraj_anime/app/data/adblock/unlock_fallback.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';

/// The no-fill screen's words: there is no blocker to explain, so no DNS
/// advice. Buttons keep the server's texts.
const _noFillEn = (
  title: 'No ad available right now',
  body: 'There is no short video to show at the moment. Watch a short promo '
      'instead, try again, or go VIP for no ads at all.',
);
const _noFillHi = (
  title: 'अभी कोई ad उपलब्ध नहीं है',
  body: 'अभी दिखाने के लिए कोई छोटा वीडियो नहीं है। इसके बजाय एक छोटा प्रोमो '
      'देखें, फिर से कोशिश करें, या बिना ads के लिए VIP लें।',
);

/// "Ads are blocked on your phone", in place of the bare "ad unavailable"
/// choice when a rewarded ad is blocked (or, without [dnsAdvice], unfilled).
///
/// Pops a [BlockedChoice] through [Navigator] (never `Get.back()`, see the
/// snackbar trap). "Open settings" does not pop: the screen is still here
/// when the viewer comes back from Settings, with Retry under their thumb.
///
/// The promo button appears when [creative] arrives with one. With
/// [autoPromo] the screen pops [BlockedChoice.promo] on its own as soon as it
/// does (no fill: the promo goes straight on).
class AdsBlockedDialog extends StatefulWidget {
  const AdsBlockedDialog({
    super.key,
    required this.texts,
    required this.dnsAdvice,
    required this.creative,
    this.autoPromo = false,
    this.offerVip = true,
    this.hindi = false,
  });

  final BlockedScreenTexts texts;
  final bool dnsAdvice;
  final Future<HouseCreative?> creative;
  final bool autoPromo;
  final bool offerVip;
  final bool hindi;

  @override
  State<AdsBlockedDialog> createState() => _AdsBlockedDialogState();
}

class _AdsBlockedDialogState extends State<AdsBlockedDialog> {
  HouseCreative? _creative;
  bool _waiting = true;

  @override
  void initState() {
    super.initState();
    widget.creative.then((c) {
      if (!mounted) return;
      setState(() {
        _creative = c;
        _waiting = false;
      });
      if (c != null && widget.autoPromo) _pop(BlockedChoice.promo);
    }, onError: (Object _) {
      if (mounted) setState(() => _waiting = false);
    });
  }

  bool _popped = false;
  void _pop(BlockedChoice c) {
    if (_popped || !mounted) return;
    _popped = closeOwnRoute<BlockedChoice>(context, c);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.texts;
    final noFill = widget.hindi ? _noFillHi : _noFillEn;
    final title = widget.dnsAdvice ? t.title : noFill.title;
    final body = widget.dnsAdvice ? t.body : noFill.body;
    final hasPromo = _creative != null;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) => _popped = true,
      child: Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        // A landscape phone gives the dialog ~340 of height: the text goes
        // left and the buttons right, as the unlock dialog does.
        child: LayoutBuilder(builder: (context, room) {
          final wide = room.maxHeight < 480 && room.maxWidth >= 560;
          return Container(
            constraints: BoxConstraints(maxWidth: wide ? 640 : 400),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: _Body(
                wide: wide,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          widget.dnsAdvice
                              ? Icons.shield_outlined
                              : Icons.hourglass_empty_rounded,
                          color: AppColors.warning,
                          size: 24,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        key: const ValueKey('adsBlockedClose'),
                        tooltip: 'Close',
                        onPressed: () => _pop(BlockedChoice.dismissed),
                        icon: const Icon(Icons.close_rounded,
                            color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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
                    body,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                  if (widget.dnsAdvice) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(Icons.settings_outlined,
                                size: 16, color: AppColors.textFaint),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              t.steps,
                              style: const TextStyle(
                                color: AppColors.text,
                                fontSize: 12.5,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const _Split(),
                  // The promo button grows in when the creative lands; nothing
                  // below it jumps, it slides.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: hasPromo
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: PrimaryButton(
                              key: const ValueKey('adsBlockedPromo'),
                              label: t.house,
                              icon: Icons.play_circle_outline_rounded,
                              iconSize: 20,
                              loading: widget.autoPromo,
                              onPressed: () => _pop(BlockedChoice.promo),
                            ),
                          )
                        : (_waiting && widget.autoPromo)
                            ? const Padding(
                                padding: EdgeInsets.only(bottom: 10),
                                child: LinearProgressIndicator(
                                  minHeight: 2,
                                  color: AppColors.textMuted,
                                  backgroundColor: Colors.transparent,
                                ),
                              )
                            : const SizedBox(width: double.infinity),
                  ),
                  if (widget.dnsAdvice) ...[
                    _outlined(
                      key: const ValueKey('adsBlockedSettings'),
                      label: t.openSettings,
                      icon: Icons.dns_outlined,
                      color: AppColors.text,
                      onPressed: () => AdEnvChannel.openNetworkSettings(),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (widget.offerVip) ...[
                    _outlined(
                      key: const ValueKey('adsBlockedVip'),
                      label: t.vip,
                      icon: Icons.workspace_premium,
                      color: AppColors.gold,
                      onPressed: () => _pop(BlockedChoice.vip),
                    ),
                    const SizedBox(height: 4),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      key: const ValueKey('adsBlockedRetry'),
                      onPressed: () => _pop(BlockedChoice.retry),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(t.retry,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        foregroundColor: AppColors.textMuted,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _outlined({
    required Key key,
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: key,
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.55)),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}

/// Where the text ends and the buttons begin.
class _Split extends StatelessWidget {
  const _Split();
  @override
  Widget build(BuildContext context) => const SizedBox(height: 18);
}

/// Text above the buttons; or, [wide], text on the left and the buttons in
/// a column on the right.
class _Body extends StatelessWidget {
  const _Body({required this.wide, required this.children});
  final bool wide;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );
    }
    final at = children.indexWhere((w) => w is _Split);
    final text = at < 0 ? children : children.sublist(0, at);
    final actions = at < 0 ? const <Widget>[] : children.sublist(at + 1);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: text,
          ),
        ),
        const SizedBox(width: 24),
        SizedBox(
          width: 250,
          child: Column(mainAxisSize: MainAxisSize.min, children: actions),
        ),
      ],
    );
  }
}
