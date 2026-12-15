import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:palette_generator/palette_generator.dart';

class Utils extends GetxController {
  Future<Color> getPaletteFromImage(ImageProvider imageProvider) async {
    final PaletteGenerator paletteGenerator =
        await PaletteGenerator.fromImageProvider(imageProvider);
    // Content, not chrome: a colour read from the artwork, black when the
    // picture gives none.
    Color dominantColor = paletteGenerator.dominantColor?.color ?? Colors.black;
    return dominantColor;
  }
}
