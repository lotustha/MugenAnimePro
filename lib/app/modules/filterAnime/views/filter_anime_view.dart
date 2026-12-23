import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';

import '../controllers/filter_anime_controller.dart';

class FilterAnimeView extends GetView<FilterAnimeController> {
  const FilterAnimeView({super.key});

  @override
  Widget build(BuildContext context) {
    // Retrieve the arguments passed from the previous screen
    final String? queryParameters = Get.arguments;

    // Parse the query parameters
    if (queryParameters != null) {
      _parseQueryParameters(queryParameters);
    }

    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: const KiroPageAppBar(title: 'Filter Anime'),
        body: SafeArea(
          top: false,
          child: CenteredColumn(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(KiroTokens.pageMargin,
                  KiroTokens.gutterSm, KiroTokens.pageMargin, 96),
              children: [
                const KiroGroupLabel('Sort and status'),
                KiroListGroup(
                  indent: KiroTokens.gutterLg,
                  children: [
                    Obx(() => _buildPopupMenuButton(
                          title: 'Type',
                          selectedValue: controller.selectedType.value,
                          options: controller.types,
                          onSelected: (value) {
                            controller.selectedType.value = value;
                          },
                        )),
                    Obx(() => _buildPopupMenuButton(
                          title: 'Status',
                          selectedValue: controller.selectedStatus.value,
                          options: controller.statuses,
                          onSelected: (value) {
                            controller.selectedStatus.value = value;
                          },
                        )),
                    Obx(() => _buildPopupMenuButton(
                          title: 'Sort',
                          selectedValue: controller.selectedSort.value,
                          options: controller.sortOptions,
                          onSelected: (value) {
                            controller.selectedSort.value = value;
                          },
                        )),
                  ],
                ),
                const KiroGroupLabel('Narrow down'),
                KiroListGroup(
                  indent: KiroTokens.gutterLg,
                  children: [
                    Obx(() => _buildMultiSelectDialogButton(
                          title: 'Year',
                          selectedValues: controller.selectedYears,
                          options: controller.years,
                        )),
                    Obx(() => _buildMultiSelectDialogButton(
                          title: 'Genre',
                          selectedValues: controller.selectedGenres,
                          options: controller.genres,
                        )),
                    Obx(() => _buildMultiSelectDialogButton(
                          title: 'Season',
                          selectedValues: controller.selectedSeasons,
                          options: controller.seasons,
                        )),
                    Obx(() => _buildMultiSelectDialogButton(
                          title: 'Language',
                          selectedValues: controller.selectedLanguages,
                          options: controller.languages,
                        )),
                  ],
                ),
              ],
            ),
          ),
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: KiroTokens.pageMargin),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kTabletSheetMaxWidth),
            child: KiroPrimaryButton(
              label: 'Apply filters',
              icon: Icons.check_rounded,
              onPressed: () {
                Get.back(result: returnQueryParameters());
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPopupMenuButton({
    required String title,
    required String selectedValue,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) {
    return PopupMenuButton<String>(
      tooltip: title,
      itemBuilder: (context) {
        return options.map((String option) {
          return PopupMenuItem<String>(
            value: option,
            child: Text(option, style: KiroText.bodyMd),
          );
        }).toList();
      },
      onSelected: onSelected,
      child: KiroListRow(
        title: title,
        subtitle: selectedValue.isNotEmpty ? selectedValue : 'Select $title',
        trailing: const Icon(Icons.expand_more_rounded,
            size: 22, color: KiroTokens.onSurfaceVariant),
      ),
    );
  }

  Widget _buildMultiSelectDialogButton({
    required String title,
    required List<String> selectedValues,
    required List<String> options,
  }) {
    return KiroListRow(
      title: title,
      subtitle: selectedValues.isNotEmpty
          ? selectedValues.join(', ')
          : 'Select $title',
      chevron: true,
      onTap: () {
        _showMultiSelectDialog(title, selectedValues, options);
      },
    );
  }

  void _showMultiSelectDialog(
      String title, List<String> selectedValues, List<String> options) {
    showDialog(
      context: Get.context!,
      builder: (context) {
        return Theme(
          data: kiroPageTheme(Theme.of(context)),
          child: AlertDialog(
            backgroundColor: KiroTokens.surfaceContainerHigh,
            surfaceTintColor: Colors.transparent,
            shape: kKiroDialogShape,
            title: Text('Select $title', style: KiroText.headlineMd),
            content: SingleChildScrollView(
              child: ListBody(
                children: options.map((option) {
                  return Obx(() {
                    return CheckboxListTile(
                      title: Text(option, style: KiroText.bodyMd),
                      value: selectedValues.contains(option),
                      onChanged: (bool? value) {
                        if (value != null) {
                          if (value) {
                            selectedValues.add(option);
                          } else {
                            selectedValues.remove(option);
                          }
                        }
                      },
                    );
                  });
                }).toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Get.back(); // Close the dialog
                },
                child: const Text('Done'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _parseQueryParameters(String queryParameters) {
    // Split the query parameters by '&' and process each one
    List<String> params = queryParameters.split('&');
    for (String param in params) {
      // Split each parameter into key and value
      List<String> keyValue = param.split('=');
      if (keyValue.length == 2) {
        String key = keyValue[0]; // The key
        String value = keyValue[1]; // The value

        switch (key) {
          case 'type':
            // Check if the value corresponds to an internal value
            String? typeKey = controller.typesMap.entries
                .firstWhere((entry) => entry.value == value,
                    orElse: () => MapEntry('All', ''))
                .key;
            controller.selectedType.value = typeKey;
            break;
          case 'status':
            String? statusKey = controller.statusesMap.entries
                .firstWhere((entry) => entry.value == value,
                    orElse: () => MapEntry('All', 'all'))
                .key;
            controller.selectedStatus.value = statusKey;
            break;
          case 'season':
            if (value.isNotEmpty) {
              controller.selectedSeasons.addAll(value.split(','));
            }
            break;
          case 'language':
            if (value.isNotEmpty) {
              controller.selectedLanguages.addAll(value.split(','));
            }
            break;
          case 'sort':
            controller.selectedSort.value =
                value.isNotEmpty ? value : 'default';
            break;
          case 'year':
            if (value.isNotEmpty) {
              controller.selectedYears.addAll(value.split(','));
            }
            break;
          case 'genres':
            if (value.isNotEmpty) {
              List<String> genreValues = value.split(',');
              for (String genreValue in genreValues) {
                String? genreKey = controller.genresMap.entries
                    .firstWhere((entry) => entry.value == genreValue,
                        orElse: () => MapEntry('', ''))
                    .key;
                if (genreKey.isNotEmpty) {
                  controller.selectedGenres.add(genreKey);
                }
              }
            }
            break;
        }
      }
    }
  }

  String returnQueryParameters() {
    String type = controller.typesMap[controller.selectedType.value] ?? '';
    String status =
        controller.statusesMap[controller.selectedStatus.value] ?? '';
    String season = controller.selectedSeasons
        .map((season) => controller.seasonsMap.entries
            .firstWhere((entry) => entry.value == season)
            .key)
        .join(',');
    String language = controller.selectedLanguages.join(',');
    String sort = controller.selectedSort.value;
    String year = controller.selectedYears.join(',');

    String genre = controller.selectedGenres
        .map((selectedGenre) => controller.genresMap[selectedGenre] ?? '')
        .where((id) => id.isNotEmpty) // Filter out any empty values
        .join(',');

    String query = '';
    if (type != '') {
      query += '&type=$type';
    }
    if (status != '') {
      query += '&status=$status';
    }
    if (season != '') {
      query += '&season=$season';
    }
    if (language != '') {
      query += '&language=$language';
    }
    if (sort != '') {
      if (sort == 'Default') {
        sort = 'default';
      }
      query += '&sort=$sort';
    }
    if (year.isNotEmpty) {
      query += '&year=$year';
    }
    if (genre.isNotEmpty) {
      query += '&genres=$genre';
    }
    return query.isNotEmpty ? query : '';
  }
}
