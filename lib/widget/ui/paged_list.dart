import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

// The two pieces every endless list shares: the scroll listener that asks for
// the next page and the footer under the last item. Used by the manga lists
// (through manga_widgets.dart's export), News and Wallpapers.

/// Calls [onLoadMore] when a vertical scroll nears its end.
class LoadMoreListener extends StatelessWidget {
  final Widget child;
  final VoidCallback onLoadMore;
  const LoadMoreListener(
      {super.key, required this.child, required this.onLoadMore});

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 700) {
          onLoadMore();
        }
        return false;
      },
      child: child,
    );
  }
}

/// List footer: spinner while loading, retry on error, nothing at the end.
///
/// A box widget: inside a `CustomScrollView` wrap it in a
/// `SliverToBoxAdapter`.
class PagedFooter extends StatelessWidget {
  final bool loading;
  final Object? error;
  final VoidCallback onRetry;
  const PagedFooter(
      {super.key, required this.loading, this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(
            child: SizedBox(
                width: 22,
                height: 22,
                // Progress is the one place the brand colour belongs.
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.brand))),
      );
    }
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            // The text colour whatever the theme gives text buttons: it
            // reaches the press, hover and focus tint too, not only the label.
            style: TextButton.styleFrom(foregroundColor: AppColors.text),
            icon: const Icon(Icons.refresh, color: AppColors.textMuted),
            label: const Text('Couldn’t load more · Retry',
                style: TextStyle(color: AppColors.text)),
          ),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}
