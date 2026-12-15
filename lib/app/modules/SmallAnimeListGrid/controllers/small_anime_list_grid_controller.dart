import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

// Enum for clarity and type safety
enum ViewMode { grid, list }

class SmallAnimeListGridController extends GetxController {
  final _storage = GetStorage();
  static const String _viewModeKey = 'anime_list_view_mode';

  String title = 'My List';
  var currentViewMode = ViewMode.grid.obs;

  @override
  void onInit() {
    super.onInit();
    // Load the saved view mode when the controller starts
    _loadViewMode();
  }

  /// Toggles between grid and list view and saves the preference.
  void toggleViewMode() {
    if (currentViewMode.value == ViewMode.grid) {
      currentViewMode.value = ViewMode.list;
    } else {
      currentViewMode.value = ViewMode.grid;
    }
    // Save the new mode using its string name ('grid' or 'list')
    _storage.write(_viewModeKey, currentViewMode.value.name);
  }

  /// Loads the view mode from local storage.
  void _loadViewMode() {
    final savedMode = _storage.read<String>(_viewModeKey);
    if (savedMode != null) {
      // Convert the saved string back to our enum
      currentViewMode.value =
          savedMode == 'list' ? ViewMode.list : ViewMode.grid;
    }
  }
}
