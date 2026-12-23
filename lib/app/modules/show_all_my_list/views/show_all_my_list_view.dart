import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/small_anime_list_grid_view.dart';

import '../controllers/show_all_my_list_controller.dart';

class ShowAllMyListView extends GetView<ShowAllMyListController> {
  const ShowAllMyListView({super.key});

  @override
  Widget build(BuildContext context) {
    final ShowAllMyListController controller =
        Get.find<ShowAllMyListController>();
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(title: controller.appBarTitle),
        body: controller.animeList.isEmpty
            ? const KiroEmptyState(
                icon: Icons.bookmark_border_rounded,
                title: 'Nothing here yet',
              )
            : KiroPosterTextClamp(
                child: SmallAnimeListGridView(
                  animeList: controller.animeList,
                  width: Get.width,
                  height: Get.width,
                  isManga: controller.isManga,
                ),
              ),
      ),
    );
  }
}
