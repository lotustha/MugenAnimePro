import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../data/comment_ban.dart';
import '../../../data/comment_service.dart';
import '../../../data/community_rules.dart';
import '../../../views/views/comment_ban_sheet.dart';
import '../../../../theme/kiro_tokens.dart';
import '../../../../widget/kiro/kiro_page_parts.dart';
import '../../../../widget/ui/adaptive.dart';

const _banColor = KiroTokens.error;

CommentService? get _service =>
    Get.isRegistered<CommentService>() ? Get.find<CommentService>() : null;

IconData _ruleIcon(String id) => switch (id) {
      'abuse' => Icons.handshake_outlined,
      'sexual' => Icons.family_restroom_rounded,
      'hate' => Icons.diversity_3_rounded,
      'spam' => Icons.link_off_rounded,
      'flooding' => Icons.repeat_rounded,
      'impersonation' => Icons.badge_outlined,
      _ => Icons.shield_outlined,
    };

/// Settings -> Community rules. The same rules every app shows, from the
/// server, with the bundled copy until it loads. While the viewer is banned a
/// status card sits on top and opens the ban sheet.
class CommunityRulesView extends StatefulWidget {
  const CommunityRulesView({super.key});

  @override
  State<CommunityRulesView> createState() => _CommunityRulesViewState();
}

class _CommunityRulesViewState extends State<CommunityRulesView> {
  late CommunityRules _rules = _service?.cachedRules ?? CommunityRules.fallback;

  @override
  void initState() {
    super.initState();
    final service = _service;
    if (service != null) {
      service.loadRules().then((r) {
        if (mounted) setState(() => _rules = r);
      });
      service.refreshBanStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(title: _rules.title),
        body: LayoutBuilder(builder: (context, box) {
          final inset = columnInset(context, box.maxWidth);
          return ListView(
            padding: EdgeInsets.fromLTRB(inset, KiroTokens.gutterLg, inset,
                32 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (service != null)
                Obx(() {
                  final ban = service.activeBan;
                  return ban == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding:
                              const EdgeInsets.only(bottom: KiroTokens.gutterLg),
                          child: BanStatusCard(ban: ban),
                        );
                }),
              Text(_rules.intro,
                  style: KiroText.bodyMd
                      .copyWith(color: KiroTokens.onSurfaceVariant)),
              const KiroGroupLabel('Rules'),
              for (var i = 0; i < _rules.rules.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: KiroTokens.gutterSm),
                  child: _RuleTile(index: i + 1, rule: _rules.rules[i]),
                ),
              const SizedBox(height: KiroTokens.gutterMd),
              _InfoCard(
                icon: Icons.gavel_rounded,
                color: KiroTokens.onSurfaceVariant,
                title: 'If a rule is broken',
                text: _rules.enforcement,
              ),
              const SizedBox(height: KiroTokens.gutterSm),
              _InfoCard(
                icon: Icons.play_circle_outline_rounded,
                color: KiroTokens.primary,
                title: 'Watching is never affected',
                text: _rules.watchingNote,
              ),
              if (kDebugMode) ...[
                const SizedBox(height: KiroTokens.gutterXl),
                // Test path: previews the ban sheet without a real ban.
                Center(
                  child: KiroTextAction(
                    label: 'Preview ban sheet (debug)',
                    onPressed: () => CommentBanSheet.show(
                      context: context,
                      ban: CommentBan(
                        rule: 'abuse',
                        ruleTitle: 'Be respectful',
                        ruleText: _rules.rules.first.text,
                        reason: 'Preview only. This account is not banned.',
                        evidence: [
                          BanEvidence(
                              body: 'An example comment',
                              title: 'One Piece',
                              episode: 12,
                              createdAt: DateTime.now()),
                        ],
                        createdAt: DateTime.now().toUtc(),
                        expiresAt: DateTime.now()
                            .toUtc()
                            .add(const Duration(seconds: 20)),
                        serverNow: DateTime.now().toUtc(),
                      ),
                      onEnded: () {},
                    ),
                  ),
                ),
              ],
            ],
          );
        }),
      ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  final int index;
  final CommunityRule rule;
  const _RuleTile({required this.index, required this.rule});

  @override
  Widget build(BuildContext context) {
    return KiroSurfaceCard(
      padding: const EdgeInsets.all(KiroTokens.gutterMd),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              color: kKiroPrimarySoft,
              borderRadius: KiroTokens.borderMd,
            ),
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(_ruleIcon(rule.id),
                  color: KiroTokens.primary, size: 20),
            ),
          ),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$index. ${rule.title}', style: KiroText.titleMd),
                const SizedBox(height: KiroTokens.gutterXs),
                Text(rule.text,
                    style: KiroText.bodyMd
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  const _InfoCard(
      {required this.icon,
      required this.color,
      required this.title,
      required this.text});

  @override
  Widget build(BuildContext context) {
    return KiroSurfaceCard(
      padding: const EdgeInsets.all(KiroTokens.gutterMd),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: KiroText.titleMd),
                const SizedBox(height: KiroTokens.gutterXs),
                Text(text,
                    style: KiroText.bodyMd
                        .copyWith(color: KiroTokens.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "You can't comment right now · Ends in …" card; opens the ban sheet.
class BanStatusCard extends StatelessWidget {
  final CommentBan ban;
  const BanStatusCard({super.key, required this.ban});

  @override
  Widget build(BuildContext context) {
    return KiroSurfaceCard(
      color: Color.alphaBlend(
          _banColor.withValues(alpha: 0.08), KiroTokens.surfaceContainer),
      onTap: () => CommentBanSheet.show(context: context, ban: ban),
      padding: const EdgeInsets.all(KiroTokens.gutterMd),
      child: Row(
        children: [
          const Icon(Icons.speaker_notes_off_rounded, color: _banColor),
          const SizedBox(width: KiroTokens.gutterMd),
          Expanded(
            child: BanCountdown(
              ban: ban,
              onEnded: () => _service?.clearEndedBan(),
              builder: (_, left) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("You can't comment right now",
                      style: KiroText.titleMd),
                  const SizedBox(height: 2),
                  Text(
                    '${ban.ruleTitle} · ${banStatusLabel(ban, left)}',
                    style: kKiroRowSubtitle.copyWith(
                        fontFeatures: KiroText.tabular),
                  ),
                ],
              ),
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              size: 22, color: KiroTokens.onSurfaceVariant),
        ],
      ),
    );
  }
}

/// Settings -> Community: a ban status row while banned, then the rules.
/// Refreshes the ban status when Settings opens.
class CommunitySettingsSection extends StatefulWidget {
  const CommunitySettingsSection({super.key});

  @override
  State<CommunitySettingsSection> createState() =>
      _CommunitySettingsSectionState();
}

class _CommunitySettingsSectionState extends State<CommunitySettingsSection> {
  @override
  void initState() {
    super.initState();
    _service?.refreshBanStatus();
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final rules = KiroListRow(
      key: const ValueKey('settings-community-rules'),
      icon: Icons.menu_book_rounded,
      title: 'Community rules',
      subtitle: 'How to keep comments and party chat friendly',
      subtitleMaxLines: 2,
      chevron: true,
      onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CommunityRulesView())),
    );
    Widget section(List<Widget> rows) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const KiroGroupLabel('Community'),
            KiroListGroup(children: rows),
          ],
        );
    if (service == null) return section([rules]);
    return Obx(() {
      final ban = service.activeBan;
      return section([
        if (ban != null)
          // Only this row ticks once a second, not the Settings list.
          BanCountdown(
            ban: ban,
            onEnded: service.clearEndedBan,
            builder: (_, left) => KiroListRow(
              key: const ValueKey('settings-ban-status'),
              leading: const Icon(Icons.speaker_notes_off_rounded,
                  size: 22, color: _banColor),
              title: 'Commenting paused',
              titleColor: _banColor,
              subtitle: '${ban.ruleTitle} · ${banStatusLabel(ban, left)}',
              subtitleMaxLines: 2,
              chevron: true,
              onTap: () => CommentBanSheet.show(context: context, ban: ban),
            ),
          ),
        rules,
      ]);
    });
  }
}
