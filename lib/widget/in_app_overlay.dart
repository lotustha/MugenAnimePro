import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/in_app_message.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/utils/safe_launch.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';

class InAppOverlay extends StatefulWidget {
  final InAppMessage message;
  final VoidCallback onDismiss;

  const InAppOverlay({
    super.key,
    required this.message,
    required this.onDismiss,
  });

  @override
  State<InAppOverlay> createState() => _InAppOverlayState();
}

class _InAppOverlayState extends State<InAppOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    )..forward();

    final isBanner = widget.message.style == 'banner';
    _slide = Tween<Offset>(
      begin: isBanner ? const Offset(0, -1) : const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _handleCta() async {
    final action = widget.message.ctaAction;
    final target = widget.message.ctaTarget ?? '';

    if (action == 'url') {
      await openExternalUrl(target);
    } else if (action == 'deeplink') {
      Get.toNamed(target);
    }
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final isBanner = m.style == 'banner';

    return Align(
      alignment: isBanner ? Alignment.topCenter : Alignment.center,
      child: SlideTransition(
        position: _slide,
        child: Material(
          color: Colors.transparent,
          child: Container(
            margin: EdgeInsets.fromLTRB(
              16,
              isBanner ? MediaQuery.of(context).padding.top + 8 : 0,
              16,
              0,
            ),
            // On a tablet the card is at most kTabletSheetMaxWidth wide (the
            // Align above centres it); 16 from each edge it was a banner
            // across the whole screen. A phone keeps the 16.
            constraints: context.isTabletUi
                ? const BoxConstraints(maxWidth: kTabletSheetMaxWidth)
                : null,
            decoration: BoxDecoration(
              // An elevated surface with a hairline; no coloured glow.
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(isBanner ? 16 : 20),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (m.imageUrl != null)
                  ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(20)),
                    child: CachedNetworkImage(
                      imageUrl: m.imageUrl!,
                      height: 160,
                      fit: BoxFit.cover,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(m.title,
                              style: const TextStyle(
                                color: AppColors.text,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              )),
                        ),
                        if (m.dismissible)
                          GestureDetector(
                            onTap: widget.onDismiss,
                            child: const Icon(Icons.close,
                                color: AppColors.textFaint, size: 18),
                          ),
                      ]),
                      const SizedBox(height: 6),
                      Text(m.body,
                          style: const TextStyle(
                              color: AppColors.textMuted, fontSize: 13)),
                      if (m.ctaLabel != null) ...[
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: PrimaryButton(
                            label: m.ctaLabel!,
                            onPressed: _handleCta,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
