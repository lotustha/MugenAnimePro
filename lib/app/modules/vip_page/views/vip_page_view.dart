import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

import '../../../controllers/billing_service.dart';
import '../controllers/vip_page_controller.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The page's list. On a tablet its rows are a centred column cut from the
/// width the page is given, while the list keeps that width and scrolls from
/// the margins too; on a phone the side padding is 16, as before.
class _VipList extends StatelessWidget {
  const _VipList({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final inset =
          context.isTabletUi ? columnInset(context, box.maxWidth) : 16.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(inset, KiroTokens.gutterMd, inset, 32),
        children: children,
      );
    });
  }
}

/// VIP paywall: the subscription tiers (Play-localized prices once the store
/// answers), current status and Restore. The free path is the rewarded ad at
/// the episode gate itself.
class VipPageView extends GetView<VipPageController> {
  const VipPageView({super.key});

  @override
  Widget build(BuildContext context) {
    final billing = controller.billing;
    return KiroPage(
        child: Scaffold(
      backgroundColor: KiroTokens.background,
      appBar: const KiroPageAppBar(title: 'Go VIP'),
      body: Obx(
        () => _VipList(
          children: [
            _statusCard(),
            const SizedBox(height: KiroTokens.gutterXl),
            const Text(
              'VIP unlocks every episode — no ads, ever.',
              style: KiroText.headlineMd,
            ),
            const SizedBox(height: KiroTokens.gutterXs),
            const Text(
              'Billed through Google Play. Cancel anytime — VIP stays active '
              'until the period ends.',
              style: KiroText.bodyMd,
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            for (final tier in kVipTiers) ...[
              _tierCard(tier, billing),
              const SizedBox(height: KiroTokens.gutterSm),
            ],
            const SizedBox(height: KiroTokens.gutterSm),
            KiroSecondaryButton(
              label: 'Restore purchases',
              icon: Icons.restore_rounded,
              onPressed: billing.busy.value ? null : billing.restore,
            ),
            const SizedBox(height: KiroTokens.gutterXl),
            // The free path is still real — it just lives at the episode gate
            // now that the rewards page is gone.
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Not ready to subscribe? You can still unlock episodes one at a '
                'time by watching a short ad.',
                style: kKiroCaption,
              ),
            ),
          ],
        ),
      ),
    ));
  }

  Widget _statusCard() {
    final active = controller.isVipActive;
    return Container(
      padding: const EdgeInsets.all(KiroTokens.gutterLg),
      decoration: BoxDecoration(
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
        // A stepped surface, never an accent fill: an active plan sits one
        // step up. The mark beside it is the VIP gold in both states.
        color: active
            ? KiroTokens.surfaceContainerHigh
            : KiroTokens.surfaceContainer,
      ),
      child: Row(
        children: [
          Icon(active ? Icons.verified : Icons.workspace_premium,
              color: AppColors.gold, size: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active ? 'VIP is active' : 'You’re on the free plan',
                  style: KiroText.titleMd,
                ),
                const SizedBox(height: 3),
                Text(
                  active
                      ? (controller.billing.vipUntil.value != null
                          ? 'Enjoy every episode ad-free until '
                              '${controller.billing.vipUntil.value}.'
                          : 'Enjoy every episode ad-free.')
                      : 'Episodes unlock with ads — or go VIP below.',
                  style: kKiroRowSubtitle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tierCard(VipTier tier, BillingService billing) {
    final enabled = billing.canBuy(tier);
    return Material(
      color: KiroTokens.surfaceContainer,
      borderRadius: KiroTokens.borderMd,
      child: InkWell(
        borderRadius: KiroTokens.borderMd,
        onTap: enabled ? () => billing.buy(tier) : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
              horizontal: KiroTokens.pageMargin, vertical: KiroTokens.gutterMd),
          decoration: BoxDecoration(
            borderRadius: KiroTokens.borderMd,
            border: Border.all(
              // The recommended plan is marked with a gold hairline.
              color: tier.badge != null
                  ? AppColors.gold.withValues(alpha: 0.6)
                  : KiroTokens.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(tier.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KiroText.titleMd),
                        ),
                        if (tier.badge != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.gold.withValues(alpha: 0.18),
                              borderRadius: KiroTokens.borderXs,
                            ),
                            child: Text(
                              tier.badge!.toUpperCase(),
                              style: KiroText.labelSm.copyWith(
                                  color: AppColors.gold, letterSpacing: 0.6),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                        tier.id.endsWith('_1w')
                            ? 'All episodes unlocked · ad-free · renews weekly'
                            : 'All episodes unlocked · ad-free',
                        style: kKiroCaption),
                  ],
                ),
              ),
              billing.busy.value
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: KiroTokens.primary),
                    )
                  : Text(
                      billing.priceOf(tier),
                      style: KiroText.headlineMd.copyWith(
                        fontSize: 18,
                        color:
                            enabled ? KiroTokens.onSurface : KiroTokens.outline,
                        fontFeatures: KiroText.tabular,
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
