import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_search_results.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// `MANGA_BROWSE` — the catalogue filtered (genre chips on the home and the
/// detail). `Get.arguments` is a map with any of `genre`, `type`, `status`,
/// or a bare genre string. The filters stay editable from the app bar.
class MangaBrowseView extends StatefulWidget {
  const MangaBrowseView({super.key});

  @override
  State<MangaBrowseView> createState() => _MangaBrowseViewState();
}

class _MangaBrowseViewState extends State<MangaBrowseView> {
  late MangaSearchQuery _query = queryFromBrowseArgs(Get.arguments);

  String get _title {
    if (_query.genres.length == 1 && _query.type == null) {
      return _query.genres.first;
    }
    final t = _query.type;
    if (_query.genres.isEmpty && t != null) {
      return mangaTypeOptions[t] ?? t;
    }
    return 'Browse manga';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: Text(_title),
        actions: [
          MangaFilterButton(
            count: _query.filterCount,
            onTap: () async {
              final next = await showMangaFilterSheet(context, _query);
              if (next != null && mounted) setState(() => _query = next);
            },
          ),
        ],
      ),
      body: _query.isRunnable
          ? MangaSearchResults(query: _query)
          : const MangaEmptyState(
              icon: Icons.tune,
              title: 'Pick a filter',
              body: 'Choose a genre, type or status to browse.',
            ),
    );
  }
}

/// The browse query a route argument describes.
MangaSearchQuery queryFromBrowseArgs(Object? args) {
  String? nonEmpty(Object? v) {
    final s = v?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  if (args is String) {
    final g = nonEmpty(args);
    return MangaSearchQuery(genres: [if (g != null) g]);
  }
  if (args is Map) {
    final g = nonEmpty(args['genre']);
    return MangaSearchQuery(
      type: nonEmpty(args['type']),
      status: nonEmpty(args['status']),
      genres: [if (g != null) g],
    );
  }
  return MangaSearchQuery();
}
