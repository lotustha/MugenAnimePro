import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/adult_mode_actions.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The 18+ question, worded once for every place that asks it.
const String kAdultModeQuestion = 'Do you want to turn on 18+ mode?';

/// What the mode does, for the Settings switch.
const String kAdultModeSummary =
    'Shows adult (18+) anime titles. Off keeps them hidden everywhere in '
    'the app.';

/// What the mode does, for the question: the summary plus where to change it.
const String kAdultModeExplainer =
    '$kAdultModeSummary You can change this anytime in Settings.';

/// The two answers, in the order the question lists them. No is first: it is
/// the preselected answer.
const String kAdultModeNoLabel = 'No, keep 18+ titles hidden';
const String kAdultModeYesLabel = 'Yes, show 18+ titles';

/// The button that confirms the chosen answer.
const String kAdultModeContinueLabel = 'Continue';

/// Confirms a change of 18+ mode with an [AppNotice].
void showAdultModeNotice(bool on) {
  AppNotice.show(
    title: on ? '18+ mode on' : '18+ mode off',
    message:
        on ? 'Adult titles are now shown.' : 'Adult titles are now hidden.',
    icon: Icons.eighteen_up_rating_outlined,
    duration: const Duration(seconds: 2),
  );
}

/// Asks the 18+ question in a Kiro sheet, with No preselected.
///
/// Resolves to the chosen answer; dismissing the sheet (back, a tap outside,
/// a swipe down) counts as No.
Future<bool> askAdultModeQuestion(BuildContext context) async {
  final answer = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: KiroTokens.surfaceContainerLow,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(KiroTokens.radiusLg)),
      side: BorderSide(color: KiroTokens.outlineVariant),
    ),
    builder: (_) => const AdultModeQuestionSheet(),
  );
  return answer ?? false;
}

/// How long after home appears the one-time question waits, so it does not
/// land on the first frame.
const Duration kAdultModeAskDelay = Duration(milliseconds: 1200);

/// Asks the 18+ question once, for viewers who finished onboarding before
/// the question existed (or left it without being asked). Viewers who
/// answered during onboarding are marked asked, so this returns at once.
///
/// Home calls it [kAdultModeAskDelay] after it appears (on a timer it cancels
/// when it goes away). It gives up for this launch, asking again next time,
/// if anything else is on top of home by then -- a notification's page, a
/// message dialog. Dismissing the sheet counts as No.
Future<void> maybeAskAdultModeOnce(BuildContext context) async {
  final mode = AdultMode.instance;
  if (mode.asked || !context.mounted) return;
  if (ModalRoute.of(context)?.isCurrent == false) return;

  final on = await askAdultModeQuestion(context);
  final changed = await applyAdultMode(on, answered: true);
  if (changed) showAdultModeNotice(on);
}

/// The question: an 18+ badge, the question and what it means, the two
/// answers as choice rows (No selected), and Continue.
class AdultModeQuestionSheet extends StatefulWidget {
  const AdultModeQuestionSheet({super.key});

  @override
  State<AdultModeQuestionSheet> createState() => _AdultModeQuestionSheetState();
}

class _AdultModeQuestionSheetState extends State<AdultModeQuestionSheet> {
  bool _on = false;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
            KiroTokens.gutterSm, KiroTokens.gutterLg, KiroTokens.gutterLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The sheet theme draws the drag handle (showDragHandle).
            const Align(alignment: Alignment.centerLeft, child: _AdultBadge()),
            const SizedBox(height: KiroTokens.gutterMd),
            Semantics(
              header: true,
              child: const Text(kAdultModeQuestion, style: KiroText.headlineMd),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            Text(
              kAdultModeExplainer,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            _ChoiceRow(
              label: kAdultModeNoLabel,
              icon: Icons.visibility_off_outlined,
              selected: !_on,
              onTap: () => setState(() => _on = false),
            ),
            const SizedBox(height: KiroTokens.gutterSm),
            _ChoiceRow(
              label: kAdultModeYesLabel,
              icon: Icons.eighteen_up_rating_outlined,
              selected: _on,
              onTap: () => setState(() => _on = true),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            KiroButton(
              key: const ValueKey('adult-mode-continue'),
              label: kAdultModeContinueLabel,
              icon: Icons.check_rounded,
              large: true,
              expand: true,
              onPressed: () => Navigator.of(context).pop(_on),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdultBadge extends StatelessWidget {
  const _AdultBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: const Icon(Icons.eighteen_up_rating_outlined,
          color: KiroTokens.tertiary, size: 22),
    );
  }
}

/// One answer: a `surface-container` row with a hairline, a radio mark on
/// the right. The selected row takes the `primary` hairline and mark.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? KiroTokens.primary : KiroTokens.onSurfaceVariant;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: KiroTokens.stateChange,
          curve: KiroTokens.stateChangeCurve,
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.gutterMd, vertical: KiroTokens.gutterSm),
          decoration: BoxDecoration(
            color: selected
                ? KiroTokens.surfaceContainerHigh
                : KiroTokens.surfaceContainer,
            borderRadius: KiroTokens.borderMd,
            border: Border.all(
                color:
                    selected ? KiroTokens.primary : KiroTokens.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: KiroTokens.gutterMd),
              Expanded(
                child: Text(
                  label,
                  style: KiroText.titleMd.copyWith(
                      color: selected
                          ? KiroTokens.onSurface
                          : KiroTokens.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: KiroTokens.gutterSm),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: fg,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Settings row for 18+ mode, styled like the other switches there.
///
/// [highlight] (Settings opened from a title's adult-content banner) scrolls
/// the row into view and lights it up for a moment.
class AdultModeRow extends StatefulWidget {
  const AdultModeRow({super.key, this.highlight = false});

  final bool highlight;

  /// How long the row stays lit when [highlight] is on.
  static const Duration highlightFor = Duration(milliseconds: 1400);

  @override
  State<AdultModeRow> createState() => _AdultModeRowState();
}

class _AdultModeRowState extends State<AdultModeRow> {
  late bool _lit = widget.highlight;
  Timer? _fade;

  @override
  void initState() {
    super.initState();
    if (!widget.highlight) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      Scrollable.ensureVisible(
        context,
        alignment: 0.3,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 300),
        curve: KiroTokens.surfaceEnterCurve,
      );
      _fade = Timer(AdultModeRow.highlightFor, () {
        if (mounted) setState(() => _lit = false);
      });
    });
  }

  @override
  void dispose() {
    _fade?.cancel();
    super.dispose();
  }

  static void _set(bool on) {
    unawaited(applyAdultMode(on, answered: true));
    showAdultModeNotice(on);
  }

  @override
  Widget build(BuildContext context) {
    final mode = AdultMode.instance;
    return AnimatedContainer(
      key: const ValueKey('adult-mode-row'),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      color: _lit ? kAdultModeRowHighlight : Colors.transparent,
      child: Obx(() {
        final on = mode.enabled.value;
        return KiroListRow(
          icon: Icons.eighteen_up_rating_outlined,
          title: '18+ mode',
          subtitle: kAdultModeSummary,
          subtitleMaxLines: 3,
          trailing: KiroSwitch(value: on, onChanged: _set),
          onTap: () => _set(!on),
        );
      }),
    );
  }
}

/// The wash behind the Settings row while it is highlighted.
const Color kAdultModeRowHighlight = Color(0x33007AFF);

// ── Adult-content banner on a title's page ──────────────────────────────────

/// The banner's headline.
const String kAdultBannerTitle = 'Adult content (18+)';

/// The banner's subline while 18+ mode is on.
const String kAdultBannerOnLine =
    'This title is for adults only. 18+ mode is on \u2014 tap to change.';

/// The banner's subline while 18+ mode is off.
const String kAdultBannerOffLine =
    'This title is for adults only and is hidden in lists while 18+ mode '
    'is off. Tap to change.';

/// The warning tone of the banner: `error` text on a dark tint of its hue,
/// distinct from the saffron Hindi tag. Text on fill is well over 4.5:1.
const Color kAdultBannerTone = KiroTokens.error;
const Color kAdultBannerFill = Color(0xFF2A1517);
const Color kAdultBannerBorder = Color(0x80FFB4AB);

/// The warning on the detail page of a title the backend marks adult. Its
/// subline follows 18+ mode live, so coming back from Settings shows the new
/// state; a tap calls [onTap] (the page opens Settings at the toggle).
class AdultTitleBanner extends StatelessWidget {
  const AdultTitleBanner({super.key, required this.onTap, this.mode});

  final VoidCallback onTap;

  /// The flag to follow; the app's own when null.
  final AdultMode? mode;

  @override
  Widget build(BuildContext context) {
    final flag = mode ?? AdultMode.instance;
    return Obx(() {
      final on = flag.enabled.value;
      final line = on ? kAdultBannerOnLine : kAdultBannerOffLine;
      return Semantics(
        button: true,
        label: '$kAdultBannerTitle. $line',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: kAdultBannerFill,
          shape: const RoundedRectangleBorder(
            borderRadius: KiroTokens.borderMd,
            side: BorderSide(color: kAdultBannerBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: KiroTokens.gutterMd,
                    vertical: KiroTokens.gutterSm + 2),
                child: Row(
                  children: [
                    const Icon(Icons.eighteen_up_rating_outlined,
                        size: 24, color: kAdultBannerTone),
                    const SizedBox(width: KiroTokens.gutterMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(kAdultBannerTitle,
                              style: KiroText.labelLg
                                  .copyWith(color: kAdultBannerTone)),
                          const SizedBox(height: 2),
                          Text(line,
                              style: KiroText.bodySm.copyWith(
                                  color: KiroTokens.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    const SizedBox(width: KiroTokens.gutterSm),
                    const Icon(Icons.chevron_right_rounded,
                        size: 20, color: KiroTokens.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
