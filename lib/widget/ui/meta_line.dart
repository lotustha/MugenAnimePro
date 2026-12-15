import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

const kMetaSeparator = '  ·  ';

/// `tv` -> `TV`, `series` -> `Series`; anything already carrying an
/// upper-case letter is left alone.
String capitaliseType(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return s;
  if (s != s.toLowerCase()) return s;
  if (s.length <= 3) return s.toUpperCase();
  return s[0].toUpperCase() + s.substring(1);
}

/// One line of meta parts joined with [kMetaSeparator]; empty parts dropped.
class MetaLine extends StatelessWidget {
  const MetaLine(this.parts, {super.key, this.maxLines = 1});

  final List<String?> parts;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final p in parts)
        if (p != null && p.trim().isNotEmpty) p.trim(),
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Text(
      shown.join(kMetaSeparator),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontFamily: 'Mulish',
        color: AppColors.textMuted,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
