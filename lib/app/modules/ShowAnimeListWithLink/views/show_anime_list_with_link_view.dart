import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/model/genera.dart';
import 'package:suraj_anime/app/modules/search/bindings/search_binding.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Categories: every Hindi genre as a tile; a tile opens search for it.
class ShowAnimeListWithLinkView extends StatelessWidget {
  const ShowAnimeListWithLinkView({super.key});

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutter(context);
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: const KiroPageAppBar(title: 'Categories'),
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, KiroTokens.gutterLg, gutter,
                  KiroTokens.gutterXl + MediaQuery.paddingOf(context).bottom),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 200,
                  crossAxisSpacing: KiroTokens.gutterMd,
                  mainAxisSpacing: KiroTokens.gutterMd,
                  mainAxisExtent: 76,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _GenreTile(
                    genre: Genres.genresList[index],
                    accent: _accents[index % _accents.length],
                  ),
                  childCount: Genres.genresList.length,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tile accents, cycled down the grid so neighbours differ.
const _accents = <Color>[
  Color(0xFF6C8CFF),
  Color(0xFFFF7A90),
  Color(0xFF4FD1A5),
  Color(0xFFFFB547),
  Color(0xFFB28DFF),
  Color(0xFF4CC3FF),
  Color(0xFFFF8F5A),
  Color(0xFF8BD450),
];

/// One genre: a dark tile washed with its accent from the left, an accent
/// bar, the name, and the genre's initial large and faint on the right.
class _GenreTile extends StatelessWidget {
  const _GenreTile({required this.genre, required this.accent});
  final Genres genre;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final name = '${genre.name}';
    final initial = name.isEmpty ? '' : name.characters.first.toUpperCase();
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: Material(
        color: KiroTokens.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: KiroTokens.borderLg,
          side: BorderSide(color: accent.withValues(alpha: 0.28)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          highlightColor: accent.withValues(alpha: 0.12),
          splashColor: Colors.transparent,
          onTap: () => Get.to(
            () => const SearchViewPage(),
            binding: SearchBinding(),
            arguments: genre.name,
          ),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  accent.withValues(alpha: 0.20),
                  accent.withValues(alpha: 0.03),
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: 10,
                  bottom: -8,
                  child: ExcludeSemantics(
                    child: Text(
                      initial,
                      style: KiroText.displayLg.copyWith(
                        fontSize: 52,
                        height: 1,
                        color: accent.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 18,
                  bottom: 18,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(3)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(KiroTokens.gutterLg, 0,
                      KiroTokens.gutterXl + KiroTokens.gutterMd, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.titleMd
                          .copyWith(color: KiroTokens.onSurface),
                    ),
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
