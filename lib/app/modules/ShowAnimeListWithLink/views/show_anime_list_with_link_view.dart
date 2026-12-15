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
                  maxCrossAxisExtent: 180,
                  crossAxisSpacing: KiroTokens.gutterMd,
                  mainAxisSpacing: KiroTokens.gutterMd,
                  mainAxisExtent: 56,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) =>
                      _GenreTile(genre: Genres.genresList[index]),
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

/// One genre: a `surface-container` tile with a hairline, radius 6, the
/// name in label-lg.
class _GenreTile extends StatelessWidget {
  const _GenreTile({required this.genre});
  final Genres genre;

  @override
  Widget build(BuildContext context) {
    final name = '${genre.name}';
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: Material(
        color: KiroTokens.surfaceContainer,
        shape: const RoundedRectangleBorder(
          borderRadius: KiroTokens.borderSm,
          side: BorderSide(color: KiroTokens.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          highlightColor: KiroTokens.surfaceContainerHigh,
          splashColor: Colors.transparent,
          onTap: () => Get.to(
            () => const SearchViewPage(),
            binding: SearchBinding(),
            arguments: genre.name,
          ),
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: KiroTokens.gutterMd),
            child: Center(
              child: Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: KiroText.labelLg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
