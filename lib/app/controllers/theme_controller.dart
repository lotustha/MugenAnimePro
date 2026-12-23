import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';

class ThemeController extends GetxController {
  final LocalStorageService storageService = Get.find<LocalStorageService>();

  Rx<ThemeMode> themeMode = ThemeMode.light.obs;

  @override
  void onInit() {
    // Initialize with the stored theme
    themeMode.value = storageService.themeMode;
    super.onInit();
  }

  void toggleTheme() {
    themeMode.value =
        themeMode.value == ThemeMode.light ? ThemeMode.dark : ThemeMode.light;
    // Update the theme in storage and apply it
    storageService.updateTheme(themeMode.value);
  }
}
