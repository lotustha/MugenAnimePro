import 'package:flutter/material.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/widget/ui/poster_badge.dart';

/// Small pill naming the catalogue a card plays from: `Sub/Dub` or `Hindi`,
/// both on the same dark neutral fill (the accent is not a badge fill). Shown
/// only under the `All` filter, where both catalogues share a row; the caller
/// decides that.
class LanguageBadge extends StatelessWidget {
  const LanguageBadge(this.id, {super.key});

  final CatalogueId id;

  static String labelOf(CatalogueId id) => switch (id) {
        CatalogueId.anikoto => 'Sub/Dub',
        CatalogueId.hindi => 'Hindi',
      };

  @override
  Widget build(BuildContext context) {
    // The one badge look of the app; the label alone tells them apart.
    return PosterBadge(label: labelOf(id));
  }
}
