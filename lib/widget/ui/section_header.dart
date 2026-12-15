import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Section heading: Poppins 17/700, optional `See all` and a trailing widget.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.onSeeAll,
    this.trailing,
  });

  final String title;
  final VoidCallback? onSeeAll;
  final Widget? trailing;

  /// The title's style here: the redesign's heading inside it, else the
  /// classic one. Public so a row can measure the title it will get.
  static TextStyle titleStyleOf(BuildContext context) =>
      KiroScope.of(context) ? KiroText.sectionTitle : kSectionTitleStyle;

  @override
  Widget build(BuildContext context) {
    // Inside the redesign: its section heading and its "See all" link.
    final kiro = KiroScope.of(context);
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: titleStyleOf(context),
            ),
          ),
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor:
                    kiro ? KiroTokens.primary : AppColors.textMuted,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: Text(
                'See all',
                style: kiro
                    ? KiroText.labelMd.copyWith(color: KiroTokens.primary)
                    : const TextStyle(
                        fontFamily: 'Mulish',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
              ),
            ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
