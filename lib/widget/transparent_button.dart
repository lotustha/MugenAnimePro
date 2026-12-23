import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

class TransparentButton extends StatelessWidget {
  const TransparentButton({
    this.iconData,
    this.function,
    required this.title,
    super.key,
    this.titleColor = AppColors.text,
    this.iconColor = AppColors.text,
    this.isDropDown = false,
    this.isManga = false,
  });

  final Color titleColor;
  final Color iconColor;
  final String title;
  final IconData? iconData;
  final Function? function;
  final bool isDropDown;
  final bool isManga;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => function?.call(),
      // Dropped a BackdropFilter(blur 10) here. This widget is instantiated
      // several times per screen (three on the homepage row alone), and each
      // instance cost its own offscreen saveLayer every frame while the page
      // behind it scrolled. The translucent fill + border already carry the
      // glassy look; the blur behind it was barely visible over a dark page.
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 15, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.actionSoft,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(
            color: AppColors.border,
            width: 2,
          ),
        ),
        child: Center(
          child: Row(
            children: [
              if (iconData != null)
                Icon(
                  Icons.movie,
                  size: 12,
                  color: iconColor,
                ),
              if (iconData != null)
                SizedBox(
                  width: 5,
                ),
              Text(
                title,
                style: TextStyle(color: titleColor),
              ),
              if (isDropDown)
                SizedBox(
                  width: 5,
                ),
              if (isDropDown)
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 14,
                  color: iconColor,
                )
            ],
          ),
        ),
      ),
    );
  }
}
