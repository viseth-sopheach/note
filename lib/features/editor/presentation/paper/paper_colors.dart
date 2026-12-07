import 'package:flutter/painting.dart';

/// Notebook paper is always white. Dark paper is no longer used: pages stay
/// white in both light and dark mode so the notebook looks like real paper.
abstract final class PaperColors {
  static const Color surface = Color(0xFFFFFFFF);
  static const Color line = Color(0xFFD9DEE3);
  static const Color ink = Color(0xFF1B1B1F);

  static Color surfaceFor(bool dark) => surface;
  static Color lineFor(bool dark) => line;

  /// Display color of a stroke. Stored data is never changed.
  /// Paper is always white, so ink is returned unchanged.
  static int inkFor(int colorValue, {required bool darkPaper}) => colorValue;
}