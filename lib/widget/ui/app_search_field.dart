import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// The one search box: `surface` fill, radius 8, no border until focused
/// (then an off-white one), with a clear button while there is text.
class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    this.onChanged,
    this.hint = 'Search anime',
    this.autofocus = false,
    this.enabled = true,
    this.inputFormatters,
    this.height = 44,
  });

  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String hint;
  final bool autofocus;
  final bool enabled;
  final List<TextInputFormatter>? inputFormatters;
  final double height;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(AppSearchField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(8);
    final focused = OutlineInputBorder(
      borderRadius: radius,
      borderSide: const BorderSide(color: AppColors.text),
    );
    final none = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide.none,
    );
    return SizedBox(
      height: widget.height,
      child: DecoratedBox(
        decoration:
            BoxDecoration(color: AppColors.surface, borderRadius: radius),
        child: TextField(
          controller: widget.controller,
          autofocus: widget.autofocus,
          enabled: widget.enabled,
          inputFormatters: widget.inputFormatters,
          onChanged: widget.onChanged,
          textInputAction: TextInputAction.search,
          // The cursor is one of the few places the accent belongs.
          cursorColor: AppColors.brand,
          style: const TextStyle(
            fontFamily: 'Mulish',
            color: AppColors.text,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: widget.hint,
            hintStyle: const TextStyle(
              fontFamily: 'Mulish',
              color: AppColors.textFaint,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
            prefixIcon: const Icon(Icons.search_rounded,
                size: 20, color: AppColors.textMuted),
            suffixIcon: widget.controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded,
                        size: 20, color: AppColors.textMuted),
                    onPressed: () {
                      widget.controller.clear();
                      widget.onChanged?.call('');
                    },
                  ),
            border: none,
            enabledBorder: none,
            disabledBorder: none,
            focusedBorder: focused,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}
