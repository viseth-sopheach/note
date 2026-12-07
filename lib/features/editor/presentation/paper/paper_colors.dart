import 'package:flutter/painting.dart';

abstract final class PaperColors {
  static const Color surface = Color(0xFFFFFFFF);
  static const Color line = Color(0xFFD9DEE3);
  static const Color ink = Color(0xFF1B1B1F);
  static const Color darkSurface = Color(0xFF202124);
  static const Color darkLine = Color(0xFF45484D);
  static const int darkInk = 0xFFF1F1F1;

  static Color surfaceFor(bool dark) => dark ? darkSurface : surface;
  static Color lineFor(bool dark) => dark ? darkLine : line;

  /// Display color of a stroke. Stored data is never changed.
  /// Display color only; persisted stroke and text colors are untouched.
  static int inkFor(int colorValue, {required bool darkPaper}) {
    if (!darkPaper) return colorValue;
    final color = Color(colorValue);
    return color.computeLuminance() < 0.18 ? darkInk : colorValue;
  }
}
