import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../data/comment_ban.dart';
import '../../data/comment_service.dart';
import '../../modules/settings/views/community_rules_view.dart';
import '../../../theme/app_color.dart';
import '../../../theme/kiro_tokens.dart';
import '../../../widget/kiro/kiro_page_parts.dart';

/// The ban's colour: Kiro's `error`, the tone the Delete Account row uses.
const _banColor = KiroTokens.error;

/// The countdown's colour: the app's warning gold.
const _timerColor = AppColors.warning;

/// A ban that has ended.
const _endedColor = AppColors.success;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "12 Nov 2026", in the phone's time zone.
String banDateLabel(DateTime d) {
  final l = d.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year}';
}

/// "Ends in 2d 4h 13m" / "Permanent", as the status rows put it.
String banStatusLabel(CommentBan ban, Duration? left) => ban.permanent
    ? 'Permanent'
    : 'Ends in ${formatBanRemaining(left ?? Duration.zero)}';

/// Rebuilds its [builder] once a second with the time left on [ban], and calls
/// [onEnded] once when a timed ban reaches zero. A permanent ban never ticks.
///
/// Only this widget rebuilds each second, so a countdown costs one Text a
/// second rather than the whole sheet or comment list.
class BanCountdown extends StatefulWidget {
  final CommentBan ban;
  final Widget Function(BuildContext context, Duration? remaining) builder;
  final VoidCallback? onEnded;

  const BanCountdown({
    super.key,
    required this.ban,
    required this.builder,
    this.onEnded,
  });

  @override
  State<BanCountdown> createState() => _BanCountdownState();
}

class _BanCountdownState extends State<BanCountdown> {
  Timer? _timer;
  bool _ended = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(BanCountdown old) {
    super.didUpdateWidget(old);
    if (!identical(old.ban, widget.ban)) {
      _timer?.cancel();
      _ended = false;
      _start();
    }
  }

  void _start() {
    if (widget.ban.permanent) return;
    if (widget.ban.isExpired) {
      // Already over when shown: report it after this frame, not during build.
      WidgetsBinding.instance.addPostFrameCallback((_) => _end());
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.ban.isExpired) {
        _end();
      } else {
        setState(() {});
      }
    });
  }

  void _end() {
    if (!mounted || _ended) return;
    _ended = true;
    _timer?.cancel();
    setState(() {});
    widget.onEnded?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.ban.remaining);
}

/// What a banned account sees the moment it tries to comment, reply, report or
/// chat in a party: the rule, the reason, their own words that broke it, and
/// when it ends. When a timed ban runs out while this is open it says so and
/// commenting works again at once.
///
/// Kiro's sheet: `surface-container-low`, radius 12 at the top with a
/// hairline, the handle, cards in `surface-container`, the primary and
/// secondary buttons pinned under the scrolling content.
class CommentBanSheet extends StatefulWidget {
  final CommentBan ban;

  /// Called once when a timed ban reaches zero while the sheet is open.
  final VoidCallback? onEnded;

  /// Opens the community rules. Defaults to pushing [CommunityRulesView].
  final VoidCallback? onOpenRules;

  const CommentBanSheet({
    super.key,
    required this.ban,
    this.onEnded,
    this.onOpenRules,
  });

  static bool _showing = false;

  /// Shows the sheet over whatever is on screen. [context] may be omitted from
  /// controllers; the navigator's own context is used instead. A second call
  /// while one is already open is ignored.
  static Future<void> show({
    BuildContext? context,
    required CommentBan ban,
    VoidCallback? onEnded,
  }) async {
    final ctx = context ?? Get.key.currentContext;
    if (ctx == null || _showing) return;
    _showing = true;
    try {
      await showModalBottomSheet<void>(
        context: ctx,
        isScrollControlled: true,
        backgroundColor: KiroTokens.surfaceContainerLow,
        shape: kKiroSheetShape,
        clipBehavior: Clip.antiAlias,
        builder: (_) => CommentBanSheet(
          ban: ban,
          onEnded: onEnded ?? _clearEndedOnService,
        ),
      );
    } finally {
      _showing = false;
    }
  }

  static void _clearEndedOnService() {
    if (Get.isRegistered<CommentService>()) {
      Get.find<CommentService>().clearEndedBan();
    }
  }

  @override
  State<CommentBanSheet> createState() => _CommentBanSheetState();
}

class _CommentBanSheetState extends State<CommentBanSheet> {
  late bool _ended = widget.ban.isExpired;
  bool _evidenceOpen = false;

  void _onEnded() {
    if (!mounted) return;
    setState(() => _ended = true);
    widget.onEnded?.call();
  }

  void _openRules() {
    final open = widget.onOpenRules;
    if (open != null) {
      open();
      return;
    }
    Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const CommunityRulesView()));
  }

  @override
  Widget build(BuildContext context) {
    final ban = widget.ban;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Material(
        color: KiroTokens.surfaceContainerLow,
        shape: kKiroSheetShape,
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const KiroSheetHandle(),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
                      KiroTokens.gutterSm, KiroTokens.gutterLg, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(),
                      const SizedBox(height: KiroTokens.gutterLg),
                      _status(ban),
                      if (!_ended) ...[
                        const SizedBox(height: KiroTokens.gutterLg),
                        _ruleCard(ban),
                        if (ban.evidence.isNotEmpty) ...[
                          const SizedBox(height: KiroTokens.gutterMd),
                          _evidence(ban.evidence),
                        ],
                      ],
                      const SizedBox(height: KiroTokens.gutterMd),
                      _watchingNote(),
                      const SizedBox(height: KiroTokens.gutterSm),
                    ],
                  ),
                ),
              ),
              const Divider(
                  height: 1, thickness: 1, color: KiroTokens.outlineVariant),
              Padding(
                padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
                    KiroTokens.gutterMd, KiroTokens.gutterLg, KiroTokens.gutterMd),
                child: Row(
                  children: [
                    Expanded(
                      child: KiroSecondaryButton(
                        label: 'Community rules',
                        icon: Icons.menu_book_rounded,
                        onPressed: _openRules,
                      ),
                    ),
                    const SizedBox(width: KiroTokens.gutterSm),
                    Expanded(
                      child: KiroPrimaryButton(
                        label: _ended ? 'Comment again' : 'Got it',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final color = _ended ? _endedColor : _banColor;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: KiroTokens.borderLg,
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
                _ended ? Icons.check_rounded : Icons.speaker_notes_off_rounded,
                color: color,
                size: 22),
          ),
        ),
        const SizedBox(width: KiroTokens.gutterMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  _ended
                      ? 'You can comment again'
                      : "You can't comment right now",
                  style: KiroText.headlineMd,
                ),
              ),
              const SizedBox(height: KiroTokens.gutterXs),
              Text(
                _ended
                    ? 'Your ban has ended. Thanks for keeping the community friendly.'
                    : 'Comments, replies, reports and party chat are paused on this account.',
                style: KiroText.bodyMd
                    .copyWith(color: KiroTokens.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _status(CommentBan ban) {
    if (_ended) {
      return const BanStatusChip(
          icon: Icons.lock_open_rounded, color: _endedColor, text: 'Ban ended');
    }
    if (ban.permanent) {
      return const BanStatusChip(
          icon: Icons.block_rounded, color: _banColor, text: 'Permanent');
    }
    return BanCountdown(
      ban: ban,
      onEnded: _onEnded,
      builder: (_, left) => BanStatusChip(
        icon: Icons.timer_outlined,
        color: _timerColor,
        text: 'Ends in ${formatBanRemaining(left ?? Duration.zero)}',
      ),
    );
  }

  static const _label = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 11,
    height: 14 / 11,
    letterSpacing: 0.8,
    fontWeight: FontWeight.w700,
    color: KiroTokens.onSurfaceVariant,
  );

  Widget _ruleCard(CommentBan ban) {
    return KiroSurfaceCard(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ColoredBox(color: _banColor, child: SizedBox(width: 3)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(KiroTokens.gutterMd,
                    KiroTokens.gutterMd, KiroTokens.gutterMd, KiroTokens.gutterMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('RULE BROKEN', style: _label),
                    const SizedBox(height: KiroTokens.gutterXs),
                    Text(ban.ruleTitle, style: KiroText.titleMd),
                    if (ban.ruleText.isNotEmpty) ...[
                      const SizedBox(height: KiroTokens.gutterXs),
                      Text(ban.ruleText,
                          style: KiroText.bodyMd
                              .copyWith(color: KiroTokens.onSurfaceVariant)),
                    ],
                    if (ban.reason != null) ...[
                      const Padding(
                        padding:
                            EdgeInsets.symmetric(vertical: KiroTokens.gutterMd),
                        child: Divider(
                            height: 1,
                            thickness: 1,
                            color: KiroTokens.outlineVariant),
                      ),
                      const Text('REASON', style: _label),
                      const SizedBox(height: KiroTokens.gutterXs),
                      Text(ban.reason!, style: KiroText.bodyMd),
                    ],
                    if (ban.createdAt != null) ...[
                      const SizedBox(height: KiroTokens.gutterMd),
                      Text('Since ${banDateLabel(ban.createdAt!)}',
                          style: kKiroCaption.copyWith(
                              color: KiroTokens.outline)),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _evidence(List<BanEvidence> items) {
    final label = items.length == 1
        ? 'The comment involved'
        : 'The ${items.length} comments involved';
    return KiroSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: _evidenceOpen,
            child: InkWell(
              onTap: () => setState(() => _evidenceOpen = !_evidenceOpen),
              highlightColor: KiroTokens.surfaceContainerHigh,
              splashColor: Colors.transparent,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: KiroTokens.gutterMd,
                      vertical: KiroTokens.gutterSm),
                  child: Row(
                    children: [
                      const Icon(Icons.format_quote_rounded,
                          color: KiroTokens.onSurfaceVariant, size: 20),
                      const SizedBox(width: KiroTokens.gutterSm),
                      Expanded(child: Text(label, style: KiroText.labelLg)),
                      AnimatedRotation(
                        turns: _evidenceOpen ? 0.5 : 0,
                        duration: KiroTokens.surfaceEnter,
                        curve: KiroTokens.surfaceEnterCurve,
                        child: const Icon(Icons.expand_more_rounded,
                            color: KiroTokens.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: KiroTokens.surfaceEnter,
            curve: KiroTokens.surfaceEnterCurve,
            alignment: Alignment.topCenter,
            child: _evidenceOpen
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(KiroTokens.gutterMd, 0,
                        KiroTokens.gutterMd, KiroTokens.gutterMd),
                    child: Column(
                      children: [for (final e in items) _evidenceItem(e)],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _evidenceItem(BanEvidence e) {
    final meta = [
      if (e.context != null) e.context!,
      if (e.createdAt != null) banDateLabel(e.createdAt!),
    ].join(' · ');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: KiroTokens.gutterSm),
      padding: const EdgeInsets.fromLTRB(KiroTokens.gutterMd,
          KiroTokens.gutterSm, KiroTokens.gutterMd, KiroTokens.gutterSm),
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderSm,
        border: Border(
            left: BorderSide(color: _banColor.withValues(alpha: 0.7), width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(e.body, style: KiroText.bodyMd),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: KiroTokens.gutterXs),
            Text(meta, style: kKiroCaption),
          ],
        ],
      ),
    );
  }

  Widget _watchingNote() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kKiroPrimarySoft,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.primary.withValues(alpha: 0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(KiroTokens.gutterMd),
        child: Row(
          children: [
            const Icon(Icons.play_circle_outline_rounded,
                color: KiroTokens.primary, size: 20),
            const SizedBox(width: KiroTokens.gutterSm),
            Expanded(
              child: Text(
                  'Watching is not affected. Everything plays as usual.',
                  style: KiroText.bodyMd),
            ),
          ],
        ),
      ),
    );
  }
}


/// A status chip in KiroPill's shape (radius 6, a hairline), tinted with
/// [color]: "Ends in 4h 13m 20s", "Permanent", "Ban ended".
class BanStatusChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const BanStatusChip({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: KiroTokens.borderSm,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterMd, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: KiroText.labelLg
                    .copyWith(color: color, fontFeatures: KiroText.tabular),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The strip at the top of a comment thread while the viewer is banned.
/// Tapping it opens [CommentBanSheet].
class CommentBanBanner extends StatelessWidget {
  final CommentBan ban;
  final VoidCallback onTap;
  final VoidCallback? onEnded;

  const CommentBanBanner({
    super.key,
    required this.ban,
    required this.onTap,
    this.onEnded,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _banColor.withValues(alpha: 0.10),
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg,
                KiroTokens.gutterSm, KiroTokens.gutterSm, KiroTokens.gutterSm),
            child: Row(
              children: [
                const Icon(Icons.speaker_notes_off_rounded,
                    color: _banColor, size: 18),
                const SizedBox(width: KiroTokens.gutterSm),
                Expanded(
                  child: BanCountdown(
                    ban: ban,
                    onEnded: onEnded,
                    builder: (_, left) => Text.rich(
                      TextSpan(children: [
                        const TextSpan(
                            text: "You can't comment right now",
                            style: KiroText.labelMd),
                        TextSpan(
                          text: ' · ${banStatusLabel(ban, left)}',
                          style: KiroText.bodySm.copyWith(
                              color: KiroTokens.onSurfaceVariant,
                              fontFeatures: KiroText.tabular),
                        ),
                      ]),
                    ),
                  ),
                ),
                Text('Why?', style: KiroText.labelMd.copyWith(color: _banColor)),
                const Icon(Icons.chevron_right_rounded, color: _banColor, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands in for a comment or chat input while the viewer is banned: the
/// field's shape, nothing to type into, and opens [CommentBanSheet] on tap.
class BannedComposerBar extends StatelessWidget {
  final CommentBan ban;
  final VoidCallback onTap;
  final VoidCallback? onEnded;

  /// The field's corner radius, so the bar keeps the shape of the input it
  /// replaces (the comment composer's 20; party chat's 6).
  final double radius;

  /// Outside the bar, as the input's own row pads it.
  final EdgeInsetsGeometry padding;

  /// The field's fill.
  final Color color;

  const BannedComposerBar({
    super.key,
    required this.ban,
    required this.onTap,
    this.onEnded,
    this.radius = 20,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 12),
    this.color = AppColors.surface,
  });

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return Padding(
      padding: padding,
      child: Semantics(
        button: true,
        label: 'Commenting is paused. Tap to see why.',
        excludeSemantics: true,
        child: Material(
          color: color,
          borderRadius: shape,
          child: InkWell(
            borderRadius: shape,
            onTap: onTap,
            highlightColor: KiroTokens.surfaceContainerHigh,
            splashColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: KiroTokens.gutterSm),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline_rounded,
                        color: KiroTokens.outline, size: 18),
                    const SizedBox(width: KiroTokens.gutterSm),
                    Expanded(
                      child: BanCountdown(
                        ban: ban,
                        onEnded: onEnded,
                        builder: (_, left) => Text(
                          ban.permanent
                              ? 'Commenting is paused on this account'
                              : 'Commenting is paused · ${formatBanRemaining(left ?? Duration.zero)} left',
                          style: KiroText.bodyMd.copyWith(
                              color: KiroTokens.outline,
                              fontFeatures: KiroText.tabular),
                        ),
                      ),
                    ),
                    const Icon(Icons.info_outline_rounded,
                        color: KiroTokens.outline, size: 18),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
