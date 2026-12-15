import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

/// Lightweight bottom notice used for "you didn't earn the reward" style
/// feedback.
///
/// Deliberately does NOT use `Get.snackbar`: GetX 4.7.2 mounts snackbars with
/// `Overlay.of(Get.overlayContext!)`, which throws `No Overlay widget found` on
/// current Flutter, so no GetX snackbar ever appears — and each failed one is
/// still counted as "open", which then makes every later `Get.back()` throw.
/// This inserts straight into the navigator's OverlayState instead, so it needs
/// no ancestor lookup and no BuildContext from the caller.
class AppNotice {
  /// Shows [message] under [title]. Safe to call when no overlay exists yet
  /// (it simply no-ops rather than throwing).
  ///
  /// With both [actionLabel] and [onAction] the notice carries one text
  /// action on its right ("Undo"): tapping it calls [onAction] and takes the
  /// notice away. Such a notice stays 6 seconds instead of 4, unless
  /// [duration] says otherwise.
  static void show({
    required String title,
    required String message,
    IconData icon = Icons.lock_outline_rounded,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final overlay = Get.key.currentState?.overlay;
    if (overlay == null) return;
    final hasAction = actionLabel != null && onAction != null;
    final shownFor = duration ?? Duration(seconds: hasAction ? 6 : 4);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _NoticeView(
        title: title,
        message: message,
        icon: icon,
        duration: shownFor,
        actionLabel: hasAction ? actionLabel : null,
        onAction: hasAction ? onAction : null,
        onDismissed: () {
          if (entry.mounted) entry.remove();
        },
      ),
    );
    overlay.insert(entry);
  }
}

class _NoticeView extends StatefulWidget {
  final String title;
  final String message;
  final IconData icon;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismissed;

  const _NoticeView({
    required this.title,
    required this.message,
    required this.icon,
    required this.duration,
    required this.onDismissed,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_NoticeView> createState() => _NoticeViewState();
}

class _NoticeViewState extends State<_NoticeView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _anim = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  // Cancelled when the notice goes early (a tap, its action, the app
  // closing), so nothing is left waiting for a notice that is gone.
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _controller.forward();
    _timer = Timer(widget.duration, _dismiss);
  }

  Future<void> _dismiss() async {
    if (!mounted || _leaving) return;
    _leaving = true;
    _timer?.cancel();
    await _controller.reverse();
    if (mounted) widget.onDismissed();
  }

  void _act() {
    if (_leaving) return;
    widget.onAction?.call();
    _dismiss();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.actionLabel;
    // 12 from each edge on a phone, turned sideways too. On a tablet the bar
    // is at most kTabletSheetMaxWidth wide and centred, like a sheet: edge to
    // edge it was one line of text across the whole screen. The overlay is
    // the navigator's, so its width is the window's.
    final side = context.isTabletUi
        ? math.max(
            12.0,
            (MediaQuery.sizeOf(context).width - kTabletSheetMaxWidth) / 2,
          )
        : 12.0;
    return Positioned(
      left: side,
      right: side,
      bottom: MediaQuery.of(context).padding.bottom + 16,
      child: FadeTransition(
        opacity: _anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.4),
            end: Offset.zero,
          ).animate(_anim),
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: _dismiss,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  // With an action the words sit level with its button.
                  crossAxisAlignment: action == null
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.actionSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(widget.icon, size: 18, color: AppColors.text),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.message,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (action != null) ...[
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: _act,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.text,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(action),
                      ),
                    ],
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
