import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/search/bindings/search_binding.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// Genres as pill buttons side by side, wrapping onto a second line when
/// they do not fit. A tap opens search for that genre on top of the current page.
class KiroGenreChips extends StatelessWidget {
  const KiroGenreChips({super.key, required this.genres, this.onOpen});

  final List<String> genres;

  /// What a tap does; defaults to search. Tests capture it.
  final ValueChanged<String>? onOpen;

  static const double height = 28;

  void _open(String name) {
    final onOpen = this.onOpen;
    if (onOpen != null) return onOpen(name);
    Get.to(() => const SearchViewPage(),
        binding: SearchBinding(), arguments: name, preventDuplicates: false);
  }

  @override
  Widget build(BuildContext context) {
    final names = [
      for (final g in genres)
        if (g.trim().isNotEmpty) g.trim()
    ];
    if (names.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final n in names)
          SizedBox(
            height: height,
            child: _Chip(
              key: ValueKey('genreChip$n'),
              label: n,
              onTap: () => _open(n),
            ),
          ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label genre',
      excludeSemantics: true,
      child: Material(
        color: KiroTokens.surfaceContainerHigh,
        shape: const StadiumBorder(
          side: BorderSide(color: KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          highlightColor: KiroTokens.surfaceContainerHighest,
          splashColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                style: KiroText.labelSm
                    .copyWith(color: KiroTokens.onSurfaceVariant, height: 1.1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
