import 'package:flutter/services.dart';

/// Loads the Kiro faces (Instrument Sans, Space Grotesk) into the test
/// engine, so text is measured as it is on a phone rather than in the
/// test font, whose square glyphs are much wider.
Future<void> loadKiroFonts() async {
  final body = FontLoader('Instrument Sans');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    body.addFont(
        rootBundle.load('assets/fonts/InstrumentSans/InstrumentSans-$f.ttf'));
  }
  final display = FontLoader('Space Grotesk');
  for (final f in ['Medium', 'SemiBold', 'Bold']) {
    display.addFont(
        rootBundle.load('assets/fonts/SpaceGrotesk/SpaceGrotesk-$f.ttf'));
  }
  await Future.wait([body.load(), display.load()]);
}
