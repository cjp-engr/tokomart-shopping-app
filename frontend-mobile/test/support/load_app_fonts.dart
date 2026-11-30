import 'package:flutter/services.dart';

/// Loads the app's own font (PlusJakartaSans, declared in pubspec.yaml) for widget tests.
///
/// Without it a widget test draws every letter in a wide placeholder font, so a screen can
/// overflow in a test and not on a phone. Call it in `setUpAll`.
Future<void> loadAppFonts() async {
  final loader = FontLoader('PlusJakartaSans');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$weight.ttf'));
  }
  await loader.load();
}
