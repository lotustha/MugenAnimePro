import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// 36x4 drag handle shared by every bottom sheet.
class AppSheetHandle extends StatelessWidget {
  const AppSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.textFaint,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// The one bottom sheet frame: elevated surface, 16 top radius, handle,
/// optional title.
class AppSheet {
  const AppSheet._();

  static Future<T?> show<T>(
    BuildContext context, {
    String? title,
    required Widget child,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: AppColors.surfaceElevated,
      isScrollControlled: true,
      // The sheet draws its own handle; the theme's would be a second one.
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppSheetHandle(),
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: kSectionTitleStyle,
                ),
              ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}
